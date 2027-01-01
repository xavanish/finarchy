//! Device-local, server/account-scoped native preferences. Never write Jellyfin.
use crate::{json, State, Value};
use ring::digest::{digest, SHA256};
use std::{
    fs::{self, OpenOptions},
    io::{Read, Write},
    os::unix::fs::OpenOptionsExt,
    path::{Path, PathBuf},
    sync::atomic::{AtomicU64, Ordering},
};

const MAX_BYTES: u64 = 64 * 1024;
static NEXT_FILE: AtomicU64 = AtomicU64::new(0);

pub fn defaults() -> Value {
    json!({"posterSize":"Normal","showYears":true,"showLibraries":true,
        "artCache":true,"artMemory":128,"artDisk":500,"libraryWorkers":3,
        "artQuality":"Adaptive","lazyRows":true,"backgroundRefresh":true,"prioritizePlayback":true,"performanceStats":false,
        "showContinue":true,"showRecent":true,"continueFirst":false,
        "showNextUp":true,"showRecommended":true,"showBecause":true,"personalizeTonight":false,
        "showFavorites":true,"showUnwatched":true,"homeOrder":[],
        "showNewEpisodes":true,"showReleased":true,"showRediscover":true,"smartSpotlight":true,
        "cinematicMotion":true,"ambientLight":false,"trailerAutoplay":false,"seekPreviews":true,
        "defaultVolume":80,"videoFit":"Fit","subtitleSize":24,
        "preferForced":false,"repairGreek":false,"autoSubtitles":false,"subtitleLanguages":"ell, eng","externalFirst":true,
        "subtitleColor":"White","subtitleBackground":"Dim","subtitleBold":true,
        "subtitlePosition":"Bottom","seekBack":15,"seekForward":15,
        "desktopMedia":false,"keepAwake":false,"privateBar":false,
        "wheelVolume":true,"clickPause":true,"autoplayNext":true})
}
fn valid(key: &str, value: &Value) -> bool {
    match key {
        "cinematicMotion" | "ambientLight" | "trailerAutoplay" | "seekPreviews" => {
            value.is_boolean()
        }
        "artCache" | "lazyRows" | "backgroundRefresh" | "prioritizePlayback"
        | "performanceStats" => value.is_boolean(),
        "artMemory" => value.as_u64().is_some_and(|n| n <= 256),
        "artDisk" => value.as_u64().is_some_and(|n| n <= 1024),
        "libraryWorkers" => value.as_u64().is_some_and(|n| (1..=4).contains(&n)),
        "artQuality" => matches!(value.as_str(), Some("Adaptive" | "High")),
        "preferForced" | "repairGreek" | "autoSubtitles" | "externalFirst" => value.is_boolean(),
        "subtitleLanguages" => value.as_str().is_some_and(|s| {
            s.len() <= 80
                && s.split(',').all(|code| {
                    let code = code.trim();
                    (2..=3).contains(&code.len()) && code.bytes().all(|c| c.is_ascii_alphabetic())
                })
        }),
        "posterSize" => matches!(value.as_str(), Some("Small" | "Normal" | "Large")),
        "videoFit" => matches!(value.as_str(), Some("Fit" | "Fill")),
        "subtitleColor" => matches!(value.as_str(), Some("White" | "Yellow" | "Cyan" | "Green")),
        "subtitleBackground" => matches!(value.as_str(), Some("Dim" | "Opaque" | "None")),
        "subtitlePosition" => matches!(value.as_str(), Some("Bottom" | "Top")),
        "defaultVolume" => value.as_u64().is_some_and(|n| n <= 100),
        "subtitleSize" => value.as_u64().is_some_and(|n| (12..=48).contains(&n)),
        "seekBack" | "seekForward" => value.as_u64().is_some_and(|n| (1..=120).contains(&n)),
        "showYears" | "showLibraries" | "showContinue" | "showRecent" | "continueFirst"
        | "desktopMedia" | "keepAwake" | "privateBar" | "subtitleBold" | "wheelVolume"
        | "clickPause" | "autoplayNext" => value.is_boolean(),
        "showNewEpisodes" | "showReleased" | "showRediscover" | "smartSpotlight" | "showNextUp"
        | "showRecommended" | "showBecause" | "showFavorites" | "showUnwatched"
        | "personalizeTonight" => value.is_boolean(),
        "homeOrder" => value.as_array().is_some_and(|rows| {
            let keys = [
                "libraries",
                "continue",
                "nextUp",
                "recommended",
                "because",
                "favorites",
                "unwatched",
                "recent",
                "newEpisodes",
                "released",
                "rediscover",
            ];
            // Preserve the eight-row format until the user actually reorders Home.
            let keys = if rows.len() == 8 {
                &keys[..8]
            } else {
                &keys[..]
            };
            rows.is_empty()
                || (rows.len() == keys.len()
                    && keys
                        .iter()
                        .all(|key| rows.iter().filter(|v| v.as_str() == Some(key)).count() == 1))
        }),
        _ => false,
    }
}
pub fn fields() -> Value {
    json!([
        {"key":"artCache","kind":"boolean","section":9,"label":"Cache tagged artwork for this session"},
        {"key":"artMemory","kind":"integer","section":9,"label":"Compressed artwork in memory (MiB)","minimum":0,"maximum":256},
        {"key":"artDisk","kind":"integer","section":9,"label":"Temporary disk overflow (MiB)","minimum":0,"maximum":1024},
        {"key":"libraryWorkers","kind":"integer","section":9,"label":"Concurrent Home library requests","minimum":1,"maximum":4},
        {"key":"artQuality","kind":"enum","section":9,"label":"Artwork quality","choices":["Adaptive","High"]},
        {"key":"lazyRows","kind":"boolean","section":9,"label":"Load artwork near visible Home rows"},
        {"key":"backgroundRefresh","kind":"boolean","section":9,"label":"Refresh Home while browsing"},
        {"key":"prioritizePlayback","kind":"boolean","section":9,"label":"Pause background refresh during playback"},
        {"key":"performanceStats","kind":"boolean","section":9,"label":"Show performance diagnostics"},
        {"key":"posterSize","kind":"enum","section":4,"label":"Poster size","choices":["Small","Normal","Large"]},
        {"key":"cinematicMotion","kind":"boolean","section":4,"label":"Cinematic page transitions"},
        {"key":"trailerAutoplay","kind":"boolean","section":4,"label":"Autoplay muted local trailers","help":"On movie details after three seconds of inactivity. Uses Jellyfin local trailers only."},
        {"key":"ambientLight","kind":"boolean","section":6,"label":"Ambient video lighting","help":"Adds a soft frame sampled from the video. Uses GPU resources. Disabled in picture-in-picture."},
        {"key":"seekPreviews","kind":"boolean","section":6,"label":"Seek and chapter thumbnails","help":"Load existing Jellyfin trickplay and chapter images when browsing the timeline."},
        {"key":"showYears","kind":"boolean","section":4,"label":"Show release years / episode labels"},
        {"key":"showLibraries","kind":"boolean","section":5,"label":"Show My libraries"},
        {"key":"showContinue","kind":"boolean","section":5,"label":"Show Continue watching"},
        {"key":"showRecent","kind":"boolean","section":5,"label":"Show Recently added"},
        {"key":"continueFirst","kind":"boolean","section":5,"label":"Place Continue watching before My libraries","help":"Compatibility shortcut, used until you save a custom row order with Move up / Move down below."},
        {"key":"showNextUp","kind":"boolean","section":5,"label":"Show Next Up"},
        {"key":"showNewEpisodes","kind":"boolean","section":5,"label":"Show Continue a Series · new episodes in the last 30 days"},
        {"key":"showReleased","kind":"boolean","section":5,"label":"Show Recently Released · last 90 days"},
        {"key":"showRediscover","kind":"boolean","section":5,"label":"Show Rediscover · last watched at least 180 days ago"},
        {"key":"smartSpotlight","kind":"boolean","section":5,"label":"Include suggested titles in Spotlight"},
        {"key":"showRecommended","kind":"boolean","section":5,"label":"Show Recommended for you"},
        {"key":"personalizeTonight","kind":"boolean","section":5,"label":"Use recent watches in Pick for tonight","help":"Compare genres and cast with recent movies on this device when the picker opens. No separate history is saved."},
        {"key":"showBecause","kind":"boolean","section":5,"label":"Show Because you watched…"},
        {"key":"showFavorites","kind":"boolean","section":5,"label":"Show Your favorites"},
        {"key":"showUnwatched","kind":"boolean","section":5,"label":"Show Unwatched movies"},
        {"key":"autoplayNext","kind":"boolean","section":6,"label":"Automatically play the next episode","help":"On by default. Finarchy waits for final watch progress to be saved, then offers a cancellable 15-second countdown. This device/account only."},
        {"key":"defaultVolume","kind":"integer","section":6,"label":"Starting volume (%)","minimum":0,"maximum":100},
        {"key":"videoFit","kind":"enum","section":6,"label":"Video framing","choices":["Fit","Fill"],"help":"Fit preserves the whole frame. Fill crops edges to fill the video area. Applies to the next playback session."},
        {"key":"autoSubtitles","kind":"boolean","section":7,"label":"Use language priority","help":"Override Jellyfin’s default with the first matching language. No match selects Off."},
        {"key":"subtitleLanguages","kind":"string","section":7,"label":"Language priority","help":"Comma-separated language codes, first choice first. Example: ell, eng (Greek, then English)."},
        {"key":"preferForced","kind":"boolean","section":7,"label":"Prefer forced subtitles","help":"With language priority on, prefer forced tracks within the first matching language. Manual choices and Off still win."},
        {"key":"repairGreek","kind":"boolean","section":7,"label":"Repair Greek subtitle encoding","help":"Try Windows-1253 for misencoded Greek text from Jellyfin. Does not change the server file."},
        {"key":"externalFirst","kind":"boolean","section":7,"label":"Prefer external subtitles","help":"Within each preferred language, try external text first. Turn off to prefer embedded tracks."},
        {"key":"subtitleSize","kind":"integer","section":7,"label":"Subtitle text size","minimum":12,"maximum":48},
        {"key":"subtitleColor","kind":"enum","section":7,"label":"Subtitle text color","choices":["White","Yellow","Cyan","Green"]},
        {"key":"subtitleBackground","kind":"enum","section":7,"label":"Subtitle background","choices":["Dim","Opaque","None"]},
        {"key":"subtitleBold","kind":"boolean","section":7,"label":"Bold subtitle text"},
        {"key":"subtitlePosition","kind":"enum","section":7,"label":"Subtitle position","choices":["Bottom","Top"]},
        {"key":"seekBack","kind":"integer","section":8,"label":"Left-arrow seek back (seconds)","minimum":1,"maximum":120},
        {"key":"seekForward","kind":"integer","section":8,"label":"Right-arrow seek forward (seconds)","minimum":1,"maximum":120},
        {"key":"wheelVolume","kind":"boolean","section":8,"label":"Scroll over video to adjust volume"},
        {"key":"desktopMedia","kind":"boolean","section":8,"label":"Desktop media controls (MPRIS)","help":"Allow desktop apps to control solo playback and see timing. Titles and artwork stay private. Requires python-gobject."},
        {"key":"keepAwake","kind":"boolean","section":8,"label":"Keep screen awake during playback","help":"Request Wayland idle inhibition while video is playing. Pausing releases it."},
        {"key":"privateBar","kind":"boolean","section":8,"label":"Hide titles and account details in the bar","help":"Use a generic Finarchy label in the bar tooltip and menu."},
        {"key":"clickPause","kind":"boolean","section":8,"label":"Click video to play / pause"}
    ])
}
fn scope(server: &str, user: &str) -> String {
    digest(
        &SHA256,
        format!(
            "{}\0{}",
            server.trim_end_matches('/'),
            user.to_ascii_lowercase()
        )
        .as_bytes(),
    )
    .as_ref()
    .iter()
    .map(|b| format!("{b:02x}"))
    .collect()
}
fn account_scope(state: &State) -> Result<String, String> {
    if !state.configured() {
        return Err("Sign in before loading native settings.".into());
    }
    let server = if state.config.server_id.is_empty() {
        &state.config.server
    } else {
        &state.config.server_id
    };
    Ok(scope(server, &state.config.user_id))
}
pub fn seerr_scope(state: &State) -> Option<String> {
    if state.temporary.is_some() || state.config.user_id.is_empty() {
        return None;
    }
    account_scope(state).ok()
}
pub fn item_path(state: &State, id: &str, folder: &str) -> Result<PathBuf, String> {
    if !crate::media::valid_id(id) || state.temporary.is_some() {
        return Err("Item preferences require a saved account and valid item.".into());
    }
    let scope = account_scope(state)?;
    let key = crate::local_store::digest(&format!("{scope}:{}", id.to_ascii_lowercase()));
    Ok(crate::data_dir().join(folder).join(format!("{key}.json")))
}

pub fn volume(state: &State, id: &str) -> Option<u64> {
    let file = item_path(state, id, "volume-choices").ok()?;
    let saved = crate::local_store::read(&file, 1024).ok()??;
    saved["volume"].as_u64().filter(|n| *n <= 100)
}

pub fn save_volume(state: &State, params: &Value) -> Result<Value, String> {
    let active = state
        .playing
        .as_ref()
        .filter(|p| params["playSessionId"] == p.play_session_id)
        .ok_or("Playback session has changed.")?;
    let value = params["volume"]
        .as_u64()
        .filter(|n| *n <= 100)
        .ok_or("Invalid volume.")?;
    let file = item_path(state, &active.item_id, "volume-choices")?;
    crate::local_store::write(&file, &json!({"version":1,"volume":value}), 1024)?;
    Ok(json!({"saved":true}))
}

fn path(state: &State) -> Result<PathBuf, String> {
    Ok(crate::data_dir().join(format!("settings-{}.json", account_scope(state)?)))
}
fn load_path(path: &Path) -> Result<Value, String> {
    let metadata = match fs::symlink_metadata(path) {
        Ok(m) => m,
        Err(e) if e.kind() == std::io::ErrorKind::NotFound => return Ok(defaults()),
        Err(_) => {
            return Err("Cannot read Finarchy settings. Existing data was not replaced.".into())
        }
    };
    if !metadata.is_file() || metadata.len() > MAX_BYTES {
        return Err("Invalid Finarchy settings file. Existing data was not replaced.".into());
    }
    let mut bytes = Vec::new();
    fs::File::open(path)
        .and_then(|f| f.take(MAX_BYTES + 1).read_to_end(&mut bytes))
        .map_err(|_| "Cannot read Finarchy settings.")?;
    if bytes.len() as u64 > MAX_BYTES {
        return Err("Finarchy settings exceed the size limit.".into());
    }
    let saved: Value = serde_json::from_slice(&bytes)
        .map_err(|_| "Finarchy settings are not valid JSON. Existing data was not replaced.")?;
    if saved["version"] != 1 {
        return Err(
            "Unsupported Finarchy settings version. Existing data was not replaced.".into(),
        );
    }
    let values = saved["values"]
        .as_object()
        .ok_or("Invalid Finarchy settings values.")?;
    let mut result = defaults();
    for (key, value) in values {
        if !valid(key, value) {
            return Err(
                "Unsupported or invalid Finarchy setting. Existing data was not replaced.".into(),
            );
        }
        result[key] = value.clone();
    }
    Ok(result)
}
pub fn load(state: &State) -> Result<Value, String> {
    if state.temporary.is_some() {
        return Ok(defaults());
    }
    load_path(&path(state)?)
}
pub fn merge(current: &Value, params: &Value) -> Result<Value, String> {
    let patch = params["changes"]
        .as_object()
        .filter(|p| !p.is_empty() && p.len() <= 18)
        .ok_or("Provide a non-empty native-settings patch (at most 18 fields).")?;
    let expected = params["expected"]
        .as_object()
        .ok_or("Refresh native settings before saving.")?;
    let mut result = current.clone();
    let mut changed = false;
    for (key, value) in patch {
        if !valid(key, value) {
            return Err(format!("Invalid or unsupported native setting: {key}."));
        }
        if expected.get(key) != current.get(key) {
            return Err("Finarchy settings changed. Refresh before saving again.".into());
        }
        changed |= current.get(key) != Some(value);
        result[key] = value.clone();
    }
    if !changed {
        return Err("No native setting changes to save.".into());
    }
    Ok(result)
}
fn save_path(path: &Path, values: &Value) -> Result<(), String> {
    let parent = path.parent().ok_or("Invalid native settings location.")?;
    fs::create_dir_all(parent).map_err(|_| "Cannot create native settings storage.")?;
    let temp = path.with_extension(format!(
        "new-{}-{}",
        std::process::id(),
        NEXT_FILE.fetch_add(1, Ordering::Relaxed)
    ));
    let mut file = OpenOptions::new()
        .write(true)
        .create_new(true)
        .mode(0o600)
        .open(&temp)
        .map_err(|_| "Cannot create native settings transaction.")?;
    let result = (|| {
        file.write_all(
            serde_json::to_string(&json!({"version":1,"values":values}))
                .map_err(|_| "Cannot encode native settings.")?
                .as_bytes(),
        )
        .map_err(|_| "Cannot write native settings.")?;
        file.sync_all()
            .map_err(|_| "Cannot sync native settings.")?;
        fs::rename(&temp, path).map_err(|_| "Cannot publish native settings.")?;
        fs::File::open(parent)
            .and_then(|dir| dir.sync_all())
            .map_err(|_| "Native settings may have been saved. Refresh before retrying.")?;
        Ok(())
    })();
    if result.is_err() {
        let _ = fs::remove_file(&temp);
    }
    result
}
pub fn save(state: &State, params: &Value) -> Result<Value, String> {
    if state.temporary.is_some() {
        return Err("Local preferences are not saved during a temporary sign-in.".into());
    }
    let path = path(state)?;
    let values = merge(&load_path(&path)?, params)?;
    save_path(&path, &values)?;
    if params["changes"]
        .as_object()
        .is_some_and(|p| p.keys().any(|k| k.starts_with("art")))
    {
        crate::relay::configure(state, &values);
    }
    Ok(json!({"ok":true,"clientSettings":values}))
}
#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn patches_are_typed_bounded_and_conflict_checked() {
        let d = defaults();
        for patch in [
            json!({"defaultVolume":101}),
            json!({"defaultVolume":1.5}),
            json!({"subtitleSize":11}),
            json!({"seekBack":0}),
            json!({"wheelVolume":"false"}),
            json!({"theme":"custom-css"}),
            json!({"subtitleColor":"<img>"}),
        ] {
            assert!(merge(&d, &json!({"changes":patch,"expected":d})).is_err());
        }
        let args = json!({"changes":{"defaultVolume":55},"expected":d});
        let saved = merge(&d, &args).unwrap();
        assert_eq!(saved["subtitleSize"], 24);
        assert!(merge(&saved, &args).is_err());
        assert_ne!(scope("server-a", "user"), scope("server-b", "user"));
        assert_ne!(scope("server-a", "user"), scope("server-a", "other"));
        assert_eq!(fields().as_array().unwrap().len(), 49);
        assert_eq!(defaults()["autoplayNext"], true);
    }
    #[test]
    fn storage_is_atomic_private_and_does_not_replace_corrupt_data() {
        use std::os::unix::fs::PermissionsExt;
        let dir =
            std::env::temp_dir().join(format!("finarchy-settings-unit-{}", std::process::id()));
        fs::create_dir(&dir).unwrap();
        let path = dir.join("settings.json");
        assert_eq!(load_path(&path).unwrap(), defaults());
        save_path(&path, &defaults()).unwrap();
        assert_eq!(load_path(&path).unwrap(), defaults());
        assert_eq!(
            fs::metadata(&path).unwrap().permissions().mode() & 0o777,
            0o600
        );
        fs::write(&path, b"broken").unwrap();
        assert!(load_path(&path).is_err());
        assert_eq!(fs::read(&path).unwrap(), b"broken");
        fs::write(&path, br#"{"version":2,"values":{}}"#).unwrap();
        assert!(load_path(&path).is_err());
        fs::remove_dir_all(dir).unwrap();
    }
    #[test]
    fn autoplay_defaults_on_but_preserves_a_saved_opt_out() {
        let dir =
            std::env::temp_dir().join(format!("finarchy-autoplay-default-{}", std::process::id()));
        fs::create_dir(&dir).unwrap();
        let path = dir.join("settings.json");
        fs::write(&path, br#"{"version":1,"values":{}}"#).unwrap();
        assert_eq!(load_path(&path).unwrap()["autoplayNext"], true);
        fs::write(&path, br#"{"version":1,"values":{"autoplayNext":false}}"#).unwrap();
        assert_eq!(load_path(&path).unwrap()["autoplayNext"], false);
        fs::remove_dir_all(dir).unwrap();
    }
}
