#![recursion_limit = "256"]
//! Finarchy backend.
//!
//! One JSON object per line on stdin, one JSON object per line on stdout.
//! Requests carry an `id`; replies carry the same `id`. Notifications
//! (no `id`) report state the UI did not ask for.
//!
//!   {"jsonrpc":"2.0","id":"1","method":"status","params":{}}
//!   {"jsonrpc":"2.0","id":"1","result":{...}}
//!   {"jsonrpc":"2.0","method":"playback.changed","params":{"playing":false}}
//!
//! Deliberately small: no async runtime, no database, no image cache.

mod account;
mod actions;
mod art_cache;
mod branding;
mod cinema;
mod client_settings;
mod connections;
mod dashboard;
mod details;
mod discovery;
mod download;
mod libraries;
mod local_store;
mod media;
mod next_up;
mod offline;
mod playback;
mod playback_choices;
mod plugins;
mod policy;
mod preferences;
mod profile;
mod recommendations;
mod relay;
mod servers;
mod spotlight;
mod streaming;
mod subtitle_choice;
mod syncplay;
mod tasks;
mod timeline;
mod tonight;
mod users;
mod viewing;
use details::{details, fetch_item, subtitle, user_data};

use std::io::{self, BufRead, Write};
use std::path::PathBuf;
use std::process::{Command, Stdio};
use std::sync::{Arc, Mutex, OnceLock};
use std::time::Duration;

use serde_json::{json, Value};

const CLIENT: &str = "Finarchy";
const DEVICE: &str = "Omarchy";
const DEVICE_ID: &str = "omarchy-finarchy";
const VERSION: &str = env!("CARGO_PKG_VERSION");
const KEYRING_SERVICE: &str = "finarchy";
const KEYRING_ACCOUNT: &str = "access_token";

// ---------------------------------------------------------------- output

fn stdout_handle() -> &'static Arc<Mutex<io::Stdout>> {
    static OUT: OnceLock<Arc<Mutex<io::Stdout>>> = OnceLock::new();
    OUT.get_or_init(|| Arc::new(Mutex::new(io::stdout())))
}

fn send(value: Value) {
    let out = stdout_handle();
    if let Ok(mut handle) = out.lock() {
        let _ = writeln!(handle, "{value}");
        let _ = handle.flush();
    }
}

fn reply(id: &Value, result: Value) {
    send(json!({"jsonrpc": "2.0", "id": id, "result": result}));
}

fn reply_error(id: &Value, message: &str) {
    send(json!({"jsonrpc": "2.0", "id": id, "error": {"code": -32000, "message": message}}));
}

fn notify(method: &str, params: Value) {
    send(json!({"jsonrpc": "2.0", "method": method, "params": params}));
}

// ---------------------------------------------------------------- paths

fn config_dir() -> PathBuf {
    let base = std::env::var_os("XDG_CONFIG_HOME")
        .map(PathBuf::from)
        .filter(|p| p.is_absolute())
        .or_else(|| std::env::var_os("HOME").map(|h| PathBuf::from(h).join(".config")))
        .unwrap_or_else(|| PathBuf::from("."));
    base.join("finarchy")
}

fn data_dir() -> PathBuf {
    let base = std::env::var_os("XDG_DATA_HOME")
        .map(PathBuf::from)
        .filter(|p| p.is_absolute())
        .or_else(|| std::env::var_os("HOME").map(|h| PathBuf::from(h).join(".local/share")))
        .unwrap_or_else(|| PathBuf::from("."));
    base.join("finarchy")
}

fn config_path() -> PathBuf {
    config_dir().join("config.json")
}

fn token_path(scope: &str) -> PathBuf {
    data_dir().join(if scope.is_empty() {
        "token".into()
    } else {
        format!("token-{}", local_store::digest(scope))
    })
}
fn token_account(scope: &str) -> String {
    if scope.is_empty() {
        KEYRING_ACCOUNT.into()
    } else {
        format!("{KEYRING_ACCOUNT}:{}", local_store::digest(scope))
    }
}

// ---------------------------------------------------------------- config

#[derive(Default, Clone)]
struct Config {
    server: String,
    user_id: String,
    user_name: String,
    local_server: String,
    remote_server: String,
    server_id: String,
    device_id: String,
    // Loaded from the matching saved connection, never from config.json.
    allow_http: bool,
}

impl Config {
    fn load() -> Config {
        let Ok(text) = std::fs::read_to_string(config_path()) else {
            return Config::default();
        };
        let Ok(value) = serde_json::from_str::<Value>(&text) else {
            return Config::default();
        };
        Config {
            server: string_of(&value, "server"),
            user_id: string_of(&value, "userId"),
            user_name: string_of(&value, "userName"),
            local_server: string_of(&value, "localServer"),
            remote_server: string_of(&value, "remoteServer"),
            server_id: string_of(&value, "serverId"),
            device_id: string_of(&value, "deviceId"),
            allow_http: false,
        }
    }

    fn save(&self) -> Result<(), String> {
        let dir = config_dir();
        std::fs::create_dir_all(&dir).map_err(|e| format!("cannot create {dir:?}: {e}"))?;
        let body = json!({
            "server": self.server,
            "userId": self.user_id,
            "userName": self.user_name,
            "localServer": self.local_server,
            "remoteServer": self.remote_server,
            "serverId": self.server_id,
            "deviceId": self.device_id,
        });
        // Existing config format stays backward-compatible; new files are private.
        let path = config_path();
        if std::fs::symlink_metadata(&path).is_ok_and(|m| !m.is_file()) {
            return Err("Refusing an unsafe config destination.".into());
        }
        let temp = dir.join(format!(".config-{}.tmp", std::process::id()));
        let mut options = std::fs::OpenOptions::new();
        options.write(true).create_new(true);
        #[cfg(unix)]
        {
            use std::os::unix::fs::OpenOptionsExt;
            options.mode(0o600);
        }
        let result = (|| {
            let mut file = options
                .open(&temp)
                .map_err(|_| "Cannot create private configuration.")?;
            file.write_all(format!("{body}\n").as_bytes())
                .and_then(|_| file.sync_all())
                .map_err(|_| "Cannot save configuration.")?;
            std::fs::rename(&temp, &path).map_err(|_| "Cannot publish configuration.")?;
            Ok(())
        })();
        if result.is_err() {
            let _ = std::fs::remove_file(temp);
        }
        result
    }

    fn allowed_http_address(&self) -> Option<&str> {
        self.allow_http.then_some(self.server.as_str())
    }
}

fn string_of(value: &Value, key: &str) -> String {
    value
        .get(key)
        .and_then(Value::as_str)
        .unwrap_or("")
        .to_string()
}

// ---------------------------------------------------------------- token

/// The token lives in the Secret Service when possible. A 0600 file is the
/// fallback for machines with no keyring, and is never written when the
/// keyring answered.
fn valid_token(token: &str) -> bool {
    !token.is_empty()
        && token.len() <= 4096
        && token
            .chars()
            .all(|c| c.is_ascii_alphanumeric() || c == '-' || c == '_')
}
fn load_token(scope: &str) -> Option<String> {
    // A fallback file only exists after keyring storage failed. It must win
    // over an older keyring entry; successful keyring saves remove the file.
    let path = token_path(scope);
    match std::fs::symlink_metadata(&path) {
        Ok(metadata) => {
            if !metadata.is_file() || metadata.len() > 4096 {
                return None;
            }
            return std::fs::read_to_string(path)
                .ok()
                .map(|t| t.trim().to_string())
                .filter(|t| valid_token(t));
        }
        Err(error) if error.kind() == std::io::ErrorKind::NotFound => {}
        Err(_) => return None,
    }
    if let Ok(output) = Command::new("secret-tool")
        .args([
            "lookup",
            "service",
            KEYRING_SERVICE,
            "account",
            &token_account(scope),
        ])
        .output()
    {
        if output.status.success() {
            let token = String::from_utf8_lossy(&output.stdout).trim().to_string();
            if valid_token(&token) {
                return Some(token);
            }
        }
    }
    None
}

fn save_token(scope: &str, token: &str) -> Result<(), String> {
    let mut child = Command::new("secret-tool")
        .args([
            "store",
            "--label",
            "Finarchy session",
            "service",
            KEYRING_SERVICE,
            "account",
            &token_account(scope),
        ])
        .stdin(Stdio::piped())
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .spawn()
        .ok()
        .filter(|_| true);

    let stored = match child.as_mut() {
        Some(child) => {
            if let Some(stdin) = child.stdin.as_mut() {
                let _ = stdin.write_all(token.as_bytes());
            }
            child.wait().map(|s| s.success()).unwrap_or(false)
        }
        None => false,
    };

    if stored {
        let _ = std::fs::remove_file(token_path(scope));
        return Ok(());
    }

    let dir = data_dir();
    std::fs::create_dir_all(&dir).map_err(|e| format!("cannot create {dir:?}: {e}"))?;
    let path = token_path(scope);
    if std::fs::symlink_metadata(&path).is_ok_and(|m| !m.is_file()) {
        return Err("Refusing an unsafe credential destination.".into());
    }
    let temporary = dir.join(format!(".credential-{}.tmp", std::process::id()));
    let mut options = std::fs::OpenOptions::new();
    options.write(true).create_new(true);
    #[cfg(unix)]
    {
        use std::os::unix::fs::OpenOptionsExt;
        options.mode(0o600);
    }
    let result = (|| {
        let mut file = options
            .open(&temporary)
            .map_err(|_| "Cannot create private credentials.")?;
        file.write_all(token.as_bytes())
            .and_then(|_| file.sync_all())
            .map_err(|_| "Cannot save credentials.")?;
        std::fs::rename(&temporary, &path).map_err(|_| "Cannot publish credentials.")?;
        Ok(())
    })();
    if result.is_err() {
        let _ = std::fs::remove_file(temporary);
    }
    result
}

fn clear_token(scope: &str) {
    let _ = Command::new("secret-tool")
        .args([
            "clear",
            "service",
            KEYRING_SERVICE,
            "account",
            &token_account(scope),
        ])
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .status();
    let _ = std::fs::remove_file(token_path(scope));
}

// ---------------------------------------------------------------- http

fn http_error(error: ureq::Error) -> String {
    match error {
        ureq::Error::Status(401, _) | ureq::Error::Status(403, _) => {
            "Wrong user name or password.".to_string()
        }
        ureq::Error::Status(400, _) => {
            "The server rejected the request (400). Check the address points at Jellyfin itself."
                .to_string()
        }
        ureq::Error::Status(code, _) => format!("The server answered {code}."),
        ureq::Error::Transport(transport) => format!("Cannot reach the server: {transport}"),
    }
}

fn http_get(url: &str, token: &str) -> Result<Value, String> {
    // Jellyfin 12 dropped `X-Emby-Token` and query-string tokens for API
    // endpoints; only the Authorization header is accepted there.
    let authorization = format!("MediaBrowser Token=\"{token}\"");
    static HTTP: std::sync::OnceLock<ureq::Agent> = std::sync::OnceLock::new();
    let response = HTTP
        .get_or_init(|| ureq::AgentBuilder::new().redirects(0).build())
        .get(url)
        .set("Authorization", &authorization)
        .set("Accept", "application/json")
        .timeout(Duration::from_secs(20))
        .call()
        .map_err(|error| match error {
            ureq::Error::Status(401, _) => "Your session expired. Sign in again.".to_string(),
            ureq::Error::Status(403, _) => "This account cannot view that.".to_string(),
            other => http_error(other),
        })?;
    response
        .into_json::<Value>()
        .map_err(|e| format!("bad response: {e}"))
}

fn http_post(
    url: &str,
    body: &Value,
    device_id: &str,
    allowed_http_address: Option<&str>,
) -> Result<Value, String> {
    servers::require_credential_transport(url, allowed_http_address)?;
    // Jellyfin 12 no longer accepts the legacy `X-Emby-Authorization` header on
    // this endpoint; it answers 400 "Error processing request". `Authorization`
    // with the MediaBrowser scheme works on 10.9 and newer.
    let authorization = format!(
        "MediaBrowser Client=\"{CLIENT}\", Device=\"{DEVICE}\", DeviceId=\"{device_id}\", Version=\"{VERSION}\""
    );
    let response = ureq::AgentBuilder::new()
        .redirects(0)
        .build()
        .post(url)
        .set("Authorization", &authorization)
        .set("Accept", "application/json")
        .timeout(Duration::from_secs(20))
        .send_json(body.clone())
        .map_err(http_error)?;
    if !(200..300).contains(&response.status()) {
        return Err("Sign-in redirects are not followed. Use the final Jellyfin address.".into());
    }
    use std::io::Read;
    let mut bytes = Vec::new();
    response
        .into_reader()
        .take(256 * 1024 + 1)
        .read_to_end(&mut bytes)
        .map_err(|_| "Could not read sign-in response.")?;
    if bytes.len() > 256 * 1024 {
        return Err("Sign-in response exceeded its size limit.".into());
    }
    serde_json::from_slice(&bytes).map_err(|_| "Jellyfin returned invalid sign-in data.".into())
}

fn normalize_server(raw: &str) -> Result<String, String> {
    let trimmed = raw.trim().trim_end_matches('/');
    if trimmed.is_empty() {
        return Err("Enter your Jellyfin address.".into());
    }
    if !(trimmed.starts_with("http://") || trimmed.starts_with("https://")) {
        return Err("The address must start with http:// or https://".into());
    }
    Ok(trimmed.to_string())
}

// ---------------------------------------------------------------- state

#[derive(Clone)]
struct Playing {
    offline: bool,
    item_id: String,
    title: String,
    media_source_id: String,
    audio_tracks: Vec<Value>,
    subtitles: Vec<Value>,
    play_session_id: String,
    runtime_ticks: u64,
    series_id: Option<String>,
}

#[derive(Clone)]
struct State {
    config: Config,
    token: Option<String>,
    playing: Option<Playing>,
    reporter: Arc<playback::Reporter>,
    switching: servers::Switching,
    temporary: Option<TemporarySession>,
    temporary_reporters: Vec<TemporaryReporter>,
    active_downloads: Arc<std::sync::atomic::AtomicUsize>,
}

#[derive(Clone)]
struct TemporaryReporter {
    selected: String,
    device_id: String,
    reporter: Arc<playback::Reporter>,
}

#[derive(Clone)]
struct TemporarySession {
    selected: String,
    saved_config: Config,
    saved_reporter: Arc<playback::Reporter>,
}

impl State {
    fn configured(&self) -> bool {
        !self.config.server.is_empty() && !self.config.user_id.is_empty() && self.token.is_some()
    }

    fn saved_config(&self) -> &Config {
        self.temporary
            .as_ref()
            .map_or(&self.config, |session| &session.saved_config)
    }

    fn leave_temporary(&mut self) {
        if let Some(session) = self.temporary.take() {
            self.reporter = session.saved_reporter;
            self.config = session.saved_config;
            self.token = None;
        }
    }
}

fn mpv_available() -> bool {
    Command::new("mpv")
        .arg("--version")
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .status()
        .map(|s| s.success())
        .unwrap_or(false)
}

// ---------------------------------------------------------------- methods

fn status(state: &State) -> Value {
    let native = if state.configured() {
        client_settings::load(state)
    } else {
        Ok(client_settings::defaults())
    };
    let saved_connections = connections::list(state);
    let connection_error = if state.config.server.is_empty() {
        None
    } else {
        servers::credential_address(&state.config.server, state.config.allow_http).err()
    }
    .or_else(|| saved_connections.as_ref().err().cloned());
    json!({
        "clientSettings": native.as_ref().ok(),
        "clientSettingsError": native.as_ref().err(),
        "seerrScope": client_settings::seerr_scope(state),
        "configured": state.configured(),
        "server": state.config.server,
        "userName": state.config.user_name,
        "userId": state.config.user_id,
        "temporaryConnectionId": state.temporary.as_ref().map(|session| &session.selected),
        "playbackSync": state.reporter.status(&state.config),
        "servers": servers::settings(state),
        "connections": saved_connections.ok(),
        "connectionError": connection_error,
        "mpv": mpv_available(),
        "playing": state.playing.as_ref().map(|p| json!({
            "itemId": p.item_id,
            "title": p.title,
        })),
    })
}

fn login(state: &mut State, params: &Value) -> Result<Value, String> {
    state.switching.invalidate();
    let server = servers::address(&normalize_server(&string_of(params, "server"))?)?;
    let selected = string_of(params, "connectionId");
    let selected = if selected.is_empty() {
        state
            .temporary
            .as_ref()
            .map_or("", |session| session.selected.as_str())
    } else {
        &selected
    };
    let (mut entry, temporary) = connections::prepare_login(state, &server, selected)?;
    let allowed_http_address = (!temporary)
        .then(|| entry.config.allowed_http_address())
        .flatten();
    servers::require_credential_transport(&server, allowed_http_address)?;
    let allow_http = allowed_http_address.is_some();
    let revision = connections::revision(state)?;
    let temporary_reporter = state
        .temporary_reporters
        .iter()
        .find(|item| temporary && item.selected == entry.id)
        .cloned();
    let device_id = if let Some(item) = &temporary_reporter {
        item.device_id.clone()
    } else if temporary {
        if state.temporary_reporters.len() >= 5 {
            return Err("Restart Finarchy before opening another temporary connection.".into());
        }
        connections::temporary_device_id()?
    } else {
        entry.login_device_id()?
    };
    let observed_server_id = servers::identity(&server)?;
    if !entry.config.server_id.is_empty()
        && !servers::same(&observed_server_id, &entry.config.server_id)
    {
        return Err(if temporary {
            "That address belongs to a different Jellyfin server than the selected entry. Check the address or choose a different server."
        } else {
            "A different Jellyfin server answers at this saved address. Remove and add it explicitly before signing in."
        }.into());
    }
    let user = string_of(params, "user");
    let password = string_of(params, "password");
    if user.trim().is_empty() {
        return Err("Enter your Jellyfin user name.".into());
    }

    let url = format!("{server}/Users/AuthenticateByName");
    let body = json!({"Username": user, "Pw": password});
    let response = http_post(&url, &body, &device_id, allowed_http_address)?;

    let token = string_of(&response, "AccessToken");
    if !valid_token(&token) {
        return Err("The server did not return a valid session token.".into());
    }
    let user_id = response
        .get("User")
        .and_then(|u| u.get("Id"))
        .and_then(Value::as_str)
        .unwrap_or("")
        .to_string();
    let user_name = response
        .get("User")
        .and_then(|u| u.get("Name"))
        .and_then(Value::as_str)
        .unwrap_or(&user)
        .to_string();

    if !media::valid_id(&user_id) {
        return Err("The server did not return a valid account identity.".into());
    }
    let claimed_server_id = string_of(&response["User"], "ServerId");
    if !claimed_server_id.is_empty() && !servers::same(&claimed_server_id, &observed_server_id) {
        return Err(
            "The authenticated server identity did not match. No saved connection was replaced."
                .into(),
        );
    }
    let next = Config {
        server,
        user_id,
        user_name,
        server_id: observed_server_id,
        device_id,
        allow_http,
        ..Config::default()
    };
    entry.config = next.clone();
    let _lock = connections::write_lock()?;
    if connections::revision(state)? != revision {
        return Err("The saved server list changed during sign-in. Nothing was replaced; refresh and try again.".into());
    }
    if temporary {
        stop(state);
        state.leave_temporary();
        // Readers and switch cancellation can retain a reporter. Reuse one
        // writer per temporary journal namespace even after leaving the route.
        let reporter = if let Some(item) = temporary_reporter {
            item.reporter.activate(&next, Some(&token));
            item.reporter
        } else {
            let reporter = Arc::new(playback::Reporter::temporary(
                &next,
                Some(&token),
                &entry.id,
            ));
            state.temporary_reporters.push(TemporaryReporter {
                selected: entry.id.clone(),
                device_id: next.device_id.clone(),
                reporter: reporter.clone(),
            });
            reporter
        };
        state.temporary = Some(TemporarySession {
            selected: entry.id,
            saved_config: state.config.clone(),
            saved_reporter: std::mem::replace(&mut state.reporter, reporter),
        });
        state.config = next;
        state.token = Some(token);
        return Ok(status(state));
    }
    let previous_token = load_token(entry.scope());
    let saved = (|| {
        save_token(entry.scope(), &token)?;
        entry.config.save()?;
        connections::remember_login(state, &entry)
    })();
    if let Err(error) = saved {
        let credential_restore = if let Some(previous) = previous_token {
            save_token(entry.scope(), &previous)
        } else {
            clear_token(entry.scope());
            Ok(())
        };
        let config_restore = state.saved_config().save();
        if credential_restore.is_err() || config_restore.is_err() {
            clear_token(entry.scope());
            state.token = None;
            return Err("Sign-in storage failed and the previous session could not be safely restored. Check local storage before signing in again.".into());
        }
        return Err(error);
    }
    stop(state);
    state.leave_temporary();
    state.config = entry.config;
    state.token = Some(token);
    state
        .reporter
        .activate(&state.config, state.token.as_deref());
    Ok(status(state))
}

fn logout(state: &mut State) -> Value {
    state.switching.invalidate();
    stop(state);
    state.reporter.sign_out(&state.config);
    if state.temporary.is_some() {
        state.leave_temporary();
        return status(state);
    }
    if let Err(error) = connections::sign_out(state) {
        // Do not retain a usable current credential after a requested sign out.
        if let Ok(scope) = connections::active_scope(&state.config) {
            clear_token(&scope);
        }
        state.token = None;
        return json!({"configured":false,"server":state.config.server,"connectionError":format!("Signed out of this window, but the saved login could not be fully cleared: {error}")});
    }
    state.token = None;
    status(state)
}

fn resume_items(state: &State, start: u64, limit: u64) -> Result<Vec<Value>, String> {
    let token = state.token.as_deref().unwrap_or_default();
    let fields = "ProductionYear,RunTimeTicks,SeriesName,ParentIndexNumber,IndexNumber,PrimaryImageAspectRatio,SeriesPrimaryImage";
    let url = format!(
        "{}/Users/{}/Items/Resume?Limit={}&StartIndex={start}&MediaTypes=Video&Fields={}&ImageTypeLimit=1&EnableImageTypes=Primary,Thumb,Backdrop",
        state.config.server, state.config.user_id, limit, fields
    );
    let response = http_get(&url, token)?;
    let mut rows: Vec<_> = response["Items"]
        .as_array()
        .into_iter()
        .flatten()
        .take(limit as usize)
        .collect();
    // Stable within a server page: keep raw offsets and preserve undated ties.
    rows.sort_by_cached_key(|item| {
        let data = &item["UserData"];
        let pos = data["PlaybackPositionTicks"].as_u64().unwrap_or_default();
        let unfinished = pos > 0
            && item["RunTimeTicks"]
                .as_u64()
                .is_none_or(|end| end == 0 || pos < end);
        std::cmp::Reverse((
            unfinished,
            recommendations::timestamp(&data["LastPlayedDate"]),
        ))
    });
    Ok(rows
        .into_iter()
        .map(|item| present_item(state, item))
        .collect())
}

fn continue_watching(state: &State, params: &Value) -> Result<Value, String> {
    if !state.configured() {
        return Err("Not signed in.".into());
    }
    let limit = params
        .get("limit")
        .and_then(Value::as_u64)
        .unwrap_or(12)
        .clamp(1, 40);
    Ok(json!({ "items": resume_items(state, 0, limit)? }))
}

fn is_live_tv(item: &Value) -> bool {
    string_of(item, "CollectionType").eq_ignore_ascii_case("livetv")
        || [
            "livetv",
            "tvchannel",
            "tvprogram",
            "livetvchannel",
            "livetvprogram",
        ]
        .contains(&string_of(item, "Type").to_ascii_lowercase().as_str())
}

/// The home screen: keep every accessible library, but exclude Live TV from
/// Recently Added for all accounts (without modifying any profile settings).
fn home(state: &State, params: &Value) -> Result<Value, String> {
    if !state.configured() {
        return Err("Not signed in.".into());
    }
    let token = state.token.as_deref().unwrap_or_default();
    let limit = params
        .get("limit")
        .and_then(Value::as_u64)
        .unwrap_or(12)
        .clamp(1, 30);

    let views_url = format!(
        "{}/Users/{}/Views",
        state.config.server, state.config.user_id
    );
    let settings = client_settings::load(state).unwrap_or_default();
    let workers = settings["libraryWorkers"].as_u64().unwrap_or(3).clamp(1, 4) as usize;
    let (resume, next, views) = std::thread::scope(|s| {
        let resume = (workers >= 2).then(|| s.spawn(|| resume_items(state, 0, 12)));
        let next = (workers >= 3).then(|| s.spawn(|| next_up::home_items(state, 0, limit.min(12))));
        let views = if params["priorityOnly"] == true {
            Ok(Value::Null)
        } else {
            http_get(&views_url, token)
        };
        let resume = resume.map_or_else(|| resume_items(state, 0, 12), |t| t.join().unwrap());
        let next = next.map_or_else(
            || next_up::home_items(state, 0, limit.min(12)),
            |t| t.join().unwrap(),
        );
        (resume, next, views)
    });
    let views = views?;
    let continue_items = resume?;
    let (next_up_items, next_up_count, next_up_error) = match next {
        Ok((items, count)) => (items, count, ""),
        Err(_) => (
            Vec::new(),
            0,
            "Could not load Next Up. Refresh Home to try again.",
        ),
    };
    if params["priorityOnly"] == true {
        return Ok(
            json!({"continue":continue_items,"nextUp":next_up_items,"nextUpCount":next_up_count,"nextUpError":next_up_error}),
        );
    }
    if let Some(generation) = params["generation"].as_u64() {
        notify(
            "home.priority",
            json!({"generation":generation,"continue":continue_items,"nextUp":next_up_items,"nextUpCount":next_up_count,"nextUpError":next_up_error}),
        );
    }
    let libraries = views
        .get("Items")
        .and_then(Value::as_array)
        .cloned()
        .unwrap_or_default();

    let fields = "ProductionYear,RunTimeTicks,SeriesName,ParentIndexNumber,IndexNumber,PrimaryImageAspectRatio,SeriesPrimaryImage";
    let load = |view: &Value| -> Result<Value, String> {
        let id = string_of(view, "Id");
        let name = string_of(view, "Name");
        let recently_added = !is_live_tv(view);
        let latest = if recently_added && settings["showRecent"] != false {
            let url = format!(
                "{}/Users/{}/Items/Latest?ParentId={}&Limit={}&Fields={}&GroupItems=true&ExcludeItemTypes=TvChannel,TvProgram",
                state.config.server, state.config.user_id, id, limit, fields
            );
            http_get(&url, token)?
        } else {
            json!([])
        };
        let items: Vec<Value> = latest
            .as_array()
            .map(|list| {
                list.iter()
                    .filter(|item| !is_live_tv(item))
                    .map(|item| present_item(state, item))
                    .collect()
            })
            .unwrap_or_default();
        Ok(json!({
            "id": id,
            "name": name,
            "image": present_item(state, view)["image"],
            "images": media::image_urls(state, view, true),
            "items": items,
            "recentlyAdded": recently_added,
        }))
    };
    let queue = std::sync::Mutex::new(
        libraries
            .iter()
            .filter(|v| {
                let id = string_of(v, "Id");
                media::valid_id(&id) || (is_live_tv(v) && !id.is_empty())
            })
            .enumerate(),
    );
    let mut rows = std::thread::scope(|s| {
        let handles: Vec<_> = (0..workers.min(libraries.len()))
            .map(|_| {
                s.spawn(|| {
                    let mut rows = Vec::new();
                    loop {
                        let Some((i, view)) = queue.lock().unwrap().next() else {
                            break;
                        };
                        rows.push((i, load(view)));
                    }
                    rows
                })
            })
            .collect();
        handles
            .into_iter()
            .flat_map(|h| h.join().unwrap())
            .collect::<Vec<_>>()
    });
    rows.sort_unstable_by_key(|r| r.0);
    let sections = rows
        .into_iter()
        .map(|r| r.1)
        .collect::<Result<Vec<_>, _>>()?;
    Ok(json!({
        "continue": continue_items,
        "nextUp": next_up_items,
        "nextUpCount": next_up_count,
        "nextUpError": next_up_error,
        "libraries": sections,
    }))
}

/// Latest groups episodes but has no offset. Continue from the beginning of
/// the same library's date-sorted title list; the UI merges overlapping IDs.
fn home_page(state: &State, params: &Value) -> Result<Value, String> {
    if !state.configured() {
        return Err("Not signed in.".into());
    }
    let start = params["start"]
        .as_u64()
        .filter(|n| *n <= i32::MAX as u64)
        .ok_or("Invalid Home row offset.")?;
    let limit = 48;
    let (items, count) = match params["row"].as_str() {
        Some("continue") => {
            let items = resume_items(state, start, limit)?;
            let count = items.len();
            (items, count)
        }
        Some("nextUp") => next_up::home_items(state, start, limit)?,
        Some("recent" | "favorites" | "unwatched") => {
            let filter = match params["row"].as_str() {
                Some("recent") => {
                    let parent = string_of(params, "parentId");
                    if !media::valid_id(&parent) {
                        return Err("Invalid library ID.".into());
                    }
                    format!("ParentId={parent}&IncludeItemTypes=Movie,Series,Video,MusicVideo&SortBy=DateCreated,SortName&SortOrder=Descending")
                }
                Some("favorites") => "IncludeItemTypes=Movie,Series&Filters=IsFavorite&SortBy=SortName&SortOrder=Ascending".into(),
                _ => "IncludeItemTypes=Movie&IsPlayed=false&SortBy=DateCreated&SortOrder=Descending".into(),
            };
            let data = servers::get(&format!(
                "{}/Users/{}/Items?{filter}&Recursive=true&StartIndex={start}&Limit={limit}&EnableTotalRecordCount=false&EnableUserData=true&Fields=ProductionYear,RunTimeTicks,PrimaryImageAspectRatio",
                state.config.server, state.config.user_id), state)?;
            let rows = data["Items"]
                .as_array()
                .ok_or("Invalid Home row response.")?;
            if rows.len() > limit as usize {
                return Err("Home row exceeded its page size.".into());
            }
            let items = rows
                .iter()
                .filter(|item| {
                    media::valid_id(&string_of(item, "Id"))
                        && match params["row"].as_str() {
                            Some("favorites") => {
                                matches!(item["Type"].as_str(), Some("Movie" | "Series"))
                                    && item["UserData"]["IsFavorite"] == true
                            }
                            Some("unwatched") => {
                                item["Type"] == "Movie" && item["UserData"]["Played"] == false
                            }
                            _ => {
                                matches!(
                                    item["Type"].as_str(),
                                    Some("Movie" | "Series" | "Video" | "MusicVideo")
                                ) && !is_live_tv(item)
                            }
                        }
                })
                .map(|item| present_item(state, item))
                .collect();
            (items, rows.len())
        }
        _ => return Err("Unknown Home row.".into()),
    };
    if count > limit as usize {
        return Err("Home row exceeded its page size.".into());
    }
    Ok(json!({"items":items, "nextStart":start + count as u64, "hasMore":count == limit as usize}))
}

fn library(state: &State, params: &Value) -> Result<Value, String> {
    discovery::library(state, params)
}

fn present_item(state: &State, item: &Value) -> Value {
    let id = string_of(item, "Id");
    let name = string_of(item, "Name");
    let series = string_of(item, "SeriesName");
    let season = item.get("ParentIndexNumber").and_then(Value::as_i64);
    let episode = item.get("IndexNumber").and_then(Value::as_i64);
    // Season details must not rely on SeriesName/title parsing for numbering.
    // Missing/invalid metadata stays unknown rather than inventing S00E00.
    let episode_code = if item["Type"] == "Episode" {
        item["ParentIndexNumber"]
            .as_u64()
            .zip(item["IndexNumber"].as_u64())
            .map(|(season, episode)| format!("S{season:02}E{episode:02}"))
    } else {
        None
    };

    let title = if series.is_empty() {
        name.clone()
    } else if string_of(item, "Type") != "Episode" {
        format!("{series} · {name}")
    } else {
        format!(
            "{series} · S{:02}E{:02}",
            season.unwrap_or(0),
            episode.unwrap_or(0)
        )
    };
    let subtitle = if series.is_empty() {
        String::new()
    } else {
        name.clone()
    };

    let runtime = item
        .get("RunTimeTicks")
        .and_then(Value::as_u64)
        .unwrap_or(0);
    let position = item
        .get("UserData")
        .and_then(|u| u.get("PlaybackPositionTicks"))
        .and_then(Value::as_u64)
        .unwrap_or(0);
    let progress = if item["Type"] == "Season" {
        item["UserData"]["PlayedPercentage"]
            .as_f64()
            .unwrap_or_default()
            .clamp(0., 100.)
            .round() as u64
    } else if runtime > 0 {
        ((position as f64 / runtime as f64) * 100.0).round() as u64
    } else {
        0
    };

    let images = media::image_urls(state, item, false);
    json!({
        "id": id,
        "type": item["Type"],
        "container": item["Container"],
        "name": name,
        "seriesId": item["SeriesId"],
        "seriesName": item["SeriesName"],
        "episodeCode": episode_code,
        "aspectRatio": item["PrimaryImageAspectRatio"],
        "images": images,
        "landscapeImages": media::image_urls(state, item, true),
        "isFolder": item.get("IsFolder").and_then(Value::as_bool).unwrap_or(false),
        "title": title,
        "subtitle": subtitle,
        "year": item.get("ProductionYear").and_then(Value::as_i64),
        "played": item["UserData"]["Played"].as_bool().unwrap_or(false),
        "favorite": item["UserData"]["IsFavorite"].as_bool().unwrap_or(false),
        "progress": progress,
        "positionTicks": position,
        "minutesLeft": runtime.saturating_sub(position).div_ceil(600_000_000),
        "image": images.first().cloned().unwrap_or_default(),
    })
}

fn play(state: &mut State, params: &Value) -> Result<Value, String> {
    let user = account::current_user(state)?;
    if !servers::same(&string_of(&user, "Id"), &state.config.user_id)
        || user["Policy"]["EnableMediaPlayback"] != true
    {
        return Err("This signed-in account cannot play media.".into());
    }
    let requested_id = string_of(params, "itemId");
    if !media::valid_id(&requested_id) {
        return Err("Invalid item to play.".into());
    }
    let requested = fetch_item(state, &requested_id)?;
    if !servers::same(&string_of(&requested, "Id"), &requested_id) {
        return Err("The requested item identity did not match.".into());
    }
    let is_season = requested["Type"] == "Season";
    let is_series = requested["Type"] == "Series";
    // Series poster Play is one action: resume/next unwatched, otherwise episode 1.
    let mut restart_series = false;
    let (item_id, item) = if is_season {
        let first_id = next_up::season_first(state, &requested)?;
        let first = fetch_item(state, &first_id)?;
        if !next_up::season_episode(&first, &requested_id, &string_of(&requested, "SeriesId")) {
            return Err("The first episode no longer belongs to this season.".into());
        }
        (first_id, first)
    } else if is_series {
        let episode_id = match next_up::series_continue(state, &requested_id)? {
            Some(id) => id,
            None => {
                restart_series = true;
                next_up::series_first(state, &requested_id)?
            }
        };
        let episode = fetch_item(state, &episode_id)?;
        if !next_up::series_episode(&episode, &requested_id) || episode["MediaType"] != "Video" {
            return Err(
                "The selected episode is no longer an accessible video in this TV show.".into(),
            );
        }
        // A partially watched rewatch can retain Jellyfin's Played flag. Resume
        // its positive position, but never silently restart a completed episode.
        if !restart_series
            && episode["UserData"]["Played"] == true
            && episode["UserData"]["PlaybackPositionTicks"]
                .as_u64()
                .unwrap_or(0)
                == 0
        {
            return Err(
                "The continuation episode changed or was completed. Refresh and try again.".into(),
            );
        }
        (episode_id, episode)
    } else {
        (requested_id, requested)
    };
    if !servers::same(&string_of(&item, "Id"), &item_id)
        || item["MediaType"] != "Video"
        || item["IsFolder"] == true
    {
        return Err("This item is not an accessible playable video.".into());
    }
    if let Some(expected) = params.get("expectedSeriesId") {
        let expected = expected
            .as_str()
            .filter(|id| media::valid_id(id))
            .ok_or("Invalid TV-show identity.")?;
        if !next_up::series_episode(&item, expected) {
            return Err("The selected episode no longer belongs to this TV show.".into());
        }
    }
    let source = cinema::source(&item, params)?;
    let media_source_id = string_of(source, "Id");
    let streams = source
        .get("MediaStreams")
        .or_else(|| item.get("MediaStreams"))
        .and_then(Value::as_array)
        .cloned()
        .unwrap_or_default();
    let subtitles = media::subtitle_tracks(&streams);
    let selected_subtitle = match params.get("subtitleIndex") {
        Some(value) => {
            let index = value.as_i64().ok_or("Invalid subtitle selection.")?;
            if index != -1
                && !subtitles
                    .iter()
                    .any(|track| track["index"].as_i64() == Some(index))
            {
                return Err("This subtitle track is no longer available. Refresh the item.".into());
            }
            index
        }
        None => media::default_subtitle(state, &item_id, source, &subtitles),
    };
    let title = if is_season || is_series || params["together"] == true {
        string_of(&present_item(state, &item), "title")
    } else {
        string_of(params, "title")
    };
    // Fetch user data at play time: another device may have advanced beyond
    // the cached poster/details position. Only explicit Play from start resets it.
    let runtime = source["RunTimeTicks"]
        .as_u64()
        .filter(|n| *n > 0)
        .or_else(|| item["RunTimeTicks"].as_u64())
        .unwrap_or(0)
        .min(i64::MAX as u64);
    let mut position = if is_season || restart_series || (!is_series && params["fromStart"] == true)
    {
        0
    } else {
        item["UserData"]["PlaybackPositionTicks"]
            .as_u64()
            .unwrap_or(0)
    };
    if runtime > 0 && position >= runtime {
        if is_series {
            return Err("The continuation episode is already at its end. Refresh or choose an episode explicitly.".into());
        }
        position = 0;
    }
    let start_paused = params
        .get("startPaused")
        .map(|v| v.as_bool().ok_or("Invalid paused playback state."))
        .transpose()?
        .unwrap_or(false);
    let start_volume = params
        .get("startVolume")
        .map(|v| {
            v.as_u64()
                .filter(|n| *n <= 100)
                .ok_or("Invalid starting volume.")
        })
        .transpose()?;
    // Episode changes inherit the previous level only if the destination has
    // no preference. A same-title quality change keeps the live slider level.
    let start_volume = if params["inheritVolume"] == true {
        client_settings::volume(state, &item_id).or(start_volume)
    } else {
        start_volume.or_else(|| client_settings::volume(state, &item_id))
    };
    if params["quality"]
        .as_str()
        .is_some_and(|q| !matches!(q, "direct" | "auto"))
        && runtime == 0
    {
        return Err(
            "Transcoding requires a finite video duration for safe resume and seeking.".into(),
        );
    }
    let token = state.token.as_deref().unwrap_or_default().to_string();
    let stream = streaming::prepare(state, &item_id, source, &streams, params, &user, runtime)?;
    let route = relay::prepare(state, stream.url)?;

    stop(state);

    let play_session_id = stream.session_id.clone();
    state.reporter.prepare(
        &state.config,
        &token,
        &play_session_id,
        &item_id,
        &media_source_id,
        runtime,
        stream.transcoded,
    )?;
    // A transcode is negotiated only by an explicit quality choice.
    let url = relay::activate(route);
    let timeline = timeline::build(state, &item, source, &item_id, runtime / 10000);
    state.playing = Some(Playing {
        offline: false,
        item_id: item_id.clone(),
        title: title.clone(),
        media_source_id,
        audio_tracks: media::audio_tracks(&streams),
        subtitles: subtitles.clone(),
        play_session_id: play_session_id.clone(),
        runtime_ticks: runtime,
        series_id: (item["Type"] == "Episode")
            .then(|| string_of(&item, "SeriesId"))
            .filter(|id| media::valid_id(id)),
    });
    Ok(json!({
        "playing": true, "itemId": item_id, "title": title,
        "timeline":timeline,
        "url": url, "positionMs": position / 10_000, "playSessionId": play_session_id, "reportProgress": state.reporter.enabled(),
        "subtitles": subtitles,
        "type":item["Type"],"seriesId":item["SeriesId"],
        "playerChoices": playback_choices::settings(state),
        "editionId":params["editionId"],
        "diagnostics":stream.diagnostics,"autoQuality":params["quality"]=="auto",
        "audioTracks": media::audio_tracks(&streams),
        "defaultAudioIndex": stream.audio_index,"selectedAudioIndex":stream.audio_index,
        "quality":stream.quality,"playMethod":if stream.transcoded{"Transcode"}else{"DirectPlay"},
        "durationMs":runtime/10000,"timelineOriginMs":0,"startPaused":start_paused,"startVolume":start_volume,
        "selectedSubtitle": selected_subtitle
    }))
}

fn playback_segments(state: &State, params: &Value) -> Result<Value, String> {
    let active = state
        .playing
        .as_ref()
        .filter(|active| params["playSessionId"].as_str() == Some(&active.play_session_id))
        .ok_or("Playback session has changed.")?;
    let segments = servers::get(
        &format!("{}/MediaSegments/{}", state.config.server, active.item_id),
        state,
    )?;
    let markers: Vec<Value> = segments["Items"]
        .as_array()
        .into_iter()
        .flatten()
        .filter_map(|segment| {
            let kind = segment["Type"].as_str()?;
            if !matches!(kind, "Intro" | "Recap" | "Outro")
                || !servers::same(segment["ItemId"].as_str()?, &active.item_id)
            {
                return None;
            }
            let start = segment["StartTicks"].as_u64()?;
            let end = segment["EndTicks"].as_u64()?;
            let (start_ms, end_ms) = (start / 10_000, end / 10_000);
            (start_ms < end_ms && end <= active.runtime_ticks)
                .then(|| json!({"type": kind, "startMs": start_ms, "endMs": end_ms}))
        })
        .take(32)
        .collect();
    Ok(json!({"markers": markers}))
}

fn playback_update(state: &mut State, params: &Value) -> Result<Value, String> {
    if !state.configured() {
        return Err("Not signed in.".into());
    }
    let action = string_of(params, "action");
    if action == "retry" || action == "discard" {
        if params["confirmed"] != true {
            return Err("Confirm how to handle recovered watch progress.".into());
        }
        return state.reporter.recover(&state.config, action == "retry");
    }
    if !["start", "checkpoint", "progress"].contains(&action.as_str()) {
        return Err("Unknown playback reporting action.".into());
    }
    let playing = state
        .playing
        .as_ref()
        .ok_or("No active playback session.")?;
    if params["playSessionId"].as_str() != Some(&playing.play_session_id) {
        return Err("This playback session is no longer active.".into());
    }
    if playing.offline {
        offline::checkpoint(state, playing, &playback::Sample::parse(params)?, false)?;
        return Ok(json!({}));
    }
    state.reporter.update(
        &playing.play_session_id,
        playback::Sample::parse(params)?,
        action == "start",
        action != "checkpoint",
    )
}

fn stop_request(state: &mut State, params: &Value) -> Result<Value, String> {
    let requested = string_of(params, "playSessionId");
    if !requested.is_empty()
        && state
            .playing
            .as_ref()
            .is_none_or(|p| p.play_session_id != requested)
    {
        return Err("This playback session is no longer active.".into());
    }
    let sample = if params.get("positionMs").is_some() {
        Some(playback::Sample::parse(params)?)
    } else {
        None
    };
    let mut saved = Ok(());
    if let Some(playing) = state.playing.take() {
        relay::stop();
        if playing.offline {
            if let Some(sample) = sample {
                saved = offline::checkpoint(state, &playing, &sample, params["ended"] == true);
            }
        } else {
            state.reporter.stop(
                &playing.play_session_id,
                sample,
                params["ended"] == true,
                params["failed"] == true,
            );
        }
        notify(
            "playback.changed",
            json!({"playing": false, "itemId": playing.item_id, "playSessionId": playing.play_session_id}),
        );
    }
    saved.map(|_| json!({"playing": false}))
}
fn stop(state: &mut State) -> Value {
    stop_request(state, &json!({})).unwrap_or_else(|_| json!({"playing":false}))
}

// ---------------------------------------------------------------- main

fn main() {
    let mut config = Config::load();
    let token = connections::startup_scope(&mut config)
        .ok()
        .and_then(|scope| load_token(&scope));
    let reporter = Arc::new(playback::Reporter::new(&config, token.as_deref()));
    let mut state = State {
        config,
        token,
        playing: None,
        reporter,
        switching: servers::Switching::default(),
        temporary: None,
        temporary_reporters: Vec::new(),
        active_downloads: Arc::default(),
    };

    relay::update(&state);
    // The UI asks for status first; nothing else is needed at startup.
    let mut together = syncplay::Room::default();
    let offline = offline::Library::default();
    let stdin = io::stdin();
    for line in stdin.lock().lines() {
        let Ok(line) = line else { break };
        let line = line.trim();
        if line.is_empty() {
            continue;
        }
        let Ok(message) = serde_json::from_str::<Value>(line) else {
            continue;
        };
        let id = message.get("id").cloned().unwrap_or(Value::Null);
        let method = string_of(&message, "method");
        let params = message.get("params").cloned().unwrap_or_else(|| json!({}));

        if method == "syncplay" {
            if let Err(error) = together.request(&state, &params, &id) {
                reply_error(&id, error);
            }
            continue;
        }
        if method == "shutdown" {
            if state
                .active_downloads
                .load(std::sync::atomic::Ordering::Acquire)
                > 0
            {
                reply_error(
                    &id,
                    "Wait for Finarchy’s downloads to finish before quitting or restarting.",
                );
            } else if state.playing.is_some() {
                reply_error(&id, "Stop playback before quitting or restarting Finarchy.");
            } else {
                reply(&id, json!({"shuttingDown": true}));
                break;
            }
            continue;
        }

        if method == "connections" && params["action"] == "select" {
            if let Err(error) = connections::begin(&state, &params, id.clone()) {
                reply_error(&id, &error);
            }
            continue;
        }
        if method == "server" && params["action"] == "switch" {
            if let Err(error) = servers::begin(&state, &params, id.clone()) {
                reply_error(&id, &error);
            }
            continue;
        }
        // Long subtitle/home requests must not prevent stdin from accepting
        // progress checkpoints and the final stop. Read workers use immutable
        // account snapshots; mutations and playback state stay ordered here.
        if [
            "home",
            "homePage",
            "recommendations",
            "tonight",
            "viewingInsights",
            "continue",
            "library",
            "details",
            "relatedTitles",
            "subtitle",
            "subtitlePreview",
            "playbackSegments",
            "episodeNeighbors",
            "nextup",
            "account",
            "dashboard",
            "branding",
            "search",
            "seerrMatch",
            "inbox",
        ]
        .contains(&method.as_str())
            || (method == "users" && params["action"] == "avatar")
            || (["users", "libraries", "tasks"].contains(&method.as_str())
                && matches!(
                    params["action"].as_str().unwrap_or("list"),
                    "list" | "get" | "cover"
                ))
            || (method == "plugins"
                && matches!(
                    params["action"].as_str().unwrap_or("list"),
                    "list" | "catalog"
                ))
        {
            static READERS: std::sync::atomic::AtomicUsize = std::sync::atomic::AtomicUsize::new(0);
            use std::sync::atomic::Ordering;
            if READERS.fetch_add(1, Ordering::SeqCst) >= 8 {
                READERS.fetch_sub(1, Ordering::SeqCst);
                reply_error(&id, "Busy loading Jellyfin data. Try again shortly.");
                continue;
            }
            let view = state.clone();
            std::thread::spawn(move || {
                let outcome = match method.as_str() {
                    "home" => home(&view, &params),
                    "homePage" => home_page(&view, &params),
                    "recommendations" => recommendations::home(&view),
                    "tonight" => tonight::picks(&view, &params),
                    "viewingInsights" => viewing::insights(&view, &params),
                    "search" => discovery::search(&view, &params),
                    "seerrMatch" => discovery::seerr_match(&view, &params),
                    "inbox" => discovery::inbox(&view, &params),
                    "branding" => branding::get(&view),
                    "continue" => continue_watching(&view, &params),
                    "library" => library(&view, &params),
                    "details" => details(&view, &params),
                    "relatedTitles" => cinema::related(&view, &params),
                    "subtitlePreview" => details::subtitle_preview(&view, &params),
                    "subtitle" => subtitle(&view, &params),
                    "playbackSegments" => playback_segments(&view, &params),
                    "episodeNeighbors" => next_up::neighbors(&view, &params),
                    "nextup" => next_up::next(&view, &params),
                    "account" => account::account(&view),
                    "dashboard" => dashboard::overview(&view, &params),
                    "users" => users::handle(&view, &params),
                    "libraries" => libraries::handle(&view, &params),
                    "plugins" => plugins::handle(&view, &params),
                    "tasks" => tasks::handle(&view, &params),
                    _ => unreachable!(),
                };
                match outcome {
                    Ok(result) => reply(&id, result),
                    Err(error) => reply_error(&id, &error),
                }
                READERS.fetch_sub(1, Ordering::SeqCst);
            });
            continue;
        }
        let outcome = match method.as_str() {
            "status" => Ok(status(&state)),
            "artCache" => relay::cache_info(&state, params["clear"] == true),
            "offline" => offline.request(&mut state, &params),
            "account" => account::account(&state),
            "profile" => profile::request(&state, &params),
            "users" => users::handle(&state, &params),
            "libraries" => libraries::handle(&state, &params),
            "plugins" => plugins::handle(&state, &params),
            "tasks" => tasks::handle(&state, &params),
            "server" => servers::request(&mut state, &params),
            "connections" => connections::request(&mut state, &params),
            "login" => login(&mut state, &params),
            "logout" => Ok(logout(&mut state)),
            "continue" => continue_watching(&state, &params),
            "home" => home(&state, &params),
            "library" => library(&state, &params),
            "details" => details(&state, &params),
            "subtitle" => subtitle(&state, &params),
            "rememberSubtitle" => subtitle_choice::save(&state, &params),
            "rememberVolume" => client_settings::save_volume(&state, &params),
            "rememberPlayerChoice" => playback_choices::save(&state, &params),
            "nextup" => next_up::next(&state, &params),
            "userData" => user_data(&state, &params),
            "itemAction" => actions::request(&state, &params),
            "play" => play(&mut state, &params),
            "playback" => playback_update(&mut state, &params),
            "stop" => stop_request(&mut state, &params),
            "preview" => cinema::preview(&state, &params),
            "closePreview" => {
                if state.playing.is_none() {
                    relay::close_preview(&string_of(&params, "url"));
                }
                Ok(json!({}))
            }
            other => Err(format!("unknown method: {other}")),
        };

        relay::update(&state);
        together.check_account(&state);
        match outcome {
            Ok(result) => reply(&id, result),
            Err(message) => reply_error(&id, &message),
        }
    }
    together.close();
    stop(&mut state);
    if let Some(session) = &state.temporary {
        session.saved_reporter.shutdown();
    } else {
        state.reporter.shutdown();
    }
    for item in &state.temporary_reporters {
        item.reporter.shutdown();
    }
}
