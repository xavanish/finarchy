//! Jellyfin artwork inheritance and subtitle parsing, kept independent of the UI.
use crate::{string_of, State};
use serde_json::{json, Value};

pub fn valid_id(id: &str) -> bool {
    !id.is_empty() && id.len() <= 64 && id.chars().all(|c| c.is_ascii_hexdigit() || c == '-')
}

fn tagged(item: &Value, path: &str) -> String {
    item.pointer(path)
        .and_then(Value::as_str)
        .unwrap_or("")
        .to_string()
}

pub fn image_urls(state: &State, item: &Value, landscape: bool) -> Vec<String> {
    sized_images(state, item, landscape, crate::relay::adaptive(state))
}
pub fn sized_images(state: &State, item: &Value, landscape: bool, adaptive: bool) -> Vec<String> {
    let size = match (adaptive, landscape) {
        (false, _) => "maxWidth=1280&maxHeight=900&quality=90",
        (true, true) => "maxWidth=640&maxHeight=480&quality=85",
        (true, false) => "maxWidth=420&maxHeight=630&quality=85",
    };
    let id = string_of(item, "Id");
    let mut images = Vec::new();
    let mut add = |owner: String, kind: &str, tag: String| {
        let own_season_primary = item["Type"] == "Season" && owner == id && kind == "Primary";
        if !valid_id(&owner)
            || (tag.is_empty() && !own_season_primary)
            || tag.len() > 128
            || !tag
                .bytes()
                .all(|b| b.is_ascii_alphanumeric() || matches!(b, b'-' | b'_'))
        {
            return;
        }
        let tag_query = if tag.is_empty() {
            String::new()
        } else {
            format!("&tag={tag}")
        };
        let url = crate::relay::image(
            state,
            &format!("/Items/{owner}/Images/{kind}?{size}{tag_query}"),
        );
        if !images.contains(&url) {
            images.push(url);
        }
    };
    // Seasons have distinct posters. Try their own endpoint even when a list
    // response omits its tag, before inheriting any series artwork.
    if item["Type"] == "Season" {
        add(id.clone(), "Primary", tagged(item, "/ImageTags/Primary"));
    }
    if landscape {
        add(id.clone(), "Thumb", tagged(item, "/ImageTags/Thumb"));
        add(
            string_of(item, "ParentThumbItemId"),
            "Thumb",
            string_of(item, "ParentThumbImageTag"),
        );
        add(id.clone(), "Backdrop", tagged(item, "/BackdropImageTags/0"));
        add(
            string_of(item, "ParentBackdropItemId"),
            "Backdrop",
            tagged(item, "/ParentBackdropImageTags/0"),
        );
    }
    // Episode primary images are stills, not posters. Prefer their series poster.
    if string_of(item, "Type") == "Episode" && !landscape {
        add(
            string_of(item, "SeriesId"),
            "Primary",
            string_of(item, "SeriesPrimaryImageTag"),
        );
    }
    add(id.clone(), "Primary", tagged(item, "/ImageTags/Primary"));
    add(
        string_of(item, "ParentPrimaryImageItemId"),
        "Primary",
        string_of(item, "ParentPrimaryImageTag"),
    );
    add(
        string_of(item, "SeriesId"),
        "Primary",
        string_of(item, "SeriesPrimaryImageTag"),
    );
    add(id.clone(), "Thumb", tagged(item, "/ImageTags/Thumb"));
    add(id.clone(), "Backdrop", tagged(item, "/BackdropImageTags/0"));
    add(
        string_of(item, "ParentBackdropItemId"),
        "Backdrop",
        tagged(item, "/ParentBackdropImageTags/0"),
    );
    // Some older servers omit image tags in list responses. Let the image loader
    // try the endpoint, then fall through instead of leaving a broken image.
    if valid_id(&id) && item["Type"] != "Season" {
        images.push(crate::relay::image(
            state,
            &format!("/Items/{id}/Images/Primary?{size}"),
        ));
    }
    images
}

pub fn audio_tracks(streams: &[Value]) -> Vec<Value> {
    let mut native = 0;
    let mut audio: Vec<_> = streams
        .iter()
        .filter(|s| s["Type"] == "Audio")
        .take(256)
        .collect();
    audio.sort_by_key(|s| s["Index"].as_i64().unwrap_or(i64::MAX));
    audio.into_iter().filter_map(|s| {
        let external = s["IsExternal"] == true;
        let native_index = if external { -1 } else { let i=native;native+=1;i };
        let index = s["Index"].as_i64().filter(|n| (0..=65535).contains(n))?;
        let codec:String=string_of(s,"Codec").chars().take(32).collect();
        let language:String=string_of(s,"Language").chars().take(32).collect();
        let channels=s["Channels"].as_u64().filter(|n|*n<=64);
        let title:String=string_of(s,"DisplayTitle").chars().take(256).collect();
        let label=if title.is_empty(){format!("{} · {}{}",if language.is_empty(){"Unknown language"}else{&language},codec,channels.map(|n|format!(" · {n} channels")).unwrap_or_default())}else{title};
        Some(json!({"index":index,"nativeIndex":native_index,"available":!external,"label":label,"language":language,"codec":codec,"channels":channels}))
    }).collect()
}

pub fn subtitle_tracks(streams: &[Value]) -> Vec<Value> {
    let mut embedded = 0;
    streams.iter().filter(|s| string_of(s, "Type") == "Subtitle").map(|s| {
        let external = s["IsExternal"].as_bool().unwrap_or(false);
        let native_index = if external { -1 } else { let i = embedded; embedded += 1; i };
        let codec = string_of(s, "Codec").to_lowercase();
        let text = s["IsTextSubtitleStream"].as_bool().unwrap_or(false)
            || ["subrip", "srt", "ass", "ssa", "webvtt", "mov_text", "text"].contains(&codec.as_str());
        let label = string_of(s, "DisplayTitle");
        json!({"index": s["Index"], "label": if label.is_empty() { format!("{} · {}", string_of(s, "Language"), codec) } else { label },
            "language": s["Language"], "codec": codec, "external": external,
            "text": text, "nativeIndex": native_index, "forced": s["IsForced"], "hearingImpaired": s["IsHearingImpaired"]})
    }).collect()
}

fn language(code: &str) -> &str {
    match code.trim().split(['-', '_']).next().unwrap_or("") {
        "el" | "gre" | "greek" | "ελληνικά" | "ελληνικα" => "ell",
        "en" => "eng",
        "fr" | "fre" => "fra",
        "de" | "ger" => "deu",
        "es" => "spa",
        "it" => "ita",
        "pt" => "por",
        "ja" => "jpn",
        "zh" | "chi" => "zho",
        "ko" => "kor",
        "ru" => "rus",
        "ar" => "ara",
        "tr" => "tur",
        other => other,
    }
}

pub fn default_subtitle(state: &State, id: &str, source: &Value, tracks: &[Value]) -> i64 {
    if let Some(index) = crate::subtitle_choice::recalled(state, id, tracks) {
        return index;
    }
    let settings = crate::client_settings::load(state).unwrap_or_default();
    if settings["autoSubtitles"] == true {
        let order = string_of(&settings, "subtitleLanguages").to_ascii_lowercase();
        let external_first = settings["externalFirst"] == true;
        return tracks
            .iter()
            .filter_map(|track| {
                let index = track["index"].as_i64()?;
                let external = track["external"] == true;
                if index < 0 || (external && track["text"] != true) {
                    return None;
                }
                let code = track["language"].as_str()?.to_lowercase();
                let rank = order
                    .split(',')
                    .position(|want| language(want) == language(&code))?;
                Some((
                    (
                        rank,
                        (track["forced"] == true) != (settings["preferForced"] == true),
                        external != external_first,
                    ),
                    index,
                ))
            })
            .min_by_key(|(key, _)| *key)
            .map_or(-1, |(_, index)| index);
    }
    // Keep Jellyfin's remembered selection unless the user opted in locally.
    source["DefaultSubtitleStreamIndex"]
        .as_i64()
        .filter(|index| {
            *index == -1
                || (*index >= 0
                    && tracks
                        .iter()
                        .any(|track| track["index"].as_i64() == Some(*index)))
        })
        .unwrap_or(-1)
}

fn timestamp(raw: &str) -> Option<u64> {
    let raw = raw.replace(',', ".");
    let parts: Vec<&str> = raw.split(':').collect();
    if !(2..=3).contains(&parts.len()) {
        return None;
    }
    let secs: f64 = parts.last()?.parse().ok()?;
    let mins: u64 = parts[parts.len() - 2].parse().ok()?;
    let hours: u64 = if parts.len() == 3 {
        parts[0].parse().ok()?
    } else {
        0
    };
    if !secs.is_finite() || !(0.0..60.0).contains(&secs) || mins >= 60 || hours > 1000 {
        return None;
    }
    Some(hours * 3_600_000 + mins * 60_000 + (secs * 1000.0).round() as u64)
}

fn plain_subtitle(text: &str) -> String {
    // Formatting is deliberately rendered as plain text: a subtitle file must
    // never cause QML's rich-text engine to load an image or external resource.
    let mut inside_tag = false;
    let mut result = String::new();
    for c in text.chars() {
        match c {
            '<' => inside_tag = true,
            '>' if inside_tag => inside_tag = false,
            _ if !inside_tag => result.push(c),
            _ => (),
        }
    }
    result
        .replace("&lt;", "<")
        .replace("&gt;", ">")
        .replace("&nbsp;", " ")
        .replace("&quot;", "\"")
        .replace("&#39;", "'")
        .replace("&amp;", "&")
}

pub fn decode_caption(bytes: &[u8], track: &Value, repair: bool) -> Result<String, String> {
    let utf8 = std::str::from_utf8(bytes);
    if repair && language(&string_of(track, "language").to_lowercase()) == "ell" {
        // Some providers wrap CP1253 bytes as Latin-1 before serving UTF-8.
        // Leave genuine Unicode (including mixed Greek and Latin) untouched.
        let raw;
        let input = if let Ok(text) = utf8 {
            let Ok(latin) = text
                .trim_start_matches('\u{feff}')
                .chars()
                .map(|c| u8::try_from(c as u32))
                .collect::<Result<Vec<_>, _>>()
            else {
                return Ok(text.to_owned());
            };
            raw = latin;
            &raw[..]
        } else {
            bytes
        };
        if let Some(decoded) =
            encoding_rs::WINDOWS_1253.decode_without_bom_handling_and_without_replacement(input)
        {
            if decoded
                .chars()
                .filter(|c| ('α'..='ω').contains(c) || ('Α'..='Ω').contains(c))
                .take(3)
                .count()
                == 3
            {
                return Ok(decoded.into_owned());
            }
        }
    }
    utf8.map(str::to_owned)
        .map_err(|_| "Cannot decode subtitle text.".into())
}

pub fn parse_vtt(text: &str) -> Vec<Value> {
    let normalized = text.replace("\r\n", "\n").replace('\r', "\n");
    let mut cues = Vec::new();
    for block in normalized.split("\n\n") {
        let lines: Vec<&str> = block.lines().collect();
        let Some(n) = lines.iter().position(|line| line.contains(" --> ")) else {
            continue;
        };
        let Some((start, end)) = lines[n].split_once(" --> ") else {
            continue;
        };
        let Some(start) = timestamp(start.trim()) else {
            continue;
        };
        let Some(end) = end.split_whitespace().next().and_then(timestamp) else {
            continue;
        };
        if end <= start {
            continue;
        }
        let body = plain_subtitle(&lines[n + 1..].join("\n"));
        if !body.is_empty() {
            cues.push(json!({"start": start, "end": end, "text": body.chars().take(8192).collect::<String>()}));
        }
        if cues.len() >= 30000 {
            break;
        }
    }
    cues.sort_by_key(|cue| cue["start"].as_u64().unwrap_or(0));
    cues
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::Config;
    #[test]
    fn artwork_inherits_series_and_uses_landscape_thumbnails() {
        let state = State {
            config: Config {
                server: "http://test".into(),
                user_id: "abc".into(),
                ..Config::default()
            },
            token: Some("test".into()),
            playing: None,
            reporter: std::sync::Arc::new(crate::playback::Reporter::new(&Config::default(), None)),
            switching: crate::servers::Switching::default(),
            temporary: None,
            temporary_reporters: Vec::new(),
            active_downloads: std::sync::Arc::default(),
        };
        crate::relay::update(&state);
        let episode = json!({"Id":"aaa", "Type":"Episode", "SeriesId":"bbb", "SeriesPrimaryImageTag":"poster", "ImageTags":{"Primary":"still"}, "ParentThumbItemId":"bbb", "ParentThumbImageTag":"thumb"});
        assert!(image_urls(&state, &episode, false)[0].contains("/bbb/Images/Primary"));
        assert!(image_urls(&state, &episode, true)[0].contains("/bbb/Images/Thumb"));
        let mut season = json!({"Id":"ccc","Type":"Season","SeriesId":"bbb","SeriesPrimaryImageTag":"series","ParentPrimaryImageItemId":"bbb","ParentPrimaryImageTag":"series"});
        for landscape in [false, true] {
            let urls = image_urls(&state, &season, landscape);
            assert!(urls[0].contains("/ccc/Images/Primary?"));
            assert!(urls
                .iter()
                .skip(1)
                .any(|u| u.contains("/bbb/Images/Primary?")));
        }
        season["ImageTags"] = json!({"Primary":"season-own"});
        assert!(image_urls(&state, &season, false)[0].contains("tag=season-own"));
    }
    #[test]
    fn parses_webvtt_safely_with_settings_and_multiline_cues() {
        let cues = parse_vtt("WEBVTT\r\n\r\n1\r\n00:01.500 --> 00:03.000 align:start\r\n<i>Hello</i> &amp; γεια\r\nworld\r\n\r\n00:03.000 --> 00:02.000\r\nbad\r\n");
        assert_eq!(cues.len(), 1);
        assert_eq!(
            cues[0],
            json!({"start":1500,"end":3000,"text":"Hello & γεια\nworld"})
        );
        assert!(parse_vtt("00:NaN --> 00:01.000\ninvalid").is_empty());
    }
    #[test]
    fn audio_indexes_are_relative_to_embedded_audio_only() {
        let tracks = audio_tracks(&[
            json!({"Type":"Video","Index":0}),
            json!({"Type":"Audio","Index":9,"Language":"ell","DisplayTitle":"<b>Greek</b>"}),
            json!({"Type":"Subtitle","Index":6}),
            json!({"Type":"Audio","Index":7,"IsExternal":true}),
            json!({"Type":"Audio","Index":4,"Language":"eng","Channels":6,"Codec":"aac"}),
        ]);
        assert_eq!(tracks[0]["nativeIndex"], 0);
        assert_eq!(tracks[1]["nativeIndex"], -1);
        assert_eq!(tracks[2]["nativeIndex"], 1);
        assert_eq!(tracks[2]["label"], "<b>Greek</b>");
        assert_eq!(tracks[0]["channels"], 6);
    }
    #[test]
    fn external_subtitles_do_not_shift_embedded_indexes() {
        let tracks = subtitle_tracks(&[
            json!({"Type":"Subtitle", "Index":0,"IsExternal":true,"Codec":"srt"}),
            json!({"Type":"Subtitle","Index":3,"Codec":"subrip"}),
        ]);
        assert_eq!(tracks[0]["nativeIndex"], -1);
        assert_eq!(tracks[1]["nativeIndex"], 0);
        assert!(tracks[0]["text"].as_bool().unwrap());
    }
}
