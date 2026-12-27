//! Details use the signed-in library only. Never return raw source paths,
//! trailer URLs from local media metadata, or unverified edition choices.
use crate::{account, media, present_item, relay, servers, string_of, State, Value};
use serde_json::json;
use std::collections::HashSet;

pub fn source<'a>(item: &'a Value, params: &Value) -> Result<&'a Value, String> {
    let sources = item["MediaSources"]
        .as_array()
        .map(Vec::as_slice)
        .unwrap_or_default();
    let Some(choice) = params.get("editionId") else {
        return Ok(sources.first().unwrap_or(item));
    };
    let id = choice
        .as_str()
        .filter(|v| media::valid_id(v))
        .ok_or("Invalid edition.")?;
    let mut matching = sources.iter().filter(|s| s["Id"] == id);
    let source = matching
        .next()
        .ok_or("This edition is no longer available. Refresh details.")?;
    if matching.next().is_some()
        || source["IsInfiniteStream"] == true
        || source["RequiresOpening"] == true
    {
        return Err("This edition is unavailable.".into());
    }
    Ok(source)
}

fn logo(state: &State, item: &Value) -> Option<String> {
    let (owner, tag) = if let Some(tag) = item["ImageTags"]["Logo"].as_str() {
        (item["Id"].as_str()?, tag)
    } else {
        (
            item["ParentLogoItemId"].as_str()?,
            item["ParentLogoImageTag"].as_str()?,
        )
    };
    if !media::valid_id(owner)
        || tag.is_empty()
        || tag.len() > 128
        || !tag
            .bytes()
            .all(|c| c.is_ascii_alphanumeric() || matches!(c, b'-' | b'_'))
    {
        return None;
    }
    Some(relay::image(
        state,
        &format!("/Items/{owner}/Images/Logo?maxWidth=800&maxHeight=320&quality=95&tag={tag}"),
    ))
}

pub fn decorate(state: &State, item: &Value, active: &Value, out: &mut Value) {
    out["logo"] = json!(logo(state, item));
    out["localTrailer"] = json!(item["LocalTrailerCount"].as_u64().unwrap_or(0) > 0);
    // Generic Jellyfin community and critic scores have no reliable attribution.
    let mut ratings = vec![];
    for (name, key, max) in [
        ("IMDb", "Imdb", 10.),
        ("TMDB", "Tmdb", 10.),
        ("Rotten Tomatoes", "RottenTomatoes", 100.),
    ] {
        let score = item["ProviderRatings"][key]
            .as_f64()
            .or_else(|| item[format!("{key}Rating")].as_f64())
            .filter(|v| (0.0..=max).contains(v));
        if let Some(value) = score {
            ratings.push(json!({"name":name,"value":value,"max":max}))
        }
    }
    out["ratings"] = json!(ratings);
    // Provider IDs permit explicit browser navigation without querying a
    // third party or assigning a source to Jellyfin's generic scores.
    let mut links = item["ExternalUrls"].as_array().cloned().unwrap_or_default();
    let mut add = |name: &str, url: String| {
        if !links
            .iter()
            .any(|link| string_of(link, "Name").eq_ignore_ascii_case(name))
        {
            links.push(json!({"Name":name,"Url":url}));
        }
    };
    if let Some(imdb) = item["ProviderIds"]["Imdb"]
        .as_str()
        .and_then(|v| v.strip_prefix("tt"))
        .filter(|s| (5..=12).contains(&s.len()) && s.bytes().all(|c| c.is_ascii_digit()))
    {
        add("IMDb", format!("https://www.imdb.com/title/tt{imdb}/"))
    }
    if let Some(tmdb) = item["ProviderIds"]["Tmdb"]
        .as_str()
        .and_then(|s| s.parse::<u32>().ok())
        .filter(|n| *n > 0)
    {
        let kind = match item["Type"].as_str() {
            Some("Movie") => Some("movie"),
            Some("Series") => Some("tv"),
            _ => None,
        };
        if let Some(kind) = kind {
            add("TMDB", format!("https://www.themoviedb.org/{kind}/{tmdb}"))
        }
    }
    out["externalUrls"] = json!(links);
    if let Some(n) = active["RunTimeTicks"].as_u64().filter(|n| *n > 0) {
        out["runtimeTicks"] = json!(n)
    }
    if active["Container"].is_string() {
        out["container"] = active["Container"].clone()
    }
    let Some(sources) = item["MediaSources"]
        .as_array()
        .filter(|s| s.len() > 1 && s.len() <= 32)
    else {
        return;
    };
    let mut editions = vec![];
    for (i, s) in sources.iter().enumerate() {
        let Some(id) = s["Id"].as_str().filter(|v| media::valid_id(v)) else {
            continue;
        };
        if sources.iter().filter(|other| other["Id"] == id).count() != 1
            || s["RequiresOpening"] == true
            || s["IsInfiniteStream"] == true
        {
            continue;
        }
        let name = s["Name"]
            .as_str()
            .filter(|v| {
                !v.is_empty()
                    && v.len() <= 120
                    && !v.contains(['/', '\\', '<', '>', '?'])
                    && !v.chars().any(char::is_control)
            })
            .map(str::to_string)
            .unwrap_or_else(|| format!("Version {}", i + 1));
        let video = s["MediaStreams"]
            .as_array()
            .and_then(|a| a.iter().find(|t| t["Type"] == "Video"));
        let height = video
            .and_then(|t| t["Height"].as_u64())
            .filter(|n| *n > 0 && *n <= 32768);
        let label = height.map(|h| format!("{name} · {h}p")).unwrap_or(name);
        editions.push(json!({"id":id,"label":label,"primary":i==0}));
    }
    if editions.len() > 1 && editions.iter().any(|e| e["id"] == active["Id"]) {
        out["editions"] = json!(editions);
        out["editionId"] = active["Id"].clone();
    }
}

pub fn related(state: &State, p: &Value) -> Result<Value, String> {
    let id = string_of(p, "itemId");
    if !state.configured() || !media::valid_id(&id) {
        return Err("Invalid title.".into());
    }
    let user = &state.config.user_id;
    let fields = "Fields=ProductionYear,PrimaryImageAspectRatio&EnableUserData=true";
    let route = if let Some(person) = p.get("personId") {
        let person = person
            .as_str()
            .filter(|v| media::valid_id(v))
            .ok_or("Invalid person.")?;
        format!("/Users/{user}/Items?PersonIds={person}&Recursive=true&IncludeItemTypes=Movie,Series&SortBy=ProductionYear,SortName&SortOrder=Descending&Limit=48&{fields}")
    } else {
        format!("/Items/{id}/Similar?UserId={user}&Limit=24&{fields}")
    };
    let data = servers::get(&format!("{}{route}", state.config.server), state)?;
    let rows = data["Items"].as_array().ok_or("Invalid title list.")?;
    let mut seen = HashSet::new();
    let items: Vec<_> = rows
        .iter()
        .filter(|row| {
            let other = string_of(row, "Id");
            media::valid_id(&other)
                && !servers::same(&other, &id)
                && matches!(row["Type"].as_str(), Some("Movie" | "Series"))
                && row["IsVirtualItem"] != true
                && row["IsMissing"] != true
                && seen.insert(other.replace('-', "").to_ascii_lowercase())
        })
        .take(48)
        .map(|row| present_item(state, row))
        .collect();
    Ok(json!({"items":items}))
}

pub fn preview(state: &State, p: &Value) -> Result<Value, String> {
    let id = string_of(p, "itemId");
    if state.playing.is_some() || !state.configured() || !media::valid_id(&id) {
        return Err("Cannot open a trailer right now.".into());
    }
    let me = account::current_user(state)?;
    if !servers::same(&string_of(&me, "Id"), &state.config.user_id)
        || me["Policy"]["EnableMediaPlayback"] != true
    {
        return Err("Playback is unavailable for this account.".into());
    }
    let base = &state.config.server;
    let user = &state.config.user_id;
    let trailers = servers::get(
        &format!("{base}/Items/{id}/LocalTrailers?UserId={user}"),
        state,
    )?;
    let trailer = trailers
        .as_array()
        .into_iter()
        .flatten()
        .find(|t| {
            t["Type"] == "Trailer"
                && t["MediaType"] == "Video"
                && t["IsMissing"] != true
                && t["IsVirtualItem"] != true
                && t["IsRemote"] != true
                && t["Id"]
                    .as_str()
                    .is_some_and(|tid| media::valid_id(tid) && !servers::same(tid, &id))
        })
        .ok_or("No playable local trailer is available.")?;
    let tid = string_of(trailer, "Id");
    let play = relay::prepare(state, format!("{base}/Videos/{tid}/stream?static=true"))?;
    Ok(json!({"url":relay::activate(play)}))
}
