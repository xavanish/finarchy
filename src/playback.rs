//! Ordered, asynchronous Jellyfin session reporting. Checkpoints contain no tokens.
//! Recovered reports are held for explicit approval: never silently overwrite
//! progress another device may have made while Finarchy was not running.
use crate::{json, notify, Config, Value, CLIENT, DEVICE, DEVICE_ID, VERSION};
use serde::{Deserialize, Serialize};
use std::{
    collections::hash_map::DefaultHasher,
    hash::{Hash, Hasher},
    io::{Read, Write},
    path::PathBuf,
    sync::{mpsc, Arc, Mutex},
    thread,
    time::{Duration, Instant},
};

#[derive(Clone, Default, Serialize, Deserialize)]
pub struct Sample {
    pub position_ms: u64,
    pub duration_ms: u64,
    pub paused: bool,
    pub muted: bool,
    pub volume: u8,
    #[serde(default)]
    pub rate: Option<f64>,
    pub can_seek: bool,
    pub subtitle: i32,
    #[serde(default)]
    pub audio: Option<i32>,
}
impl Sample {
    pub fn parse(v: &Value) -> Result<Self, String> {
        let number = |key: &str| {
            v[key]
                .as_u64()
                .filter(|n| *n <= 31_536_000_000)
                .ok_or_else(|| format!("Invalid playback {key}."))
        };
        let audio = v
            .get("audioIndex")
            .map(|value| {
                value
                    .as_i64()
                    .filter(|n| (-1..=65535).contains(n))
                    .map(|n| n as i32)
                    .ok_or("Invalid audio index.")
            })
            .transpose()?;
        Ok(Self {
            audio,
            rate: v
                .get("playbackRate")
                .map(|value| {
                    value
                        .as_f64()
                        .filter(|n| (0.5..=2.0).contains(n))
                        .ok_or("Invalid playback rate.")
                })
                .transpose()?,
            position_ms: number("positionMs")?,
            duration_ms: number("durationMs")?,
            paused: v["paused"].as_bool().ok_or("Invalid paused state.")?,
            muted: v["muted"].as_bool().ok_or("Invalid muted state.")?,
            volume: v["volume"]
                .as_u64()
                .filter(|n| *n <= 100)
                .ok_or("Invalid volume.")? as u8,
            can_seek: v["canSeek"].as_bool().ok_or("Invalid seek state.")?,
            subtitle: v["subtitleIndex"]
                .as_i64()
                .filter(|n| (-1..=65535).contains(n))
                .ok_or("Invalid subtitle index.")? as i32,
        })
    }
}
#[derive(Clone, Serialize, Deserialize)]
struct Record {
    server: String,
    user_id: String,
    id: String,
    item_id: String,
    media_source_id: String,
    runtime_ticks: u64,
    sample: Sample,
    initialized: bool,
    started: bool,
    stopped: bool,
    failed: bool,
    ended: bool,
    #[serde(default)]
    last_progress_ticks: Option<u64>,
    #[serde(default)]
    transcoded: bool,
    #[serde(default)]
    cleanup_only: bool,
}
#[derive(Clone)]
struct Auth {
    server: String,
    token: String,
    device_id: String,
}
#[derive(Clone)]
struct Job {
    record: Record,
    auth: Auth,
    held: bool,
    force_recovery: bool,
    revision: u64,
    acknowledged: u64,
    urgent: bool,
    next: Instant,
}
#[derive(Default)]
struct Queue {
    version: u64,
    jobs: Vec<Job>,
    loaded: Vec<PathBuf>,
    shutdown: Option<Instant>,
    journal_namespace: Option<String>,
}
pub struct Reporter {
    enabled: bool,
    queue: Arc<Mutex<Queue>>,
    wake: mpsc::Sender<()>,
    worker: Mutex<Option<thread::JoinHandle<()>>>,
}

fn public_server(server: &str) -> String {
    if let Ok(parsed) = ureq::get(server).request_url() {
        let mut url = parsed.as_url().clone();
        let _ = url.set_username("");
        let _ = url.set_password(None);
        url.set_query(None);
        url.set_fragment(None);
        url.as_str().trim_end_matches('/').to_string()
    } else {
        String::new()
    }
}
fn path(server: &str, user: &str, namespace: Option<&str>) -> PathBuf {
    let mut hash = DefaultHasher::new();
    server.hash(&mut hash);
    user.hash(&mut hash);
    let name = match namespace {
        None => format!("playback-{:016x}.json", hash.finish()),
        Some(namespace) => format!(
            "playback-temp-{}-{:016x}.json",
            crate::local_store::digest(namespace),
            hash.finish()
        ),
    };
    crate::data_dir().join(name)
}
fn persist(queue: &Queue, server: &str, user: &str) -> Result<(), String> {
    let file = path(server, user, queue.journal_namespace.as_deref());
    let records: Vec<_> = queue
        .jobs
        .iter()
        // Pre-frame cleanup has no watch position to recover. In particular,
        // older clients must never replay it as a zero-position history save.
        .filter(|j| {
            j.record.server == server
                && j.record.user_id == user
                && j.record.initialized
                && !j.record.cleanup_only
        })
        .map(|j| &j.record)
        .collect();
    if records.is_empty() {
        match std::fs::remove_file(file) {
            Ok(()) => {}
            Err(e) if e.kind() == std::io::ErrorKind::NotFound => {}
            Err(_) => return Err("Could not remove the local playback checkpoint.".into()),
        };
        return Ok(());
    }
    std::fs::create_dir_all(crate::data_dir())
        .map_err(|_| "Could not create the local playback checkpoint directory.")?;
    let temp = file.with_extension(format!("{}.tmp", std::process::id()));
    use std::os::unix::fs::OpenOptionsExt;
    let result = (|| {
        let mut out = std::fs::OpenOptions::new()
            .create(true)
            .truncate(true)
            .write(true)
            .mode(0o600)
            .open(&temp)?;
        out.write_all(serde_json::to_string(&records).unwrap().as_bytes())?;
        out.sync_all()?;
        std::fs::rename(&temp, &file)
    })();
    if result.is_err() {
        let _ = std::fs::remove_file(temp);
        return Err("Could not save the local playback checkpoint.".into());
    }
    Ok(())
}
fn counts(queue: &Queue, server: &str, user: &str) -> Value {
    let jobs: Vec<_> = queue
        .jobs
        .iter()
        .filter(|j| j.record.server == server && j.record.user_id == user)
        .collect();
    let mut value = json!({"version":queue.version,"pending":jobs.iter().filter(|j|j.record.stopped&&!j.held).count(),"recovery":jobs.iter().filter(|j|j.held).count()});
    if let Some(namespace) = &queue.journal_namespace {
        value["scope"] = json!(crate::local_store::digest(namespace));
    }
    value
}
fn event(queue: &Queue, record: &Record, state: &str, error: &str) {
    let mut value = counts(queue, &record.server, &record.user_id);
    value["server"] = json!(record.server);
    value["userId"] = json!(record.user_id);
    value["playSessionId"] = json!(record.id);
    value["itemId"] = json!(record.item_id);
    value["state"] = json!(state);
    value["error"] = json!(error);
    value["stopped"] = json!(record.stopped);
    value["finished"] =
        json!(state == "saved" && !queue.jobs.iter().any(|j| j.record.id == record.id));
    value["positionMs"] = json!(record.sample.position_ms);
    notify("playback.sync", value);
}
pub fn session_id() -> Result<String, String> {
    let mut bytes = [0u8; 16];
    std::fs::File::open("/dev/urandom")
        .and_then(|mut f| f.read_exact(&mut bytes))
        .map_err(|_| "Could not create a playback session.")?;
    Ok(bytes.iter().map(|b| format!("{b:02x}")).collect())
}
impl Reporter {
    pub fn new(config: &Config, token: Option<&str>) -> Self {
        Self::with_namespace(config, token, None)
    }

    // Keep temporary jobs and checkpoints independent of saved sessions, even
    // when both use the same server address and account.
    pub fn temporary(config: &Config, token: Option<&str>, namespace: &str) -> Self {
        Self::with_namespace(config, token, Some(namespace.to_owned()))
    }

    fn with_namespace(config: &Config, token: Option<&str>, namespace: Option<String>) -> Self {
        let queue = Arc::new(Mutex::new(Queue {
            journal_namespace: namespace,
            ..Queue::default()
        }));
        let (wake, rx) = mpsc::channel();
        // Normal playback must save its position, not just read an old resume point.
        // Keep an explicit diagnostic opt-out; recovery still needs user approval.
        let enabled = std::env::var("FINARCHY_WATCH_PROGRESS").as_deref() != Ok("0");
        let shared = queue.clone();
        // Even diagnostic progress opt-out must release explicitly requested
        // transcode sessions. No history reports are queued for direct opt-out.
        let worker = Some(thread::spawn(move || run(shared, rx)));
        let reporter = Self {
            enabled,
            queue,
            wake,
            worker: Mutex::new(worker),
        };
        reporter.activate(config, token);
        reporter
    }
    pub fn enabled(&self) -> bool {
        self.enabled
    }
    pub fn activate(&self, config: &Config, token: Option<&str>) {
        if !self.enabled {
            return;
        }
        let Some(token) = token else { return };
        let server = public_server(&config.server);
        let mut q = self.queue.lock().unwrap();
        let file = path(&server, &config.user_id, q.journal_namespace.as_deref());
        q.version += 1;
        for job in &mut q.jobs {
            if job.record.server == server && job.record.user_id == config.user_id {
                job.auth.token = token.into();
            }
        }
        if q.loaded.contains(&file) {
            return;
        }
        q.loaded.push(file.clone());
        if let Ok(metadata) = std::fs::metadata(&file) {
            if metadata.len() > 512 * 1024 {
                return;
            }
        }
        if let Ok(text) = std::fs::read_to_string(file) {
            if let Ok(records) = serde_json::from_str::<Vec<Record>>(&text) {
                for mut record in records.into_iter().take(32) {
                    if record.server != server
                        || record.user_id != config.user_id
                        || !record.initialized
                        || !crate::media::valid_id(&record.item_id)
                        || !crate::media::valid_id(&record.id)
                    {
                        continue;
                    }
                    record.stopped = true;
                    q.jobs.push(Job {
                        record,
                        auth: Auth {
                            server: config.server.clone(),
                            token: token.into(),
                            device_id: if config.device_id.is_empty() {
                                DEVICE_ID.into()
                            } else {
                                config.device_id.clone()
                            },
                        },
                        held: true,
                        force_recovery: false,
                        revision: 1,
                        acknowledged: 0,
                        urgent: true,
                        next: Instant::now(),
                    });
                }
            }
        }
    }
    pub fn status(&self, config: &Config) -> Value {
        let server = public_server(&config.server);
        let mut value = counts(&self.queue.lock().unwrap(), &server, &config.user_id);
        value["server"] = json!(server);
        value
    }
    #[allow(clippy::too_many_arguments)]
    pub fn prepare(
        &self,
        config: &Config,
        token: &str,
        id: &str,
        item: &str,
        source: &str,
        runtime: u64,
        transcoded: bool,
    ) -> Result<(), String> {
        let mut q = self.queue.lock().unwrap();
        q.version += 1;
        if !self.enabled && !transcoded {
            return Ok(());
        }
        if q.jobs.iter().any(|j| {
            j.record.cleanup_only
                && !j.held
                && j.record.server == public_server(&config.server)
                && j.record.user_id == config.user_id
        }) {
            return Err("The previous transcode session is still finishing. Wait for its cleanup before playing again.".into());
        }
        if q.jobs.len() >= 32 {
            return Err("Too many unsynced playback sessions. Reconnect and save or discard pending progress first.".into());
        }
        q.jobs.push(Job {
            record: Record {
                server: public_server(&config.server),
                user_id: config.user_id.clone(),
                id: id.into(),
                item_id: item.into(),
                media_source_id: source.into(),
                runtime_ticks: runtime,
                sample: Sample::default(),
                initialized: false,
                started: false,
                stopped: false,
                failed: false,
                ended: false,
                last_progress_ticks: None,
                transcoded,
                cleanup_only: false,
            },
            auth: Auth {
                server: config.server.clone(),
                token: token.into(),
                device_id: if config.device_id.is_empty() {
                    DEVICE_ID.into()
                } else {
                    config.device_id.clone()
                },
            },
            held: false,
            force_recovery: false,
            revision: 0,
            acknowledged: 0,
            urgent: true,
            next: Instant::now(),
        });
        Ok(())
    }
    pub fn update(
        &self,
        id: &str,
        sample: Sample,
        start: bool,
        urgent: bool,
    ) -> Result<Value, String> {
        let mut q = self.queue.lock().unwrap();
        q.version += 1;
        let job = q
            .jobs
            .iter_mut()
            .find(|j| j.record.id == id && !j.record.stopped)
            .ok_or("This playback session is no longer active.")?;
        if !job.record.initialized && !start {
            return Err("Playback has not started yet.".into());
        }
        job.record.initialized = true;
        job.record.sample = sample;
        job.revision += 1;
        job.urgent |= urgent;
        if urgent {
            job.next = Instant::now();
        }
        let record = job.record.clone();
        // Starting a new viewing session explicitly supersedes older held
        // checkpoints for this item, never the other way around.
        q.jobs.retain(|j| {
            !(j.held
                && j.record.server == record.server
                && j.record.user_id == record.user_id
                && j.record.item_id == record.item_id)
        });
        let result = persist(&q, &record.server, &record.user_id);
        let _ = self.wake.send(());
        result?;
        Ok(json!({"queued":true}))
    }
    pub fn stop(&self, id: &str, sample: Option<Sample>, ended: bool, failed: bool) {
        let mut q = self.queue.lock().unwrap();
        q.version += 1;
        let Some(index) = q.jobs.iter().position(|j| j.record.id == id) else {
            return;
        };
        if !q.jobs[index].record.initialized {
            if !q.jobs[index].record.transcoded {
                q.jobs.remove(index);
                return;
            }
            // A manifest can start encoding before the first decoded frame.
            // Send only a failed Stopped event; never mark unseen media watched.
            let record = &mut q.jobs[index].record;
            record.initialized = true;
            record.started = true;
            record.cleanup_only = true;
        }
        let job = &mut q.jobs[index];
        if let Some(sample) = sample {
            job.record.sample = sample
        }
        job.record.stopped = true;
        job.record.ended = ended;
        job.record.failed = failed || job.record.cleanup_only;
        job.revision += 1;
        job.urgent = true;
        job.next = Instant::now();
        let record = job.record.clone();
        let error = persist(&q, &record.server, &record.user_id)
            .err()
            .unwrap_or_default();
        event(
            &q,
            &record,
            if error.is_empty() { "saving" } else { "error" },
            &error,
        );
        let _ = self.wake.send(());
    }
    pub fn recover(&self, config: &Config, retry: bool) -> Result<Value, String> {
        let server = public_server(&config.server);
        let mut q = self.queue.lock().unwrap();
        q.version += 1;
        if q.jobs.iter().any(|j| !j.held && !j.record.stopped) {
            return Err("Stop playback before handling recovered progress.".into());
        }
        if retry {
            for j in &mut q.jobs {
                if j.held && j.record.server == server && j.record.user_id == config.user_id {
                    j.held = false;
                    j.force_recovery = true;
                    j.next = Instant::now();
                }
            }
        } else {
            q.jobs.retain(|j| {
                !(j.held && j.record.server == server && j.record.user_id == config.user_id)
            });
        }
        persist(&q, &server, &config.user_id)?;
        let _ = self.wake.send(());
        Ok(counts(&q, &server, &config.user_id))
    }
    pub fn sign_out(&self, config: &Config) {
        let deadline = Instant::now() + Duration::from_secs(2);
        let server = public_server(&config.server);
        while Instant::now() < deadline {
            let q = self.queue.lock().unwrap();
            if !q
                .jobs
                .iter()
                .any(|j| !j.held && j.record.server == server && j.record.user_id == config.user_id)
            {
                break;
            }
            drop(q);
            thread::sleep(Duration::from_millis(20));
        }
        let mut q = self.queue.lock().unwrap();
        q.version += 1;
        for j in &mut q.jobs {
            if j.record.server == server && j.record.user_id == config.user_id {
                j.held = true;
                j.auth.token.clear();
            }
        }
        let _ = persist(&q, &server, &config.user_id);
    }
}
impl Reporter {
    pub fn shutdown(&self) {
        self.queue.lock().unwrap().shutdown = Some(Instant::now() + Duration::from_secs(2));
        let _ = self.wake.send(());
        if let Some(worker) = self.worker.lock().unwrap().take() {
            let _ = worker.join();
        }
    }
}
impl Drop for Reporter {
    fn drop(&mut self) {
        self.shutdown();
    }
}
fn body(record: &Record) -> Value {
    let mut ticks = record
        .sample
        .position_ms
        .saturating_mul(10_000)
        .min(i64::MAX as u64);
    if record.ended && record.runtime_ticks > 0 {
        ticks = record.runtime_ticks
    } else if record.runtime_ticks > 0 {
        ticks = ticks.min(record.runtime_ticks)
    }
    let mut result = json!({"ItemId":record.item_id,"MediaSourceId":record.media_source_id,"PlaySessionId":record.id,
        "PositionTicks":ticks,"CanSeek":record.sample.can_seek,"IsPaused":record.sample.paused,
        "IsMuted":record.sample.muted,"VolumeLevel":record.sample.volume,"SubtitleStreamIndex":record.sample.subtitle,
        "PlayMethod":if record.transcoded{"Transcode"}else{"DirectPlay"},"RepeatMode":"RepeatNone","Failed":record.failed});
    result["PlaybackRate"] = json!(record.sample.rate.unwrap_or(1.0));
    if let Some(audio) = record.sample.audio {
        result["AudioStreamIndex"] = json!(audio);
    }
    result
}
fn post(job: &Job, route: &str) -> Result<(), String> {
    let authorization=format!("MediaBrowser Client=\"{CLIENT}\", Device=\"{DEVICE}\", DeviceId=\"{}\", Version=\"{VERSION}\", Token=\"{}\"",job.auth.device_id,job.auth.token);
    // Stopped has a smaller DTO; do not send start/progress-only fields.
    let mut data = body(&job.record);
    if route == "Stopped"
        && job.record.sample.paused
        && !job.record.ended
        && !job.record.failed
        && !job.force_recovery
    {
        // A paused window may be closed much later, after another device has
        // advanced the same item. End this session without rolling that back.
        let response = ureq::get(&format!(
            "{}/Users/{}/Items/{}",
            job.auth.server, job.record.user_id, job.record.item_id
        ))
        .set(
            "Authorization",
            &format!("MediaBrowser Token=\"{}\"", job.auth.token),
        )
        .timeout(Duration::from_secs(2))
        .call()
        .map_err(|_| {
            "Could not verify paused watch progress before closing the session.".to_string()
        })?;
        let current: Value = serde_json::from_reader(response.into_reader().take(512 * 1024))
            .map_err(|_| "Could not read paused watch progress.".to_string())?;
        let position = current["UserData"]["PlaybackPositionTicks"]
            .as_u64()
            .ok_or("Jellyfin did not return a resume position.")?;
        if Some(position) != job.record.last_progress_ticks {
            data["Failed"] = json!(true);
        }
    }
    if route != "Stopped" {
        data.as_object_mut().unwrap().remove("Failed");
    }
    if job.record.cleanup_only {
        data.as_object_mut().unwrap().remove("PositionTicks");
    }
    if route == "Stopped" {
        data.as_object_mut().unwrap().retain(|k, _| {
            [
                "ItemId",
                "MediaSourceId",
                "PlaySessionId",
                "PositionTicks",
                "Failed",
            ]
            .contains(&k.as_str())
        });
    }
    // Jellyfin may wait for FFmpeg to exit before acknowledging a transcode stop.
    // Two seconds can time out after the server already saved it, unnecessarily
    // forcing recovery and blocking quality/audio changes. Keep the wait bounded;
    // an actual failure still retains the checkpoint and requires explicit recovery.
    let timeout = if route == "Stopped" && job.record.transcoded {
        10
    } else {
        2
    };
    ureq::post(&format!("{}/Sessions/Playing{}",job.auth.server,if route.is_empty(){String::new()}else{format!("/{route}")}))
        .set("Authorization",&authorization).timeout(Duration::from_secs(timeout)).send_json(data).map(|_|()).map_err(|error|match error {
            ureq::Error::Status(401,_)=>"Watch progress is not synced: your session expired. Sign in again.".into(),
            ureq::Error::Status(403,_)=>"Jellyfin refused the watch-progress update.".into(),
            _=>"Watch progress is not synced. Reconnect to Jellyfin; Finarchy will retry while it remains running.".into(),
        })
}
fn run(shared: Arc<Mutex<Queue>>, rx: mpsc::Receiver<()>) {
    loop {
        let next = {
            let q = shared.lock().unwrap();
            if q.shutdown
                .is_some_and(|deadline| Instant::now() >= deadline)
            {
                break;
            }
            let first = q.jobs.iter().find(|j| !j.held && j.record.initialized);
            first
                .filter(|j| {
                    Instant::now() >= j.next
                        && (!j.record.started || j.record.stopped || j.revision > j.acknowledged)
                })
                .cloned()
        };
        let Some(job) = next else {
            let q = shared.lock().unwrap();
            if q.shutdown.is_some() && !q.jobs.iter().any(|j| !j.held && j.record.initialized) {
                break;
            }
            drop(q);
            let _ = rx.recv_timeout(Duration::from_millis(100));
            continue;
        };
        let route = if job.record.cleanup_only {
            "Stopped"
        } else if !job.record.started {
            ""
        } else if job.record.stopped
            && (job.record.failed || (job.record.sample.paused && !job.record.ended))
            && job.record.last_progress_ticks != body(&job.record)["PositionTicks"].as_u64()
        {
            // Failed stops do not update user data on Jellyfin. Commit the
            // final checkpoint first; a paused stop must also have a saved pause.
            "Progress"
        } else if job.record.stopped {
            "Stopped"
        } else {
            "Progress"
        };
        let result = post(&job, route);
        let mut q = shared.lock().unwrap();
        let Some(index) = q.jobs.iter().position(|j| j.record.id == job.record.id) else {
            continue;
        };
        q.version += 1;
        match result {
            Ok(()) => {
                if route == "Stopped" {
                    q.jobs.remove(index);
                } else {
                    let current = &mut q.jobs[index];
                    current.record.started = true;
                    if route == "Progress" {
                        current.record.last_progress_ticks =
                            body(&job.record)["PositionTicks"].as_u64();
                    }
                    current.acknowledged = job.revision;
                    current.urgent = current.revision > job.revision && current.urgent;
                    current.next = if current.record.stopped || current.urgent {
                        Instant::now()
                    } else {
                        Instant::now() + Duration::from_secs(5)
                    };
                }
                let _ = persist(&q, &job.record.server, &job.record.user_id);
                event(&q, &job.record, "saved", "");
            }
            Err(error) => {
                q.jobs[index].next = Instant::now() + Duration::from_secs(3);
                if job.record.stopped {
                    q.jobs[index].held = true;
                    let _ = persist(&q, &job.record.server, &job.record.user_id);
                    event(&q,&job.record,"error","Final watch progress is saved locally but not synced. Retry recovered progress only if you have not continued on another device.");
                } else {
                    event(&q, &job.record, "error", &error);
                }
            }
        }
    }
}

#[cfg(test)]
#[path = "playback_tests.rs"]
mod tests;

#[cfg(test)]
mod namespace_tests {
    use super::*;

    #[test]
    fn temporary_journals_and_notification_scopes_are_isolated() {
        let server = "http://127.0.0.1:8096";
        let user = "synthetic-user";
        let mut legacy_hash = DefaultHasher::new();
        server.hash(&mut legacy_hash);
        user.hash(&mut legacy_hash);
        let saved = path(server, user, None);
        assert_eq!(
            saved,
            crate::data_dir().join(format!("playback-{:016x}.json", legacy_hash.finish()))
        );
        let temporary = path(server, user, Some("selected-entry"));
        assert_ne!(temporary, saved);
        assert_eq!(temporary, path(server, user, Some("selected-entry")));
        assert_ne!(temporary, path(server, user, Some("other-entry")));
        assert_ne!(
            temporary,
            path("http://127.0.0.1:8097", user, Some("selected-entry"))
        );
        assert_ne!(
            temporary,
            path(server, "other-user", Some("selected-entry"))
        );
        let saved_queue = Queue::default();
        let temp_queue = Queue {
            journal_namespace: Some("selected-entry".into()),
            ..Queue::default()
        };
        assert!(counts(&saved_queue, server, user).get("scope").is_none());
        assert_eq!(
            counts(&temp_queue, server, user)["scope"],
            crate::local_store::digest("selected-entry")
        );
    }
}
