//! One cache per authenticated relay account. Compressed bytes only.
//! Anonymous spill files disappear even on crashes; no URL or token on disk.
use crate::{download, State, Value};
use std::{
    collections::VecDeque,
    fs::{File, OpenOptions},
    io::{Read, Seek, Write},
    os::unix::fs::OpenOptionsExt,
    time::{Duration, Instant},
};

enum Body {
    Memory(Vec<u8>),
    Disk(File),
}
struct Entry {
    key: String,
    kind: String,
    created: Instant,
    size: usize,
    body: Body,
}
pub struct Cache {
    entries: VecDeque<Entry>,
    memory: usize,
    disk: usize,
    memory_limit: usize,
    disk_limit: usize,
    pub generation: u64,
    hits: u64,
    misses: u64,
}

impl Cache {
    pub fn new(state: &State, settings: &Value) -> Self {
        let enabled = settings["artCache"] != false;
        Self {
            entries: VecDeque::new(),
            memory: 0,
            disk: 0,
            generation: 0,
            hits: 0,
            misses: 0,
            memory_limit: if enabled {
                (settings["artMemory"].as_u64().unwrap_or(128).min(256) as usize) << 20
            } else {
                0
            },
            disk_limit: if enabled && state.temporary.is_none() {
                (settings["artDisk"].as_u64().unwrap_or(500).min(1024) as usize) << 20
            } else {
                0
            },
        }
    }
    pub fn stats(&self) -> Value {
        serde_json::json!({"entries":self.entries.len(),"memory":self.memory,"disk":self.disk,"hits":self.hits,"misses":self.misses})
    }
    pub fn clear(&mut self) {
        self.entries.clear();
        self.memory = 0;
        self.disk = 0;
        self.hits = 0;
        self.misses = 0;
        self.generation += 1;
    }
    fn remove(&mut self, i: usize) -> Entry {
        let entry = self.entries.remove(i).unwrap();
        match entry.body {
            Body::Memory(_) => self.memory -= entry.size,
            Body::Disk(_) => self.disk -= entry.size,
        }
        entry
    }
    pub fn get(&mut self, key: &str) -> Option<(String, Vec<u8>)> {
        self.misses += 1;
        let index = self.entries.iter().position(|e| e.key == key)?;
        let mut entry = self.remove(index);
        if entry.created.elapsed() > Duration::from_secs(900) {
            return None;
        }
        let data = match &mut entry.body {
            Body::Memory(data) => {
                self.memory += entry.size;
                data.clone()
            }
            Body::Disk(file) => {
                file.rewind().ok()?;
                let mut data = vec![0; entry.size];
                file.read_exact(&mut data).ok()?;
                self.disk += entry.size;
                data
            }
        };
        let kind = entry.kind.clone();
        self.entries.push_back(entry);
        self.hits += 1;
        self.misses -= 1;
        Some((kind, data))
    }
    pub fn enabled(&self) -> bool {
        self.memory_limit + self.disk_limit > 0
    }
    pub fn insert(&mut self, key: String, kind: String, data: Vec<u8>, generation: u64) {
        let size = data.len();
        if generation != self.generation
            || size == 0
            || size > 4 << 20
            || self.entries.iter().any(|e| e.key == key)
        {
            return;
        }
        while self.entries.len() >= 1024 {
            self.remove(0);
        }
        let body = if self.memory + size <= self.memory_limit {
            self.memory += size;
            Body::Memory(data)
        } else if size <= self.disk_limit {
            while self.disk + size > self.disk_limit || self.entries.len() >= 512 {
                let Some(i) = self
                    .entries
                    .iter()
                    .position(|e| matches!(e.body, Body::Disk(_)))
                else {
                    break;
                };
                self.remove(i);
            }
            if std::fs::create_dir_all(crate::data_dir()).is_err() {
                return;
            }
            let Ok(file) = OpenOptions::new()
                .read(true)
                .write(true)
                .mode(0o600)
                .custom_flags(libc::O_TMPFILE)
                .open(crate::data_dir())
            else {
                return;
            };
            for chunk in data.chunks(256 * 1024) {
                if download::guarded(&file, chunk.len() as u64, || {
                    (&file).write_all(chunk).map_err(|_| String::new())
                })
                .is_err()
                {
                    return;
                }
            }
            self.disk += size;
            Body::Disk(file)
        } else if size <= self.memory_limit {
            while self.memory + size > self.memory_limit {
                self.remove(0);
            }
            self.memory += size;
            Body::Memory(data)
        } else {
            return;
        };
        self.entries.push_back(Entry {
            key,
            kind,
            created: Instant::now(),
            size,
            body,
        });
    }
}
