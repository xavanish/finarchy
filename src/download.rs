//! Shared limits for both managed offline copies and user-selected files.
use std::{
    fs::File,
    io::{Read, Write},
    os::fd::AsRawFd,
    sync::Mutex,
};

const GIB: u64 = 1 << 30;
const MAX_VIDEO: u64 = 32 * GIB;
const RESERVE: u64 = 2 * GIB;
const TOO_LARGE: &str = "This video exceeds Finarchy’s 32 GiB download limit.";
const LOW: &str = "Download stopped to keep 2 GiB free. Free up space and try again.";
const UNKNOWN: &str = "Cannot verify free space on the download drive.";
const LENGTH: &str = "Download size does not match the expected size.";
const CHUNK: usize = 256 * 1024;
static WRITER: Mutex<()> = Mutex::new(());

pub(crate) fn available(file: &File) -> Result<u64, String> {
    let mut stats = std::mem::MaybeUninit::<libc::statvfs>::uninit();
    // SAFETY: the open destination descriptor remains borrowed throughout.
    // fstatvfs initializes the output structure only on success.
    let stats = unsafe {
        if libc::fstatvfs(file.as_raw_fd(), stats.as_mut_ptr()) != 0 {
            return Err(UNKNOWN.into());
        }
        stats.assume_init()
    };
    // Use blocks available to this user, excluding filesystem reservations.
    if stats.f_frsize == 0 {
        return Err(UNKNOWN.into());
    }
    stats
        .f_bavail
        .checked_mul(stats.f_frsize)
        .ok_or_else(|| UNKNOWN.into())
}

fn check(free: u64, needed: u64) -> Result<(), String> {
    if free < RESERVE.saturating_add(needed) {
        return Err(LOW.into());
    }
    Ok(())
}

// Keep concurrent Finarchy writers from spending the same free space. Never
// hold this lock while waiting for the server, cancellation or UI callbacks.
pub fn guarded<T>(
    file: &File,
    needed: u64,
    write: impl FnOnce() -> Result<T, String>,
) -> Result<T, String> {
    let _lock = WRITER.lock().map_err(|_| UNKNOWN)?;
    check(available(file)?, needed)?;
    write()
}

pub fn copy(
    input: impl Read,
    file: &File,
    expected: Option<u64>,
    extra: u64,
    cancelled: impl Fn() -> bool,
    progress: impl Fn(u64),
) -> Result<u64, String> {
    let total = transfer(input, expected, cancelled, progress, |pending, chunk| {
        guarded(file, pending.saturating_add(extra), || {
            let mut writer = file;
            writer
                .write_all(chunk)
                .map_err(|_| "Cannot save download. Check free space and permissions.".into())
        })
    })?;
    file.sync_all()
        .map_err(|_| "Cannot finish saving the download.")?;
    check(available(file)?, extra)?;
    Ok(total)
}

fn transfer(
    mut input: impl Read,
    expected: Option<u64>,
    cancelled: impl Fn() -> bool,
    progress: impl Fn(u64),
    mut write: impl FnMut(u64, &[u8]) -> Result<(), String>,
) -> Result<u64, String> {
    if expected.is_some_and(|size| size > MAX_VIDEO) {
        return Err(TOO_LARGE.into());
    }
    write(expected.unwrap_or(0), &[])?;
    let mut buffer = vec![0; CHUNK];
    let mut total = 0u64;
    loop {
        if cancelled() {
            return Err("Download cancelled.".into());
        }
        let n = input
            .read(&mut buffer)
            .map_err(|_| "Download interrupted. Try again.")?;
        if n == 0 {
            break;
        }
        if cancelled() {
            return Err("Download cancelled.".into());
        }
        let next = total + n as u64;
        if next > MAX_VIDEO {
            return Err(TOO_LARGE.into());
        }
        if expected.is_some_and(|size| next > size) {
            return Err(LENGTH.into());
        }
        write(expected.unwrap_or(next) - total, &buffer[..n])?;
        total = next;
        progress(total);
    }
    if total == 0 || expected.is_some_and(|size| total != size) {
        return Err(LENGTH.into());
    }
    Ok(total)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn refuses_oversized_declarations_before_reading() {
        for size in [MAX_VIDEO + 1, u64::MAX] {
            assert_eq!(
                transfer(&[][..], Some(size), || false, |_| {}, |_, _| panic!()).unwrap_err(),
                TOO_LARGE
            );
        }
    }

    #[test]
    fn preflight_preserves_reserve_and_detects_unknown_space() {
        assert!(check(RESERVE + MAX_VIDEO, MAX_VIDEO).is_ok());
        assert_eq!(check(RESERVE + 15, 16).unwrap_err(), LOW);
        assert!(check(0, 0).is_err());
        assert_eq!(
            transfer(
                &[1][..],
                Some(1),
                || false,
                |_| {},
                |_, _| Err(UNKNOWN.into())
            )
            .unwrap_err(),
            UNKNOWN
        );
    }

    #[test]
    fn stops_before_next_write_when_space_drops() {
        let data = vec![1; CHUNK + 1];
        for expected in [None, Some(data.len() as u64)] {
            let mut written = 0;
            let result = transfer(
                &data[..],
                expected,
                || false,
                |_| {},
                |needed, chunk| {
                    let free = if written == 0 {
                        RESERVE + data.len() as u64
                    } else {
                        RESERVE
                    };
                    check(free, needed)?;
                    written += chunk.len();
                    Ok(())
                },
            );
            assert_eq!(result.unwrap_err(), LOW);
            assert_eq!(written, CHUNK);
        }
    }

    #[test]
    fn rejects_false_lengths_and_accepts_bounded_unknown_length() {
        for expected in [Some(1), Some(3)] {
            assert_eq!(
                transfer(&[1, 2][..], expected, || false, |_| {}, |_, _| Ok(())).unwrap_err(),
                LENGTH
            );
        }
        assert!(transfer(&[1, 2][..], None, || false, |_| {}, |_, _| Ok(())).is_ok());
    }
}
