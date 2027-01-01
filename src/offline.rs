//! Managed downloads. Keep original media and a private, account-scoped
//! checkpoint together. No stream URL or credential is stored with the file.
use crate::{
    account, data_dir, json, local_store, media, notify, playback, servers, string_of, Playing,
    State, Value,
};
use serde::{Deserialize, Serialize};
use std::{
    collections::HashMap,
    fs::{self, DirBuilder, OpenOptions},
    io::Read,
    os::unix::fs::{DirBuilderExt, OpenOptionsExt},
    path::{Path, PathBuf},
    sync::{
        atomic::{AtomicBool, Ordering},
        Arc, Mutex,
    },
    time::{Duration, Instant},
};

const LIMIT: u64 = 512 * 1024;
const CAPTIONS: u64 = 10 * 1024 * 1024;
const BAD: &str = "This offline copy is missing or incomplete.";
const IO: &str = "Cannot save offline data. Check free space and permissions.";
const NETWORK: &str = "Cannot reach Jellyfin. Check your connection and sign-in.";
const CANCEL: &str = "Download cancelled.";

fn directory(state: &State) -> Result<PathBuf, String> {
    if !state.configured() || state.temporary.is_some() {
        return Err("Offline copies require a saved Jellyfin account.".into());
    }
    let c = &state.config;
    let server = if c.server_id.is_empty() {
        &c.server
    } else {
        &c.server_id
    };
    let scope = local_store::digest(&format!("{server}\0{}", c.user_id.to_ascii_lowercase()));
    Ok(data_dir().join(format!("offline-{scope}")))
}

fn folder(base: &Path, id: &str) -> Result<PathBuf, String> {
    if !media::valid_id(id) {
        return Err("Invalid download ID.".into());
    }
    Ok(base.join(local_store::digest(id)))
}

#[derive(Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
struct CopyInfo {
    version: u8,
    id: String,
    title: String,
    kind: String,
    source: String,
    bytes: u64,
    duration_ms: u64,
    audio_tracks: Vec<Value>,
    subtitles: Vec<Value>,
    default_audio: i64,
    selected_subtitle: i64,
    position_ms: u64,
    completed: bool,
    baseline: Value,
    pending: bool,
    changed_at: String,
    conflict: Option<Value>,
}

impl CopyInfo {
    fn read(path: &Path) -> Result<Self, String> {
        if !fs::symlink_metadata(path).is_ok_and(|m| m.is_dir()) {
            return Err(BAD.into());
        }
        let value = local_store::read(&path.join("item.json"), LIMIT)?.ok_or(BAD)?;
        let info: Self = serde_json::from_value(value).map_err(|_| BAD)?;
        if path.file_name() != Some(local_store::digest(&info.id).as_ref())
            || !media::valid_id(&info.id)
        {
            return Err(BAD.into());
        }
        Ok(info)
    }
    fn save(&self, path: &Path) -> Result<(), String> {
        local_store::write(
            &path.join("item.json"),
            &serde_json::to_value(self).map_err(|_| IO)?,
            LIMIT,
        )
    }
    fn intact(&self, path: &Path) -> bool {
        fs::symlink_metadata(path.join("video"))
            .is_ok_and(|m| m.is_file() && m.len() == self.bytes && self.bytes > 0)
    }
    fn entry(&self, path: &Path) -> Value {
        json!({"id":self.id,"title":self.title,"type":self.kind,"bytes":self.bytes,
               "durationMs":self.duration_ms,"positionMs":self.position_ms,"completed":self.completed,
               "pending":self.pending,"conflict":self.conflict,"intact":self.intact(path),
               "subtitleCount":self.subtitles.len(),
               "externalSubtitle":self.subtitles.iter().any(|t| t["external"] == true)})
    }
}

struct Job {
    cancel: Arc<AtomicBool>,
    summary: Value,
    started: Instant,
}

#[derive(Default)]
pub struct Library {
    jobs: Arc<Mutex<HashMap<PathBuf, Job>>>,
}

impl Library {
    fn list(&self, base: &Path) -> Result<Value, String> {
        let mut rows = Vec::new();
        if base.exists() {
            if !fs::symlink_metadata(base).is_ok_and(|m| m.is_dir()) {
                return Err(BAD.into());
            }
            for entry in fs::read_dir(base).map_err(|_| BAD)?.flatten() {
                // A killed helper can leave a large partial behind. A live
                // download locks its directory before creating any files.
                let name = entry.file_name();
                if name
                    .to_str()
                    .and_then(|n| n.strip_prefix(".partial-"))
                    .is_some_and(|s| s.len() == 32 && s.bytes().all(|c| c.is_ascii_hexdigit()))
                    && entry.file_type().is_ok_and(|t| t.is_dir())
                {
                    if let Ok(dir) = fs::File::open(entry.path()) {
                        if dir.try_lock().is_ok() && entry.path().join("video").is_file() {
                            let _ = fs::remove_dir_all(entry.path());
                        }
                    }
                    continue;
                }
                if entry.file_name().len() != 64 {
                    continue;
                }
                let path = entry.path();
                if let Ok(info) = CopyInfo::read(&path) {
                    rows.push(info.entry(&path));
                }
            }
        }
        rows.sort_by_cached_key(|r| string_of(r, "title").to_lowercase());
        // Avoid holding the worker lock during filesystem reads and sorting.
        let mut result = self.transfer_status(base, &mut rows)?;
        result["items"] = Value::Array(rows);
        Ok(result)
    }

    fn transfer_status(&self, base: &Path, rows: &mut [Value]) -> Result<Value, String> {
        let jobs = self.jobs.lock().unwrap();
        for row in rows {
            row["syncing"] =
                json!(!jobs.is_empty() && jobs.contains_key(&folder(base, &string_of(row, "id"))?));
        }
        let transfers: Vec<_> = jobs
            .iter()
            .filter(|(p, j)| p.parent() == Some(base) && j.summary.is_object())
            .map(|(_, j)| {
                let mut row = j.summary.clone();
                let elapsed = j.started.elapsed().as_secs_f64();
                if elapsed >= 1.0 {
                    let bytes = row["bytes"].as_u64().unwrap_or_default();
                    row["bytesPerSecond"] = json!((bytes as f64 / elapsed) as u64);
                }
                row["cancelling"] = json!(j.cancel.load(Ordering::Acquire));
                row
            })
            .collect();
        drop(jobs);
        // Inspect the closest existing parent before the first download.
        // Listing must not create a directory or expose a filesystem path.
        let free = base
            .ancestors()
            .find(|path| path.exists())
            .and_then(|path| fs::File::open(path).ok())
            .and_then(|file| crate::download::available(&file).ok());
        Ok(json!({"transfers":transfers,"freeBytes":free}))
    }

    pub fn request(&self, state: &mut State, p: &Value) -> Result<Value, String> {
        let base = directory(state)?;
        let action = string_of(p, "action");
        if action == "download"
            && (p
                .get("expectedServer")
                .is_some_and(|s| s != &state.config.server)
                || p.get("expectedUser")
                    .is_some_and(|u| u != &state.config.user_id))
        {
            return Err("The download account changed. Select the title again.".into());
        }
        if action == "list" {
            return self.list(&base);
        }
        if action == "transfers" {
            return self.transfer_status(&base, &mut []);
        }
        let id = string_of(p, "itemId");
        let path = folder(&base, &id)?;
        let season = if action == "download" && p.get("expectedSeason").is_some() {
            Some(
                p["expectedSeason"]
                    .as_str()
                    .filter(|v| media::valid_id(v) && v.chars().any(|c| c.is_ascii_hexdigit()))
                    .ok_or("Invalid season.")?
                    .to_owned(),
            )
        } else {
            None
        };
        let mut jobs = self.jobs.lock().unwrap();
        if let Some(job) = jobs.get(&path) {
            if action == "cancel" && job.summary.is_object() {
                job.cancel.store(true, Ordering::Release);
                return Ok(json!({}));
            }
            return Err("This title is busy. Try again shortly.".into());
        }
        if state
            .playing
            .as_ref()
            .is_some_and(|v| servers::same(&v.item_id, &id))
        {
            return Err("Stop this title first.".into());
        }
        match action.as_str() {
            "play" => return play(state, &path, p["fromStart"] == true),
            "remove" => {
                if p["confirmed"] != true {
                    return Err("Confirm removing this local copy.".into());
                }
                if CopyInfo::read(&path)?.pending {
                    return Err("Sync the watch position before removing this copy.".into());
                }
                fs::remove_dir_all(path).map_err(|_| "Could not remove the offline copy.")?;
                return Ok(json!({}));
            }
            "download" if path.exists() => return Err("Already downloaded.".into()),
            "download" | "sync" => (),
            "keepLocal" | "keepServer" if p["confirmed"] == true => (),
            _ => return Err("Unknown or unconfirmed offline action.".into()),
        }
        if jobs.len() >= 4 {
            return Err("Wait for a download or sync to finish.".into());
        }
        servers::require_credential_transport(
            &state.config.server,
            state.config.allowed_http_address(),
        )?;
        let downloading = action == "download";
        let summary = if downloading {
            json!({"id":id,"title":string_of(p,"title").chars().take(240).collect::<String>(),"bytes":0,"total":0})
        } else {
            Value::Null
        };
        let cancel = Arc::new(AtomicBool::new(false));
        jobs.insert(
            path.clone(),
            Job {
                cancel: cancel.clone(),
                summary,
                started: Instant::now(),
            },
        );
        let active = self.jobs.clone();
        let view = state.clone();
        let selected = p["subtitleIndex"].as_i64();
        view.active_downloads.fetch_add(1, Ordering::AcqRel);
        std::thread::spawn(move || {
            let result = if downloading {
                download(
                    &view,
                    &path,
                    &id,
                    selected,
                    season.as_deref(),
                    &cancel,
                    |bytes, total| {
                        if let Some(job) = active.lock().unwrap().get_mut(&path) {
                            job.summary["bytes"] = json!(bytes);
                            job.summary["total"] = json!(total);
                        }
                    },
                )
            } else {
                sync(&view, &path, &action)
            };
            active.lock().unwrap().remove(&path);
            view.active_downloads.fetch_sub(1, Ordering::AcqRel);
            notify(
                "offline.changed",
                json!({"server":view.config.server,"user":view.config.user_id,
                "itemId":id,"action":action,"error":result.as_ref().err(),"message":result.ok()}),
            );
        });
        Ok(json!({"started":true}))
    }
}

fn request(state: &State, method: &str, route: &str) -> ureq::Request {
    ureq::AgentBuilder::new()
        .redirects(0)
        .timeout_connect(Duration::from_secs(8))
        .timeout_read(Duration::from_secs(20))
        .build()
        .request(method, &format!("{}{route}", state.config.server))
        .set(
            "Authorization",
            &format!(
                "MediaBrowser Token=\"{}\"",
                state.token.as_deref().unwrap_or_default()
            ),
        )
}

fn check_user(state: &State, download: bool) -> Result<(), String> {
    let me = account::current_user(state).map_err(|_| NETWORK)?;
    if !account::matches_account(state, &me)
        || me["Policy"]["EnableMediaPlayback"] != true
        || (download && me["Policy"]["EnableContentDownloading"] != true)
    {
        return Err("This account does not have permission for this action.".into());
    }
    Ok(())
}

fn progress(user: &Value) -> Result<Value, String> {
    let ticks = user["PlaybackPositionTicks"]
        .as_u64()
        .ok_or("Missing Jellyfin watch position.")?;
    let played = user["Played"]
        .as_bool()
        .ok_or("Missing Jellyfin watched status.")?;
    Ok(
        json!({"ticks":ticks,"played":played,"count":user["PlayCount"].as_u64().unwrap_or(0),
        "date":user["LastPlayedDate"].as_str()}),
    )
}

pub(crate) fn season_episode(item: &Value, season: &str) -> bool {
    item["Type"] == "Episode"
        && item["IsFolder"] != true
        && item["IsMissing"] != true
        && item["IsVirtualItem"] != true
        && item["LocationType"] != "Virtual"
        && item["SeasonId"]
            .as_str()
            .is_some_and(|id| media::valid_id(id) && servers::same(id, season))
}

fn download(
    state: &State,
    path: &Path,
    id: &str,
    selected: Option<i64>,
    season: Option<&str>,
    cancel: &AtomicBool,
    update: impl Fn(u64, u64),
) -> Result<&'static str, String> {
    check_user(state, true)?;
    let item = servers::get(
        &format!(
            "{}/Users/{}/Items/{id}",
            state.config.server, state.config.user_id
        ),
        state,
    )?;
    if season.is_some_and(|id| !season_episode(&item, id)) {
        return Err("Episode unavailable or moved to another season.".into());
    }
    if !servers::same(&string_of(&item, "Id"), id)
        || item["CanDownload"] != true
        || item["MediaType"] != "Video"
        || !matches!(item["Type"].as_str(), Some("Movie" | "Episode"))
    {
        return Err("Jellyfin does not allow this video to be downloaded.".into());
    }
    let base = path.parent().ok_or(IO)?;
    DirBuilder::new()
        .recursive(true)
        .mode(0o700)
        .create(base)
        .map_err(|_| IO)?;
    if !fs::symlink_metadata(base).is_ok_and(|m| m.is_dir()) {
        return Err(IO.into());
    }
    let temp = base.join(format!(".partial-{}", playback::session_id()?));
    DirBuilder::new()
        .mode(0o700)
        .create(&temp)
        .map_err(|_| IO)?;
    let result = (|| {
        let guard = fs::File::open(&temp).map_err(|_| IO)?;
        guard.try_lock().map_err(|_| IO)?;
        let baseline = progress(&item["UserData"])?;
        let source = item["MediaSources"].get(0).unwrap_or(&item);
        let source_id = string_of(source, "Id");
        let streams = source
            .get("MediaStreams")
            .unwrap_or(&item["MediaStreams"])
            .as_array()
            .cloned()
            .unwrap_or_default();
        let audio = media::audio_tracks(&streams);
        let mut tracks = media::subtitle_tracks(&streams);
        let preferred =
            selected.unwrap_or_else(|| media::default_subtitle(state, id, source, &tracks));
        let mut cached = false;
        if cancel.load(Ordering::Acquire) {
            return Err(CANCEL.into());
        }
        let response = request(state, "GET", &format!("/Items/{id}/Download"))
            .call()
            .map_err(|_| NETWORK)?;
        if response.status() != 200
            || matches!(
                response.content_type(),
                "text/html" | "application/json" | "application/x-mpegurl"
            )
        {
            return Err("Jellyfin did not return an original video.".into());
        }
        let expected = response
            .header("Content-Length")
            .and_then(|v| v.parse::<u64>().ok())
            .or_else(|| source["Size"].as_u64())
            .filter(|v| *v > 0)
            .ok_or("Jellyfin did not provide a file size to verify the download.")?;
        let output = OpenOptions::new()
            .create_new(true)
            .write(true)
            .mode(0o600)
            .open(temp.join("video"))
            .map_err(|_| IO)?;
        let bytes = crate::download::copy(
            response.into_reader(),
            &output,
            Some(expected),
            LIMIT + 2 * CAPTIONS,
            || cancel.load(Ordering::Acquire),
            |n| update(n, expected),
        )?;
        if let Some(track) = tracks.iter().find(|t| {
            preferred >= 0
                && media::valid_id(&source_id)
                && t["index"] == preferred
                && t["external"] == true
                && t["text"] == true
        }) {
            let route = format!("/Videos/{id}/{source_id}/Subtitles/{preferred}/0/Stream.vtt");
            if let Some(response) = request(state, "GET", &route)
                .call()
                .ok()
                .filter(|r| r.status() == 200)
            {
                let mut raw = Vec::new();
                let read = response
                    .into_reader()
                    .take(CAPTIONS + 1)
                    .read_to_end(&mut raw);
                let text = if read.is_ok() && raw.len() as u64 <= CAPTIONS {
                    let repair = crate::client_settings::load(state).unwrap_or_default()
                        ["repairGreek"]
                        == true;
                    media::decode_caption(&raw, track, repair).ok()
                } else {
                    None
                };
                if let Some(text) =
                    text.filter(|s| s.len() as u64 <= CAPTIONS && !media::parse_vtt(s).is_empty())
                {
                    crate::download::guarded(&guard, LIMIT + CAPTIONS * 2, || {
                        local_store::write(
                            &temp.join("subtitle.json"),
                            &json!({"version":1,"text":text}),
                            CAPTIONS * 2,
                        )
                    })?;
                    cached = true;
                }
            }
        }
        let missed = tracks
            .iter()
            .any(|t| t["index"] == preferred && t["external"] == true)
            && !cached;
        tracks.retain(|t| t["external"] != true || (cached && t["index"] == preferred));
        let selected_subtitle = if missed {
            media::default_subtitle(state, id, source, &tracks)
        } else {
            preferred
        };
        let duration_ms = item["RunTimeTicks"].as_u64().unwrap_or(0) / 10000;
        let info = CopyInfo {
            version: 1,
            id: id.into(),
            kind: string_of(&item, "Type"),
            title: string_of(&crate::present_item(state, &item), "title")
                .chars()
                .take(300)
                .collect(),
            source: source_id,
            bytes,
            duration_ms,
            audio_tracks: audio,
            subtitles: tracks,
            default_audio: source["DefaultAudioStreamIndex"].as_i64().unwrap_or(-1),
            selected_subtitle,
            position_ms: baseline["ticks"].as_u64().unwrap_or(0) / 10000,
            completed: baseline["played"] == true,
            baseline,
            pending: false,
            changed_at: String::new(),
            conflict: None,
        };
        crate::download::guarded(&guard, LIMIT, || info.save(&temp))?;
        if cancel.load(Ordering::Acquire) {
            return Err(CANCEL.into());
        }
        crate::download::guarded(&guard, 0, || {
            fs::rename(&temp, path).map_err(|_| String::from(IO))
        })?;
        Ok(if missed {
            "Saved offline without the unavailable external subtitle."
        } else {
            "Ready to watch offline."
        })
    })();
    if result.is_err() {
        let _ = fs::remove_dir_all(temp);
    }
    result
}

fn play(state: &mut State, path: &Path, from_start: bool) -> Result<Value, String> {
    if state.playing.is_some() {
        return Err("Stop playback first.".into());
    }
    let info = CopyInfo::read(path)?;
    if !info.intact(path) {
        return Err(BAD.into());
    }
    let url = url::Url::from_file_path(path.join("video")).map_err(|_| BAD)?;
    let selected = crate::subtitle_choice::recalled(state, &info.id, &info.subtitles)
        .unwrap_or(info.selected_subtitle);
    let session = playback::session_id()?;
    let position = if from_start || info.position_ms >= info.duration_ms && info.duration_ms > 0 {
        0
    } else {
        info.position_ms
    };
    state.playing = Some(Playing {
        offline: true,
        item_id: info.id.clone(),
        title: info.title.clone(),
        media_source_id: info.source,
        audio_tracks: info.audio_tracks.clone(),
        subtitles: info.subtitles.clone(),
        play_session_id: session.clone(),
        runtime_ticks: info.duration_ms.saturating_mul(10000),
        series_id: None,
    });
    Ok(
        json!({"playing":true,"offline":true,"itemId":info.id,"type":info.kind,"title":info.title,
        "url":url.as_str(),"positionMs":position,"durationMs":info.duration_ms,"playSessionId":session,
        "startVolume":crate::client_settings::volume(state, &info.id),
        "reportProgress":true,"playMethod":"Offline","quality":"direct","audioTracks":info.audio_tracks,
        "playerChoices":crate::playback_choices::settings(state),
        "defaultAudioIndex":crate::playback_choices::audio(state,&info.id,&info.audio_tracks).unwrap_or(info.default_audio),
        "subtitles":info.subtitles,"selectedSubtitle":selected}),
    )
}

pub fn subtitle(state: &State, playing: &Playing, index: i64) -> Result<Value, String> {
    if !playing
        .subtitles
        .iter()
        .any(|t| t["index"] == index && t["external"] == true)
    {
        return Err(BAD.into());
    }
    let path = folder(&directory(state)?, &playing.item_id)?;
    let data = local_store::read(&path.join("subtitle.json"), CAPTIONS * 2)?.ok_or(BAD)?;
    Ok(json!({"cues":media::parse_vtt(data["text"].as_str().ok_or(BAD)?)}))
}

pub fn checkpoint(
    state: &State,
    playing: &Playing,
    sample: &playback::Sample,
    ended: bool,
) -> Result<(), String> {
    let path = folder(&directory(state)?, &playing.item_id)?;
    let mut info = CopyInfo::read(&path)?;
    let position = if ended { 0 } else { sample.position_ms };
    if !ended && position == info.position_ms {
        return Ok(());
    }
    info.position_ms = position;
    info.completed = ended;
    info.pending = true;
    info.changed_at = time::OffsetDateTime::now_utc()
        .format(&time::format_description::well_known::Rfc3339)
        .map_err(|_| IO)?;
    info.save(&path)
}

fn sync(state: &State, path: &Path, action: &str) -> Result<&'static str, String> {
    let mut info = CopyInfo::read(path)?;
    if !info.pending {
        return Ok("Already synced.");
    }
    if action == "sync" && info.conflict.is_some() {
        return Err("Choose which watch position to keep.".into());
    }
    check_user(state, false)?;
    let route = format!("/UserItems/{}/UserData", info.id);
    let current = servers::get(&format!("{}{route}", state.config.server), state)?;
    let mut remote = progress(&current)?;
    let ticks = info.position_ms.saturating_mul(10000);
    let matches = |v: &Value| v["ticks"] == ticks && v["played"] == info.completed;
    if !matches(&remote) {
        let approved = action != "sync" && info.conflict.as_ref() == Some(&remote);
        if !approved && (remote != info.baseline || action != "sync") {
            info.conflict = Some(remote);
            info.save(path)?;
            return Err(
                "Progress changed on another device. Choose which position to keep.".into(),
            );
        }
        if action == "keepServer" {
            info.position_ms = remote["ticks"].as_u64().unwrap_or(0) / 10000;
            info.completed = remote["played"] == true;
        } else {
            let mut patch = json!({"PlaybackPositionTicks":ticks,"Played":info.completed,"LastPlayedDate":info.changed_at});
            if info.completed {
                patch["PlayCount"] = json!(remote["count"].as_u64().unwrap_or(0).saturating_add(1));
            }
            let response = request(state, "POST", &route)
                .timeout(Duration::from_secs(8))
                .send_json(patch)
                .map_err(|_| NETWORK)?;
            if response.status() != 200 {
                return Err(NETWORK.into());
            }
            let reply: Value =
                serde_json::from_reader(response.into_reader().take(LIMIT)).map_err(|_| NETWORK)?;
            remote = progress(&reply)?;
            if !matches(&remote) {
                return Err("Jellyfin did not confirm the watch position.".into());
            }
        }
    }
    info.baseline = remote;
    info.pending = false;
    info.conflict = None;
    info.save(path)?;
    Ok("Offline progress synced.")
}
