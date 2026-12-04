//! Bounded private JSON for connection profiles and the local new-media inbox.
use serde_json::Value;
use std::{
    fs,
    io::{Read, Write},
    path::Path,
};

pub fn read(path: &Path, limit: u64) -> Result<Option<Value>, String> {
    let metadata = match fs::symlink_metadata(path) {
        Ok(value) => value,
        Err(error) if error.kind() == std::io::ErrorKind::NotFound => return Ok(None),
        Err(_) => return Err("Cannot inspect local Finarchy data.".into()),
    };
    if !metadata.is_file() || metadata.len() > limit {
        return Err(
            "Local Finarchy data is not a regular bounded file; it was not replaced.".into(),
        );
    }
    let mut bytes = Vec::new();
    fs::File::open(path)
        .map_err(|_| "Cannot open local Finarchy data.")?
        .take(limit + 1)
        .read_to_end(&mut bytes)
        .map_err(|_| "Cannot read local Finarchy data.")?;
    if bytes.len() as u64 > limit {
        return Err("Local Finarchy data exceeds its limit.".into());
    }
    let value: Value = serde_json::from_slice(&bytes)
        .map_err(|_| "Local Finarchy data is corrupt; it was not replaced.")?;
    if value["version"] != 1 {
        return Err("Unsupported local Finarchy data version; it was not replaced.".into());
    }
    Ok(Some(value))
}

pub fn write(path: &Path, value: &Value, limit: u64) -> Result<(), String> {
    // Refuse corrupt, future or symlink destinations, including on writes.
    read(path, limit)?;
    let bytes = serde_json::to_vec(value).map_err(|_| "Cannot encode local data.")?;
    if bytes.len() as u64 > limit {
        return Err("Local Finarchy data exceeds its limit.".into());
    }
    let parent = path.parent().ok_or("Missing local data directory.")?;
    let mut builder = fs::DirBuilder::new();
    builder.recursive(true);
    #[cfg(unix)]
    {
        use std::os::unix::fs::DirBuilderExt;
        builder.mode(0o700);
    }
    builder
        .create(parent)
        .map_err(|_| "Cannot create local data directory.")?;
    let nonce = std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .map_err(|_| "Invalid clock.")?
        .as_nanos();
    let temporary = parent.join(format!(".finarchy-{}-{nonce}.tmp", std::process::id()));
    let result = (|| {
        let mut options = fs::OpenOptions::new();
        options.write(true).create_new(true);
        #[cfg(unix)]
        {
            use std::os::unix::fs::OpenOptionsExt;
            options.mode(0o600);
        }
        let mut file = options
            .open(&temporary)
            .map_err(|_| "Cannot create private local data.")?;
        file.write_all(&bytes)
            .and_then(|_| file.sync_all())
            .map_err(|_| "Cannot save local data.")?;
        fs::rename(&temporary, path).map_err(|_| "Cannot publish local data.")?;
        Ok(())
    })();
    if result.is_err() {
        let _ = fs::remove_file(temporary);
    }
    result
}

pub fn digest(raw: &str) -> String {
    ring::digest::digest(&ring::digest::SHA256, raw.as_bytes())
        .as_ref()
        .iter()
        .map(|b| format!("{b:02x}"))
        .collect()
}
