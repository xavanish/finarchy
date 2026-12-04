//! Administrator-only, current-user policy patch validation.
use crate::{json, profile::POLICY_FIELDS, string_of, Value};

const NUMBERS: &[&str] = &[
    "MaxParentalRating",
    "MaxParentalSubRating",
    "InvalidLoginAttemptCount",
    "LoginAttemptsBeforeLockout",
    "MaxActiveSessions",
    "RemoteClientBitrateLimit",
];
const LISTS: &[&str] = &[
    "BlockedTags",
    "AllowedTags",
    "BlockUnratedItems",
    "EnableContentDeletionFromFolders",
    "EnabledDevices",
    "EnabledChannels",
    "EnabledFolders",
    "BlockedMediaFolders",
    "BlockedChannels",
];
const GUID_LISTS: &[&str] = &[
    "EnabledChannels",
    "EnabledFolders",
    "BlockedMediaFolders",
    "BlockedChannels",
];
const TEXT: &[&str] = &["AuthenticationProviderId", "PasswordResetProviderId"];
const LOCKED: &[&str] = &[
    "IsAdministrator",
    "IsDisabled",
    "InvalidLoginAttemptCount",
    "AuthenticationProviderId",
    "PasswordResetProviderId",
];
const SYNC: &[&str] = &["CreateAndJoinGroups", "JoinGroups", "None"];
const UNRATED: &[&str] = &[
    "Movie",
    "Trailer",
    "Series",
    "Music",
    "Book",
    "LiveTvChannel",
    "LiveTvProgram",
    "ChannelContent",
    "Other",
];
const DAYS: &[&str] = &[
    "Sunday",
    "Monday",
    "Tuesday",
    "Wednesday",
    "Thursday",
    "Friday",
    "Saturday",
    "Everyday",
    "Weekday",
    "Weekend",
];
fn kind(key: &str) -> &'static str {
    if NUMBERS.contains(&key) {
        "integer"
    } else if LISTS.contains(&key) {
        "list"
    } else if TEXT.contains(&key) {
        "text"
    } else if key == "AccessSchedules" {
        "schedules"
    } else if key == "SyncPlayAccess" {
        "enum"
    } else {
        "boolean"
    }
}
pub fn fields() -> Value {
    json!(POLICY_FIELDS.iter().map(|key| json!({
        "key":key, "kind":kind(key), "locked":LOCKED.contains(key),
        "minimum": if *key=="LoginAttemptsBeforeLockout" { -1 } else { 0 },
        "nullable": matches!(*key,"MaxParentalRating"|"MaxParentalSubRating") || LISTS.contains(key) || *key=="AccessSchedules",
        "choices": if *key=="SyncPlayAccess" { SYNC } else { &[] },
    })).collect::<Vec<_>>())
}
pub(crate) fn guid(s: &str) -> bool {
    (s.len() == 32 && s.bytes().all(|b| b.is_ascii_hexdigit()))
        || (s.len() == 36
            && s.bytes().enumerate().all(|(i, b)| {
                if [8, 13, 18, 23].contains(&i) {
                    b == b'-'
                } else {
                    b.is_ascii_hexdigit()
                }
            }))
}
fn same_guid(a: &str, b: &str) -> bool {
    a.replace('-', "").eq_ignore_ascii_case(&b.replace('-', ""))
}
fn validate(key: &str, value: &Value, user: &Value) -> Result<(), String> {
    let bad = || format!("Invalid value for {key}.");
    if value.is_null()
        && (LISTS.contains(&key)
            || key == "AccessSchedules"
            || matches!(key, "MaxParentalRating" | "MaxParentalSubRating"))
    {
        return Ok(());
    }
    match kind(key) {
        "boolean" => {
            if !value.is_boolean() {
                return Err(bad());
            }
        }
        "integer" => {
            let minimum = if key == "LoginAttemptsBeforeLockout" {
                -1
            } else {
                0
            };
            if !value
                .as_i64()
                .is_some_and(|n| (minimum..=i32::MAX as i64).contains(&n))
            {
                return Err(format!(
                    "{key} must be an integer between {minimum} and 2147483647."
                ));
            }
        }
        "text" => {
            if !value
                .as_str()
                .is_some_and(|s| !s.is_empty() && s.len() <= 512 && !s.contains('\0'))
            {
                return Err(bad());
            }
        }
        "enum" => {
            if !value.as_str().is_some_and(|s| SYNC.contains(&s)) {
                return Err(bad());
            }
        }
        "list" => {
            let list = value.as_array().ok_or_else(bad)?;
            if list.len() > 512 {
                return Err("Permission lists are limited to 512 entries.".into());
            }
            for v in list {
                let s = v
                    .as_str()
                    .filter(|s| !s.is_empty() && s.len() <= 512 && !s.contains('\0'))
                    .ok_or_else(bad)?;
                if GUID_LISTS.contains(&key) && !guid(s) {
                    return Err(format!("{key} must contain valid library/channel UUIDs."));
                }
                if key == "BlockUnratedItems" && !UNRATED.contains(&s) {
                    return Err("Invalid unrated media category.".into());
                }
            }
        }
        "schedules" => {
            let list = value.as_array().ok_or_else(bad)?;
            if list.len() > 128 {
                return Err("Access schedules are limited to 128 entries.".into());
            }
            let own_id = string_of(user, "Id");
            for schedule in list {
                let obj = schedule.as_object().ok_or_else(bad)?;
                if obj.keys().any(|k| {
                    !["Id", "UserId", "DayOfWeek", "StartHour", "EndHour"].contains(&k.as_str())
                }) {
                    return Err("Unknown access-schedule field.".into());
                }
                if let Some(id) = schedule.get("UserId") {
                    if !id
                        .as_str()
                        .is_some_and(|s| guid(s) && same_guid(s, &own_id))
                    {
                        return Err(
                            "Access schedules can only belong to the selected account.".into()
                        );
                    }
                }
                if let Some(id) = schedule.get("Id") {
                    let n = id
                        .as_i64()
                        .filter(|n| (0..=i32::MAX as i64).contains(n))
                        .ok_or_else(bad)?;
                    if n != 0
                        && !user["Policy"]["AccessSchedules"]
                            .as_array()
                            .is_some_and(|s| s.iter().any(|existing| existing["Id"] == *id))
                    {
                        return Err("Unknown access-schedule ID.".into());
                    }
                }
                if !schedule["DayOfWeek"]
                    .as_str()
                    .is_some_and(|s| DAYS.contains(&s))
                {
                    return Err("Choose a valid schedule day.".into());
                }
                let start = schedule["StartHour"].as_f64().ok_or_else(bad)?;
                let end = schedule["EndHour"].as_f64().ok_or_else(bad)?;
                if !(0.0..24.0).contains(&start) || end > 24.0 || end <= start {
                    return Err("Schedule hours must be between 0 and 24, with end after start. Split overnight periods into two schedules.".into());
                }
            }
        }
        _ => return Err(bad()),
    }
    Ok(())
}
pub fn merge(user: &Value, params: &Value) -> Result<Value, String> {
    if user["Policy"]["IsAdministrator"] != true {
        return Err("Only administrators can edit account permissions.".into());
    }
    merge_for_user(user, params, true)
}

// Caller must independently authenticate an active administrator. This helper
// validates the TARGET's policy without pretending the target is an admin.
pub(crate) fn merge_for_user(user: &Value, params: &Value, own: bool) -> Result<Value, String> {
    let changes = params["changes"]
        .as_object()
        .filter(|v| !v.is_empty())
        .ok_or("Choose at least one permission change.")?;
    let expected = params["expected"]
        .as_object()
        .ok_or("Reload the profile before editing permissions.")?;
    if params["changes"].to_string().len() > 64 * 1024
        || params["expected"].to_string().len() > 256 * 1024
    {
        return Err("The permission update is too large.".into());
    }
    let current = user["Policy"]
        .as_object()
        .ok_or("Jellyfin did not return an account policy.")?;
    let mut merged = current.clone();
    let mut count = 0;
    for (key, value) in changes {
        if !POLICY_FIELDS.contains(&key.as_str()) {
            return Err(format!("Unknown permission field: {key}"));
        }
        validate(key, value, user)?;
        let old = current.get(key).unwrap_or(&Value::Null);
        if old == value {
            continue;
        }
        if own && (key == "IsAdministrator" || key == "IsDisabled") {
            return Err("You cannot remove your own administrator access or disable your active account here.".into());
        }
        if LOCKED.contains(&key.as_str())
            && !["IsAdministrator", "IsDisabled"].contains(&key.as_str())
        {
            return Err(format!(
                "{key} is protected authentication/server-managed state."
            ));
        }
        if expected.get(key).unwrap_or(&Value::Null) != old {
            return Err(format!("{key} changed on Jellyfin since you opened this page. Refresh your profile before saving."));
        }
        merged.insert(key.clone(), value.clone());
        count += 1;
    }
    if count == 0 {
        return Err("No permission changes to save.".into());
    }
    Ok(Value::Object(merged))
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn patch_preserves_server_fields_and_checks_admin() {
        let user = json!({"Policy":{"IsAdministrator":true,"EnableContentDownloading":true,"FutureServerField":7}});
        let p = json!({"changes":{"EnableContentDownloading":false},"expected":{"EnableContentDownloading":true}});
        assert_eq!(merge(&user, &p).unwrap()["FutureServerField"], 7);
        assert!(merge(&json!({"Policy":{"IsAdministrator":"true"}}), &p).is_err());
        assert!(merge(
            &user,
            &json!({"changes":{"IsAdministrator":false},"expected":{"IsAdministrator":true}})
        )
        .is_err());
        assert!(merge(&user,&json!({"changes":{"EnableContentDownloading":false},"expected":{"EnableContentDownloading":false}})).is_err());
    }
    #[test]
    fn administrator_target_policy_does_not_require_the_target_to_be_admin() {
        let target = json!({"Id":"bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb","Policy":{"IsAdministrator":false,"IsDisabled":false,"FutureField":42}});
        let params = json!({"changes":{"IsAdministrator":true,"IsDisabled":true},"expected":target["Policy"]});
        let merged = merge_for_user(&target, &params, false).unwrap();
        assert_eq!(merged["IsAdministrator"], true);
        assert_eq!(merged["IsDisabled"], true);
        assert_eq!(merged["FutureField"], 42);
        assert!(merge_for_user(&target, &params, true).is_err());
        let schedule = json!({"changes":{"AccessSchedules":[{"UserId":"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","DayOfWeek":"Everyday","StartHour":0,"EndHour":24}]},"expected":target["Policy"]});
        assert!(merge_for_user(&target, &schedule, false).is_err());
    }
}
