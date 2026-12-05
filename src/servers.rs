//! Verify transport, server identity, and account before reusing a saved login.
use crate::{
    json, playback::Reporter, status, stop, string_of, Config, State, TemporarySession, Value,
};
use std::{
    io::Read,
    sync::{Arc, Mutex},
    time::Duration,
};

#[derive(Clone, Default)]
pub struct Switching(Arc<Mutex<Attempt>>);
#[derive(Default)]
struct Attempt {
    generation: u64,
    operation: String,
    original: Option<Config>,
    prepared: Option<Config>,
    committed: bool,
    workers: usize,
    original_token: Option<String>,
    prepared_token: Option<Option<String>>,
    original_temporary: Option<(TemporarySession, Arc<Reporter>)>,
}
impl Switching {
    pub fn invalidate(&self) {
        let mut attempt = self.0.lock().unwrap();
        attempt.generation += 1;
        attempt.operation.clear();
        attempt.original = None;
        attempt.prepared = None;
        attempt.committed = false;
        attempt.original_token = None;
        attempt.prepared_token = None;
        attempt.original_temporary = None;
    }
}

// Validation runs away from the RPC loop. Only an explicit, still-current
// commit can modify config; cancellation never waits on a dead network socket.
pub fn begin(state: &State, params: &Value, id: Value) -> Result<(), String> {
    if state.temporary.is_some() {
        return Err("Choose a saved connection before switching its saved addresses.".into());
    }
    if !state.configured() {
        return Err("Sign in before switching server addresses.".into());
    }
    let operation = string_of(params, "operation");
    if operation.is_empty() || operation.len() > 64 {
        return Err("Missing server switch operation.".into());
    }
    let kind = string_of(params, "kind");
    let shared = state.switching.clone();
    let generation = {
        let mut attempt = shared.0.lock().unwrap();
        if attempt.workers >= 8 {
            return Err("Previous connection checks are finishing. Try again shortly.".into());
        }
        attempt.generation += 1;
        attempt.operation = operation.clone();
        attempt.original = Some(state.config.clone());
        attempt.original_token = state.token.clone();
        attempt.original_temporary = None;
        attempt.prepared_token = None;
        attempt.prepared = None;
        attempt.committed = false;
        attempt.workers += 1;
        attempt.generation
    };
    let config = state.config.clone();
    let token = state.token.clone().unwrap_or_default();
    std::thread::spawn(move || {
        let current = || {
            let attempt = shared.0.lock().unwrap();
            if attempt.generation == generation && attempt.operation == operation {
                Ok(())
            } else {
                Err("Server switch cancelled.".to_string())
            }
        };
        let result = validate(&config, &token, &kind, current);
        let mut attempt = shared.0.lock().unwrap();
        attempt.workers -= 1;
        if attempt.generation != generation || attempt.operation != operation {
            crate::reply_error(&id, "Server switch cancelled.");
            return;
        }
        match result {
            Ok(config) => {
                attempt.prepared = Some(config);
                crate::reply(&id, json!({"operation":operation,"prepared":true}));
            }
            Err(error) => crate::reply_error(&id, &error),
        }
    });
    Ok(())
}
// Independent-server selection uses the same cancellable prepare/commit gate,
// but carries that connection's own credential, never the previous server's.
pub fn begin_connection(
    state: &State,
    mut candidate: Config,
    mut token: Option<String>,
    params: &Value,
    id: Value,
) -> Result<(), String> {
    let operation = string_of(params, "operation");
    if operation.is_empty() || operation.len() > 64 {
        return Err("Missing server selection operation.".into());
    }
    let shared = state.switching.clone();
    let generation = {
        let mut attempt = shared.0.lock().unwrap();
        if attempt.workers >= 8 {
            return Err("Previous connection checks are finishing. Try again shortly.".into());
        }
        attempt.generation += 1;
        attempt.operation = operation.clone();
        attempt.original = Some(state.config.clone());
        attempt.original_token = state.token.clone();
        attempt.original_temporary = state
            .temporary
            .clone()
            .map(|session| (session, state.reporter.clone()));
        attempt.prepared = None;
        attempt.prepared_token = None;
        attempt.committed = false;
        attempt.workers += 1;
        attempt.generation
    };
    std::thread::spawn(move || {
        let current = || {
            let attempt = shared.0.lock().unwrap();
            if attempt.generation == generation && attempt.operation == operation {
                Ok(())
            } else {
                Err("Server selection cancelled.".to_string())
            }
        };
        let result: Result<(), String> = (|| {
            current()?;
            if let Some(saved) = token.as_deref() {
                let actual = identity(&candidate.server)?;
                current()?;
                if !candidate.server_id.is_empty() && !same(&actual, &candidate.server_id) {
                    return Err("This address now belongs to a different server. Its saved session was not sent.".into());
                }
                let user = get_json(&format!("{}/Users/Me", candidate.server), Some(saved), true)?;
                current()?;
                let Some(user) = user else {
                    // A verified destination with an expired credential remains a
                    // saved connection. Commit a sign-in form, never borrow tokens
                    // from another route/profile or delete the entry.
                    candidate.user_id.clear();
                    candidate.server_id = actual;
                    token = None;
                    return Ok(());
                };
                if !same(&string_of(&user, "Id"), &candidate.user_id)
                    || user["Policy"]["IsDisabled"] == true
                {
                    return Err("This server's saved account is no longer available. Sign out and sign in again.".into());
                }
                if user["ServerId"]
                    .as_str()
                    .is_some_and(|server| !same(server, &actual))
                {
                    return Err("The authenticated server identity did not match.".into());
                }
                candidate.server_id = actual;
            }
            current()?;
            Ok(())
        })();
        let mut attempt = shared.0.lock().unwrap();
        attempt.workers -= 1;
        if attempt.generation != generation || attempt.operation != operation {
            crate::reply_error(&id, "Server selection cancelled.");
            return;
        }
        match result {
            Ok(()) => {
                attempt.prepared = Some(candidate);
                attempt.prepared_token = Some(token);
                crate::reply(&id, json!({"operation":operation,"prepared":true}));
            }
            Err(error) => crate::reply_error(&id, &error),
        }
    });
    Ok(())
}
fn validate(
    config: &Config,
    token: &str,
    kind: &str,
    current: impl Fn() -> Result<(), String>,
) -> Result<Config, String> {
    current()?;
    let target = match kind {
        "local" => {
            if config.local_server.is_empty() {
                config.server.clone()
            } else {
                config.local_server.clone()
            }
        }
        "remote" => config.remote_server.clone(),
        _ => return Err("Choose Local network or Tailscale.".into()),
    };
    let target = credential_address(&target)?;
    if credential_address(&config.server)?.starts_with("https://") && target.starts_with("http://")
    {
        return Err("A saved HTTPS session cannot switch to HTTP. Sign in separately to a loopback address.".into());
    }
    let trusted = trusted_id(config)?;
    current()?;
    if !same(&identity(&target)?, &trusted) {
        return Err("This is a different Jellyfin server. Your session was not sent and the active address was not changed.".into());
    }
    current()?;
    let user = get(&format!("{target}/Users/Me"), Some(token))?;
    current()?;
    if !same(&string_of(&user, "Id"), &config.user_id) || user["Policy"]["IsDisabled"] == true {
        return Err("The saved account could not be verified at this address. The active server was not changed.".into());
    }
    if let Some(id) = user["ServerId"].as_str() {
        if !same(id, &trusted) {
            return Err("The authenticated server identity did not match.".into());
        }
    }
    let mut config = config.clone();
    config.server = target;
    config.server_id = trusted;
    Ok(config)
}

pub fn settings(state: &State) -> Value {
    json!({"active":state.config.server,
        "local":if state.config.local_server.is_empty(){&state.config.server}else{&state.config.local_server},
        "remote":state.config.remote_server})
}
pub(crate) fn address(raw: &str) -> Result<String, String> {
    if raw.len() > 2048 {
        return Err("The server address is too long.".into());
    }
    let parsed = ureq::get(raw.trim())
        .request_url()
        .map_err(|_| "Enter a complete HTTP or HTTPS Jellyfin address.")?;
    let url = parsed.as_url();
    if !matches!(url.scheme(), "http" | "https")
        || url.host_str().is_none()
        || !url.username().is_empty()
        || url.password().is_some()
        || url.query().is_some()
        || url.fragment().is_some()
    {
        return Err("Use an HTTP/HTTPS server address without credentials, query parameters, or a fragment.".into());
    }
    Ok(url.as_str().trim_end_matches('/').to_string())
}

pub(crate) fn require_credential_transport(raw: &str) -> Result<(), String> {
    let parsed = ureq::get(raw)
        .request_url()
        .map_err(|_| "Enter a valid Jellyfin server address.")?;
    let url = parsed.as_url();
    let loopback = url.host_str().is_some_and(|host| {
        // URL hosts enclose IPv6 in brackets. Require an IP literal rather
        // than trusting DNS to resolve a hostname to a loopback address.
        host.trim_start_matches('[')
            .trim_end_matches(']')
            .parse::<std::net::IpAddr>()
            .is_ok_and(|ip| ip.is_loopback())
    });
    if url.host_str().is_some() && (url.scheme() == "https" || (url.scheme() == "http" && loopback))
    {
        return Ok(());
    }
    Err("Use HTTPS for Jellyfin on another machine. HTTP is allowed only at a loopback IP such as 127.0.0.1 or [::1].".into())
}

pub(crate) fn credential_address(raw: &str) -> Result<String, String> {
    let address = address(raw)?;
    require_credential_transport(&address)?;
    Ok(address)
}

pub(crate) fn get(url: &str, token: Option<&str>) -> Result<Value, String> {
    get_json(url, token, false)?
        .ok_or_else(|| "Your saved session is not accepted at this address.".into())
}
fn get_json(url: &str, token: Option<&str>, allow_expired: bool) -> Result<Option<Value>, String> {
    // Do not forward authentication across HTTP redirects.
    if token.is_some() {
        require_credential_transport(url)?;
    }
    let agent = ureq::AgentBuilder::new()
        .redirects(0)
        .timeout(Duration::from_secs(5))
        .build();
    let mut req = agent.get(url).set("Accept", "application/json");
    if let Some(token) = token {
        req = req.set("Authorization", &format!("MediaBrowser Token=\"{token}\""));
    }
    let called = req.call();
    if allow_expired && matches!(&called, Err(ureq::Error::Status(401, _))) {
        return Ok(None);
    }
    let response=called.map_err(|error|match error {
        ureq::Error::Status(401,_)=>"Your saved session is not accepted at this address. The active server was not changed.".to_string(),
        ureq::Error::Status(300..=399,_)=>"This address redirects elsewhere. Enter Jellyfin's final server address instead.".to_string(),
        _=>"Cannot reach Jellyfin at that address. Check your network/Tailscale connection. The active server was not changed.".to_string(),
    })?;
    if (300..400).contains(&response.status()) {
        return Err(
            "This address redirects elsewhere. Enter Jellyfin's final server address instead."
                .into(),
        );
    }
    let mut text = String::new();
    response
        .into_reader()
        .take(256 * 1024 + 1)
        .read_to_string(&mut text)
        .map_err(|_| "Could not read the server response.")?;
    if text.len() > 256 * 1024 {
        return Err("The server response was too large.".into());
    }
    serde_json::from_str(&text)
        .map(Some)
        .map_err(|_| "That address did not return a valid Jellyfin response.".into())
}
pub(crate) fn identity(server: &str) -> Result<String, String> {
    let value = get(&format!("{server}/System/Info/Public"), None)?;
    let id = string_of(&value, "Id");
    if !crate::media::valid_id(&id) {
        return Err("That address did not return a valid Jellyfin server identity.".into());
    }
    Ok(id)
}
pub(crate) fn same(a: &str, b: &str) -> bool {
    a.replace('-', "").eq_ignore_ascii_case(&b.replace('-', ""))
}
fn trusted_id(config: &Config) -> Result<String, String> {
    if !config.server_id.is_empty() {
        Ok(config.server_id.clone())
    } else {
        identity(&address(&config.server)?)
    }
}
pub fn request(state: &mut State, params: &Value) -> Result<Value, String> {
    if !state.configured() && !matches!(params["action"].as_str(), Some("commit" | "cancel")) {
        return Err("Sign in before configuring server addresses.".into());
    }
    match string_of(params, "action").as_str() {
        "get" => Ok(settings(state)),
        "save" => {
            if state.temporary.is_some() {
                return Err(
                    "Edit the saved server from the server list to change its address.".into(),
                );
            }
            let local = credential_address(&string_of(params, "local"))?;
            let remote = credential_address(&string_of(params, "remote"))?;
            state.switching.invalidate();
            let mut config = state.config.clone();
            config.server_id = trusted_id(&config)?;
            config.local_server = local;
            config.remote_server = remote;
            // An unreachable alias can still be saved while away from home.
            // Its identity is always verified before switching or sending auth.
            config.save()?;
            state.config = config;
            Ok(settings(state))
        }
        "commit" => {
            let shared = state.switching.clone();
            let mut attempt = shared.0.lock().unwrap();
            if attempt.operation != string_of(params, "operation") || attempt.operation.is_empty() {
                return Err("Server switch cancelled.".into());
            }
            let config = attempt
                .prepared
                .take()
                .ok_or("This server switch is no longer ready.")?;
            config.save()?;
            stop(state);
            state.leave_temporary();
            state.config = config;
            if let Some(token) = attempt.prepared_token.take() {
                state.token = token;
            }
            attempt.committed = true;
            state
                .reporter
                .activate(&state.config, state.token.as_deref());
            Ok(status(state))
        }
        "cancel" => {
            let shared = state.switching.clone();
            let mut attempt = shared.0.lock().unwrap();
            if attempt.operation == string_of(params, "operation") && !attempt.operation.is_empty()
            {
                // If cancellation crosses the tiny commit/reply window, roll
                // back as well instead of leaving the UI on a different route.
                if attempt.committed {
                    let config = attempt
                        .original
                        .clone()
                        .ok_or("The previous route is unavailable.")?;
                    if let Some((session, _)) = &attempt.original_temporary {
                        session.saved_config.save()?;
                    } else {
                        config.save()?;
                    }
                    stop(state);
                    state.config = config;
                    state.token = attempt.original_token.clone();
                    if let Some((session, reporter)) = attempt.original_temporary.take() {
                        state.temporary = Some(session);
                        state.reporter = reporter;
                    }
                    state
                        .reporter
                        .activate(&state.config, state.token.as_deref());
                }
                attempt.generation += 1;
                attempt.operation.clear();
                attempt.original = None;
                attempt.prepared = None;
                attempt.original_temporary = None;
                attempt.committed = false;
            }
            Ok(status(state))
        }
        _ => Err("Unknown server action.".into()),
    }
}
#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn aliases_are_addresses_not_credentials() {
        assert_eq!(
            address("http://100.64.0.2:8096/").unwrap(),
            "http://100.64.0.2:8096"
        );
        assert_eq!(
            address("https://example.invalid/jellyfin/").unwrap(),
            "https://example.invalid/jellyfin"
        );
        for bad in [
            "file:///tmp/server",
            "http://user:password@example.invalid",
            "https://example.invalid/?api_key=secret",
            "https://example.invalid/#/web",
        ] {
            assert!(address(bad).is_err())
        }
    }

    #[test]
    fn credential_transport_requires_https_or_literal_loopback() {
        for safe in [
            "https://jellyfin.example.invalid/base",
            "https://192.0.2.1:8920",
            "http://127.0.0.1:8096",
            "http://127.0.0.2:8096",
            "http://[::1]:8096",
        ] {
            assert!(credential_address(safe).is_ok(), "{safe}");
        }
        for insecure in [
            "http://192.0.2.1:8096",
            "http://100.64.0.2:8096",
            "http://localhost:8096",
            "http://127.0.0.1.example.invalid:8096",
            "http://[fe80::1]:8096",
        ] {
            assert!(credential_address(insecure).is_err(), "{insecure}");
            let error = get(insecure, Some("synthetic-token")).unwrap_err();
            assert!(error.starts_with("Use HTTPS"), "{error}");
        }
    }

    #[test]
    fn saved_https_session_cannot_switch_to_loopback_http() {
        let config = Config {
            server: "https://jellyfin.example.invalid".into(),
            remote_server: "http://127.0.0.1:8096".into(),
            ..Config::default()
        };
        let error = validate(&config, "synthetic-token", "remote", || Ok(()))
            .err()
            .unwrap();
        assert!(error.contains("saved HTTPS session cannot switch"));
    }
}
