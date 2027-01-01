use crate::{http_error, json, string_of, State, Value};
use std::io::Read;
use std::time::Duration;

fn web_links(server: &str, administrator: bool) -> Result<Value, String> {
    // Parse using ureq's URL type without adding another dependency. Never
    // forward credentials, query strings, or session tokens to the browser.
    let parsed = ureq::get(server)
        .request_url()
        .map_err(|_| "The saved server address is invalid.".to_string())?;
    let mut url = parsed.as_url().clone();
    if !matches!(url.scheme(), "http" | "https") || url.host_str().is_none() {
        return Err("The server address must use HTTP or HTTPS.".into());
    }
    let _ = url.set_username("");
    let _ = url.set_password(None);
    url.set_query(None);
    url.set_fragment(None);
    url.set_path(&format!("{}/web/", url.path().trim_end_matches('/')));
    let mut links = json!({});
    for (key, route) in [
        ("profile", "/userprofile"),
        ("settings", "/mypreferencesmenu"),
        ("dashboard", "/dashboard"),
    ] {
        if key == "dashboard" && !administrator {
            continue;
        }
        url.set_fragment(Some(route));
        links[key] = json!(url.as_str());
    }
    Ok(links)
}

pub(crate) fn current_user(state: &State) -> Result<Value, String> {
    if !state.configured() {
        return Err("Not signed in.".into());
    }
    let response = ureq::AgentBuilder::new()
        .redirects(0)
        .build()
        .get(&format!("{}/Users/Me", state.config.server))
        .set(
            "Authorization",
            &format!(
                "MediaBrowser Token=\"{}\"",
                state.token.as_deref().unwrap_or_default()
            ),
        )
        .set("Accept", "application/json")
        .timeout(Duration::from_secs(20))
        .call()
        .map_err(|error| match error {
            ureq::Error::Status(401, _) => "Your session expired. Sign in again.".into(),
            ureq::Error::Status(403, _) => "This account cannot access its profile.".into(),
            other => http_error(other),
        })?;
    if response.status() != 200 {
        return Err("Jellyfin rejected or redirected the account request.".into());
    }
    let mut body = String::new();
    response
        .into_reader()
        .take(256 * 1024 + 1)
        .read_to_string(&mut body)
        .map_err(|_| "Could not read the account response.".to_string())?;
    if body.len() > 256 * 1024 {
        return Err("The account response is too large.".into());
    }
    let user: Value = serde_json::from_str(&body)
        .map_err(|_| "Jellyfin did not return valid account information.".to_string())?;
    if !user.is_object() {
        return Err("Jellyfin did not return valid account information.".into());
    }
    if user["Policy"]["IsDisabled"] == true {
        return Err("This Jellyfin account is disabled.".into());
    }
    Ok(user)
}

pub(crate) fn matches_account(state: &State, user: &Value) -> bool {
    user["Id"]
        .as_str()
        .is_some_and(|id| !id.is_empty() && crate::servers::same(id, &state.config.user_id))
        && (state.config.server_id.is_empty()
            || user.get("ServerId").is_none_or(|v| {
                v.as_str()
                    .is_some_and(|id| crate::servers::same(id, &state.config.server_id))
            }))
        && user["Policy"].get("IsDisabled").is_none_or(|v| v == false)
}

pub(crate) fn active_administrator(state: &State, user: &Value) -> bool {
    matches_account(state, user) && user["Policy"]["IsAdministrator"] == true
}

pub fn account(state: &State) -> Result<Value, String> {
    let user = current_user(state)?;
    let administrator = active_administrator(state, &user);
    let name = string_of(&user, "Name");
    let name = if name.is_empty() {
        &state.config.user_name
    } else {
        &name
    };
    Ok(json!({
        "userName": name.chars().take(512).collect::<String>(),
        "administrator": administrator,
        "urls": web_links(&state.config.server, administrator)?,
    }))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn links_preserve_base_paths_without_credentials_or_tokens() {
        let links = web_links(
            "https://user:password@example.com/jellyfin/?api_key=secret#old",
            true,
        )
        .unwrap();
        assert_eq!(
            links["profile"],
            "https://example.com/jellyfin/web/#/userprofile"
        );
        assert_eq!(
            links["settings"],
            "https://example.com/jellyfin/web/#/mypreferencesmenu"
        );
        assert_eq!(
            links["dashboard"],
            "https://example.com/jellyfin/web/#/dashboard"
        );
        assert!(!links.to_string().contains("secret"));
        assert!(!links.to_string().contains("password"));
        assert!(web_links("https://example.com", false)
            .unwrap()
            .get("dashboard")
            .is_none());
        assert!(web_links("file:///tmp/example", true).is_err());
    }
}
