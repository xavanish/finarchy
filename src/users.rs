//! Explicit administrator user management. Mock-test mutations, never real users.
use crate::{json, policy, profile::POLICY_FIELDS, State, Value};
use std::io::Read;
use std::time::Duration;

fn request(state: &State, method: &str, path: &str, body: Option<Value>) -> Result<Value, String> {
    let req = ureq::AgentBuilder::new()
        .redirects(0)
        .timeout(Duration::from_secs(20))
        .build()
        .request(method, &format!("{}{path}", state.config.server))
        .set(
            "Authorization",
            &format!(
                "MediaBrowser Token=\"{}\"",
                state.token.as_deref().unwrap_or_default()
            ),
        )
        .set("Accept", "application/json");
    let response = match body { Some(value) => req.send_json(value), None => req.call() }
        .map_err(|_| "Jellyfin could not complete the user request. Check permissions and connection. If you submitted a change, refresh before retrying; it may already have applied.".to_string())?;
    if ![200, 201, 204].contains(&response.status()) {
        return Err(
            "Jellyfin redirected or rejected the user request. Refresh before retrying a change."
                .into(),
        );
    }
    let mut bytes = Vec::new();
    response
        .into_reader()
        .take(1024 * 1024 + 1)
        .read_to_end(&mut bytes)
        .map_err(|_| "Could not read user data. Refresh before retrying a change.".to_string())?;
    if bytes.len() > 1024 * 1024 {
        return Err("User response is too large. Refresh before retrying a change.".into());
    }
    if bytes.is_empty() {
        return Ok(Value::Null);
    }
    serde_json::from_slice(&bytes)
        .map_err(|_| "Invalid user response. Refresh before retrying a change.".into())
}
fn administrator(state: &State) -> Result<Value, String> {
    if !state.configured() {
        return Err("Not signed in.".into());
    }
    let actor = request(state, "GET", "/Users/Me", None)?;
    if actor["Policy"]["IsAdministrator"] != true || actor["Policy"]["IsDisabled"] == true {
        return Err("Users management requires an active administrator.".into());
    }
    if !actor["Id"].as_str().is_some_and(policy::guid) {
        return Err("Jellyfin did not identify the signed-in administrator safely.".into());
    }
    Ok(actor)
}
fn same_id(a: &str, b: &str) -> bool {
    a.replace('-', "").eq_ignore_ascii_case(&b.replace('-', ""))
}
fn text(value: &Value, key: &str) -> String {
    value[key]
        .as_str()
        .unwrap_or_default()
        .chars()
        .take(512)
        .collect()
}
fn image_tag(user: &Value) -> &str {
    user["PrimaryImageTag"]
        .as_str()
        .filter(|tag| {
            !tag.is_empty()
                && tag.len() <= 128
                && tag
                    .bytes()
                    .all(|b| b.is_ascii_alphanumeric() || b == b'-' || b == b'_')
        })
        .unwrap_or("")
}
fn summary(user: &Value) -> Value {
    json!({"id":text(user,"Id"),"name":text(user,"Name"),"administrator":user["Policy"]["IsAdministrator"]==true,
        "disabled":user["Policy"]["IsDisabled"]==true,"lastLogin":text(user,"LastLoginDate"),"lastActivity":text(user,"LastActivityDate"),"imageTag":image_tag(user)})
}
fn avatar(state: &State, id: &str, tag: &str) -> Result<String, String> {
    let response = ureq::AgentBuilder::new()
        .redirects(0)
        .timeout(Duration::from_secs(10))
        .build()
        .get(&format!("{}/UserImage", state.config.server))
        .query("userId", id)
        .query("tag", tag)
        .query("format", "Png")
        .set(
            "Authorization",
            &format!(
                "MediaBrowser Token=\"{}\"",
                state.token.as_deref().unwrap_or_default()
            ),
        )
        .call();
    let response = match response {
        Ok(response) if response.status() == 200 => response,
        Err(ureq::Error::Status(404, _)) => return Ok(String::new()),
        _ => return Err("Could not load this profile avatar.".into()),
    };
    let mut bytes = Vec::new();
    response
        .into_reader()
        .take(1024 * 1024 + 1)
        .read_to_end(&mut bytes)
        .map_err(|_| "Could not read this profile avatar.")?;
    if bytes.len() > 1024 * 1024
        || bytes.len() < 24
        || !bytes.starts_with(b"\x89PNG\r\n\x1a\n")
        || &bytes[12..16] != b"IHDR"
    {
        return Err("Invalid or oversized profile avatar.".into());
    }
    let width = u32::from_be_bytes(bytes[16..20].try_into().unwrap());
    let height = u32::from_be_bytes(bytes[20..24].try_into().unwrap());
    // /UserImage supports userId/tag/format, not thumbnail-size parameters.
    // Bound originals before Qt decodes them at sourceSize 192 in UserAvatar.
    if width == 0 || height == 0 || width > 2048 || height > 2048 {
        return Err("Profile avatar dimensions exceed the 2048×2048 limit.".into());
    }
    Ok(format!(
        "data:image/png;base64,{}",
        crate::actions::base64(&bytes)
    ))
}
fn name(params: &Value) -> Result<&str, String> {
    params["name"]
        .as_str()
        .filter(|s| !s.trim().is_empty() && s.len() <= 256 && !s.chars().any(char::is_control))
        .ok_or_else(|| "Enter an account name of 1–256 bytes without control characters.".into())
}
fn password(params: &Value) -> Result<&str, String> {
    let pw = params["password"]
        .as_str()
        .filter(|s| !s.is_empty() && s.len() <= 1024 && !s.contains('\0'))
        .ok_or("Enter a non-empty password of at most 1024 bytes.")?;
    if params["confirmPassword"].as_str() != Some(pw) {
        return Err("The passwords do not match.".into());
    }
    Ok(pw)
}
pub fn handle(state: &State, params: &Value) -> Result<Value, String> {
    let action = params["action"].as_str().unwrap_or("list");
    if ![
        "list",
        "get",
        "avatar",
        "create",
        "name.save",
        "policy.save",
        "password.set",
        "password.remove",
        "delete",
    ]
    .contains(&action)
    {
        return Err("Unknown users action.".into());
    }
    let actor = administrator(state)?;
    if action == "list" {
        let users = request(state, "GET", "/Users", None)?;
        let users = users
            .as_array()
            .ok_or("Jellyfin returned an invalid user list.")?;
        if users.len() > 500 {
            return Err(
                "More than 500 users returned; user pagination is not supported yet.".into(),
            );
        }
        let rows: Vec<Value> = users.iter().map(summary).collect();
        administrator(state)?;
        return Ok(json!({"users":rows}));
    }
    if action != "get" && action != "avatar" && params["confirmed"] != true {
        return Err("Confirm this user change first.".into());
    }
    if action == "create" {
        let name = name(params)?;
        let pw = password(params)?;
        // Recheck immediately before the write; default policy remains Jellyfin's.
        administrator(state)?;
        let created = request(
            state,
            "POST",
            "/Users/New",
            Some(json!({"Name":name,"Password":pw})),
        )?;
        return Ok(json!({"ok":true,"user":summary(&created)}));
    }
    let id = params["userId"]
        .as_str()
        .filter(|id| policy::guid(id))
        .ok_or("Choose a valid user UUID.")?;
    let target = request(state, "GET", &format!("/Users/{id}"), None)?;
    if !target["Id"]
        .as_str()
        .is_some_and(|returned| same_id(returned, id))
    {
        return Err("Jellyfin returned the wrong user.".into());
    }
    if action == "avatar" {
        let tag = image_tag(&target);
        if params["imageTag"].as_str() != Some(tag) {
            return Err("The profile avatar changed. Refresh the user list.".into());
        }
        let image = if tag.is_empty() {
            String::new()
        } else {
            avatar(state, id, tag)?
        };
        administrator(state)?;
        return Ok(json!({"image":image}));
    }
    let own = actor["Id"]
        .as_str()
        .is_some_and(|actor_id| same_id(actor_id, id));
    if action == "get" {
        let mut policy = json!({});
        for key in POLICY_FIELDS {
            if let Some(v) = target["Policy"].get(*key) {
                policy[*key] = v.clone();
            }
        }
        let mut fields = policy::fields();
        if !own {
            for field in fields.as_array_mut().unwrap() {
                if ["IsAdministrator", "IsDisabled"].contains(&field["key"].as_str().unwrap_or(""))
                {
                    field["locked"] = json!(false);
                }
            }
        }
        let folders = request(state, "GET", "/Library/VirtualFolders", None)?;
        let folders = folders
            .as_array()
            .ok_or("Jellyfin returned an invalid library list.")?;
        let libraries: Vec<Value> = folders
            .iter()
            .take(500)
            .map(|f| json!({"id":text(f,"ItemId"),"name":text(f,"Name")}))
            .collect();
        administrator(state)?;
        return Ok(
            json!({"user":summary(&target),"policy":policy,"policyFields":fields,"own":own,"libraries":libraries}),
        );
    }
    if params["expectedName"].as_str() != target["Name"].as_str() {
        return Err(
            "This account's name changed. Reload the account before making changes.".into(),
        );
    }
    let (method, path, body) = match action {
        "policy.save" => (
            "POST",
            format!("/Users/{id}/Policy"),
            Some(policy::merge_for_user(&target, params, own)?),
        ),
        "name.save" => {
            let new_name = name(params)?;
            // Preserve fresh known DTO fields, not arbitrary password/auth fields.
            let mut dto = json!({});
            for key in [
                "Name",
                "Id",
                "ServerId",
                "PrimaryImageTag",
                "LastLoginDate",
                "LastActivityDate",
                "Configuration",
                "Policy",
                "HasPassword",
                "HasConfiguredPassword",
                "HasConfiguredEasyPassword",
                "EnableAutoLogin",
                "PrimaryImageAspectRatio",
            ] {
                if let Some(value) = target.get(key) {
                    dto[key] = value.clone();
                }
            }
            dto["Name"] = json!(new_name);
            ("POST", format!("/Users?userId={id}"), Some(dto))
        }
        "password.set" | "password.remove" => {
            if own {
                return Err("Use My profile to change your own password with current-password verification.".into());
            }
            let body = if action == "password.remove" {
                if params["removePassword"] != true {
                    return Err(
                        "Explicitly confirm password removal; this does not send a reset email."
                            .into(),
                    );
                }
                json!({"ResetPassword":true})
            } else {
                json!({"NewPw":password(params)?,"ResetPassword":false})
            };
            ("POST", format!("/Users/Password?userId={id}"), Some(body))
        }
        "delete" => {
            if own {
                return Err("You cannot delete your signed-in administrator account.".into());
            }
            if params["confirmName"].as_str() != target["Name"].as_str() {
                return Err("Type the account name to confirm permanent deletion.".into());
            }
            ("DELETE", format!("/Users/{id}"), None)
        }
        _ => unreachable!(),
    };
    administrator(state)?;
    request(state, method, &path, body)?;
    Ok(json!({"ok":true}))
}
