//! Build a bounded playback timeline from the item already checked for play.
//! Only generated image paths enter the account-scoped artwork relay.
use crate::{json, media, relay, servers, State, Value};

fn sheet(info: &Value) -> Option<(u64, u64, u64, u64, u64, u64)> {
    let field = |key: &str, max| info[key].as_u64().filter(|v| (1..=max).contains(v));
    let width = field("Width", 640)?;
    let height = field("Height", 640)?;
    let cols = field("TileWidth", 32)?;
    let rows = field("TileHeight", 32)?;
    let count = field("ThumbnailCount", 100_000)?;
    let interval = field("Interval", 120_000)?;
    (width * cols <= 4096
        && height * rows <= 4096
        && width * height * cols * rows <= 8_388_608
        && interval >= 250
        && count.div_ceil(cols * rows) <= 128)
        .then_some((width, height, cols, rows, count, interval))
}

pub fn build(state: &State, item: &Value, source: &Value, id: &str, duration: u64) -> Value {
    if duration == 0 || !media::valid_id(id) {
        return Value::Null;
    }
    let source_id = source["Id"].as_str().filter(|v| media::valid_id(v));
    let mut chapters = Vec::new();
    // Item-level chapter timestamps belong to the primary edition only.
    if item["MediaSources"][0]["Id"] == source["Id"] || !item["MediaSources"].is_array() {
        for (index, chapter) in item["Chapters"]
            .as_array()
            .into_iter()
            .flatten()
            .take(128)
            .enumerate()
        {
            let Some(ms) = chapter["StartPositionTicks"].as_u64().map(|t| t / 10000) else {
                continue;
            };
            if ms >= duration
                || chapters
                    .last()
                    .is_some_and(|c: &Value| c["ms"].as_u64() >= Some(ms))
            {
                continue;
            }
            let title: String = chapter["Name"]
                .as_str()
                .unwrap_or("")
                .trim()
                .chars()
                .take(120)
                .collect();
            let image = chapter["ImageTag"]
                .as_str()
                .filter(|s| !s.is_empty())
                .map(|_| {
                    relay::image(
                        state,
                        &format!("/Items/{id}/Images/Chapter/{index}?maxWidth=320&quality=80"),
                    )
                });
            chapters.push(json!({"ms":ms,"name":title,"image":image}));
        }
    }
    let trickplay = source_id.and_then(|sid| {
        let (_,sizes)=item["Trickplay"].as_object()?.iter().take(32)
            .find(|(key,_)|media::valid_id(key) && servers::same(key,sid))?;
        let (width,height,cols,rows,count,interval)=sizes.as_object()?.iter().take(16)
            .filter_map(|(key,info)|sheet(info).filter(|s|key.parse::<u64>()==Ok(s.0)))
            .min_by_key(|s|s.0.abs_diff(240))?;
        let urls:Vec<_>=(0..count.div_ceil(cols*rows)).map(|n|
            relay::image(state,&format!("/Videos/{id}/Trickplay/{width}/{n}.jpg?mediaSourceId={sid}"))).collect();
        Some(json!({"width":width,"height":height,"cols":cols,"rows":rows,"count":count,"interval":interval,"urls":urls}))
    });
    json!({"chapters":chapters,"trickplay":trickplay})
}
