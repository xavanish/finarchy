//! Only explicit selector actions write here. Automatic playback samples never do.
use crate::{client_settings, local_store, string_of, State};
use serde_json::{json, Value};
use std::path::PathBuf;

const LIMIT: u64 = 1024;

fn path(state: &State, id: &str) -> Result<PathBuf, String> {
    client_settings::item_path(state, id, "subtitle-choices")
}

// Stream indices can move after a rescan. Do not retain labels or filenames.
fn identity(track: &Value) -> String {
    local_store::digest(
        &json!([
            track["language"],
            track["external"],
            track["codec"],
            track["label"],
            track["forced"] == true,
            track["hearingImpaired"] == true
        ])
        .to_string(),
    )
}

pub fn save(state: &State, params: &Value) -> Result<Value, String> {
    let id = string_of(params, "itemId");
    let file = path(state, &id)?;
    let index = params["index"]
        .as_i64()
        .filter(|n| (-1..=65535).contains(n))
        .ok_or("Invalid subtitle selection.")?;
    let track = if let Some(session) = params.get("playSessionId") {
        let active = state
            .playing
            .as_ref()
            .filter(|p| p.item_id == id && session == &p.play_session_id)
            .ok_or("Playback session has changed.")?;
        active.subtitles.iter().find(|t| t["index"] == index)
    } else {
        // Details has no playback session yet. Use its already fetched track.
        params.get("track").filter(|t| t["index"] == index)
    };
    let mut choice = json!({"version":1,"index":index});
    if index != -1 {
        choice["identity"] = json!(identity(track.ok_or("Unknown subtitle track.")?));
    }
    local_store::write(&file, &choice, LIMIT)?;
    Ok(json!({"saved":true}))
}

pub fn recalled(state: &State, id: &str, tracks: &[Value]) -> Option<i64> {
    let choice = local_store::read(&path(state, id).ok()?, LIMIT).ok()??;
    let index = choice["index"].as_i64()?;
    if index == -1 {
        return Some(-1);
    }
    let matches: Vec<_> = tracks
        .iter()
        .filter(|t| choice["identity"] == identity(t))
        .filter_map(|t| t["index"].as_i64().filter(|n| *n >= 0))
        .collect();
    // Ambiguous duplicate tracks: only reuse the original slot if it matches.
    match matches.as_slice() {
        [only] => Some(*only),
        _ => matches.contains(&index).then_some(index),
    }
}
