//! Up to five independent, credential-isolated Jellyfin connections.
use crate::{json, string_of, Config, State, Value};
use ring::rand::{SecureRandom, SystemRandom};
const LIMIT: u64 = 65536;
fn path() -> std::path::PathBuf {
    crate::config_dir().join("connections.json")
}

#[derive(Clone)]
pub struct Entry {
    pub id: String,
    pub name: String,
    pub config: Config,
}
impl Entry {
    pub fn login_device_id(&self) -> Result<String, String> {
        let saved = &self.config.device_id;
        if saved.is_empty() {
            return Ok(format!("{}-{}", crate::DEVICE_ID, new_id()?));
        }
        if saved.len() > 128
            || !saved
                .chars()
                .all(|c| c.is_ascii_alphanumeric() || c == '-' || c == '_')
        {
            return Err(
                "Invalid saved device identity. Edit or remove this connection before signing in."
                    .into(),
            );
        }
        Ok(saved.clone())
    }
    pub fn scope(&self) -> &str {
        if self.id == "legacy" {
            ""
        } else {
            &self.id
        }
    }
    fn stored(&self) -> Value {
        json!({"id":self.id,"name":self.name,"url":self.config.server,"userId":self.config.user_id,"userName":self.config.user_name,"serverId":self.config.server_id,"deviceId":self.config.device_id,"allowHttp":self.config.allow_http})
    }
}
fn load(active: &Config) -> Result<Vec<Entry>, String> {
    let Some(value) = crate::local_store::read(&path(), LIMIT)? else {
        return Ok(if active.server.is_empty() {
            vec![]
        } else {
            vec![Entry {
                id: "legacy".into(),
                name: "My Jellyfin".into(),
                config: active.clone(),
            }]
        });
    };
    let list = value["entries"]
        .as_array()
        .ok_or("Invalid saved server list.")?;
    if list.len() > 5 {
        return Err("The saved server list exceeds five entries.".into());
    }
    let mut entries: Vec<Entry> = Vec::new();
    for raw in list {
        let id = string_of(raw, "id");
        let name = label(&string_of(raw, "name"))?;
        if (id != "legacy" && (id.len() != 32 || !id.chars().all(|c| c.is_ascii_hexdigit())))
            || entries.iter().any(|e| e.id == id)
        {
            return Err("Invalid saved connection identity.".into());
        }
        let url = crate::servers::address(&string_of(raw, "url"))?;
        if entries.iter().any(|e| e.config.server == url) {
            return Err("Duplicate saved server address.".into());
        }
        entries.push(Entry {
            id,
            name,
            config: Config {
                server: url,
                user_id: string_of(raw, "userId"),
                user_name: string_of(raw, "userName"),
                server_id: string_of(raw, "serverId"),
                device_id: string_of(raw, "deviceId"),
                allow_http: raw["allowHttp"] == true,
                ..Config::default()
            },
        });
    }
    // Saved rows are authoritative. Never merge another process's stale active
    // configuration into this list or reconstruct/replace entries by server ID.
    Ok(entries)
}
fn save(entries: &[Entry]) -> Result<(), String> {
    crate::local_store::write(
        &path(),
        &json!({"version":1,"entries":entries.iter().map(Entry::stored).collect::<Vec<_>>()}),
        LIMIT,
    )
}
fn label(raw: &str) -> Result<String, String> {
    let name = raw.trim();
    if name.is_empty() || name.chars().count() > 64 || name.chars().any(char::is_control) {
        return Err("Use a server name of 1–64 characters.".into());
    }
    Ok(name.into())
}
fn new_id() -> Result<String, String> {
    let mut bytes = [0u8; 16];
    SystemRandom::new()
        .fill(&mut bytes)
        .map_err(|_| "Cannot create a connection ID.")?;
    Ok(bytes.iter().map(|b| format!("{b:02x}")).collect())
}
pub fn temporary_device_id() -> Result<String, String> {
    Ok(format!("{}-{}", crate::DEVICE_ID, new_id()?))
}
fn active_entry(config: &Config) -> Result<Entry, String> {
    load(config)?
        .into_iter()
        .find(|e| e.config.server == config.server)
        .ok_or_else(|| "The active server is not in the saved list.".into())
}
pub fn active_scope(config: &Config) -> Result<String, String> {
    if config.server.is_empty() {
        return Ok(String::new());
    }
    Ok(active_entry(config)?.scope().to_string())
}
pub fn startup_scope(config: &mut Config) -> Result<String, String> {
    let entry = active_entry(config)?;
    config.allow_http = entry.config.allow_http;
    crate::servers::credential_address(&config.server, config.allow_http)?;
    if config.allow_http
        && (entry.config.user_id.is_empty() || entry.config.user_id != config.user_id)
    {
        return Err("Sign in again to use this HTTP connection.".into());
    }
    Ok(entry.scope().to_string())
}
pub fn list(state: &State) -> Result<Value, String> {
    let entries = load(state.saved_config())?;
    Ok(
        json!({"maximum":5,"entries":entries.iter().map(|e|json!({"id":e.id,"name":e.name,"url":e.config.server,"userName":e.config.user_name,"active":state.temporary.is_none() && e.config.server==state.config.server,"allowHttp":e.config.allow_http})).collect::<Vec<_>>()}),
    )
}
pub fn prepare_login(state: &State, url: &str, selected: &str) -> Result<(Entry, bool), String> {
    let entries = load(state.saved_config())?;
    if !selected.is_empty() {
        let entry = entries
            .iter()
            .find(|entry| entry.id == selected)
            .ok_or("The selected server was removed. Refresh the server list.")?;
        return Ok((entry.clone(), entry.config.server != url));
    }
    if let Some(entry) = entries.iter().find(|e| e.config.server == url) {
        return Ok((entry.clone(), false));
    }
    if entries.len() >= 5 {
        return Err("Five servers are already saved. Remove one before adding another.".into());
    }
    Ok((
        Entry {
            id: new_id()?,
            name: "Jellyfin".into(),
            config: Config {
                server: url.into(),
                ..Config::default()
            },
        },
        false,
    ))
}
pub fn revision(state: &State) -> Result<String, String> {
    let entries = load(state.saved_config())?;
    Ok(crate::local_store::digest(
        &json!(entries.iter().map(Entry::stored).collect::<Vec<_>>()).to_string(),
    ))
}
// Serialize connection writers across backend processes, without holding a lock
// during network authentication. The revision is checked again under this lock.
pub fn write_lock() -> Result<std::fs::File, String> {
    let directory = crate::config_dir();
    std::fs::create_dir_all(&directory).map_err(|_| "Cannot create connection directory.")?;
    let path = directory.join(".connections.lock");
    if std::fs::symlink_metadata(&path).is_ok_and(|m| !m.is_file()) {
        return Err("Unsafe connection lock destination.".into());
    }
    let mut options = std::fs::OpenOptions::new();
    options.read(true).write(true).create(true).truncate(false);
    #[cfg(unix)]
    {
        use std::os::unix::fs::OpenOptionsExt;
        options.mode(0o600);
    }
    let file = options
        .open(path)
        .map_err(|_| "Cannot open the connection lock.")?;
    file.try_lock()
        .map_err(|_| "Another connection update is in progress. Try again shortly.")?;
    Ok(file)
}
pub fn remember_login(state: &State, entry: &Entry) -> Result<(), String> {
    let mut entries = load(state.saved_config())?;
    if let Some(previous) = entries.iter_mut().find(|e| e.id == entry.id) {
        if previous.config.server != entry.config.server {
            return Err(
                "The selected connection changed during sign-in. Refresh and try again.".into(),
            );
        }
        *previous = entry.clone();
    } else {
        if entries.len() >= 5 {
            return Err("Five servers are already saved.".into());
        }
        entries.push(entry.clone());
    }
    save(&entries)
}
pub fn sign_out(state: &mut State) -> Result<(), String> {
    let _lock = write_lock()?;
    let mut entries = load(&state.config)?;
    if let Some(entry) = entries
        .iter_mut()
        .find(|e| e.config.server == state.config.server)
    {
        crate::clear_token(entry.scope());
        entry.config.user_id.clear();
        entry.config.user_name.clear();
        state.config = entry.config.clone();
    }
    save(&entries)?;
    state.config.save()?;
    Ok(())
}
pub fn begin(state: &State, params: &Value, id: Value) -> Result<(), String> {
    let entry = load(state.saved_config())?
        .into_iter()
        .find(|e| e.id == string_of(params, "id"))
        .ok_or("This saved server no longer exists.")?;
    crate::servers::credential_address(&entry.config.server, entry.config.allow_http)?;
    let token = if entry.config.user_id.is_empty() {
        None
    } else {
        crate::load_token(entry.scope())
    };
    crate::servers::begin_connection(state, entry.config, token, params, id)
}
pub fn request(state: &mut State, params: &Value) -> Result<Value, String> {
    let _lock = if matches!(
        params["action"].as_str(),
        Some("add" | "edit" | "remove" | "commit" | "cancel")
    ) {
        Some(write_lock()?)
    } else {
        None
    };
    match params["action"].as_str().unwrap_or("list") {
        "list" => list(state),
        "add" => {
            if params["confirmed"] != true {
                return Err("Confirm adding this server.".into());
            }
            let mut entries = load(state.saved_config())?;
            if entries.len() >= 5 {
                return Err("You can save up to five servers.".into());
            }
            let allow_http = params["allowHttp"] == true;
            let url = crate::servers::credential_address(&string_of(params, "url"), allow_http)?;
            if entries.iter().any(|e| e.config.server == url) {
                return Err("This server address is already saved.".into());
            }
            entries.push(Entry {
                id: new_id()?,
                name: label(&string_of(params, "name"))?,
                config: Config {
                    server: url,
                    allow_http,
                    ..Config::default()
                },
            });
            save(&entries)?;
            list(state)
        }
        "edit" => {
            if params["confirmed"] != true {
                return Err("Confirm saving this server entry.".into());
            }
            let mut entries = load(state.saved_config())?;
            let index = entries
                .iter()
                .position(|entry| entry.id == string_of(params, "id"))
                .ok_or("This saved server no longer exists.")?;
            let previous = entries[index].clone();
            if string_of(params, "expectedName") != previous.name
                || string_of(params, "expectedUrl") != previous.config.server
                || (params["expectedAllowHttp"] == true) != previous.config.allow_http
            {
                return Err("The server entry changed. Reopen Edit before saving.".into());
            }
            let name = label(&string_of(params, "name"))?;
            let url = crate::servers::address(&string_of(params, "url"))?;
            if entries
                .iter()
                .any(|entry| entry.id != previous.id && entry.config.server == url)
            {
                return Err("This server address is already saved.".into());
            }
            let address_changed = url != previous.config.server;
            let allow_http = params["allowHttp"]
                .as_bool()
                .unwrap_or(!address_changed && previous.config.allow_http);
            if address_changed || allow_http {
                crate::servers::credential_address(&url, allow_http)?;
            }
            let changed = address_changed || allow_http != previous.config.allow_http;
            let active = previous.config.server == state.saved_config().server;
            if changed && active && state.playing.is_some() {
                return Err(
                    "Stop playback before changing the active server address or HTTP permission."
                        .into(),
                );
            }
            entries[index].name = name;
            if changed {
                // Never carry a saved credential to an edited, unverified destination.
                entries[index].config = Config {
                    server: url,
                    allow_http,
                    ..Config::default()
                };
            }
            state.switching.invalidate();
            save(&entries)?;
            if changed {
                crate::clear_token(previous.scope());
            }
            let mut result = json!({"connections":list(state)?});
            if changed && active {
                if let Some(session) = &mut state.temporary {
                    session.saved_config = entries[index].config.clone();
                    session.saved_config.save()?;
                    return Ok(result);
                }
                state.reporter.sign_out(&state.config);
                state.config = entries[index].config.clone();
                state.token = None;
                let warning = state.config.save().err();
                result["connections"] = list(state)?;
                result["status"] = crate::status(state);
                if let Some(error) = warning {
                    result["status"]["connectionError"] = json!(format!("The connection was changed and its login cleared, but active configuration could not be saved: {error}"));
                }
            }
            Ok(result)
        }
        "remove" => {
            if params["confirmed"] != true {
                return Err("Confirm removing this saved server and login.".into());
            }
            let mut entries = load(state.saved_config())?;
            let index = entries
                .iter()
                .position(|e| e.id == string_of(params, "id"))
                .ok_or("This saved server no longer exists.")?;
            let entry = entries[index].clone();
            if string_of(params, "expectedName") != entry.name {
                return Err("The server entry changed. Refresh before removing it.".into());
            }
            if state.playing.is_some() {
                return Err("Stop playback before removing a server.".into());
            }
            state.switching.invalidate();
            entries.remove(index);
            save(&entries)?;
            crate::clear_token(entry.scope());
            let mut warning = None;
            if state.saved_config().server == entry.config.server {
                if let Some(session) = &mut state.temporary {
                    session.saved_config = Config::default();
                    warning = session.saved_config.save().err();
                } else {
                    state.reporter.sign_out(&state.config);
                    state.config = Config::default();
                    state.token = None;
                    warning = state.config.save().err();
                }
            }
            let mut status = crate::status(state);
            if let Some(error) = warning {
                status["connectionError"]=json!(format!("The connection and login were removed, but the inactive configuration could not be cleared: {error}"));
            }
            Ok(json!({"connections":list(state)?,"status":status}))
        }
        "commit" | "cancel" => crate::servers::request(state, params),
        _ => Err("Unknown saved-server action.".into()),
    }
}
