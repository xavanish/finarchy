//! Allowlisted current-user configuration patches. Preserve fresh unknown fields.
use crate::{json, media, Value};

const BOOLEAN_FIELDS: &[&str] = &[
    "PlayDefaultAudioTrack",
    "DisplayMissingEpisodes",
    "DisplayCollectionsView",
    "HidePlayedInLatest",
    "RememberAudioSelections",
    "RememberSubtitleSelections",
    "EnableNextEpisodeAutoPlay",
];
const LANGUAGE_FIELDS: &[&str] = &["AudioLanguagePreference", "SubtitleLanguagePreference"];
const LIST_FIELDS: &[&str] = &[
    "GroupedFolders",
    "OrderedViews",
    "LatestItemsExcludes",
    "MyMediaExcludes",
];
const MODES: &[&str] = &["Default", "Always", "OnlyForced", "None", "Smart"];

fn valid(key: &str, value: &Value) -> bool {
    if BOOLEAN_FIELDS.contains(&key) {
        return value.is_boolean();
    }
    if LANGUAGE_FIELDS.contains(&key) {
        return value.as_str().is_some_and(|s| {
            s.len() <= 32 && s.bytes().all(|b| b.is_ascii_alphabetic() || b == b'-')
        });
    }
    if key == "SubtitleMode" {
        return value.as_str().is_some_and(|s| MODES.contains(&s));
    }
    if LIST_FIELDS.contains(&key) {
        return value.as_array().is_some_and(|a| {
            a.len() <= 128
                && a.iter().all(|v| {
                    v.as_str()
                        .is_some_and(|s| s.len() <= 128 && media::valid_id(s))
                })
        });
    }
    false
}

pub fn fields(config: &Value) -> Value {
    let Some(object) = config.as_object() else {
        return json!([]);
    };
    Value::Array(object.iter().filter(|(k,v)| valid(k,v)).map(|(key,_)| {
        if BOOLEAN_FIELDS.contains(&key.as_str()) { json!({"key":key,"kind":"boolean"}) }
        else if LIST_FIELDS.contains(&key.as_str()) { json!({"key":key,"kind":"list","help":"JSON array of Jellyfin library IDs (up to 128). [] clears this preference, not library access permissions."}) }
        else if key == "SubtitleMode" { json!({"key":key,"kind":"enum","choices":MODES}) }
        else { json!({"key":key,"kind":"text","help":"Language code, for example ell for Greek or eng for English. Empty means no preference."}) }
    }).collect())
}

pub fn merge(config: &Value, params: &Value) -> Result<Value, String> {
    let changes = params["changes"]
        .as_object()
        .filter(|v| !v.is_empty() && v.len() <= 14)
        .ok_or("Provide a non-empty preferences patch (at most 14 fields).")?;
    let expected = params["expected"]
        .as_object()
        .ok_or("Reload your stored preferences first.")?;
    let mut result = config
        .as_object()
        .cloned()
        .ok_or("Jellyfin did not return stored preferences.")?;
    let mut changed = false;
    for (key, value) in changes {
        if !valid(key, value) {
            return Err(format!("Invalid or protected preference: {key}."));
        }
        let current = result
            .get(key)
            .filter(|v| valid(key, v))
            .ok_or("This preference cannot be edited on this server.")?;
        if expected.get(key) != Some(current) {
            return Err(
                "Stored preferences changed on Jellyfin. Refresh before saving again.".into(),
            );
        }
        changed |= current != value;
        result.insert(key.clone(), value.clone());
    }
    if !changed {
        return Err("No preference changes to save.".into());
    }
    Ok(Value::Object(result))
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn preference_patches_preserve_fresh_fields_and_reject_conflicts() {
        let config = json!({"SubtitleMode":"Smart","RememberSubtitleSelections":true,"EnableLocalPassword":true,"FutureField":{"keep":7}});
        let p = json!({"changes":{"SubtitleMode":"Always"},"expected":{"SubtitleMode":"Smart"}});
        let merged = merge(&config, &p).unwrap();
        assert_eq!(merged["FutureField"], config["FutureField"]);
        assert_eq!(merged["EnableLocalPassword"], true);
        assert!(merge(&merged, &p).is_err());
        for patch in [
            json!({"EnableLocalPassword":false}),
            json!({"SubtitleMode":"Unknown"}),
            json!({"RememberSubtitleSelections":"false"}),
            json!({"UserId":"other"}),
        ] {
            assert!(merge(&config, &json!({"changes":patch,"expected":config})).is_err());
        }
        assert!(valid("SubtitleLanguagePreference", &json!("ell")));
        assert!(!valid("SubtitleLanguagePreference", &json!("<img>")));
        assert!(!valid("OrderedViews", &json!(["../private"])));
        assert_eq!(fields(&config).as_array().unwrap().len(), 2);
    }
}
