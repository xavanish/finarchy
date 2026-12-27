//! Bounded, user-scoped sequential episode discovery; never marks anything watched.
use crate::{account, fetch_item, json, media, present_item, servers, string_of, State, Value};
/// Resolve the first available episode, including watched episodes. This is
/// metadata only; the caller re-fetches the episode before preparing playback.
pub fn season_first(state: &State, season: &Value) -> Result<String, String> {
    let id = string_of(season, "Id");
    let series = string_of(season, "SeriesId");
    if season["Type"] != "Season" || !media::valid_id(&id) || !media::valid_id(&series) {
        return Err("This season could not be verified.".into());
    }
    let response=servers::get(&format!("{}/Shows/{series}/Episodes?userId={}&seasonId={id}&sortBy=IndexNumber&sortOrder=Ascending&startIndex=0&limit=1&isMissing=false&enableUserData=true",state.config.server,state.config.user_id),state)?;
    let rows = response["Items"]
        .as_array()
        .filter(|r| r.len() <= 1)
        .ok_or("Invalid first-episode response.")?;
    let first = rows
        .first()
        .ok_or("This season has no available episodes to play.")?;
    if !season_episode(first, &id, &series) {
        return Err("Jellyfin did not return a playable episode from this season.".into());
    }
    Ok(string_of(first, "Id"))
}
pub fn season_episode(item: &Value, season: &str, series: &str) -> bool {
    media::valid_id(&string_of(item, "Id"))
        && item["Type"] == "Episode"
        && item["IsFolder"] != true
        && item["IsMissing"] != true
        && item["IsVirtualItem"] != true
        && servers::same(&string_of(item, "SeasonId"), season)
        && servers::same(&string_of(item, "SeriesId"), series)
}
/// Continue a show: most recently watched unfinished episode, then Jellyfin's
/// Next Up, then the first available unwatched episode for a not-yet-started show.
/// Returns None when no continuation exists; the caller can then start episode 1.
/// Never mutates watched state merely to choose an episode.
pub fn series_continue(state: &State, series: &str) -> Result<Option<String>, String> {
    if !media::valid_id(series) {
        return Err("Invalid TV show.".into());
    }
    let base=format!("{}/Users/{}/Items?ParentId={series}&Recursive=true&IncludeItemTypes=Episode&Limit=1&StartIndex=0&IsMissing=false&EnableUserData=true",state.config.server,state.config.user_id);
    let queries=[format!("{base}&Filters=IsResumable&SortBy=DatePlayed&SortOrder=Descending"),format!("{}/Shows/NextUp?userId={}&seriesId={series}&limit=1&enableResumable=true&enableRewatching=false&enableUserData=true",state.config.server,state.config.user_id),format!("{base}&IsPlayed=false&SortBy=ParentIndexNumber,IndexNumber&SortOrder=Ascending")];
    for (stage, url) in queries.iter().enumerate() {
        let response = servers::get(url, state)?;
        let rows = response["Items"]
            .as_array()
            .filter(|r| r.len() <= 1)
            .ok_or("Invalid TV-show continuation response.")?;
        let Some(item) = rows.first() else { continue };
        if !series_episode(item, series)
            || (stage != 0 && item["UserData"]["Played"] == true)
            || (stage == 0
                && item["UserData"]["PlaybackPositionTicks"]
                    .as_u64()
                    .unwrap_or(0)
                    == 0)
        {
            return Err(
                "Jellyfin returned an invalid continuation episode. Refresh and try again.".into(),
            );
        }
        return Ok(Some(string_of(item, "Id")));
    }
    Ok(None)
}
/// Read-only first-episode target for a show with no continuation. Never
/// clears Played flags or changes any episode's progress just to select it.
pub fn series_first(state: &State, series: &str) -> Result<String, String> {
    if !media::valid_id(series) {
        return Err("Invalid TV show.".into());
    }
    let response=servers::get(&format!("{}/Users/{}/Items?ParentId={series}&Recursive=true&IncludeItemTypes=Episode&Limit=1&StartIndex=0&IsMissing=false&SortBy=ParentIndexNumber,IndexNumber&SortOrder=Ascending&EnableUserData=true",state.config.server,state.config.user_id),state)?;
    let rows = response["Items"]
        .as_array()
        .filter(|r| r.len() <= 1)
        .ok_or("Invalid first-episode response.")?;
    let item = rows
        .first()
        .ok_or("This TV show has no available episodes.")?;
    if !series_episode(item, series) {
        return Err("Jellyfin returned an invalid first episode. Refresh and try again.".into());
    }
    Ok(string_of(item, "Id"))
}
pub fn series_episode(item: &Value, series: &str) -> bool {
    media::valid_id(&string_of(item, "Id"))
        && item["Type"] == "Episode"
        && item["IsFolder"] != true
        && item["IsMissing"] != true
        && item["IsVirtualItem"] != true
        && servers::same(&string_of(item, "SeriesId"), series)
}
/// Read Jellyfin's user-scoped, server-curated Home Next Up selection. This is
/// independent of Continue Watching and never mutates episode progress.
pub fn home_items(state: &State, start: u64, limit: u64) -> Result<(Vec<Value>, usize), String> {
    if !state.configured() {
        return Err("Not signed in.".into());
    }
    let limit = limit.clamp(1, 48);
    let fields = "PrimaryImageAspectRatio,DateCreated";
    let url = format!(
        "{}/Shows/NextUp?userId={}&startIndex={start}&limit={limit}&enableResumable=false&enableRewatching=false&enableUserData=true&enableImages=true&Fields={fields}&ImageTypeLimit=1&EnableImageTypes=Primary,Thumb,Backdrop",
        state.config.server, state.config.user_id
    );
    let response = servers::get(&url, state)?;
    let rows = response["Items"]
        .as_array()
        .filter(|rows| rows.len() <= limit as usize)
        .ok_or("Invalid Home Next Up response.")?;
    let mut series_seen: Vec<String> = Vec::new();
    let mut items = Vec::new();
    for item in rows {
        let id = string_of(item, "Id");
        let series = string_of(item, "SeriesId");
        if !media::valid_id(&id)
            || !media::valid_id(&series)
            || item["Type"] != "Episode"
            || item["IsFolder"] == true
            || item["IsMissing"] == true
            || item["IsVirtualItem"] == true
            || item["UserData"]["Played"] == true
            || item["UserData"]["PlaybackPositionTicks"]
                .as_u64()
                .unwrap_or(0)
                > 0
            || series_seen.iter().any(|seen| servers::same(seen, &series))
        {
            continue;
        }
        series_seen.push(series);
        let mut card = present_item(state, item);
        card["newEpisode"] = json!(crate::recommendations::new_episode(item));
        items.push(card);
    }
    Ok((items, rows.len()))
}
pub fn next(state: &State, params: &Value) -> Result<Value, String> {
    let user = account::current_user(state)?;
    if !servers::same(&string_of(&user, "Id"), &state.config.user_id)
        || user["Policy"]["EnableMediaPlayback"] != true
    {
        return Err("This account cannot play media.".into());
    }
    let id = string_of(params, "itemId");
    let current = fetch_item(state, &id)?;
    let series = string_of(&current, "SeriesId");
    if current["Type"] != "Episode"
        || !media::valid_id(&series)
        || !servers::same(&string_of(&current, "Id"), &id)
    {
        return Err("Next Up requires an accessible episode.".into());
    }
    let result=servers::get(&format!("{}/Shows/{series}/Episodes?userId={}&startItemId={id}&limit=2&isMissing=false&enableUserData=true",state.config.server,state.config.user_id),state)?;
    let rows = result["Items"]
        .as_array()
        .ok_or("Invalid next-episode response.")?;
    if rows.len() > 2 {
        return Err("Next-episode response exceeded its limit.".into());
    }
    if rows.is_empty() {
        return Ok(json!({"next":null}));
    }
    if !servers::same(&string_of(&rows[0], "Id"), &id) {
        return Err(
            "Jellyfin could not locate the current episode in sequence. Autoplay was not started."
                .into(),
        );
    }
    let Some(next) = rows.get(1) else {
        return Ok(json!({"next":null}));
    };
    let next_id = string_of(next, "Id");
    if !media::valid_id(&next_id)
        || servers::same(&next_id, &id)
        || next["Type"] != "Episode"
        || next["IsFolder"] == true
        || next["IsMissing"] == true
        || !servers::same(&string_of(next, "SeriesId"), &series)
    {
        return Err("The next episode was not a valid playable sibling.".into());
    }
    Ok(json!({"next":present_item(state,next)}))
}

/// Jellyfin returns the previous item, the current item, and the next item in
/// series order (including across seasons). Resolve both with one optional read.
pub fn neighbors(state: &State, params: &Value) -> Result<Value, String> {
    let active = state
        .playing
        .as_ref()
        .filter(|active| params["playSessionId"].as_str() == Some(&active.play_session_id))
        .ok_or("Playback session has changed.")?;
    let series = active
        .series_id
        .as_deref()
        .ok_or("Episode navigation requires a TV episode.")?;
    let id = &active.item_id;
    let result = servers::get(
        &format!(
            "{}/Shows/{series}/Episodes?userId={}&adjacentTo={id}&limit=3&isMissing=false&enableUserData=true",
            state.config.server, state.config.user_id
        ),
        state,
    )?;
    let rows = result["Items"]
        .as_array()
        .filter(|rows| rows.len() <= 3)
        .ok_or("Invalid adjacent episode response.")?;
    if rows.is_empty() {
        return Ok(json!({"previous": null, "next": null}));
    }
    if rows.iter().enumerate().any(|(index, item)| {
        !series_episode(item, series)
            || rows[..index]
                .iter()
                .any(|prior| servers::same(&string_of(prior, "Id"), &string_of(item, "Id")))
    }) {
        return Err("Jellyfin returned invalid adjacent episodes.".into());
    }
    let index = rows
        .iter()
        .position(|item| servers::same(&string_of(item, "Id"), id))
        .ok_or("Jellyfin could not locate the current episode in sequence.")?;
    if index > 1 || rows.len() - index > 2 {
        return Err("Jellyfin did not return an adjacent episode on each side.".into());
    }
    let previous = index
        .checked_sub(1)
        .map(|index| present_item(state, &rows[index]));
    let next = rows.get(index + 1).map(|item| present_item(state, item));
    Ok(json!({"previous": previous, "next": next}))
}
