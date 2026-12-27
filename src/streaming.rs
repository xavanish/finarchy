//! Explicit, bounded Jellyfin HLS negotiation. Direct play never negotiates a transcode.
use crate::{
    json, media, playback, servers, string_of, State, Value, CLIENT, DEVICE, DEVICE_ID, VERSION,
};
use std::{
    io::Read,
    time::{Duration, Instant},
};
pub struct Stream {
    pub url: String,
    pub session_id: String,
    pub quality: String,
    pub audio_index: i64,
    pub transcoded: bool,
    pub diagnostics: Value,
}

// One bounded measurement only when the viewer chose Auto. Include request
// latency, reserve 25% headroom and never probe by downloading the movie.
fn connection_rate(state: &State) -> Option<u64> {
    const SIZE: u64 = 524288;
    let agent = ureq::AgentBuilder::new().redirects(0).build();
    let start = Instant::now();
    let response = agent
        .get(&format!(
            "{}/Playback/BitrateTestBytes?size={SIZE}",
            state.config.server
        ))
        .set(
            "Authorization",
            &format!("MediaBrowser Token=\"{}\"", state.token.as_deref()?),
        )
        .set("Accept-Encoding", "identity")
        .timeout(Duration::from_secs(3))
        .call()
        .ok()?;
    if response.status() != 200 || response.content_type() != "application/octet-stream" {
        return None;
    }
    let count = std::io::copy(
        &mut response.into_reader().take(SIZE + 1),
        &mut std::io::sink(),
    )
    .ok()?;
    (count == SIZE).then(|| SIZE * 8000 / (start.elapsed().as_millis() as u64).max(1))
}

fn auto_profile(rate: u64, source: u64, limit: u64, height: u64) -> &'static str {
    let budget = (rate * 3 / 4).min(limit);
    if source <= budget || source <= 1_500_000 {
        "direct"
    } else if budget >= 8_000_000 && height >= 1080 {
        "1080p"
    } else if budget >= 4_000_000 && height >= 720 {
        "720p"
    } else {
        "480p"
    }
}

pub fn prepare(
    state: &State,
    item_id: &str,
    source: &Value,
    streams: &[Value],
    params: &Value,
    user: &Value,
    runtime: u64,
) -> Result<Stream, String> {
    let requested_quality = params
        .get("quality")
        .map(|v| v.as_str().ok_or("Invalid playback quality."))
        .transpose()?
        .unwrap_or("direct");
    let video = streams
        .iter()
        .find(|t| t["Type"] == "Video")
        .unwrap_or(&Value::Null);
    let bitrate = source["Bitrate"]
        .as_u64()
        .or_else(|| video["BitRate"].as_u64())
        .filter(|n| *n > 0);
    let height = video["Height"].as_u64().filter(|n| *n <= 32768);
    let limit = user["Policy"]["RemoteClientBitrateLimit"]
        .as_u64()
        .filter(|n| *n > 0)
        .unwrap_or(u64::MAX);
    let mut measured = None;
    let mut reason = "direct";
    let quality = if requested_quality == "auto" {
        if params["confirmed"] != true || params["together"] == true {
            return Err("Select Auto explicitly for individual playback.".into());
        }
        if runtime == 0
            || source["IsInfiniteStream"] == true
            || source["RequiresOpening"] == true
            || !media::valid_id(&string_of(source, "Id"))
            || limit < 256000
            || user["Policy"]["EnableVideoPlaybackTranscoding"] != true
            || user["Policy"]["EnableAudioPlaybackTranscoding"] != true
        {
            reason = "unavailable";
            "direct"
        } else if let Some(original) = bitrate {
            measured = connection_rate(state);
            if let Some(rate) = measured {
                let selected = auto_profile(rate, original, limit, height.unwrap_or(1080));
                reason = if selected == "direct" {
                    "fits"
                } else if limit < rate * 3 / 4 {
                    "limit"
                } else {
                    "bandwidth"
                };
                selected
            } else {
                reason = "unmeasured";
                "direct"
            }
        } else {
            reason = "unknown";
            "direct"
        }
    } else {
        if requested_quality != "direct" {
            reason = "manual"
        }
        requested_quality
    };
    let codec: String = string_of(video, "Codec")
        .chars()
        .filter(|c| c.is_ascii_alphanumeric() || matches!(c, '-' | '_' | '.'))
        .take(24)
        .collect();
    let mut diagnostics = json!({"sourceBitrate":bitrate,"width":video["Width"].as_u64().filter(|n|*n<=32768),
        "height":height,"videoCodec":codec,"connectionBps":measured,"reason":reason});
    let profile = match quality {
        "direct" => None,
        "1080p" => Some((1920, 1080, 8_000_000u64)),
        "720p" => Some((1280, 720, 4_000_000)),
        "480p" => Some((854, 480, 1_500_000)),
        _ => return Err("Choose Direct play, 1080p, 720p or 480p.".into()),
    };
    let tracks = media::audio_tracks(streams);
    let requested = params
        .get("audioIndex")
        .map(|v| {
            v.as_i64()
                .filter(|n| (-1..=65535).contains(n))
                .ok_or("Invalid requested audio track.")
        })
        .transpose()?;
    let audio_index = requested
        .filter(|n| *n >= 0)
        .or_else(|| crate::playback_choices::audio(state, item_id, &tracks))
        .or_else(|| {
            source["DefaultAudioStreamIndex"].as_i64().filter(|n| {
                *n >= 0
                    && tracks
                        .iter()
                        .any(|t| t["index"] == *n && t["available"] == true)
            })
        })
        .or_else(|| {
            tracks
                .iter()
                .find(|t| t["available"] == true)
                .and_then(|t| t["index"].as_i64())
        })
        .unwrap_or(-1);
    if audio_index >= 0
        && !tracks
            .iter()
            .any(|t| t["index"] == audio_index && t["available"] == true)
    {
        return Err("That audio track is not available in this media source.".into());
    }
    let source_id = string_of(source, "Id");
    if let Some((width, height, mut bitrate)) = profile {
        if source["IsInfiniteStream"] == true || source["RequiresOpening"] == true {
            return Err(
                "Only finite on-demand video sources can use these quality presets.".into(),
            );
        }
        if params["confirmed"] != true {
            return Err("Explicitly confirm starting server-side transcoding.".into());
        }
        if user["Policy"]["EnableVideoPlaybackTranscoding"] != true
            || user["Policy"]["EnableAudioPlaybackTranscoding"] != true
        {
            return Err(
                "This account does not allow the requested video/audio transcoding.".into(),
            );
        }
        if !media::valid_id(&source_id) {
            return Err("A valid media source is required for transcoding.".into());
        }
        if let Some(limit) = user["Policy"]["RemoteClientBitrateLimit"]
            .as_u64()
            .filter(|n| *n > 0)
        {
            bitrate = bitrate.min(limit);
        }
        if bitrate < 256000 {
            return Err("The account's bitrate limit is too low for these quality presets.".into());
        }
        // Always negotiate the complete zero-origin VOD timeline. Qt seeks to the
        // absolute resume position; neither captions nor watch progress get offsets.
        let body = json!({"UserId":state.config.user_id,"MediaSourceId":source_id,"StartTimeTicks":0,
            "MaxStreamingBitrate":bitrate,"AudioStreamIndex":if audio_index>=0{Some(audio_index)}else{None},"SubtitleStreamIndex":-1,"MaxAudioChannels":2,
            "EnableDirectPlay":false,"EnableDirectStream":false,"EnableTranscoding":true,
            "AllowVideoStreamCopy":false,"AllowAudioStreamCopy":false,"AutoOpenLiveStream":false,"AlwaysBurnInSubtitleWhenTranscoding":false,
            "DeviceProfile":{"Name":"Finarchy explicit H264/AAC HLS","MaxStreamingBitrate":bitrate,"DirectPlayProfiles":[],
                "TranscodingProfiles":[{"Container":"ts","Type":"Video","VideoCodec":"h264","AudioCodec":"aac","Protocol":"hls","Context":"Streaming","MaxAudioChannels":"2","MinSegments":2,"SegmentLength":3}],
                "CodecProfiles":[{"Type":"Video","Codec":"h264","Conditions":[{"Condition":"LessThanEqual","Property":"Width","Value":width.to_string(),"IsRequired":true},{"Condition":"LessThanEqual","Property":"Height","Value":height.to_string(),"IsRequired":true}]}],
                "SubtitleProfiles":[{"Format":"vtt","Method":"External"}]}});
        let info = post_info(state, item_id, &body)?;
        if !info["ErrorCode"].is_null() {
            return Err(
                "Jellyfin refused this transcoding profile. Direct play was not substituted."
                    .into(),
            );
        }
        let session_id = string_of(&info, "PlaySessionId");
        if !media::valid_id(&session_id) {
            return Err("Jellyfin did not return a valid transcoding session.".into());
        }
        let sources = info["MediaSources"]
            .as_array()
            .filter(|s| s.len() <= 64)
            .ok_or("Invalid playback-info response.")?;
        let negotiated = sources
            .iter()
            .find(|s| servers::same(&string_of(s, "Id"), &source_id))
            .ok_or("Jellyfin returned a different media source.")?;
        if negotiated["SupportsTranscoding"] != true || negotiated["RequiresOpening"] == true {
            return Err("This source cannot use the requested on-demand transcode.".into());
        }
        let selected = negotiated["DefaultAudioStreamIndex"]
            .as_i64()
            .unwrap_or(audio_index);
        let selected = if audio_index >= 0 {
            audio_index
        } else {
            selected
        };
        if !(-1..=65535).contains(&selected) {
            return Err("Jellyfin returned an invalid audio stream index.".into());
        }
        let url = hls_url(
            &state.config,
            item_id,
            &source_id,
            &session_id,
            &string_of(negotiated, "TranscodingUrl"),
            selected,
            width,
            height,
            bitrate,
        )?;
        diagnostics["targetBps"] = json!(bitrate);
        return Ok(Stream {
            url,
            session_id,
            quality: quality.into(),
            audio_index: selected,
            transcoded: true,
            diagnostics,
        });
    }
    let session_id = playback::session_id()?;
    let mut url = format!(
        "{}/Videos/{item_id}/stream?static=true&playSessionId={session_id}",
        state.config.server
    );
    if media::valid_id(&source_id) {
        url.push_str(&format!("&mediaSourceId={source_id}"));
    }
    Ok(Stream {
        url,
        session_id,
        quality: "direct".into(),
        audio_index,
        transcoded: false,
        diagnostics,
    })
}
fn post_info(state: &State, id: &str, body: &Value) -> Result<Value, String> {
    let device = if state.config.device_id.is_empty() {
        DEVICE_ID
    } else {
        &state.config.device_id
    };
    let authorization=format!("MediaBrowser Client=\"{CLIENT}\", Device=\"{DEVICE}\", DeviceId=\"{device}\", Version=\"{VERSION}\", Token=\"{}\"",state.token.as_deref().unwrap_or_default());
    let response=ureq::AgentBuilder::new().redirects(0).timeout(Duration::from_secs(15)).build().post(&format!("{}/Items/{id}/PlaybackInfo",state.config.server)).set("Authorization",&authorization).send_json(body).map_err(|_|"Jellyfin could not prepare this transcode. No automatic direct-play fallback was started.")?;
    let mut text = String::new();
    response
        .into_reader()
        .take(2 * 1024 * 1024 + 1)
        .read_to_string(&mut text)
        .map_err(|_| "Could not read playback information.")?;
    if text.len() > 2 * 1024 * 1024 {
        return Err("Playback information exceeded its size limit.".into());
    }
    serde_json::from_str(&text).map_err(|_| "Invalid Jellyfin playback information.".into())
}
#[allow(clippy::too_many_arguments)]
fn hls_url(
    config: &crate::Config,
    item: &str,
    source: &str,
    session: &str,
    raw: &str,
    audio: i64,
    width: i32,
    height: i32,
    bitrate: u64,
) -> Result<String, String> {
    if raw.is_empty() || raw.len() > 16384 {
        return Err("Jellyfin did not provide a bounded HLS URL.".into());
    }
    let base = ureq::get(&format!("{}/", config.server))
        .request_url()
        .map_err(|_| "Invalid server URL.")?
        .as_url()
        .clone();
    let prefix = base.path().trim_end_matches('/');
    let candidate = if raw.starts_with('/')
        && !raw.starts_with("//")
        && !prefix.is_empty()
        && !raw.starts_with(&format!("{prefix}/"))
    {
        format!("{prefix}{raw}")
    } else {
        raw.to_string()
    };
    let mut url = base.join(&candidate).map_err(|_| "Invalid HLS URL.")?;
    let expected = format!("{prefix}/Videos/{item}/master.m3u8");
    // Jellyfin 12 can return canonical dashed GUIDs for compact item IDs.
    // Accept only that exact UUID alias, never arbitrary path normalization.
    let path_matches = url.path().eq_ignore_ascii_case(&expected)
        || alternate_guid(item).is_some_and(|alias| {
            url.path()
                .eq_ignore_ascii_case(&format!("{prefix}/Videos/{alias}/master.m3u8"))
        });
    if url.origin() != base.origin()
        || !url.username().is_empty()
        || url.password().is_some()
        || url.fragment().is_some()
        || !path_matches
    {
        return Err("Jellyfin returned an untrusted or unrelated HLS destination. No credential was forwarded.".into());
    }
    let controlled = [
        "api_key",
        "apikey",
        "token",
        "starttimeticks",
        "subtitleStreamIndex",
        "audioStreamIndex",
        "playSessionId",
        "deviceId",
        "userId",
        "mediaSourceId",
        "maxWidth",
        "maxHeight",
        "videoCodec",
        "audioCodec",
        "videoBitRate",
        "audioBitRate",
        "maxAudioChannels",
        "static",
        "allowVideoStreamCopy",
        "allowAudioStreamCopy",
        "enableAutoStreamCopy",
        "segmentContainer",
    ];
    let pairs: Vec<(String, String)> = url
        .query_pairs()
        .filter(|(k, _)| !controlled.iter().any(|c| k.eq_ignore_ascii_case(c)))
        .map(|(k, v)| (k.into_owned(), v.into_owned()))
        .collect();
    let device = if config.device_id.is_empty() {
        DEVICE_ID
    } else {
        &config.device_id
    };
    url.query_pairs_mut()
        .clear()
        .extend_pairs(pairs)
        .append_pair("StartTimeTicks", "0")
        .append_pair("SubtitleStreamIndex", "-1")
        .append_pair("PlaySessionId", session)
        .append_pair("DeviceId", device)
        .append_pair("UserId", &config.user_id)
        .append_pair("MediaSourceId", source)
        .append_pair("MaxWidth", &width.to_string())
        .append_pair("MaxHeight", &height.to_string())
        .append_pair("VideoCodec", "h264")
        .append_pair("AudioCodec", "aac")
        .append_pair("VideoBitRate", &(bitrate - 192000).to_string())
        .append_pair("AudioBitRate", "192000")
        .append_pair("MaxAudioChannels", "2")
        .append_pair("AllowVideoStreamCopy", "false")
        .append_pair("AllowAudioStreamCopy", "false")
        .append_pair("EnableAutoStreamCopy", "false")
        .append_pair("SegmentContainer", "ts");
    if audio >= 0 {
        url.query_pairs_mut()
            .append_pair("AudioStreamIndex", &audio.to_string());
    }
    Ok(url.to_string())
}
fn alternate_guid(id: &str) -> Option<String> {
    if id.len() == 32 && id.bytes().all(|c| c.is_ascii_hexdigit()) {
        Some(format!(
            "{}-{}-{}-{}-{}",
            &id[..8],
            &id[8..12],
            &id[12..16],
            &id[16..20],
            &id[20..]
        ))
    } else if id.len() == 36
        && id.bytes().enumerate().all(|(i, c)| {
            if [8, 13, 18, 23].contains(&i) {
                c == b'-'
            } else {
                c.is_ascii_hexdigit()
            }
        })
    {
        Some(id.replace('-', ""))
    } else {
        None
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn auto_quality_leaves_headroom_and_respects_caps() {
        assert_eq!(
            auto_profile(20_000_000, 12_000_000, u64::MAX, 1080),
            "direct"
        );
        assert_eq!(
            auto_profile(12_000_000, 12_000_000, u64::MAX, 1080),
            "1080p"
        );
        assert_eq!(
            auto_profile(12_000_000, 12_000_000, 4_000_000, 1080),
            "720p"
        );
        assert_eq!(auto_profile(5_000_000, 12_000_000, u64::MAX, 1080), "480p");
        assert_eq!(auto_profile(12_000_000, 12_000_000, u64::MAX, 720), "720p");
    }
    #[test]
    fn hls_accepts_only_exact_guid_aliases_on_the_trusted_route() {
        let config = crate::Config {
            server: "https://media.example.invalid/jellyfin".into(),
            ..Default::default()
        };
        let compact = "0123456789abcdef0123456789abcdef";
        let dashed = "01234567-89ab-cdef-0123-456789abcdef";
        for (item, path) in [(compact, dashed), (dashed, compact)] {
            let raw = format!("/videos/{path}/master.m3u8?ApiKey=stale&api_key=also-stale");
            let output = hls_url(
                &config, item, compact, compact, &raw, 4, 854, 480, 1_500_000,
            )
            .unwrap();
            assert!(!output.contains("stale"));
            let parsed = ureq::get(&output).request_url().unwrap();
            assert_eq!(
                parsed
                    .as_url()
                    .query_pairs()
                    .filter(|(k, _)| k.eq_ignore_ascii_case("api_key")
                        || k.eq_ignore_ascii_case("apikey"))
                    .count(),
                0
            );
        }
        for raw in [
            format!("https://foreign.invalid/Videos/{dashed}/master.m3u8"),
            format!("https://name@media.example.invalid/jellyfin/Videos/{dashed}/master.m3u8"),
            format!("/Videos/{dashed}/other.m3u8"),
            format!("/Users/{dashed}/master.m3u8"),
            format!("/Videos/{dashed}/master.m3u8#fragment"),
            "/Videos/01234567-89ab-cdef-0123-456789abcdee/master.m3u8".into(),
            "/Videos/012345678-9ab-cdef-0123-456789abcdef/master.m3u8".into(),
        ] {
            assert!(
                hls_url(&config, compact, compact, compact, &raw, 4, 854, 480, 1_500_000).is_err()
            );
        }
        assert!(alternate_guid("abc").is_none());
        assert!(alternate_guid("012345678-9ab-cdef-0123-456789abcdef").is_none());
    }

    #[test]
    fn hls_urls_preserve_base_paths_but_never_foreign_origins_or_offsets() {
        let config = crate::Config {
            server: "https://media.example.invalid/jellyfin".into(),
            user_id: "abcdef".into(),
            device_id: "entry-device".into(),
            ..Default::default()
        };
        for raw in [
            "/Videos/abc/master.m3u8?STARTTIMETICKS=900&API_KEY=stale&AudioStreamIndex=99",
            "/jellyfin/Videos/abc/master.m3u8",
            "Videos/abc/master.m3u8",
        ] {
            let value =
                hls_url(&config, "abc", "abc", "ddd", raw, 9, 1280, 720, 4_000_000).unwrap();
            assert!(
                value.starts_with("https://media.example.invalid/jellyfin/Videos/abc/master.m3u8?")
            );
            let parsed = ureq::get(&value).request_url().unwrap();
            let query: Vec<_> = parsed.as_url().query_pairs().collect();
            assert_eq!(
                query
                    .iter()
                    .filter(|(k, _)| k.eq_ignore_ascii_case("starttimeticks"))
                    .count(),
                1
            );
            assert!(query.iter().any(|(k, v)| k == "StartTimeTicks" && v == "0"));
            assert!(query
                .iter()
                .any(|(k, v)| k == "DeviceId" && v == "entry-device"));
            assert!(!value.contains("stale"));
        }
        for raw in [
            "//foreign.invalid/Videos/abc/master.m3u8",
            "https://foreign.invalid/Videos/abc/master.m3u8",
            "/Videos/def/master.m3u8",
            "/Videos/abc/master.m3u8#fragment",
        ] {
            assert!(hls_url(&config, "abc", "abc", "ddd", raw, 9, 1280, 720, 4_000_000).is_err());
        }
    }
}
