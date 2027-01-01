//! Native, current-user-only profile operations. Never return credentials.
use crate::{account::current_user, actions, json, media, string_of, State, Value};
use std::time::Duration;

const USER_FIELDS: &[&str] = &[
    "Name",
    "Id",
    "ServerId",
    "ServerName",
    "PrimaryImageTag",
    "HasPassword",
    "HasConfiguredPassword",
    "HasConfiguredEasyPassword",
    "EnableAutoLogin",
    "LastLoginDate",
    "LastActivityDate",
    "PrimaryImageAspectRatio",
];
const CONFIG_FIELDS: &[&str] = &[
    "AudioLanguagePreference",
    "PlayDefaultAudioTrack",
    "SubtitleLanguagePreference",
    "DisplayMissingEpisodes",
    "GroupedFolders",
    "SubtitleMode",
    "DisplayCollectionsView",
    "EnableLocalPassword",
    "OrderedViews",
    "LatestItemsExcludes",
    "MyMediaExcludes",
    "HidePlayedInLatest",
    "RememberAudioSelections",
    "RememberSubtitleSelections",
    "EnableNextEpisodeAutoPlay",
    "CastReceiverId",
];
pub(crate) const POLICY_FIELDS: &[&str] = &[
    "IsAdministrator",
    "IsHidden",
    "IsDisabled",
    "EnableCollectionManagement",
    "EnableSubtitleManagement",
    "EnableLyricManagement",
    "MaxParentalRating",
    "MaxParentalSubRating",
    "BlockedTags",
    "AllowedTags",
    "EnableUserPreferenceAccess",
    "AccessSchedules",
    "BlockUnratedItems",
    "EnableRemoteControlOfOtherUsers",
    "EnableSharedDeviceControl",
    "EnableRemoteAccess",
    "EnableLiveTvManagement",
    "EnableLiveTvAccess",
    "EnableMediaPlayback",
    "EnableAudioPlaybackTranscoding",
    "EnableVideoPlaybackTranscoding",
    "EnablePlaybackRemuxing",
    "ForceRemoteSourceTranscoding",
    "EnableContentDeletion",
    "EnableContentDeletionFromFolders",
    "EnableContentDownloading",
    "EnableSyncTranscoding",
    "EnableMediaConversion",
    "EnabledDevices",
    "EnableAllDevices",
    "EnabledChannels",
    "EnableAllChannels",
    "EnabledFolders",
    "EnableAllFolders",
    "InvalidLoginAttemptCount",
    "LoginAttemptsBeforeLockout",
    "MaxActiveSessions",
    "EnablePublicSharing",
    "BlockedMediaFolders",
    "BlockedChannels",
    "RemoteClientBitrateLimit",
    "AuthenticationProviderId",
    "PasswordResetProviderId",
    "SyncPlayAccess",
];
fn select(value: &Value, fields: &[&str]) -> Value {
    let mut result = json!({});
    for key in fields {
        if let Some(v) = value.get(*key) {
            result[*key] = v.clone();
        }
    }
    result
}
fn can_edit(user: &Value) -> bool {
    user["Policy"]["IsAdministrator"] == true
        || user["Policy"]["EnableUserPreferenceAccess"] == true
}
fn has_password(user: &Value) -> bool {
    // Missing/deprecated flags are not evidence of a passwordless account.
    user["HasConfiguredPassword"]
        .as_bool()
        .or_else(|| user["HasPassword"].as_bool())
        .unwrap_or(true)
}
fn details(state: &State, user: &Value) -> Result<Value, String> {
    let id = string_of(user, "Id");
    let tag = string_of(user, "PrimaryImageTag");
    let parsed = ureq::get(&state.config.server)
        .request_url()
        .map_err(|_| "Invalid server address.".to_string())?;
    let mut base = parsed.as_url().clone();
    let _ = base.set_username("");
    let _ = base.set_password(None);
    base.set_query(None);
    base.set_fragment(None);
    let address = base.as_str().trim_end_matches('/');
    let mut image = String::new();
    if !tag.is_empty() && tag.len() <= 128 && media::valid_id(&id) {
        image = ureq::get(&format!("{address}/UserImage"))
            .query("userId", &id)
            .query("tag", &tag)
            .query("format", "Png")
            .request_url()
            .map_err(|_| "Invalid profile image address.".to_string())?
            .as_url()
            .to_string();
    }
    let native = if id == state.config.user_id {
        crate::client_settings::load(state)
    } else {
        Err("The signed-in account changed. Sign in again before loading native settings.".into())
    };
    Ok(json!({
        "clientSettings": native.as_ref().ok(),
        "clientSettingsError": native.as_ref().err(),
        "clientSettingsFields": crate::client_settings::fields(),
        "user": select(user, USER_FIELDS),
        "configuration": select(&user["Configuration"], CONFIG_FIELDS),
        "configurationFields": crate::preferences::fields(&user["Configuration"]),
        "policy": select(&user["Policy"], POLICY_FIELDS),
        "canEditPolicy": user["Policy"]["IsAdministrator"] == true,
        "policyFields": if user["Policy"]["IsAdministrator"] == true { crate::policy::fields() } else { json!([]) },
        "imageUrl": image,
        "serverAddress": address,
        "canEdit": can_edit(user),
        "requiresCurrentPassword": has_password(user),
        "canResetPassword": can_edit(user) && has_password(user) && user["Policy"]["IsAdministrator"] != true,
    }))
}
fn change_error(error: ureq::Error, password: bool) -> String {
    // Do not echo response bodies: they can contain sensitive submitted values.
    match error {
        ureq::Error::Status(401, _) if password => {
            "Jellyfin rejected the password change. Check your current password.".into()
        }
        ureq::Error::Status(401, _) => "Your session expired. Sign in again.".into(),
        ureq::Error::Status(403, _) if password => {
            "Jellyfin rejected the password change. Check your current password or account permissions.".into()
        }
        ureq::Error::Status(403, _) => {
            "Your account is not allowed to change this profile setting.".into()
        }
        ureq::Error::Status(400, _) => {
            "Jellyfin rejected the profile change. Check the supplied values or image.".into()
        }
        ureq::Error::Status(_, _) => "Jellyfin could not complete the profile change.".into(),
        _ => "Could not reach Jellyfin to update your profile. Check your connection.".into(),
    }
}
fn image_mime(bytes: &[u8]) -> Option<&'static str> {
    if bytes.starts_with(b"\x89PNG\r\n\x1a\n") {
        Some("image/png")
    } else if bytes.starts_with(b"\xff\xd8\xff") {
        Some("image/jpeg")
    } else if bytes.starts_with(b"GIF87a") || bytes.starts_with(b"GIF89a") {
        Some("image/gif")
    } else if bytes.starts_with(b"RIFF") && bytes.get(8..12) == Some(b"WEBP") {
        Some("image/webp")
    } else {
        None
    }
}
pub fn request(state: &State, params: &Value) -> Result<Value, String> {
    let action = string_of(params, "action");
    if ![
        "get",
        "image.upload",
        "image.delete",
        "password.change",
        "password.reset",
        "policy.save",
        "configuration.save",
        "client.save",
    ]
    .contains(&action.as_str())
    {
        return Err("Unknown profile action.".into());
    }
    if params.get("userId").is_some() || params.get("Id").is_some() {
        return Err("Profile actions can only target your currently signed-in account.".into());
    }
    let user = current_user(state)?;
    let id = string_of(&user, "Id");
    if !media::valid_id(&id) {
        return Err("Jellyfin did not return a valid current user ID.".into());
    }
    if !crate::account::matches_account(state, &user) {
        return Err(
            "The signed-in account changed. Sign in again before accessing this profile.".into(),
        );
    }
    if action == "get" {
        return details(state, &user);
    }
    if params["confirmed"] != true {
        return Err("Confirm this profile change first.".into());
    }
    if action == "client.save" {
        if id != state.config.user_id {
            return Err(
                "The signed-in account changed. Refresh before saving native settings.".into(),
            );
        }
        return crate::client_settings::save(state, params);
    }
    let policy = if action == "policy.save" {
        Some(crate::policy::merge(&user, params)?)
    } else {
        None
    };
    if !can_edit(&user) {
        return Err("Your account cannot edit its profile preferences.".into());
    }
    let configuration = if action == "configuration.save" {
        if id != state.config.user_id {
            return Err(
                "The signed-in account changed. Sign in again before saving preferences.".into(),
            );
        }
        Some(crate::preferences::merge(&user["Configuration"], params)?)
    } else {
        None
    };
    let (method, path) = if action == "configuration.save" {
        ("POST", format!("/Users/Configuration?userId={id}"))
    } else if action == "policy.save" {
        ("POST", format!("/Users/{id}/Policy"))
    } else if action.starts_with("image.") {
        (
            if action == "image.delete" {
                "DELETE"
            } else {
                "POST"
            },
            "/UserImage".to_string(),
        )
    } else {
        // An explicit self ID also makes Jellyfin verify the current password
        // for administrator accounts; omitting it can bypass that check.
        ("POST", format!("/Users/Password?userId={id}"))
    };
    let request = ureq::AgentBuilder::new()
        .redirects(0)
        .build()
        .request(method, &format!("{}{path}", state.config.server))
        .set(
            "Authorization",
            &format!(
                "MediaBrowser Token=\"{}\"",
                state.token.as_deref().unwrap_or_default()
            ),
        )
        .timeout(Duration::from_secs(30));
    let response = match action.as_str() {
        "policy.save" => request.send_json(policy.unwrap()),
        "configuration.save" => request.send_json(configuration.unwrap()),
        "image.upload" => {
            let path = std::path::PathBuf::from(string_of(params, "path"));
            if !path.is_absolute() || !std::fs::metadata(&path).is_ok_and(|m| m.is_file()) {
                return Err("Choose a regular local image file.".into());
            }
            let (bytes, _) = actions::upload_file(params, 10 * 1024 * 1024)?;
            let mime = image_mime(&bytes)
                .ok_or("Choose a PNG, JPEG, GIF, or WebP image (at most 10 MiB).")?;
            request
                .set("Content-Type", mime)
                .send_string(&actions::base64(&bytes))
        }
        "image.delete" => request.call(),
        "password.change" => {
            let current = params["currentPassword"].as_str().unwrap_or("");
            let new = params["newPassword"].as_str().unwrap_or("");
            if new.is_empty() || new.len() > 1024 || current.len() > 1024 {
                return Err("Enter a non-empty new password (at most 1024 bytes).".into());
            }
            if has_password(&user) && current.is_empty() {
                return Err("Enter your current password first.".into());
            }
            if params["confirmPassword"].as_str() != Some(new) {
                return Err("The new passwords do not match.".into());
            }
            request.send_json(json!({"CurrentPw":current, "NewPw":new, "ResetPassword":false}))
        }
        "password.reset" => {
            if user["Policy"]["IsAdministrator"] == true
                || !has_password(&user)
                || params["removePassword"] != true
            {
                return Err("Password removal is not available for this profile.".into());
            }
            request.send_json(json!({"ResetPassword":true}))
        }
        _ => unreachable!(),
    };
    let response = response.map_err(|error| change_error(error, action == "password.change"))?;
    if !(200..300).contains(&response.status()) {
        return Err(
            "Jellyfin did not confirm the profile change. Refresh before trying again.".into(),
        );
    }
    Ok(json!({"ok":true}))
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn images_and_sensitive_fields_are_restricted() {
        assert_eq!(image_mime(b"\x89PNG\r\n\x1a\nrest"), Some("image/png"));
        assert!(image_mime(b"<svg><image href='file:///secret'/></svg>").is_none());
        assert_eq!(
            select(&json!({"Name":"A", "PasswordHash":"secret"}), USER_FIELDS),
            json!({"Name":"A"})
        );
        assert!(!can_edit(
            &json!({"Policy":{"EnableUserPreferenceAccess":"true"}})
        ));
        assert!(has_password(&json!({})));
    }
}
