//! A single account-scoped snapshot. Never persist history or infer actual
//! time spent watching from Jellyfin's per-item last-played timestamps.
use crate::{account, json, media, recommendations, servers, State, Value};
use std::collections::{BTreeMap, HashMap, HashSet};

const DAY: i64 = 86400;
const LIMIT: usize = 250;
const ERROR: &str = "Could not load viewing insights. Check your connection and account access.";

fn label(value: &Value, max: usize) -> String {
    value
        .as_str()
        .unwrap_or_default()
        .trim()
        .chars()
        .filter(|c| !c.is_control())
        .take(max)
        .collect()
}
fn key(value: &Value) -> Option<String> {
    let id = value
        .as_str()
        .filter(|v| media::valid_id(v))?
        .replace('-', "")
        .to_ascii_lowercase();
    (!id.is_empty()).then_some(id)
}

type Counts = BTreeMap<String, (String, usize)>;
fn count(map: &mut Counts, key: String, title: String) {
    map.entry(key).or_insert((title, 0)).1 += 1;
}
fn top(map: Counts) -> Vec<Value> {
    let mut entries: Vec<_> = map.into_values().collect();
    entries.sort_by(|a, b| b.1.cmp(&a.1).then_with(|| a.0.cmp(&b.0)));
    entries
        .into_iter()
        .take(5)
        .map(|(name, count)| json!({"name":name,"count":count}))
        .collect()
}

fn summary(rows: &[(i64, &Value)], today: i64, days: usize) -> Value {
    let mut activity = vec![0usize; days];
    let mut movies = 0;
    let mut episodes = 0;
    let mut favorites = 0;
    let mut unknown = 0;
    let mut ticks = 0;
    let mut genres = Counts::new();
    let mut shows = Counts::new();
    let mut recent = Vec::new();
    for &(when, item) in rows {
        let age = (today - when.div_euclid(DAY)) as usize;
        if age >= days {
            break;
        }
        activity[days - 1 - age] += 1;
        let episode = item["Type"] == "Episode";
        let series = label(&item["SeriesName"], 100);
        if episode {
            episodes += 1;
            if let Some(id) = key(&item["SeriesId"]).filter(|_| !series.is_empty()) {
                count(&mut shows, id, series.clone());
            }
        } else {
            movies += 1
        }
        if item["UserData"]["IsFavorite"] == true {
            favorites += 1;
        }
        if let Some(runtime) = item["RunTimeTicks"]
            .as_u64()
            .filter(|r| (1..=864_000_000_000).contains(r))
        {
            ticks += runtime;
        } else {
            unknown += 1
        }
        let mut seen = HashSet::new();
        for g in item["Genres"].as_array().into_iter().flatten().take(12) {
            let name = label(g, 64);
            let normalized = name.to_lowercase();
            if !name.is_empty() && seen.insert(normalized.clone()) {
                count(&mut genres, normalized, name);
            }
        }
        if recent.len() < 12 {
            let name = label(&item["Name"], 140);
            if !name.is_empty() {
                let title = if episode && !series.is_empty() {
                    format!("{series} · {name}")
                } else {
                    name
                };
                recent
                    .push(json!({"id":item["Id"],"type":item["Type"],"title":title,"daysAgo":age}));
            }
        }
    }
    json!({"days":days,"movies":movies,"episodes":episodes,"favorites":favorites,
        "runtimeMinutes":ticks/600_000_000,"unknownRuntime":unknown,
        "activeDays":activity.iter().filter(|n|**n>0).count(),"activity":activity,
        "genres":top(genres),"series":top(shows),"recent":recent})
}

fn snapshot(response: &Value, now: i64) -> Result<Value, String> {
    let items = response["Items"].as_array().ok_or(ERROR)?;
    let mut latest = HashMap::new();
    let today = now.div_euclid(DAY);
    for item in items.iter().take(LIMIT) {
        if !matches!(item["Type"].as_str(), Some("Movie" | "Episode"))
            || item["UserData"]["Played"] != true
            || item["IsVirtualItem"] == true
            || item["IsMissing"] == true
            || item["LocationType"] == "Virtual"
        {
            continue;
        }
        let Some(id) = key(&item["Id"]) else { continue };
        let Some(when) = recommendations::timestamp(&item["UserData"]["LastPlayedDate"]) else {
            continue;
        };
        if when > now || today - when.div_euclid(DAY) >= 90 {
            continue;
        }
        let entry = latest.entry(id).or_insert((when, item));
        if when > entry.0 {
            *entry = (when, item)
        }
    }
    let mut rows: Vec<_> = latest.into_values().collect();
    rows.sort_by(|a, b| {
        b.0.cmp(&a.0)
            .then_with(|| a.1["Id"].as_str().cmp(&b.1["Id"].as_str()))
    });
    let periods = [7, 30, 90].map(|days| summary(&rows, today, days));
    Ok(json!({"periods":periods,"limited":items.len()>=LIMIT}))
}

pub fn insights(state: &State, params: &Value) -> Result<Value, String> {
    if !params.as_object().is_some_and(|p| p.is_empty())
        || !state.configured()
        || !media::valid_id(&state.config.user_id)
        || state.playing.is_some()
    {
        return Err(ERROR.into());
    }
    let user = account::current_user(state).map_err(|_| ERROR)?;
    if !account::matches_account(state, &user) || user["Policy"]["EnableMediaPlayback"] != true {
        return Err(ERROR.into());
    }
    let query=format!("Recursive=true&IncludeItemTypes=Movie,Episode&IsPlayed=true&SortBy=DatePlayed&SortOrder=Descending&EnableUserData=true&EnableImages=false&Fields=Genres&Limit={LIMIT}");
    let response = servers::media_list(state, &query).map_err(|_| ERROR)?;
    snapshot(&response, time::OffsetDateTime::now_utc().unix_timestamp())
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn utc_calendar_windows_and_replays() {
        let now = 100 * DAY + 60;
        let movie = |id: &str, age: i64| {
            json!({"Id":id,"Type":"Movie","Name":"test",
            "UserData":{"Played":true,"LastPlayedDate":time::OffsetDateTime::from_unix_timestamp((100-age)*DAY).unwrap().format(&time::format_description::well_known::Rfc3339).unwrap()}})
        };
        let result = snapshot(
            &json!({"Items":[movie("a-b",20),movie("AB",0),movie("b",6),
            movie("c",7),movie("d",29),movie("e",30),movie("f",89),movie("aa",90),movie("cc",-1)]}),
            now,
        )
        .unwrap();
        let p = &result["periods"];
        assert_eq!(p[0]["activity"], json!([1, 0, 0, 0, 0, 0, 1]));
        assert_eq!(p[1]["movies"], 4);
        assert_eq!(p[2]["movies"], 6);
        assert_eq!(p[2]["unknownRuntime"], 6);
    }
}
