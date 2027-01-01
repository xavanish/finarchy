//! Bounded, read-only account-scoped Home discovery. No external AI or history cache.
use crate::{client_settings, json, media, present_item, servers, State, Value};
use std::collections::HashSet;

fn items(state: &State, suffix: &str) -> Result<Vec<Value>, String> {
    let response = servers::get(&format!("{}{suffix}", state.config.server), state)?;
    response["Items"]
        .as_array()
        .map(|rows| rows.iter().take(48).cloned().collect())
        .ok_or_else(|| "Jellyfin returned an invalid discovery list.".into())
}
fn key(item: &Value) -> String {
    item["Id"]
        .as_str()
        .unwrap_or("")
        .replace('-', "")
        .to_ascii_lowercase()
}
fn usable(item: &Value, unwatched: bool) -> bool {
    item["Id"].as_str().is_some_and(media::valid_id)
        && matches!(item["Type"].as_str(), Some("Movie" | "Series"))
        && (!unwatched || item["UserData"]["Played"].as_bool() == Some(false))
}
fn present(state: &State, rows: &[Value], unwatched: bool) -> Vec<Value> {
    let mut seen = HashSet::new();
    rows.iter()
        .filter(|item| usable(item, unwatched) && seen.insert(key(item)))
        .take(12)
        .map(|item| present_item(state, item))
        .collect()
}
const DAY: i64 = 86_400;
fn now() -> i64 {
    time::OffsetDateTime::now_utc().unix_timestamp()
}
pub fn timestamp(value: &Value) -> Option<i64> {
    time::OffsetDateTime::parse(
        value.as_str()?,
        &time::format_description::well_known::Rfc3339,
    )
    .ok()
    .map(|d| d.unix_timestamp())
}
pub fn new_episode(item: &Value) -> bool {
    let today = now();
    let premiere = timestamp(&item["PremiereDate"]);
    if premiere.is_some_and(|date| date > today) {
        return false;
    }
    [premiere, timestamp(&item["DateCreated"])]
        .into_iter()
        .flatten()
        .any(|date| (today - 30 * DAY..=today).contains(&date))
}
fn available(item: &Value) -> bool {
    item["IsMissing"] != true
        && item["IsVirtualItem"] != true
        && item["UserData"]["PlaybackPositionTicks"]
            .as_u64()
            .unwrap_or_default()
            == 0
}
pub fn home(state: &State) -> Result<Value, String> {
    if !state.configured() {
        return Err("Not signed in.".into());
    }
    let settings = client_settings::load(state)?;
    let user = &state.config.user_id;
    let base=format!("/Users/{user}/Items?Recursive=true&EnableUserData=true&Fields=ProductionYear,SeriesName,PrimaryImageAspectRatio&Limit=24");
    let mut result = json!({"recommended":[],"because":[],"becauseTitle":"","favorites":[],"unwatched":[],"released":[],"rediscover":[],"errors":{}});
    let today = now();
    let date = |t| {
        time::OffsetDateTime::from_unix_timestamp(t)
            .unwrap()
            .format(&time::format_description::well_known::Rfc3339)
            .unwrap()
    };
    let releases=format!("&IncludeItemTypes=Movie,Series&SortBy=PremiereDate&SortOrder=Descending&MinPremiereDate={}&MaxPremiereDate={}",date(today-90*DAY),date(today));
    let queries = [
        (
            "favorites",
            "showFavorites",
            "&IncludeItemTypes=Movie,Series&Filters=IsFavorite&SortBy=SortName&SortOrder=Ascending",
        ),
        (
            "unwatched",
            "showUnwatched",
            "&IncludeItemTypes=Movie&IsPlayed=false&SortBy=DateCreated&SortOrder=Descending",
        ),
        ("released", "showReleased", releases.as_str()),
        (
            "rediscover",
            "showRediscover",
            "&IncludeItemTypes=Movie,Series&IsPlayed=true&SortBy=DatePlayed&SortOrder=Ascending",
        ),
    ];
    let enabled: Vec<_> = queries
        .into_iter()
        .filter(|(_, flag, _)| settings[*flag] != false)
        .collect();
    // Keep optional discovery bounded even when all categories are enabled.
    let workers = settings["libraryWorkers"].as_u64().unwrap_or(3).clamp(1, 2) as usize;
    for batch in enabled.chunks(workers) {
        std::thread::scope(|scope| {
            let jobs: Vec<_> = batch
                .iter()
                .map(|&(name, _, query)| {
                    let path = format!("{base}{query}");
                    (name, scope.spawn(move || items(state, &path)))
                })
                .collect();
            for (name, job) in jobs {
                let Ok(Ok(mut rows)) = job.join() else {
                    result["errors"][name] =
                        json!("This category could not be loaded. Refresh Home to try again.");
                    continue;
                };
                rows.retain(|item| match name {
                    "favorites" => item["UserData"]["IsFavorite"] == true,
                    "unwatched" => item["Type"] == "Movie",
                    "released" => {
                        item["IsMissing"] != true
                            && item["IsVirtualItem"] != true
                            && timestamp(&item["PremiereDate"])
                                .is_some_and(|t| (today - 90 * DAY..=today).contains(&t))
                    }
                    "rediscover" => {
                        available(item)
                            && item["UserData"]["Played"] == true
                            && timestamp(&item["UserData"]["LastPlayedDate"])
                                .is_some_and(|t| (1..=today - 180 * DAY).contains(&t))
                    }
                    _ => false,
                });
                if name == "released" {
                    rows.sort_by_key(|item| std::cmp::Reverse(timestamp(&item["PremiereDate"])));
                }
                result[name] = json!(present(state, &rows, name == "unwatched"));
            }
        });
    }
    if settings["showRecommended"] == false && settings["showBecause"] == false {
        return Ok(result);
    }
    let mut seeds = HashSet::new();
    let watched=match items(state,&format!("/Users/{user}/Items?Recursive=true&EnableUserData=true&IncludeItemTypes=Movie,Series&IsPlayed=true&SortBy=DatePlayed&SortOrder=Descending&Limit=12")) {
        Ok(rows)=>rows.into_iter().filter(|item|usable(item,false)&&item["UserData"]["Played"]==true&&seeds.insert(key(item))).take(2).collect::<Vec<_>>(),
        Err(_)=>{
            result["errors"]["recommended"]=json!("Viewing history could not be loaded. Refresh Home to try again.");
            result["errors"]["because"]=result["errors"]["recommended"].clone();
            return Ok(result)
        },
    };
    if watched.is_empty() {
        result["recommendationNote"] =
            json!("Watch a movie or show to get suggestions based on your history.");
        return Ok(result);
    }
    let mut seen: HashSet<String> = watched.iter().map(key).collect();
    let mut recommended = Vec::new();
    let mut because = Vec::new();
    let mut pools = Vec::new();
    let mut failed = false;
    for seed in &watched {
        let id = seed["Id"].as_str().unwrap();
        let Ok(rows)=items(state,&format!("/Items/{id}/Similar?UserId={user}&Limit=24&Fields=ProductionYear,PrimaryImageAspectRatio&EnableUserData=true")) else {
            failed=true;
            continue;
        };
        let mut pool = Vec::new();
        for item in rows {
            if usable(&item, true) && available(&item) && seen.insert(key(&item)) {
                pool.push(item);
            }
        }
        if pool.is_empty() {
            continue;
        }
        if because.is_empty() && settings["showBecause"] != false {
            result["becauseTitle"] = json!(seed["Name"]
                .as_str()
                .unwrap_or("")
                .chars()
                .take(160)
                .collect::<String>());
            because.extend(
                pool.drain(..pool.len().min(6))
                    .map(|item| present_item(state, &item)),
            );
        }
        if settings["showRecommended"] == false {
            break;
        }
        pools.push(pool.into_iter());
    }
    // Alternate seeds so a long first list cannot crowd out the second.
    while recommended.len() < 12 {
        let before = recommended.len();
        for pool in &mut pools {
            if let Some(item) = pool.next() {
                recommended.push(present_item(state, &item));
            }
            if recommended.len() == 12 {
                break;
            }
        }
        if recommended.len() == before {
            break;
        }
    }
    if failed {
        let message =
            json!("Some similar-title suggestions could not be loaded. Refresh Home to try again.");
        if settings["showRecommended"] != false {
            result["errors"]["recommended"] = message.clone();
        }
        if because.is_empty() && settings["showBecause"] != false {
            result["errors"]["because"] = message;
        }
    }
    result["recommended"] = json!(recommended);
    result["because"] = json!(because);
    if result["recommended"].as_array().is_some_and(Vec::is_empty)
        && result["because"].as_array().is_some_and(Vec::is_empty)
        && result["errors"]["recommended"].is_null()
    {
        result["recommendationNote"] =
            json!("No unwatched similar titles were found in your accessible libraries.");
    }
    Ok(result)
}
