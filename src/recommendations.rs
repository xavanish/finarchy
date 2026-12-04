//! Bounded, read-only account-scoped Home discovery. No external AI or history cache.
use crate::{client_settings, json, media, present_item, servers, State, Value};
use std::collections::HashSet;

fn items(state: &State, suffix: &str) -> Result<Vec<Value>, String> {
    let response = servers::get(
        &format!("{}{suffix}", state.config.server),
        state.token.as_deref(),
    )?;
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
pub fn home(state: &State) -> Result<Value, String> {
    if !state.configured() {
        return Err("Not signed in.".into());
    }
    let settings = client_settings::load(state)?;
    let user = &state.config.user_id;
    let base=format!("/Users/{user}/Items?Recursive=true&EnableUserData=true&Fields=ProductionYear,SeriesName,PrimaryImageAspectRatio&Limit=24");
    let mut result = json!({"recommended":[],"because":[],"becauseTitle":"","favorites":[],"unwatched":[],"errors":{}});
    for (name, setting, query, unwatched) in [
        (
            "favorites",
            "showFavorites",
            "&IncludeItemTypes=Movie,Series&Filters=IsFavorite&SortBy=SortName&SortOrder=Ascending",
            false,
        ),
        (
            "unwatched",
            "showUnwatched",
            "&IncludeItemTypes=Movie&IsPlayed=false&SortBy=DateCreated&SortOrder=Descending",
            true,
        ),
    ] {
        if settings[setting] == false {
            continue;
        }
        match items(state, &format!("{base}{query}")) {
            Ok(rows) => {
                let rows = rows
                    .into_iter()
                    .filter(|item| {
                        if name == "favorites" {
                            item["UserData"]["IsFavorite"] == true
                        } else {
                            item["Type"] == "Movie"
                        }
                    })
                    .collect::<Vec<_>>();
                result[name] = json!(present(state, &rows, unwatched));
            }
            Err(_) => {
                result["errors"][name] =
                    json!("This category could not be loaded. Refresh Home to try again.")
            }
        }
    }
    if settings["showRecommended"] == false && settings["showBecause"] == false {
        return Ok(result);
    }
    let watched=match items(state,&format!("/Users/{user}/Items?Recursive=true&EnableUserData=true&IncludeItemTypes=Movie,Series&IsPlayed=true&SortBy=DatePlayed&SortOrder=Descending&Limit=2")) {
        Ok(rows)=>rows.into_iter().filter(|item|usable(item,false)&&item["UserData"]["Played"]==true).take(2).collect::<Vec<_>>(),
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
    for (index, seed) in watched
        .iter()
        .take(if settings["showRecommended"] == false {
            1
        } else {
            2
        })
        .enumerate()
    {
        let id = seed["Id"].as_str().unwrap();
        let similar=match items(state,&format!("/Items/{id}/Similar?UserId={user}&Limit=24&Fields=ProductionYear,PrimaryImageAspectRatio&EnableUserData=true")) {
            Ok(rows)=>rows,
            Err(_)=>{
                result["errors"]["recommended"]=json!("Some similar-title suggestions could not be loaded. Refresh Home to try again.");
                if index==0 {result["errors"]["because"]=result["errors"]["recommended"].clone()}
                continue
            },
        };
        if index == 0 {
            result["becauseTitle"] = json!(seed["Name"]
                .as_str()
                .unwrap_or("")
                .chars()
                .take(160)
                .collect::<String>());
        }
        for item in similar {
            if !usable(&item, true) || !seen.insert(key(&item)) {
                continue;
            }
            if index == 0 && settings["showBecause"] != false && because.len() < 6 {
                because.push(present_item(state, &item));
            } else if settings["showRecommended"] != false && recommended.len() < 12 {
                recommended.push(present_item(state, &item));
            }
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
