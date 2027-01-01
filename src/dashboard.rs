//! Administrator dashboard. Never expose raw session/system payloads.
use crate::{json, State, Value};
use std::io::Read;
use std::time::Duration;

fn get(state: &State, path: &str) -> Result<Value, String> {
    let response = ureq::AgentBuilder::new()
        .redirects(0)
        .timeout(Duration::from_secs(15))
        .build()
        .get(&format!("{}{path}", state.config.server))
        .set("Authorization", &format!("MediaBrowser Token=\"{}\"", state.token.as_deref().unwrap_or_default()))
        .set("Accept", "application/json")
        .call()
        .map_err(|_| "Could not load the administrator dashboard. Check your session, permissions, and connection.".to_string())?;
    if response.status() != 200 {
        return Err("Jellyfin redirected or rejected the dashboard request.".into());
    }
    let mut bytes = Vec::new();
    response
        .into_reader()
        .take(1024 * 1024 + 1)
        .read_to_end(&mut bytes)
        .map_err(|_| "Could not read dashboard data.".to_string())?;
    if bytes.len() > 1024 * 1024 {
        return Err("Dashboard response is too large.".into());
    }
    serde_json::from_slice(&bytes).map_err(|_| "Jellyfin returned invalid dashboard data.".into())
}
fn administrator(state: &State) -> Result<(), String> {
    if !state.configured() {
        return Err("Not signed in.".into());
    }
    let user = get(state, "/Users/Me")?;
    if !crate::account::active_administrator(state, &user) {
        return Err("The server dashboard is only available to active administrators.".into());
    }
    Ok(())
}
fn text(value: &Value, key: &str) -> String {
    value[key]
        .as_str()
        .unwrap_or_default()
        .chars()
        .take(512)
        .collect()
}

fn playback_ms(value: &Value) -> Option<u64> {
    // Jellyfin reports 100 ns ticks. Bound the display to one year of media.
    let ms = value.as_u64()? / 10_000;
    (ms <= 365 * 24 * 60 * 60 * 1000).then_some(ms)
}

fn session_artwork(state: &State, item: &Value) -> Vec<String> {
    let id = item["Id"].as_str().unwrap_or_default();
    let parent = item["ParentBackdropItemId"].as_str().unwrap_or_default();
    let mut urls = Vec::new();
    let mut add = |owner: &str, kind: &str| {
        if crate::media::valid_id(owner) {
            let url = format!(
                "{}/Items/{owner}/Images/{kind}?maxWidth=640&maxHeight=360&quality=80",
                state.config.server
            );
            if !urls.contains(&url) {
                urls.push(url);
            }
        }
    };
    // Jellyfin image routes can serve tokenless images. Do not include admin
    // credentials in dashboard URLs. If unavailable, the UI keeps its themed card.
    if item["ImageTags"]["Thumb"]
        .as_str()
        .is_some_and(|s| !s.is_empty())
    {
        add(id, "Thumb");
    }
    if item["BackdropImageTags"][0]
        .as_str()
        .is_some_and(|s| !s.is_empty())
    {
        add(id, "Backdrop");
    }
    if !parent.is_empty() {
        add(parent, "Backdrop");
    }
    add(id, "Primary");
    if urls.len() > 3 {
        urls.remove(2); // Keep the item's primary image as the final fallback.
    }
    urls
}

// A stale TranscodingInfo object can outlive playback. Only interpret it
// for sessions explicitly marked Transcode by Jellyfin.
fn method(session: &Value) -> &'static str {
    if !session["NowPlayingItem"].is_object() {
        return "Idle";
    }
    match session["PlayState"]["PlayMethod"].as_str() {
        Some("DirectPlay") => "DirectPlay",
        Some("DirectStream") => "DirectStream",
        Some("Transcode") => "Transcode",
        _ => "Unknown",
    }
}

fn output_bitrate(info: &Value) -> Option<u64> {
    info["Bitrate"]
        .as_u64()
        .filter(|n| (1..=1_000_000_000).contains(n))
}

fn transcode_details(session: &Value) -> Value {
    let info = &session["TranscodingInfo"];
    if method(session) != "Transcode" || !info.is_object() {
        return Value::Null;
    }
    // Group known reasons only. Do not copy arbitrary server error text,
    // command lines, device identifiers or source URLs into the UI.
    let mut reasons = Vec::new();
    for reason in info["TranscodeReasons"]
        .as_array()
        .into_iter()
        .flatten()
        .take(32)
    {
        let category = match reason.as_str().unwrap_or_default() {
            "ContainerNotSupported" => "container",
            "VideoCodecNotSupported"
            | "VideoProfileNotSupported"
            | "VideoLevelNotSupported"
            | "VideoBitDepthNotSupported"
            | "VideoRangeTypeNotSupported"
            | "VideoResolutionNotSupported"
            | "VideoFramerateNotSupported"
            | "VideoCodecTagNotSupported" => "video",
            "AudioCodecNotSupported"
            | "AudioChannelsNotSupported"
            | "AudioSampleRateNotSupported"
            | "AudioProfileNotSupported"
            | "AudioIsExternal"
            | "AudioBitDepthNotSupported" => "audio",
            "SubtitleCodecNotSupported" | "SubtitleIsExternal" => "subtitles",
            "VideoBitrateNotSupported"
            | "AudioBitrateNotSupported"
            | "BitrateTooHigh"
            | "ContainerBitrateExceedsLimit" => "bitrate",
            "DirectPlayError" => "directPlay",
            _ => continue,
        };
        if !reasons.contains(&category) {
            reasons.push(category);
        }
    }
    let dimension = |key: &str| info[key].as_u64().filter(|v| (1..=16384).contains(v));
    json!({"videoDirect":info["IsVideoDirect"].as_bool(),"audioDirect":info["IsAudioDirect"].as_bool(),
           "bitrate":output_bitrate(info),"width":dimension("Width"),"height":dimension("Height"),
           "reasons":reasons})
}

fn playback_summary(sessions: &[Value]) -> Value {
    let (mut direct, mut stream, mut transcode, mut unknown, mut paused) = (0, 0, 0, 0, 0);
    let (mut video_encodes, mut rated, mut output) = (0, 0, 0_u64);
    for session in sessions {
        let mode = method(session);
        if mode == "Idle" {
            continue;
        }
        if session["PlayState"]["IsPaused"] == true {
            paused += 1;
            continue;
        }
        match mode {
            "DirectPlay" => direct += 1,
            "DirectStream" => stream += 1,
            "Transcode" => {
                transcode += 1;
                let info = &session["TranscodingInfo"];
                if info["IsVideoDirect"] == false {
                    video_encodes += 1;
                }
                if let Some(rate) = output_bitrate(info) {
                    rated += 1;
                    output += rate;
                }
            }
            _ => unknown += 1,
        }
    }
    json!({"playing":direct+stream+transcode+unknown,"paused":paused,
           "directPlay":direct,"directStream":stream,"transcoding":transcode,"unknown":unknown,
           "videoEncodes":video_encodes,"ratedTranscodes":rated,"outputBitrate":output})
}

fn session_row(state: &State, session: &Value) -> Value {
    let item = &session["NowPlayingItem"];
    let play_state = &session["PlayState"];
    let playing = item.is_object();
    let duration_ms = playback_ms(&item["RunTimeTicks"]).filter(|n| *n > 0);
    let position_ms = playback_ms(&play_state["PositionTicks"])
        .filter(|n| playing && duration_ms.is_none_or(|duration| *n <= duration));
    let episode_number = |key: &str| {
        item[key]
            .as_u64()
            .filter(|n| item["Type"] == "Episode" && *n < 10_000)
    };
    json!({
        "user":text(session,"UserName"),"client":text(session,"Client"),
        "clientVersion":text(session,"ApplicationVersion"),"device":text(session,"DeviceName"),
        "lastActivity":text(session,"LastActivityDate"),"title":text(item,"Name"),
        "type":text(item,"Type"),"series":text(item,"SeriesName"),
        "season":episode_number("ParentIndexNumber"),"episode":episode_number("IndexNumber"),
        "playing":playing,"paused":playing && play_state["IsPaused"] == true,
        "method":method(session),"transcode":transcode_details(session),
        "durationMs":duration_ms,"positionMs":position_ms,
        "artwork":if playing {session_artwork(state,item)}else{Vec::new()}
    })
}

pub fn overview(state: &State, params: &Value) -> Result<Value, String> {
    if params["action"] == "scanStatus" {
        if params
            .as_object()
            .is_none_or(|p| p.len() != 1 || !p.contains_key("action"))
        {
            return Err("Library scan status accepts no additional parameters.".into());
        }
        return crate::tasks::library_scan_status(state);
    }
    if params["action"] == "scanAll" {
        if params.as_object().is_none_or(|p| {
            p.len() != 2 || !p.contains_key("action") || !p.contains_key("confirmed")
        }) || params["confirmed"] != true
        {
            return Err("An explicit full-library scan request is required.".into());
        }
        // Recheck the active account immediately before the single mutation.
        administrator(state)?;
        let response = ureq::AgentBuilder::new()
            .redirects(0)
            .timeout(Duration::from_secs(15))
            .build()
            .post(&format!(
                "{}{path}",
                state.config.server,
                path = "/Library/Refresh"
            ))
            .set(
                "Authorization",
                &format!(
                    "MediaBrowser Token=\"{}\"",
                    state.token.as_deref().unwrap_or_default()
                ),
            )
            .call()
            .map_err(|error| match error {
                ureq::Error::Status(status, _) => {
                    format!("Jellyfin rejected the full-library scan request (HTTP {status}).")
                }
                _ => "Could not confirm the full-library scan request. It may already have been accepted; check Jellyfin before retrying.".into(),
            })?;
        if !(200..300).contains(&response.status()) {
            return Err("Jellyfin rejected the full-library scan request.".into());
        }
        return Ok(json!({"requested":true,"message":"Full-library scan requested."}));
    }
    if params.as_object().is_none_or(|p| !p.is_empty()) {
        return Err(
            "The dashboard supports only an overview, scan status, or explicit full-library scan request.".into(),
        );
    }
    administrator(state)?;
    let info = get(state, "/System/Info")?;
    let sessions = get(state, "/Sessions")?;
    let activity = get(state, "/System/ActivityLog/Entries?StartIndex=0&Limit=20")?;
    if !info.is_object() || !sessions.is_array() || !activity["Items"].is_array() {
        return Err("Jellyfin returned unexpected dashboard data.".into());
    }
    // Active and paused playback should not be hidden by the 100-session cap.
    // Retain server order within each group; do not return connection details.
    let session_list = sessions.as_array().unwrap();
    let playback_rank = |s: &Value| match s["NowPlayingItem"].is_object() {
        true if s["PlayState"]["IsPaused"] == true => 1,
        true => 0,
        false => 2,
    };
    let mut session_order: Vec<&Value> = session_list.iter().collect();
    session_order.sort_by_key(|s| playback_rank(s));
    let session_rows: Vec<Value> = session_order
        .into_iter()
        .take(100)
        .map(|s| session_row(state, s))
        .collect();
    let entries: Vec<Value> = activity["Items"].as_array().unwrap().iter().take(20).map(|a| {
        json!({"name":text(a,"Name"),"date":text(a,"Date"),"type":text(a,"Type"),"severity":text(a,"Severity")})
    }).collect();
    administrator(state)?;
    Ok(
        json!({"server":{"name":text(&info,"ServerName"),"version":text(&info,"Version"),
        "operatingSystem":text(&info,"OperatingSystem"),"architecture":text(&info,"SystemArchitecture"),
        "pendingRestart":info["HasPendingRestart"].as_bool()},
        "playback":playback_summary(session_list),
        "sessions":session_rows,"sessionTotal":session_list.len(),
        "activity":entries,"activityTotal":activity["TotalRecordCount"].as_u64().unwrap_or(0)}),
    )
}
