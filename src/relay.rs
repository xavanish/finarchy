//! Qt and mpv can log URLs. Give them only loopback references scoped to
//! one image or playback. Never accept a client-supplied upstream URL.
use crate::State;
use ring::hmac;
use std::{
    collections::HashMap,
    io::{self, Read, Write},
    net::{TcpListener, TcpStream},
    sync::{
        atomic::{AtomicBool, Ordering},
        Arc, Mutex, OnceLock,
    },
    time::{Duration, Instant},
};
use url::Url;

struct Account {
    cache: Mutex<crate::art_cache::Cache>,
    adaptive: AtomicBool,
    server: String,
    user: String,
    token: String,
    key: hmac::Key,
    valid: AtomicBool,
}

impl Account {
    fn matches(&self, state: &State) -> bool {
        state.config.server == self.server
            && state.config.user_id == self.user
            && state.token.as_ref() == Some(&self.token)
    }
}

pub struct Playback {
    account: Arc<Account>,
    first: String,
    key: hmac::Key,
    routes: Mutex<Routes>,
    valid: AtomicBool,
}

#[derive(Default)]
struct Routes {
    targets: HashMap<String, Url>,
    bytes: usize,
}

fn signature(key: &hmac::Key, value: &str) -> String {
    hmac::sign(key, value.as_bytes())
        .as_ref()
        .iter()
        .map(|b| format!("{b:02x}"))
        .collect()
}

struct Relay {
    host: String,
    agent: ureq::Agent,
    account: Mutex<Option<Arc<Account>>>,
    playing: Mutex<Option<Arc<Playback>>>,
}

static SERVER: OnceLock<Option<Relay>> = OnceLock::new();
const UNAVAILABLE: &str = "Local media service unavailable. Restart Finarchy and try again.";

fn server() -> Option<&'static Relay> {
    SERVER.get_or_init(|| {
        let listener = TcpListener::bind("127.0.0.1:0").ok()?;
        let host = listener.local_addr().ok()?.to_string();
        let agent = ureq::AgentBuilder::new().redirects(0)
            .timeout_connect(Duration::from_secs(8))
            .timeout_read(Duration::from_secs(30))
            .timeout_write(Duration::from_secs(8)).build();
        // Slow artwork must not occupy the workers accepting video seeks or
        // playlist reads. Queue only authenticated, already parsed requests.
        let (images,queue)=std::sync::mpsc::sync_channel::<(TcpStream,Request)>(16);
        let queue=Arc::new(Mutex::new(queue));
        for _ in 0..6 {
            let queue=queue.clone();
            std::thread::Builder::new().spawn(move ||loop {
                let job=queue.lock().unwrap().recv();
                let Ok((mut client,request))=job else {break};
                if let Some(relay)=server(){
                    let _=relay.send(&mut client,request);
                }
            }).ok()?;
        }
        let listener = Arc::new(listener);
        for _ in 0..6 {
            let socket = listener.clone();
            let images=images.clone();
            std::thread::Builder::new().spawn(move || {
                while let Ok((mut client, _)) = socket.accept() {
                    if client.set_read_timeout(Some(Duration::from_secs(4))).is_err()
                        || client.set_write_timeout(Some(Duration::from_secs(30))).is_err() {continue}
                    if let Some(relay) = server() {
                        if let Some(request) = relay.request(&mut client) {
                            if request.play.is_none(){
                                if let Err(e)=images.try_send((client,request)){
                                    use std::sync::mpsc::TrySendError::{Full,Disconnected};
                                    let (Full((mut client,_))|Disconnected((mut client,_)))=e;
                                    let _=client.write_all(b"HTTP/1.1 503 Busy\r\nConnection: close\r\nContent-Length: 0\r\n\r\n");
                                }
                            } else {
                                let _ = relay.send(&mut client,request);
                            }
                        } else {
                            let _ = client.write_all(b"HTTP/1.1 404 Not Found\r\nConnection: close\r\nContent-Length: 0\r\n\r\n");
                        }
                    }
                }
            }).ok()?;
        }
        Some(Relay{host,agent,account:Mutex::default(),playing:Mutex::default()})
    }).as_ref()
}

pub fn update(state: &State) {
    if !state.configured() && SERVER.get().is_none() {
        return;
    }
    let Some(relay) = server() else { return };
    let mut current = relay.account.lock().unwrap();
    if current.as_ref().is_some_and(|a| a.matches(state)) {
        return;
    }
    if let Some(old) = current.take() {
        old.valid.store(false, Ordering::Release)
    }
    stop();
    if state.configured() {
        let Ok(key) = hmac::Key::generate(hmac::HMAC_SHA256, &ring::rand::SystemRandom::new())
        else {
            return;
        };
        let settings = crate::client_settings::load(state).unwrap_or_default();
        *current = Some(Arc::new(Account {
            adaptive: AtomicBool::new(settings["artQuality"] != "High"),
            cache: Mutex::new(crate::art_cache::Cache::new(state, &settings)),
            server: state.config.server.clone(),
            user: state.config.user_id.clone(),
            token: state.token.clone().unwrap_or_default(),
            key,
            valid: AtomicBool::new(true),
        }));
    }
}

fn account_for(state: &State) -> Option<Arc<Account>> {
    server()?
        .account
        .lock()
        .unwrap()
        .as_ref()
        .filter(|a| a.matches(state))
        .cloned()
}
pub fn adaptive(state: &State) -> bool {
    account_for(state).is_some_and(|a| a.adaptive.load(Ordering::Relaxed))
}
pub fn configure(state: &State, settings: &crate::Value) {
    if let Some(account) = account_for(state) {
        account
            .adaptive
            .store(settings["artQuality"] != "High", Ordering::Relaxed);
        let mut cache = account.cache.lock().unwrap();
        let mut fresh = crate::art_cache::Cache::new(state, settings);
        fresh.generation = cache.generation + 1;
        *cache = fresh;
    }
}
pub fn cache_info(state: &State, clear: bool) -> Result<crate::Value, String> {
    let account = account_for(state).ok_or("Sign in first.")?;
    let mut cache = account.cache.lock().unwrap();
    if clear {
        cache.clear()
    }
    Ok(cache.stats())
}
pub fn image(state: &State, path: &str) -> String {
    let Some(relay) = server() else {
        return String::new();
    };
    let current = relay.account.lock().unwrap();
    let Some(account) = current.as_ref().filter(|a| a.matches(state)) else {
        return String::new();
    };
    let signature = signature(&account.key, path);
    format!("http://{}/{signature}{path}", relay.host)
}

pub fn prepare(state: &State, raw: String) -> Result<Playback, String> {
    let relay = server().ok_or(UNAVAILABLE)?;
    let account = relay
        .account
        .lock()
        .unwrap()
        .clone()
        .filter(|a| a.matches(state))
        .ok_or(UNAVAILABLE)?;
    let url = Url::parse(&raw).map_err(|_| UNAVAILABLE)?;
    let mut play = Playback {
        account,
        first: String::new(),
        key: hmac::Key::generate(hmac::HMAC_SHA256, &ring::rand::SystemRandom::new())
            .map_err(|_| UNAVAILABLE)?,
        routes: Mutex::default(),
        valid: AtomicBool::new(true),
    };
    play.first = play.register(url).ok_or(UNAVAILABLE)?;
    Ok(play)
}

pub fn activate(play: Playback) -> String {
    stop();
    let first = play.first.clone();
    *server().unwrap().playing.lock().unwrap() = Some(Arc::new(play));
    first
}

// A late dialog close cannot revoke a replacement route.
pub fn close_preview(url: &str) {
    if let Some(Some(relay)) = SERVER.get() {
        let mut slot = relay.playing.lock().unwrap();
        if slot.as_ref().is_some_and(|p| p.first == url) {
            if let Some(play) = slot.take() {
                play.valid.store(false, Ordering::Release)
            }
        }
    }
}

pub fn stop() {
    if let Some(Some(relay)) = SERVER.get() {
        if let Some(play) = relay.playing.lock().unwrap().take() {
            play.valid.store(false, Ordering::Release)
        }
    }
}

impl Playback {
    fn register(&self, url: Url) -> Option<String> {
        let ext = if url.path().to_ascii_lowercase().ends_with(".m3u8") {
            ".m3u8"
        } else if url.path().ends_with(".ts") {
            ".ts"
        } else {
            ""
        };
        // A playlist refresh or seek reuses existing references. A new play
        // of the same item always gets an independent key.
        let path = format!("/play/{}{ext}", signature(&self.key, url.as_str()));
        let mut routes = self.routes.lock().ok()?;
        if !routes.targets.contains_key(&path) {
            let size = url.as_str().len();
            if routes.targets.len() >= 32768 || routes.bytes + size > 32 * 1024 * 1024 {
                return None;
            }
            routes.bytes += size;
            routes.targets.insert(path.clone(), url);
        }
        Some(format!("http://{}{path}", server()?.host))
    }

    // Finarchy requests finite H.264/AAC MPEG-TS playlists. Reject other
    // resource mechanisms (keys, external renditions, maps) rather than
    // passing an unchecked URI through to a native media decoder.
    fn playlist(&self, base: &Url, input: &str) -> Option<String> {
        let mut lines = input.lines();
        if lines.next()?.trim() != "#EXTM3U" {
            return None;
        }
        let mut output = String::from("#EXTM3U\n");
        let prefix = base.path().rsplit_once('/')?.0;
        for line in lines.map(str::trim).filter(|l| !l.is_empty()) {
            if line.len() > 16384 || line.chars().any(char::is_control) {
                return None;
            }
            if line.starts_with('#') {
                if line.to_ascii_uppercase().contains("URI=") || line.contains(&self.account.token)
                {
                    return None;
                }
                if !matches!(
                    line.split(':').next()?,
                    "#EXTINF"
                        | "#EXT-X-VERSION"
                        | "#EXT-X-STREAM-INF"
                        | "#EXT-X-TARGETDURATION"
                        | "#EXT-X-MEDIA-SEQUENCE"
                        | "#EXT-X-PLAYLIST-TYPE"
                        | "#EXT-X-ENDLIST"
                        | "#EXT-X-INDEPENDENT-SEGMENTS"
                        | "#EXT-X-DISCONTINUITY"
                        | "#EXT-X-ALLOW-CACHE"
                        | "#EXT-X-START"
                ) {
                    if line.starts_with("#EXT") {
                        return None;
                    }
                    continue;
                }
                output.push_str(line);
            } else {
                let mut url = base.join(line).ok()?;
                let path = url.path().strip_prefix(prefix)?.strip_prefix('/')?;
                if url.origin() != base.origin()
                    || !url.username().is_empty()
                    || url.password().is_some()
                    || url.fragment().is_some()
                    || !path
                        .bytes()
                        .all(|c| c.is_ascii_alphanumeric() || b"/_-.".contains(&c))
                    || !(path == "main.m3u8" || (path.starts_with("hls") && path.ends_with(".ts")))
                {
                    return None;
                }
                let pairs: Vec<_> = url
                    .query_pairs()
                    .filter(|(k, _)| {
                        !matches!(
                            k.to_ascii_lowercase().as_str(),
                            "api_key" | "apikey" | "token" | "access_token"
                        )
                    })
                    .map(|(k, v)| (k.into_owned(), v.into_owned()))
                    .collect();
                url.set_query(None);
                if !pairs.is_empty() {
                    url.query_pairs_mut().extend_pairs(pairs);
                }
                if url.as_str().contains(&self.account.token) {
                    return None;
                }
                output.push_str(&self.register(url)?);
            }
            output.push('\n');
        }
        Some(output)
    }
}

struct Request {
    account: Arc<Account>,
    play: Option<Arc<Playback>>,
    url: Url,
    head: bool,
    range: Option<String>,
}
impl Request {
    fn valid(&self) -> bool {
        self.account.valid.load(Ordering::Acquire)
            && self
                .play
                .as_ref()
                .is_none_or(|p| p.valid.load(Ordering::Acquire))
    }
}
impl Relay {
    fn request(&self, client: &mut TcpStream) -> Option<Request> {
        let mut buf = [0; 8192];
        let mut end = 0;
        let mut headers = [httparse::EMPTY_HEADER; 48];
        let mut req = httparse::Request::new(&mut headers);
        let start = Instant::now();
        loop {
            let n = client.read(&mut buf[end..]).ok()?;
            if n == 0 || start.elapsed() > Duration::from_secs(5) {
                return None;
            }
            end += n;
            if buf[..end].windows(4).any(|s| s == b"\r\n\r\n") {
                break;
            }
        }
        if !req.parse(&buf[..end]).ok()?.is_complete() || !matches!(req.method?, "GET" | "HEAD") {
            return None;
        }
        let mut host = false;
        let mut range = None;
        for h in req.headers.iter() {
            match h.name.to_ascii_lowercase().as_str() {
                "host" if !host && h.value == self.host.as_bytes() => host = true,
                "host" | "origin" | "transfer-encoding" | "content-length" => return None,
                "range" => {
                    let value = std::str::from_utf8(h.value).ok()?;
                    let (a, b) = value.strip_prefix("bytes=")?.split_once('-')?;
                    if range.is_some()
                        || a.len() > 20
                        || b.len() > 20
                        || (a.is_empty() && b.is_empty())
                        || !a.bytes().chain(b.bytes()).all(|c| c.is_ascii_digit())
                    {
                        return None;
                    }
                    range = Some(value.to_owned());
                }
                _ => {}
            }
        }
        if !host {
            return None;
        }
        let path = req.path?;
        let head = req.method? == "HEAD";
        if path.starts_with("/play/") {
            let play = self.playing.lock().ok()?.clone()?;
            let url = play.routes.lock().ok()?.targets.get(path)?.clone();
            return Some(Request {
                account: play.account.clone(),
                play: Some(play),
                url,
                head,
                range,
            });
        }
        let (signature, tail) = path.strip_prefix('/')?.split_once('/')?;
        let artwork = tail.starts_with("Items/")
            || (tail.starts_with("Videos/")
                && tail.contains("/Trickplay/")
                && tail.contains(".jpg?mediaSourceId="));
        if signature.len() != 64 || !signature.is_ascii() || !artwork {
            return None;
        }
        let mut tag = [0; 32];
        for (i, b) in tag.iter_mut().enumerate() {
            *b = u8::from_str_radix(&signature[i * 2..i * 2 + 2], 16).ok()?
        }
        let account = self.account.lock().ok()?.clone()?;
        hmac::verify(&account.key, format!("/{tail}").as_bytes(), &tag).ok()?;
        let url = Url::parse(&format!("{}/{tail}", account.server)).ok()?;
        Some(Request {
            account,
            play: None,
            url,
            head,
            range: None,
        })
    }

    fn send(&self, client: &mut TcpStream, req: Request) -> io::Result<()> {
        let bad = b"HTTP/1.1 502 Bad Gateway\r\nConnection: close\r\nContent-Length: 0\r\n\r\n";
        let playlist = req.play.is_some() && req.url.path().to_ascii_lowercase().ends_with(".m3u8");
        let mut upstream = self
            .agent
            .request(
                if req.head && !playlist { "HEAD" } else { "GET" },
                req.url.as_str(),
            )
            .set(
                "Authorization",
                &format!("MediaBrowser Token=\"{}\"", req.account.token),
            )
            .set("Accept-Encoding", "identity");
        if let Some(range) = req.range.as_ref().filter(|_| !playlist) {
            upstream = upstream.set("Range", range)
        }
        if !req.valid() {
            return client.write_all(bad);
        }
        let cache_generation = if req.play.is_none()
            && !req.head
            && req.range.is_none()
            && req
                .url
                .query_pairs()
                .any(|(k, v)| k == "tag" && !v.is_empty())
        {
            let mut cache = req.account.cache.lock().unwrap();
            if let Some((kind, body)) = cache.get(req.url.as_str()) {
                drop(cache);
                if !req.valid() {
                    return client.write_all(bad);
                }
                write!(client,"HTTP/1.1 200 OK\r\nConnection: close\r\nCache-Control: no-store\r\nX-Content-Type-Options: nosniff\r\nContent-Type: {kind}\r\nContent-Length: {}\r\n\r\n",body.len())?;
                return client.write_all(&body);
            }
            cache.enabled().then_some(cache.generation)
        } else {
            None
        };
        let response=match upstream.call(){
            Ok(r) if matches!(r.status(),200|206) && req.valid()=>r,
            Err(ureq::Error::Status(416,_))=>return client.write_all(b"HTTP/1.1 416 Range Not Satisfiable\r\nConnection: close\r\nContent-Length: 0\r\n\r\n"),
            _=>return client.write_all(bad)
        };
        let mut headers = String::from(
            "Connection: close\r\nCache-Control: no-store\r\nX-Content-Type-Options: nosniff\r\n",
        );
        if let Some(play) = req.play.as_ref().filter(|_| playlist) {
            let mut input = String::new();
            if response
                .into_reader()
                .take(4194305)
                .read_to_string(&mut input)
                .is_err()
                || input.len() > 4194304
            {
                return client.write_all(bad);
            }
            let Some(body) = play.playlist(&req.url, &input).filter(|_| req.valid()) else {
                return client.write_all(bad);
            };
            write!(client,"HTTP/1.1 200 OK\r\n{headers}Content-Type: application/vnd.apple.mpegurl\r\nContent-Length: {}\r\n\r\n",body.len())?;
            if !req.head {
                client.write_all(body.as_bytes())?
            }
            return Ok(());
        }
        let kind = response.content_type();
        let image = req.play.is_none();
        if (image
            && !matches!(
                kind,
                "image/jpeg" | "image/png" | "image/webp" | "image/gif" | "image/avif"
            ))
            || (!image
                && !kind.starts_with("video/")
                && !matches!(
                    kind,
                    "application/octet-stream" | "application/x-matroska" | "audio/mpeg"
                ))
            || !kind
                .bytes()
                .all(|c| c.is_ascii_alphanumeric() || b"/-+.".contains(&c))
        {
            return client.write_all(bad);
        }
        if let Some(size) = response
            .header("Content-Length")
            .and_then(|v| v.parse::<u64>().ok())
        {
            if image && size > 12 * 1024 * 1024 {
                return client.write_all(bad);
            }
            headers.push_str(&format!("Content-Length: {size}\r\n"));
        }
        if let Some(range) = response
            .header("Content-Range")
            .and_then(|v| v.strip_prefix("bytes "))
            .filter(|v| v.bytes().all(|b| b.is_ascii_digit() || b"-/*".contains(&b)))
        {
            headers.push_str(&format!("Content-Range: bytes {range}\r\n"));
        }
        if response.header("Accept-Ranges") == Some("bytes") || response.status() == 206 {
            headers.push_str("Accept-Ranges: bytes\r\n")
        }
        let status = if response.status() == 206 {
            "206 Partial Content"
        } else {
            "200 OK"
        };
        write!(
            client,
            "HTTP/1.1 {status}\r\n{headers}Content-Type: {kind}\r\n\r\n"
        )?;
        if req.head {
            return Ok(());
        }
        let length = response
            .header("Content-Length")
            .and_then(|v| v.parse::<usize>().ok());
        let mut cached = cache_generation
            .filter(|_| {
                response.status() == 200
                    && response.header("Content-Range").is_none()
                    && !response.all("Cache-Control").iter().any(|v| {
                        v.split(',').any(|directive| {
                            let d = directive.trim().to_ascii_lowercase();
                            d == "no-store" || d.starts_with("no-cache") || d == "max-age=0"
                        })
                    })
                    && length.is_none_or(|n| n <= 4 << 20)
            })
            .map(|g| (g, kind.to_string(), Vec::new()));
        let mut reader =
            response
                .into_reader()
                .take(if image { 12 * 1024 * 1024 } else { u64::MAX });
        let mut buffer = [0; 65536];
        loop {
            let n = reader.read(&mut buffer)?;
            if n == 0 || !req.valid() {
                break;
            }
            client.write_all(&buffer[..n])?;
            if let Some((_, _, bytes)) = &mut cached {
                if bytes.len() + n <= 4 << 20 {
                    bytes.extend_from_slice(&buffer[..n])
                } else {
                    cached = None
                }
            }
        }
        if let Some((generation, kind, bytes)) =
            cached.filter(|(_, _, b)| req.valid() && length.is_none_or(|n| n == b.len()))
        {
            req.account
                .cache
                .lock()
                .unwrap()
                .insert(req.url.to_string(), kind, bytes, generation);
        }
        Ok(())
    }
}
