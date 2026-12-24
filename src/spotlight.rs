//! Local Spotlight composition. Only the authenticated item's Jellyfin image
//! tags can supply candidates. Never accept a URL or model from the caller.
use crate::{json, local_store, servers, string_of, State, Value};
use serde::{Deserialize, Serialize};
use std::{
    io::Read,
    sync::Mutex,
    time::{Duration, Instant},
};
use zune_jpeg::{
    zune_core::{bytestream::ZCursor, colorspace::ColorSpace, options::DecoderOptions},
    JpegDecoder,
};

// Original PICO v3 facefinder and cascade evaluation adapted from
// https://github.com/nenadmarkus/pico/tree/7d550c78b2c31a4e1dfc5bcdfe9da013297b5cc8/rnt
// Copyright (c) 2013 Nenad Markus, MIT (see facefinder.LICENSE).
const MODEL: &[u8; 239632] = include_bytes!("facefinder.bin");

struct Preview {
    pixels: Vec<u8>,
    w: usize,
    h: usize,
}

#[derive(Clone, Copy)]
struct Face {
    x: f32,
    y: f32,
    size: f32,
    votes: usize,
    score: f32,
}

impl Preview {
    fn decode(bytes: &[u8]) -> Option<Self> {
        let options = DecoderOptions::default()
            .set_max_width(448)
            .set_max_height(300)
            .jpeg_set_max_scans(32)
            .jpeg_set_out_colorspace(ColorSpace::Luma);
        let mut decoder = JpegDecoder::new_with_options(ZCursor::new(bytes), options);
        decoder.decode_headers().ok()?;
        let info = decoder.info()?;
        let (w, h) = (info.width as usize, info.height as usize);
        if !(96..=448).contains(&w) || !(54..=300).contains(&h) || w <= h {
            return None;
        }
        let pixels = decoder.decode().ok()?;
        (pixels.len() == w * h).then_some(Self { pixels, w, h })
    }

    // Each of the 468 fixed-depth trees compares six pairs of intensity
    // samples, rejecting most windows in the first few trees.
    fn classify(&self, x: usize, y: usize, size: usize) -> Option<f32> {
        let sample = |a: u8, b: u8| {
            let shift = |v: u8| (v as i8 as isize * size as isize) >> 8;
            self.pixels
                [(y as isize + shift(a)) as usize * self.w + (x as isize + shift(b)) as usize]
        };
        let mut sum = 0.;
        let mut margin = 0.;
        for tree in MODEL[16..].as_chunks::<512>().0 {
            let mut node = 0;
            for _ in 0..6 {
                let i = node * 4;
                let bit = sample(tree[i], tree[i + 1]) <= sample(tree[i + 2], tree[i + 3]);
                node = node * 2 + 1 + usize::from(bit);
            }
            let float = |i: usize| f32::from_le_bytes(tree[i..i + 4].try_into().unwrap());
            sum += float(node * 4);
            margin = sum - float(508);
            if margin <= 0. {
                return None;
            }
        }
        Some(margin)
    }

    fn faces(&self) -> Vec<Face> {
        let mut groups: Vec<Face> = vec![];
        // Even windows keep all signed offsets (-128..127)/256 in bounds.
        let mut size = 2 * (self.h / 20).max(10);
        while size <= self.h {
            let step = (size / 12).max(2);
            let half = size / 2;
            for y in (half..=self.h - size + half).step_by(step) {
                for x in (half..=self.w - size + half).step_by(step) {
                    let Some(score) = self.classify(x, y, size) else {
                        continue;
                    };
                    let (x, y, s) = (x as f32, y as f32, size as f32);
                    if let Some(g) = groups
                        .iter_mut()
                        .find(|g| (g.x - x).abs().max((g.y - y).abs()) < g.size.min(s) * 0.4)
                    {
                        g.votes += 1;
                        g.score += score;
                        g.x += (x - g.x) / g.votes as f32;
                        g.y += (y - g.y) / g.votes as f32;
                        g.size += (s - g.size) / g.votes as f32;
                    } else if groups.len() < 96 {
                        groups.push(Face {
                            x,
                            y,
                            size: s,
                            votes: 1,
                            score,
                        });
                    }
                }
            }
            size += 2 * (size / 18).max(1);
        }
        groups.retain(|g| g.votes >= 3 && g.score >= 10.);
        groups
    }

    // Use local contrast for landscapes and illustrations, where a frontal
    // detector may find nothing. Reward detail on the side opposite the copy.
    fn composition(&self) -> Frame {
        let mut weight = 0.;
        let mut cx = 0.;
        let mut cy = 0.;
        for y in (2..self.h).step_by(2) {
            for x in (2..self.w).step_by(2) {
                let i = y * self.w + x;
                let v = self.pixels[i];
                let energy = f32::from(v.abs_diff(self.pixels[i - 2]))
                    + f32::from(v.abs_diff(self.pixels[i - 2 * self.w]));
                let detail = (energy - 8.).clamp(0., 120.);
                weight += detail;
                cx += detail * x as f32;
                cy += detail * y as f32;
            }
        }
        let (w, h) = (self.w as f32, self.h as f32);
        let detail = (4. * weight / (w * h * 30.)).min(1.);
        let (x, y) = if weight > 0. {
            (cx / weight / w, cy / weight / h)
        } else {
            (0.5, 0.5)
        };
        let faces = self.faces();
        if faces.is_empty() {
            // Err towards preserving the top of a painted figure. Avoid
            // zooming in on featureless art or text-only title cards.
            let top = (y - 0.56).clamp(0., 0.22);
            return Frame {
                top,
                bottom: (top + 1. - 0.32 * detail).min(1.),
                focus: y,
                left: x,
                score: detail * 0.45 + x * 0.55,
            };
        }
        let mut frame = Frame {
            top: 1.,
            bottom: 0.,
            focus: 0.,
            left: 1.,
            score: 0.,
        };
        let mut mass = 0.;
        for face in faces {
            let importance = face.size * face.score.sqrt();
            frame.focus += face.y / h * importance;
            mass += importance;
            frame.left = frame.left.min(((face.x - 0.55 * face.size) / w).max(0.));
            frame.top = frame.top.min(((face.y - 0.82 * face.size) / h).max(0.));
            frame.bottom = frame.bottom.max(((face.y + 0.68 * face.size) / h).min(1.));
        }
        frame.focus /= mass;
        frame.top = (frame.top - 0.04).max(0.);
        frame.bottom = (frame.bottom + 0.03).min(1.);
        frame.score = 1. + frame.left * 0.8 + detail * 0.25 - (frame.bottom - frame.top) * 0.45;
        frame
    }
}

#[derive(Serialize, Deserialize, Clone, Copy)]
struct Frame {
    top: f32,
    bottom: f32,
    focus: f32,
    left: f32,
    score: f32,
}

const CACHE_LIMIT: u64 = 64 * 1024;
static CACHE: Mutex<()> = Mutex::new(());

// Store only normalized composition and a hash of the artwork identity,
// never a URL, credential, face crop or image. Keep disk I/O off the UI.
fn cache(key: &str, update: Option<Frame>) -> Option<Frame> {
    let _guard = CACHE.lock().ok()?;
    let path = crate::data_dir().join("spotlight-v1.json");
    let mut rows: Vec<(String, Frame)> = match local_store::read(&path, CACHE_LIMIT).ok()? {
        Some(mut data) => serde_json::from_value(data["frames"].take()).ok()?,
        None => vec![],
    };
    if let Some(frame) = update {
        rows.retain(|(k, _)| k != key);
        rows.insert(0, (key.into(), frame));
        rows.truncate(128);
        local_store::write(&path, &json!({"version":1,"frames":rows}), CACHE_LIMIT).ok()?;
    }
    rows.into_iter().find(|(k, _)| k == key).map(|(_, f)| f)
}

fn tag(value: &Value) -> Option<&str> {
    value.as_str().filter(|s| {
        !s.is_empty()
            && s.len() <= 128
            && s.bytes()
                .all(|c| c.is_ascii_alphanumeric() || c == b'-' || c == b'_')
    })
}

fn fetch(
    agent: &ureq::Agent,
    url: &str,
    token: &str,
    deadline: Instant,
    limit: usize,
) -> Option<Vec<u8>> {
    let remaining = deadline.checked_duration_since(Instant::now())?;
    if remaining < Duration::from_millis(100) {
        return None;
    }
    let response = agent
        .get(url)
        .timeout(remaining.min(Duration::from_millis(1400)))
        .set("Authorization", &format!("MediaBrowser Token=\"{token}\""))
        .call()
        .ok()?;
    if response.status() != 200 {
        return None;
    }
    let mut data = Vec::new();
    response
        .into_reader()
        .take(limit as u64 + 1)
        .read_to_end(&mut data)
        .ok()?;
    (data.len() <= limit).then_some(data)
}

fn backdrop(data: &[u8]) -> Option<String> {
    let options = DecoderOptions::default()
        .set_max_width(1920)
        .set_max_height(1080)
        .jpeg_set_max_scans(32)
        .jpeg_set_out_colorspace(ColorSpace::Luma);
    let mut decoder = JpegDecoder::new_with_options(ZCursor::new(data), options);
    decoder.decode().ok()?;
    Some(format!(
        "data:image/jpeg;base64,{}",
        crate::actions::base64(data)
    ))
}

pub fn summary(state: &State, id: &str, item: &Value) -> Result<Value, String> {
    if !servers::same(id, &string_of(item, "Id"))
        || !matches!(item["Type"].as_str(), Some("Movie" | "Series"))
    {
        return Err("Unexpected Spotlight title.".into());
    }
    let server = &state.config.server;
    let token = state.token.as_deref().unwrap_or_default();
    let base = format!("{server}/Items/{id}/Images");
    let mut result = json!({"id":id,"type":item["Type"],"year":item["ProductionYear"],"logo":null,
        "overview":item["Overview"],"officialRating":item["OfficialRating"],"runtimeTicks":item["RunTimeTicks"],
        "genres":item["Genres"],"trailers":item["RemoteTrailers"]});
    let agent = ureq::AgentBuilder::new().redirects(0).build();
    let deadline = Instant::now() + Duration::from_secs(3);
    let mut best = f32::NEG_INFINITY;
    let mut selected = None;
    for (i, value) in item["BackdropImageTags"]
        .as_array()
        .into_iter()
        .flatten()
        .take(3)
        .enumerate()
    {
        let Some(t) = tag(value) else { continue };
        selected.get_or_insert((i, t));
        let key = local_store::digest(&format!(
            "{server}\n{}\n{id}\n{i}\n{t}",
            state.config.user_id
        ));
        let frame = cache(&key, None).or_else(|| {
            let url = format!(
                "{base}/Backdrop/{i}?maxWidth=384&maxHeight=256&format=Jpg&quality=85&tag={t}"
            );
            let data = fetch(&agent, &url, token, deadline, 256 * 1024)?;
            let frame = Preview::decode(&data)?.composition();
            cache(&key, Some(frame));
            Some(frame)
        });
        if let Some(frame) = frame.filter(|f| f.score > best) {
            best = frame.score;
            result["frame"] = json!(frame);
            selected = Some((i, t));
        }
    }
    // Keep credentials in the header, including the full-size and fallback
    // requests. Never hand a network URL to the Spotlight image decoder.
    let deadline = Instant::now() + Duration::from_secs(3);
    let load = |path: &str, t: &str| {
        let url =
            format!("{base}/{path}?maxWidth=1920&maxHeight=1080&format=Jpg&quality=92&tag={t}");
        backdrop(&fetch(&agent, &url, token, deadline, 2 * 1024 * 1024)?)
    };
    let image = selected.and_then(|(i, t)| load(&format!("Backdrop/{i}"), t));
    result["backdrop"] = json!(image.or_else(|| {
        result.as_object_mut()?.remove("frame");
        load("Thumb", tag(&item["ImageTags"]["Thumb"])?)
    }));
    if let Some(t) = tag(&item["ImageTags"]["Logo"]) {
        let url = format!("{base}/Logo?maxWidth=800&maxHeight=240&format=Png&tag={t}");
        if let Some(bytes) = fetch(&agent, &url, token, deadline, 512 * 1024)
            .filter(|data| crate::branding::valid_png(data))
        {
            result["logo"] = json!(format!(
                "data:image/png;base64,{}",
                crate::actions::base64(&bytes)
            ));
        }
    }
    Ok(result)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn flat_backdrops_keep_the_full_frame() {
        let frame = Preview {
            w: 193,
            h: 111,
            pixels: vec![125; 193 * 111],
        }
        .composition();
        assert_eq!((frame.top, frame.bottom, frame.focus), (0., 1., 0.5));
        assert!(Preview::decode(b"not jpeg").is_none());
    }

    #[test]
    fn detail_on_the_right_scores_above_the_same_art_behind_text() {
        let mut preview =
            Preview::decode(include_bytes!("../tests/spotlight-stripes.jpg")).unwrap();
        let right = preview.composition();
        preview.pixels.reverse();
        let left = preview.composition();
        assert!(right.score > left.score && right.left > 0.6 && left.left < 0.4);
    }
}
