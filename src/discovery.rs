//! User-scoped media search and a bounded, private, in-app-only new-media inbox.
use crate::{json, string_of, State, Value};
use std::sync::Mutex;
static INBOX_LOCK: Mutex<()> = Mutex::new(());
const STORE_LIMIT: u64 = 256 * 1024;
fn signed(state: &State) -> Result<Value, String> {
    let user = crate::account::current_user(state)?;
    if !crate::servers::same(&string_of(&user, "Id"), &state.config.user_id) {
        return Err("The active Jellyfin account changed. Sign in again.".into());
    }
    Ok(user)
}
fn query(state: &State, query: &str) -> Result<Value, String> {
    if !state.configured() {
        return Err("Sign in to browse media.".into());
    }
    crate::servers::get(
        &format!(
            "{}/Users/{}/Items?{}",
            state.config.server, state.config.user_id, query
        ),
        state,
    )
}
// Only expose an unambiguous TMDB number to the results grid. Movie and TV
// numbers occupy different namespaces, so always compare with the media type.
fn tmdb_id(item: &Value) -> Option<i32> {
    let mut ids = item["ProviderIds"]
        .as_object()?
        .iter()
        .filter(|(key, _)| key.eq_ignore_ascii_case("tmdb"));
    let raw = ids.next()?.1.as_str()?;
    let id = raw.parse::<i32>().ok()?;
    (id > 0 && raw == id.to_string() && ids.next().is_none()).then_some(id)
}

/// Seerr's availability is server-wide. Confirm a unique, visible Jellyfin
/// item with the same provider identity before handing off to normal playback.
pub fn seerr_match(state: &State, params: &Value) -> Result<Value, String> {
    let kind = match params["kind"].as_str() {
        Some("movie") => "Movie",
        Some("tv") => "Series",
        _ => return Err("Invalid Seerr media type.".into()),
    };
    let tmdb = params["mid"]
        .as_u64()
        .filter(|id| (1..=i32::MAX as u64).contains(id))
        .ok_or("Invalid TMDB number.")? as i32;
    let title = string_of(params, "title");
    if title.trim().is_empty() || title.chars().count() > 180 || title.chars().any(char::is_control)
    {
        return Err("Invalid Seerr title.".into());
    }
    let hint = string_of(params, "jellyfinId");
    let mut filters = Vec::new();
    if crate::media::valid_id(&hint) {
        filters.push(format!("Ids={hint}"));
    }
    filters.push(format!("SearchTerm={}", crate::actions::encode(&title)));
    signed(state)?;
    for filter in filters {
        let data = query(state, &format!(
            "Recursive=true&IncludeItemTypes={kind}&Fields=ProviderIds&Limit=60&EnableTotalRecordCount=true&{filter}"
        ))?;
        let items = data["Items"]
            .as_array()
            .ok_or("Invalid Jellyfin response.")?;
        if items.len() > 60 || data["TotalRecordCount"].as_u64().unwrap_or(0) > items.len() as u64 {
            return Err("Too many results. Choose a title in Jellyfin search.".into());
        }
        let mut matches = items.iter().filter(|item| {
            item["Type"] == kind
                && crate::media::valid_id(&string_of(item, "Id"))
                && tmdb_id(item) == Some(tmdb)
        });
        if let Some(item) = matches.next() {
            if matches.next().is_some() {
                return Err("Multiple editions found. Choose one in Jellyfin search.".into());
            }
            return Ok(crate::present_item(state, item));
        }
    }
    Err("No matching title is visible in your Jellyfin library yet.".into())
}

pub fn search(state: &State, params: &Value) -> Result<Value, String> {
    signed(state)?;
    let term = string_of(params, "query");
    let term = term.trim();
    if term.chars().count() > 200 || term.chars().any(char::is_control) {
        return Err("Use a search of at most 200 characters.".into());
    }
    if term.is_empty() {
        return Ok(json!({"items":[],"total":0}));
    }
    let options = options(params, 60, true)?;
    if params["type"] == "episodes" {
        return Err("Search supports movie and TV show titles only.".into());
    }
    // Library browsing retains episodes; global title search does not. Ask the
    // server to filter before paging so result counts/offsets stay meaningful.
    let options = options.replace(
        "IncludeItemTypes=Movie,Series,Episode",
        "IncludeItemTypes=Movie,Series",
    );
    let data = query(
        state,
        &format!(
            "Recursive=true&SearchTerm={}&{}",
            crate::actions::encode(term),
            options
        ),
    )?;
    let list = data["Items"]
        .as_array()
        .ok_or("Jellyfin returned invalid search results.")?;
    if list.len() > 60 {
        return Err("Search response exceeded the page limit.".into());
    }
    let items: Vec<Value> = list
        .iter()
        .filter(|v| {
            crate::media::valid_id(&string_of(v, "Id"))
                && matches!(v["Type"].as_str(), Some("Movie" | "Series"))
        })
        .map(|v| {
            let mut item = crate::present_item(state, v);
            if let Some(id) = tmdb_id(v) {
                item["tmdbId"] = json!(id);
            }
            item
        })
        .collect();
    Ok(
        json!({"items":items,"total":data["TotalRecordCount"].as_u64().unwrap_or(items.len() as u64),"query":term,"nextStart":params["start"].as_u64().unwrap_or(0)+list.len() as u64}),
    )
}

// The only accepted sort/filter values are these local enums, never raw URL fragments.
fn options(params: &Value, page_size: u64, search: bool) -> Result<String, String> {
    for key in ["sort", "filter", "type"] {
        if params.get(key).is_some_and(|value| !value.is_string()) {
            return Err("Invalid browse option type.".into());
        }
    }
    let start = match params.get("start") {
        None => 0,
        Some(value) => value.as_u64().ok_or("Invalid page offset.")?,
    };
    if start > 10_000_000 {
        return Err("Page offset is out of range.".into());
    }
    let sort = match params["sort"].as_str().unwrap_or("name") {
        "name" => "SortName",
        "added" => "DateCreated,SortName",
        "year" => "ProductionYear,SortName",
        "rating" => "CommunityRating,SortName",
        "runtime" => "Runtime,SortName",
        _ => return Err("Invalid media sort.".into()),
    };
    let order = match params.get("descending") {
        None => false,
        Some(value) => value.as_bool().ok_or("Invalid sort direction.")?,
    };
    let filter = match params["filter"].as_str().unwrap_or("all") {
        "all" => "",
        "unwatched" => "&Filters=IsUnplayed",
        "watched" => "&Filters=IsPlayed",
        "favorite" => "&Filters=IsFavorite",
        "resume" => "&Filters=IsResumable",
        _ => return Err("Invalid media filter.".into()),
    };
    let kind = match params["type"].as_str().unwrap_or("all") {
        "all" => "Movie,Series,Episode",
        "movies" => "Movie",
        "shows" => "Series",
        "episodes" => "Episode",
        _ => return Err("Invalid media type filter.".into()),
    };
    let extra = if search { ",ProviderIds" } else { "" };
    Ok(format!("StartIndex={start}&Limit={page_size}&SortBy={sort}&SortOrder={}&IncludeItemTypes={kind}{filter}&Fields=ProductionYear,RunTimeTicks,SeriesName,ParentIndexNumber,IndexNumber,PrimaryImageAspectRatio,SeriesPrimaryImageTag{extra}&EnableTotalRecordCount=true",if order {"Descending"} else {"Ascending"}))
}
pub fn library(state: &State, params: &Value) -> Result<Value, String> {
    library_page(state, params, 60)
}
// Keep the pre-existing bounded details-child capacity; ordinary browsing uses 60.
pub fn children(state: &State, params: &Value) -> Result<Value, String> {
    library_page(state, params, 200)
}
fn library_page(state: &State, params: &Value, page_size: u64) -> Result<Value, String> {
    signed(state)?;
    let parent = string_of(params, "parentId");
    if !crate::media::valid_id(&parent) {
        return Err("Invalid library ID.".into());
    }
    let mut query_options = options(params, page_size, false)?;
    // Ordinary folder browsing preserves folder hierarchy. Filtering is recursive
    // and media-only, so watched/type filters can find titles inside collections.
    let filtered = params["filter"].as_str().unwrap_or("all") != "all"
        || params["type"].as_str().unwrap_or("all") != "all";
    if filtered {
        query_options.push_str("&Recursive=true");
    } else {
        query_options = query_options.replace("&IncludeItemTypes=Movie,Series,Episode", "");
    }
    let data = query(state, &format!("ParentId={parent}&{query_options}"))?;
    let list = data["Items"]
        .as_array()
        .ok_or("Jellyfin returned invalid library results.")?;
    if list.len() as u64 > page_size {
        return Err("Library response exceeded its page limit.".into());
    }
    let items: Vec<Value> = list
        .iter()
        .filter(|item| crate::media::valid_id(&string_of(item, "Id")))
        .map(|item| {
            let mut row = crate::present_item(state, item);
            // Folder listings may omit CanDownload. Check actual permission
            // and season membership on the fresh item before fetching bytes.
            if state.temporary.is_none()
                && crate::offline::season_episode(item, &parent)
                && item["CanDownload"] != false
            {
                row["offlineSeason"] = json!(parent);
                row["offlineNumber"] = json!(item["IndexNumber"]
                    .as_u64()
                    .filter(|n| *n <= u32::MAX as u64));
            }
            row
        })
        .collect();
    Ok(
        json!({"items":items,"total":data["TotalRecordCount"].as_u64().unwrap_or(items.len() as u64),"start":params["start"].as_u64().unwrap_or(0),"pageSize":page_size}),
    )
}
fn path(state: &State) -> std::path::PathBuf {
    let server = if state.config.server_id.is_empty() {
        &state.config.server
    } else {
        &state.config.server_id
    };
    let key = if let Some(session) = &state.temporary {
        format!(
            "temporary\0{}\0{}\0{server}\0{}",
            session.selected, state.config.server, state.config.user_id
        )
    } else {
        format!("{server}\0{}", state.config.user_id)
    };
    crate::data_dir().join(format!("inbox-{}.json", crate::local_store::digest(&key)))
}
fn text(v: &Value, key: &str, max: usize) -> String {
    string_of(v, key)
        .chars()
        .take(max)
        .filter(|c| !c.is_control())
        .collect()
}
fn date(raw: &str) -> Option<String> {
    if raw.len() < 19 || !raw.is_ascii() {
        return None;
    }
    let base = &raw[..19];
    if !base.bytes().enumerate().all(|(i, c)| match i {
        4 | 7 => c == b'-',
        10 => c == b'T',
        13 | 16 => c == b':',
        _ => c.is_ascii_digit(),
    }) {
        return None;
    }
    let tail = raw[19..].strip_suffix('Z').unwrap_or(&raw[19..]);
    let fraction = if tail.is_empty() {
        ""
    } else {
        tail.strip_prefix('.')?
    };
    if fraction.len() > 7 || !fraction.bytes().all(|c| c.is_ascii_digit()) {
        return None;
    }
    Some(format!("{base}.{fraction:0<7}Z"))
}
fn fresh() -> Value {
    json!({"version":1,"initialized":false,"cursor":"","ties":[],"items":[],"truncated":false})
}
// Persist only bounded artwork identities/tags, never authenticated image URLs.
// Recreate URLs with the current connection/token on every inbox response.
fn poster_reference(item: &Value) -> Value {
    let mut reference = json!({});
    for field in ["SeriesId", "ParentPrimaryImageItemId"] {
        let id = string_of(item, field);
        if crate::media::valid_id(&id) {
            reference[field] = json!(id);
        }
    }
    for field in ["SeriesPrimaryImageTag", "ParentPrimaryImageTag"] {
        if let Some(tag) = poster_tag(item.get(field)) {
            reference[field] = json!(tag);
        }
    }
    if let Some(tag) = poster_tag(item.pointer("/ImageTags/Primary")) {
        reference["ImageTags"] = json!({"Primary":tag});
    }
    reference
}
fn poster_tag(value: Option<&Value>) -> Option<&str> {
    value.and_then(Value::as_str).filter(|tag| {
        !tag.is_empty()
            && tag.len() <= 128
            && tag
                .bytes()
                .all(|c| c.is_ascii_alphanumeric() || b"_-".contains(&c))
    })
}
fn output(state: &State, store: &Value) -> Value {
    let mut items = store["items"].as_array().cloned().unwrap_or_default();
    for item in &mut items {
        let mut reference = poster_reference(&item["artwork"]);
        reference["Id"] = item["id"].clone();
        reference["Type"] = item["type"].clone();
        let images = crate::media::image_urls(state, &reference, false);
        item["image"] = json!(images.first().cloned().unwrap_or_default());
        item["images"] = json!(images);
        if let Some(object) = item.as_object_mut() {
            object.remove("artwork");
        }
    }
    json!({"items":items,"unread":store["items"].as_array().map(|items|items.iter().filter(|item|item["read"]!=true).count()).unwrap_or(0),"truncated":store["truncated"]==true,"initialized":store["initialized"]==true})
}
pub fn inbox(state: &State, params: &Value) -> Result<Value, String> {
    let user = signed(state)?;
    let policy = crate::local_store::digest(&user["Policy"].to_string());
    let _lock = INBOX_LOCK
        .lock()
        .map_err(|_| "The notifications store is unavailable.")?;
    let path = path(state);
    let mut store = crate::local_store::read(&path, STORE_LIMIT)?.unwrap_or_else(fresh);
    if store["policy"].as_str().is_some_and(|old| old != policy) {
        store = fresh();
    }
    if !store["items"].is_array()
        || !store["ties"].is_array()
        || store["items"].as_array().is_some_and(|v| {
            v.len() > 200
                || v.iter().any(|item| {
                    !item.is_object()
                        || !crate::media::valid_id(&string_of(item, "id"))
                        || !matches!(item["type"].as_str(), Some("Movie" | "Series" | "Episode"))
                })
        })
    {
        return Err("Invalid local notification data; it was not replaced.".into());
    }
    match params["action"].as_str().unwrap_or("get") {
        "get" => return Ok(output(state, &store)),
        "read" | "readAll" => {
            let all = params["action"] == "readAll";
            let id = string_of(params, "id");
            if !all && !crate::media::valid_id(&id) {
                return Err("Invalid notification identity.".into());
            }
            for item in store["items"].as_array_mut().unwrap() {
                if all || item["id"] == id {
                    item["read"] = json!(true);
                }
            }
        }
        "refresh" => {
            let initialized = store["initialized"] == true;
            let cursor = string_of(&store, "cursor");
            let ties: Vec<String> = store["ties"]
                .as_array()
                .unwrap()
                .iter()
                .filter_map(|v| v.as_str().map(String::from))
                .collect();
            let mut newest = cursor.clone();
            let mut new_ties = ties.clone();
            let mut incoming = Vec::new();
            let mut truncated = false;
            for page in 0..5 {
                let data=query(state,&format!("Recursive=true&IncludeItemTypes=Movie,Series,Episode&SortBy=DateCreated&SortOrder=Descending&StartIndex={}&Limit=100&Fields=DateCreated,SeriesName,ParentIndexNumber,IndexNumber&EnableImages=true&ImageTypeLimit=1&EnableTotalRecordCount=true",page*100))?;
                let items = data["Items"]
                    .as_array()
                    .ok_or("Invalid new-media response.")?;
                if items.len() > 100 {
                    return Err("New-media response exceeded its page limit.".into());
                }
                let mut reached = false;
                for item in items {
                    let id = string_of(item, "Id");
                    if !crate::media::valid_id(&id)
                        || !matches!(item["Type"].as_str(), Some("Movie" | "Series" | "Episode"))
                    {
                        continue;
                    }
                    let Some(created) = date(&string_of(item, "DateCreated")) else {
                        continue;
                    };
                    if initialized && created < cursor {
                        reached = true;
                        break;
                    }
                    if created > newest {
                        newest = created.clone();
                        new_ties.clear();
                    }
                    if created == newest && !new_ties.contains(&id) {
                        new_ties.push(id.clone());
                    }
                    if initialized
                        && (created > cursor || (created == cursor && !ties.contains(&id)))
                    {
                        incoming.push(json!({"id":id,"title":text(item,"Name",256),"type":item["Type"],"series":text(item,"SeriesName",256),"season":item["ParentIndexNumber"].as_u64(),"episode":item["IndexNumber"].as_u64(),"added":created,"read":false,"artwork":poster_reference(item)}));
                    }
                }
                if reached || items.len() < 100 {
                    break;
                }
                // The initial baseline needs only the complete newest timestamp tie.
                if !initialized
                    && items
                        .last()
                        .and_then(|v| date(&string_of(v, "DateCreated")))
                        .is_some_and(|v| v < newest)
                {
                    break;
                }
                if page == 4 {
                    truncated = true;
                }
            }
            if new_ties.len() > 1000 {
                return Err(
                    "Too many simultaneous additions; notifications were not advanced.".into(),
                );
            }
            let mut notifications = store["items"].as_array().unwrap().clone();
            let mut ids: std::collections::HashSet<String> = notifications
                .iter()
                .map(|item| string_of(item, "id"))
                .collect();
            incoming.retain(|new| ids.insert(string_of(new, "id")));
            incoming.append(&mut notifications);
            incoming.truncate(200);
            store = json!({"version":1,"initialized":true,"cursor":newest,"ties":new_ties,"items":incoming,"truncated":truncated});
        }
        _ => return Err("Unknown notifications action.".into()),
    }
    // Recheck permission before saving or returning newly fetched item identities.
    if crate::local_store::digest(&signed(state)?["Policy"].to_string()) != policy {
        return Err("Your library permissions changed. Refresh notifications again.".into());
    }
    store["policy"] = json!(policy);
    crate::local_store::write(&path, &store, STORE_LIMIT)?;
    Ok(output(state, &store))
}
#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn timestamps_compare_with_normalized_fractions() {
        assert_eq!(
            date("2026-11-07T10:00:00Z").unwrap(),
            "2026-11-07T10:00:00.0000000Z"
        );
        assert!(date("2026-11-07T10:00:00.1Z") > date("2026-11-07T10:00:00Z"));
        assert!(date("2026-11-07T10:00:00+02:00").is_none());
    }
}
