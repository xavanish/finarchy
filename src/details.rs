//! Item metadata and authenticated, bounded subtitle retrieval.
use crate::{discovery, http_error, http_get, media, present_item, string_of, State};
use serde_json::{json, Value};
use std::io::Read;
use std::time::Duration;

pub fn fetch_item(state: &State, id: &str) -> Result<Value, String> {
    if !state.configured() {
        return Err("Not signed in.".into());
    }
    if !media::valid_id(id) {
        return Err("Invalid item ID.".into());
    }
    http_get(
        &format!(
            "{}/Users/{}/Items/{}",
            state.config.server, state.config.user_id, id
        ),
        state.token.as_deref().unwrap_or_default(),
    )
}

pub fn details(state: &State, params: &Value) -> Result<Value, String> {
    let id = string_of(params, "itemId");
    let item = fetch_item(state, &id)?;
    if !crate::servers::same(&id, &string_of(&item, "Id")) {
        return Err("The requested title changed. Refresh and try again.".into());
    }
    if params["spotlight"] == true {
        return crate::spotlight::summary(state, &id, &item);
    }
    let mut result = present_item(state, &item);
    result["canDownload"] = json!(item["CanDownload"] == true && state.temporary.is_none());
    let mut backdrops = media::sized_images(state, &item, true, false);
    backdrops.sort_by_key(|url| !url.contains("/Images/Backdrop?"));
    result["backdropImages"] = json!(backdrops);
    for (out, key) in [
        ("originalTitle", "OriginalTitle"),
        ("overview", "Overview"),
        ("taglines", "Taglines"),
        ("genres", "Genres"),
        ("tags", "Tags"),
        ("officialRating", "OfficialRating"),
        ("communityRating", "CommunityRating"),
        ("criticRating", "CriticRating"),
        ("premiereDate", "PremiereDate"),
        ("endDate", "EndDate"),
        ("status", "Status"),
        ("studios", "Studios"),
        ("locations", "ProductionLocations"),
        ("externalUrls", "ExternalUrls"),
        ("trailers", "RemoteTrailers"),
        ("userData", "UserData"),
        ("container", "Container"),
        ("seasonName", "SeasonName"),
        ("seriesName", "SeriesName"),
        ("episode", "IndexNumber"),
        ("season", "ParentIndexNumber"),
        ("runtimeTicks", "RunTimeTicks"),
    ] {
        result[out] = item[key].clone();
    }
    let people = item["People"].as_array().cloned().unwrap_or_default();
    result["people"] = json!(people
        .iter()
        .take(150)
        .map(|person| {
            let mut value = json!({"id":person["Id"].as_str().filter(|s|media::valid_id(s)),
                    "name": person["Name"], "role": person["Role"], "type": person["Type"]});
            let dto = json!({"Id":person["Id"], "ImageTags":{"Primary":person["PrimaryImageTag"]}});
            value["images"] = json!(media::image_urls(state, &dto, false));
            value
        })
        .collect::<Vec<_>>());
    let source = crate::cinema::source(&item, params)?;
    crate::cinema::decorate(state, &item, source, &mut result);
    let streams = source
        .get("MediaStreams")
        .or_else(|| item.get("MediaStreams"))
        .and_then(Value::as_array)
        .cloned()
        .unwrap_or_default();
    let subtitles = media::subtitle_tracks(&streams);
    result["selectedSubtitle"] = json!(media::default_subtitle(state, &id, source, &subtitles));
    result["subtitles"] = Value::Array(subtitles);
    // Do not expose filesystem paths or arbitrary server fields to the UI.
    result["streams"] = json!(streams
        .iter()
        .map(|s| {
            let mut v = json!({});
            for key in [
                "Type",
                "DisplayTitle",
                "Codec",
                "Language",
                "Width",
                "Height",
                "BitRate",
                "Channels",
                "ChannelLayout",
                "SampleRate",
                "VideoRange",
                "Profile",
                "BitDepth",
                "AverageFrameRate",
                "IsDefault",
                "IsForced",
                "IsExternal",
                "Title",
                "VideoRangeType",
                "AudioSpatialFormat",
                "IsInterlaced",
                "RealFrameRate",
                "ReferenceFrameRate",
                "AspectRatio",
                "TimeBase",
                "PixelFormat",
                "Level",
                "RefFrames",
                "IsAVC",
                "IsAnamorphic",
                "NalLengthSize",
                "CodecTag",
                "ColorPrimaries",
                "ColorSpace",
                "ColorTransfer",
                "DvVersionMajor",
                "DvVersionMinor",
                "DvProfile",
                "DvLevel",
                "RpuPresentFlag",
                "ElPresentFlag",
                "BlPresentFlag",
                "DvBlSignalCompatibilityId",
                "Rotation",
                "LocalizedLanguage",
                "IsHearingImpaired",
                "IsOriginal",
            ] {
                v[key] = s[key].clone();
            }
            v
        })
        .collect::<Vec<_>>());
    result["children"] = if item["IsFolder"].as_bool().unwrap_or(false) {
        discovery::children(state, &json!({"parentId": id}))?["items"].clone()
    } else {
        json!([])
    };
    Ok(result)
}

pub fn subtitle(state: &State, params: &Value) -> Result<Value, String> {
    let playing = state
        .playing
        .as_ref()
        .ok_or("No active playback session.")?;
    if string_of(params, "itemId") != playing.item_id {
        return Err("Playback session changed.".into());
    }
    let index = params["index"].as_i64().ok_or("Invalid subtitle index.")?;
    if playing.offline {
        return crate::offline::subtitle(state, playing, index);
    }
    let track = playing
        .subtitles
        .iter()
        .find(|track| track["index"].as_i64() == Some(index))
        .ok_or("Subtitle track not found.")?;
    if track["text"] != true {
        return Err("This image-based subtitle must be decoded by the player. External image-based subtitles are not supported.".into());
    }
    if !media::valid_id(&playing.media_source_id) {
        return Err("No media source available for subtitle extraction.".into());
    }
    let url = format!(
        "{}/Videos/{}/{}/Subtitles/{}/0/Stream.vtt",
        state.config.server, playing.item_id, playing.media_source_id, index
    );
    let response = ureq::get(&url)
        .set(
            "Authorization",
            &format!(
                "MediaBrowser Token=\"{}\"",
                state.token.as_deref().unwrap_or_default()
            ),
        )
        .timeout(Duration::from_secs(60))
        .call()
        .map_err(http_error)?;
    let mut body = String::new();
    response
        .into_reader()
        .take(10 * 1024 * 1024 + 1)
        .read_to_string(&mut body)
        .map_err(|_| "Cannot decode subtitle text.".to_string())?;
    if body.len() > 10 * 1024 * 1024 {
        return Err("The subtitle file exceeds the 10 MiB limit.".into());
    }
    let cues = media::parse_vtt(&body);
    if cues.is_empty()
        && !body
            .trim_start_matches('\u{feff}')
            .trim_start()
            .starts_with("WEBVTT")
    {
        return Err("The server did not return WebVTT subtitles.".into());
    }
    Ok(json!({"cues": cues}))
}

pub fn user_data(state: &State, params: &Value) -> Result<Value, String> {
    if !state.configured() {
        return Err("Not signed in.".into());
    }
    let id = string_of(params, "itemId");
    if !media::valid_id(&id) {
        return Err("Invalid item ID.".into());
    }
    let kind = match string_of(params, "kind").as_str() {
        "favorite" => "FavoriteItems",
        "played" => "PlayedItems",
        _ => return Err("Unknown user-data action.".into()),
    };
    let enabled = params["enabled"]
        .as_bool()
        .ok_or("Invalid user-data action.")?;
    let method = if enabled { "POST" } else { "DELETE" };
    let url = format!(
        "{}/Users/{}/{}/{}",
        state.config.server, state.config.user_id, kind, id
    );
    let response = ureq::request(method, &url)
        .set(
            "Authorization",
            &format!(
                "MediaBrowser Token=\"{}\"",
                state.token.as_deref().unwrap_or_default()
            ),
        )
        .timeout(Duration::from_secs(20))
        .call()
        .map_err(http_error)?;
    response
        .into_json::<Value>()
        .map_err(|error| format!("Bad user-data response: {error}"))
}
