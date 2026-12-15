//! A single device-scoped Jellyfin SyncPlay connection. The worker serializes
//! group commands without blocking the playback journal or the RPC reader.
use crate::{json, notify, policy, reply, reply_error, servers, string_of, State, Value};
use std::io::{ErrorKind, Read};
use std::net::{TcpStream, ToSocketAddrs};
use std::sync::mpsc::{self, Receiver, SyncSender, TryRecvError};
use std::thread::{self, JoinHandle};
use std::time::{Duration, Instant, SystemTime, UNIX_EPOCH};
use tungstenite::{client::IntoClientRequest, protocol::WebSocketConfig, Message};

const LOST: &str = "Watch Together lost its Jellyfin connection.";
const INVALID: &str = "Invalid SyncPlay response.";
type Result<T> = std::result::Result<T, &'static str>;

#[derive(Default)]
pub struct Room {
    worker: Option<JoinHandle<()>>,
    sender: Option<SyncSender<Value>>,
    epoch: u64,
    account: String,
}

fn account(state: &State) -> String {
    crate::local_store::digest(&format!(
        "{}\0{}\0{}\0{}",
        state.config.server,
        state.config.user_id,
        state.config.device_id,
        state.token.as_deref().unwrap_or_default()
    ))
}

impl Room {
    pub fn check_account(&mut self, state: &State) {
        if self.sender.is_some() && self.account != account(state) {
            self.sender = None;
        }
    }

    pub fn close(&mut self) {
        self.sender = None;
        if let Some(worker) = self.worker.take() {
            let _ = worker.join();
        }
    }

    pub fn request(&mut self, state: &State, data: &Value, id: &Value) -> Result<()> {
        self.check_account(state);
        let action = string_of(data, "action");
        let epoch = data["epoch"].as_u64().ok_or(INVALID)?;
        if action == "list" {
            let api = Api::new(state)?;
            let id = id.clone();
            thread::spawn(move || match api.call("SyncPlay/List", None) {
                Ok(groups) if groups.is_array() => reply(&id, json!({"groups":groups})),
                Err(error) => reply_error(&id, error),
                _ => reply_error(&id, INVALID),
            });
            return Ok(());
        }
        if matches!(action.as_str(), "create" | "join") {
            if self.worker.as_ref().is_some_and(|w| !w.is_finished()) {
                return Err("Still leaving the previous group. Try again shortly.");
            }
            let api = Api::new(state)?;
            let first = if action == "create" {
                let name = string_of(data, "name");
                if name.trim().is_empty() || name.chars().count() > 64 {
                    return Err("Enter a group name.");
                }
                ("SyncPlay/New", json!({"GroupName":name.trim()}))
            } else {
                ("SyncPlay/Join", json!({"GroupId":guid(data,"group")?}))
            };
            let (tx, rx) = mpsc::sync_channel(32);
            self.sender = Some(tx);
            self.account = account(state);
            self.epoch = epoch;
            self.worker = Some(thread::spawn(move || {
                let mut joined = false;
                let outcome = api.run(epoch, &rx, first, &mut joined);
                let mut error = outcome.err();
                if joined && api.call("SyncPlay/Leave", Some(json!({}))).is_err() && error.is_none()
                {
                    error = Some("Could not confirm leaving the group.");
                }
                notify(
                    "syncplay",
                    json!({"epoch":epoch,"event":"closed","error":error}),
                );
            }));
        } else if epoch != self.epoch {
            return Err("This group session has ended.");
        } else if action == "leave" {
            self.sender = None;
        } else {
            self.sender
                .as_ref()
                .ok_or(LOST)?
                .try_send(data.clone())
                .map_err(|_| LOST)?;
        }
        reply(id, json!({}));
        Ok(())
    }
}

fn guid(data: &Value, name: &str) -> Result<String> {
    let id = string_of(data, name);
    policy::guid(&id).then_some(id).ok_or(INVALID)
}

fn command(data: &Value) -> Result<(&'static str, Value)> {
    let ticks = || {
        data["positionMs"]
            .as_u64()
            .and_then(|v| v.checked_mul(10_000))
            .filter(|v| *v <= i64::MAX as u64)
            .ok_or(INVALID)
    };
    let action = string_of(data, "action");
    Ok(match action.as_str() {
        "queue" => (
            "SyncPlay/SetNewQueue",
            json!({"PlayingQueue":[guid(data,"item")?],
            "PlayingItemPosition":0,"StartPositionTicks":ticks()?}),
        ),
        "pause" => ("SyncPlay/Pause", json!({})),
        "play" => ("SyncPlay/Unpause", json!({})),
        "seek" => ("SyncPlay/Seek", json!({"PositionTicks":ticks()?})),
        "ready" | "buffer" => {
            let when = string_of(data, "when");
            if when.len() > 40 || !when.ends_with('Z') {
                return Err(INVALID);
            }
            (
                if action == "ready" {
                    "SyncPlay/Ready"
                } else {
                    "SyncPlay/Buffering"
                },
                json!({"When":when,"PositionTicks":ticks()?,"PlaylistItemId":guid(data,"playlist")?,
                    "IsPlaying":data["playing"]==true}),
            )
        }
        _ => return Err("Unsupported SyncPlay action."),
    })
}

struct Api {
    base: String,
    auth: String,
    agent: ureq::Agent,
}

fn now() -> u128 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .unwrap_or_default()
        .as_millis()
}

impl Api {
    fn new(state: &State) -> Result<Self> {
        if !state.configured() {
            return Err("Sign in to Jellyfin first.");
        }
        let base = servers::credential_address(&state.config.server, state.config.allow_http)
            .map_err(|_| "Check the Jellyfin server address.")?;
        let device = if state.config.device_id.is_empty() {
            crate::DEVICE_ID
        } else {
            &state.config.device_id
        };
        let auth = format!("MediaBrowser Client=\"{}\", Device=\"{}\", DeviceId=\"{}\", Version=\"{}\", Token=\"{}\"",
            crate::CLIENT,crate::DEVICE,device,crate::VERSION,state.token.as_deref().ok_or(LOST)?);
        Ok(Self {
            base,
            auth,
            agent: ureq::AgentBuilder::new()
                .redirects(0)
                .timeout(Duration::from_secs(5))
                .build(),
        })
    }

    fn call(&self, path: &str, body: Option<Value>) -> Result<Value> {
        let url = format!("{}/{path}", self.base);
        let req = self
            .agent
            .request(if body.is_some() { "POST" } else { "GET" }, &url)
            .set("Authorization", &self.auth)
            .set("Accept", "application/json");
        let response = match body {
            Some(payload) => req.send_json(payload),
            None => req.call(),
        }
        .map_err(|e| match e {
            ureq::Error::Status(403, _) => {
                "This Jellyfin account cannot perform that SyncPlay action."
            }
            ureq::Error::Status(401, _) => "Sign in to Jellyfin again.",
            _ => LOST,
        })?;
        if !(200..300).contains(&response.status()) {
            return Err(LOST);
        }
        let mut bytes = Vec::new();
        response
            .into_reader()
            .take(524_289)
            .read_to_end(&mut bytes)
            .map_err(|_| LOST)?;
        if bytes.len() > 524_288 {
            return Err(INVALID);
        }
        if bytes.is_empty() {
            return Ok(Value::Null);
        }
        serde_json::from_slice(&bytes).map_err(|_| INVALID)
    }

    fn run(
        &self,
        epoch: u64,
        rx: &Receiver<Value>,
        first: (&str, Value),
        joined: &mut bool,
    ) -> Result<()> {
        let url = format!("{}/socket", self.base.replacen("http", "ws", 1));
        let mut request = url.into_client_request().map_err(|_| INVALID)?;
        request
            .headers_mut()
            .insert("Authorization", self.auth.parse().map_err(|_| INVALID)?);
        let uri = request.uri();
        let host = uri.host().ok_or(INVALID)?.trim_matches(['[', ']']);
        let port = uri
            .port_u16()
            .unwrap_or(if self.base.starts_with("https:") {
                443
            } else {
                80
            });
        let timeout = Duration::from_secs(5);
        let tcp = (host, port)
            .to_socket_addrs()
            .map_err(|_| LOST)?
            .take(4)
            .find_map(|addr| TcpStream::connect_timeout(&addr, timeout).ok())
            .ok_or(LOST)?;
        tcp.set_read_timeout(Some(timeout)).map_err(|_| LOST)?;
        tcp.set_write_timeout(Some(timeout)).map_err(|_| LOST)?;
        let control = tcp.try_clone().map_err(|_| LOST)?;
        let config = WebSocketConfig::default()
            .max_message_size(Some(524288))
            .max_frame_size(Some(524288));
        let (mut socket, _) = tungstenite::client_tls_with_config(request, tcp, Some(config), None)
            .map_err(|_| {
                "Could not open Jellyfin’s WebSocket. Check the server or reverse proxy."
            })?;
        // HTTP 101 precedes Jellyfin attaching this socket to the device.
        // Wait for its initial keepalive before requesting a group, or the
        // GroupJoined/PlayQueue messages can be sent before we are listening.
        let opened = Instant::now();
        loop {
            if opened.elapsed() > timeout {
                return Err(LOST);
            }
            match socket.read().map_err(|_| LOST)? {
                Message::Text(text) => {
                    if serde_json::from_str::<Value>(&text)
                        .is_ok_and(|msg| msg["MessageType"] == "ForceKeepAlive")
                    {
                        break;
                    }
                }
                Message::Close(_) => return Err(LOST),
                _ => (),
            }
        }
        control
            .set_read_timeout(Some(Duration::from_millis(40)))
            .map_err(|_| LOST)?;
        let mut heartbeat = Instant::now();
        let mut keep_alive = true;
        let mut last_packet = Instant::now();
        let mut clock = None::<Instant>;
        let mut buffered = Vec::new();
        loop {
            loop {
                match rx.try_recv() {
                    Ok(data) => buffered.push(data),
                    Err(TryRecvError::Disconnected) => return Ok(()),
                    Err(TryRecvError::Empty) => break,
                }
                if buffered.len() >= 32 {
                    return Err(LOST);
                }
            }
            if !*joined {
                self.call(first.0, Some(first.1.clone()))?;
                *joined = true;
            }
            if clock.is_none_or(|t| t.elapsed().as_secs() >= 30) {
                let t0 = now();
                let stamp = self.call("GetUtcTime", None)?;
                let t1 = now();
                notify(
                    "syncplay",
                    json!({"epoch":epoch,"event":"clock","sent":t0,"received":t1,
                    "in":stamp["RequestReceptionTime"],"out":stamp["ResponseTransmissionTime"]}),
                );
                self.call(
                    "SyncPlay/Ping",
                    Some(json!({"Ping":t1.saturating_sub(t0).min(5000)/2})),
                )?;
                clock = Some(Instant::now());
            }
            for data in buffered.drain(..) {
                let (path, body) = command(&data)?;
                self.call(path, Some(body))?;
            }
            if keep_alive || heartbeat.elapsed().as_secs() >= 15 {
                socket
                    .send(Message::Text(r#"{"MessageType":"KeepAlive"}"#.into()))
                    .map_err(|_| LOST)?;
                socket
                    .send(Message::Ping(Default::default()))
                    .map_err(|_| LOST)?;
                heartbeat = Instant::now();
                keep_alive = false;
            }
            if last_packet.elapsed().as_secs() > 45 {
                return Err(LOST);
            }
            let message = match socket.read() {
                Err(tungstenite::Error::Io(e))
                    if matches!(e.kind(), ErrorKind::WouldBlock | ErrorKind::TimedOut) =>
                {
                    continue
                }
                Err(_) | Ok(Message::Close(_)) => return Err(LOST),
                Ok(message) => message,
            };
            last_packet = Instant::now();
            if let Message::Text(text) = message {
                let Ok(msg) = serde_json::from_str::<Value>(&text) else {
                    continue;
                };
                match msg["MessageType"].as_str() {
                    Some("SyncPlayCommand" | "SyncPlayGroupUpdate") => notify(
                        "syncplay",
                        json!({
                        "epoch":epoch,"event":msg["MessageType"],"data":msg["Data"]}),
                    ),
                    Some("ForceKeepAlive") => keep_alive = true,
                    _ => (),
                }
            }
        }
    }
}
