//! Device-local player choices. Resolve scope and track identity from the
//! active session, never from a caller-supplied item or series.
use crate::{client_settings::item_path, local_store, State, Value};
use serde_json::json;

const LIMIT: u64 = 2048;

fn load(state: &State, id: &str, folder: &str) -> Value {
    item_path(state, id, folder)
        .ok()
        .and_then(|path| local_store::read(&path, LIMIT).ok().flatten())
        .unwrap_or(Value::Null)
}

fn identity(track: &Value) -> String {
    local_store::digest(
        &json!([
            track["language"],
            track["codec"],
            track["channels"],
            track["label"]
        ])
        .to_string(),
    )
}

pub fn audio(state: &State, id: &str, tracks: &[Value]) -> Option<i64> {
    let saved = load(state, id, "player-choices");
    let key = saved["audio"].as_str()?;
    let matches: Vec<_> = tracks
        .iter()
        .filter(|t| t["available"] == true && identity(t) == key)
        .filter_map(|t| t["index"].as_i64())
        .collect();
    match matches.as_slice() {
        [only] => Some(*only),
        _ => saved["index"].as_i64().filter(|n| matches.contains(n)),
    }
}

pub fn settings(state: &State) -> Value {
    let Some(active) = &state.playing else {
        return Value::Null;
    };
    let saved = load(state, &active.item_id, "player-choices");
    let series = active
        .series_id
        .as_deref()
        .map(|id| load(state, id, "series-skips"))
        .unwrap_or(Value::Null);
    json!({
        "delayMs":saved["delayMs"].as_i64().filter(|n|(-5000..=5000).contains(n)).unwrap_or(0),
        "size":saved["size"].as_u64().filter(|n|(12..=48).contains(n)),
        "skipIntro":series["skipIntro"]==true,
        "skipCredits":series["skipCredits"]==true
    })
}

pub fn save(state: &State, params: &Value) -> Result<Value, String> {
    let active = state
        .playing
        .as_ref()
        .filter(|p| params["playSessionId"] == p.play_session_id)
        .ok_or("Playback session has changed.")?;
    let key = params["key"].as_str().ok_or("Missing player choice.")?;
    let value = params.get("value").ok_or("Missing player value.")?;
    let file = if matches!(key, "skipIntro" | "skipCredits") {
        let series = active.series_id.as_deref().ok_or("No active series.")?;
        item_path(state, series, "series-skips")?
    } else {
        item_path(state, &active.item_id, "player-choices")?
    };
    let mut saved = local_store::read(&file, LIMIT)?.unwrap_or_else(|| json!({"version":1}));
    if !saved.is_object() || saved["version"] != 1 {
        return Err("Invalid stored player choices.".into());
    }
    match key {
        "audio" => {
            let track = active
                .audio_tracks
                .iter()
                .find(|t| t["available"] == true && t["index"] == *value)
                .ok_or("Unknown audio track.")?;
            saved["audio"] = json!(identity(track));
            saved["index"] = value.clone();
        }
        "delayMs" if value.as_i64().is_some_and(|n| (-5000..=5000).contains(&n)) => {
            saved[key] = value.clone()
        }
        "size" if value.is_null() || value.as_u64().is_some_and(|n| (12..=48).contains(&n)) => {
            saved[key] = value.clone()
        }
        "skipIntro" | "skipCredits" if value.is_boolean() => saved[key] = value.clone(),
        _ => return Err("Invalid player choice.".into()),
    }
    local_store::write(&file, &saved, LIMIT)?;
    Ok(json!({"saved":true}))
}
