//! On-demand movie recommendations. The nearest-neighbour model lives for
//! one read. No watched titles, dates or person IDs are returned to QML.
use crate::{account, json, media, recommendations, servers, State, Value};
use std::collections::HashSet;

const UNAVAILABLE: &str = "Could not load movie picks. Check your connection and try again.";

fn label(v: &Value, limit: usize) -> String {
    v.as_str()
        .unwrap_or("")
        .trim()
        .chars()
        .filter(|c| !c.is_control())
        .take(limit)
        .collect()
}

#[derive(Default)]
struct Features {
    genres: Vec<String>,
    actors: Vec<(String, String)>,
}

impl Features {
    fn read(movie: &Value) -> Self {
        let mut f = Self::default();
        for value in movie["Genres"].as_array().into_iter().flatten().take(12) {
            let name = label(value, 64);
            if !name.is_empty() && !f.genres.iter().any(|g| g.eq_ignore_ascii_case(&name)) {
                f.genres.push(name);
            }
        }
        for person in movie["People"].as_array().into_iter().flatten().take(64) {
            if person["Type"] != "Actor" {
                continue;
            }
            let name = label(&person["Name"], 96);
            if name.is_empty() {
                continue;
            }
            let key = person["Id"]
                .as_str()
                .filter(|id| media::valid_id(id))
                .map(|id| id.replace('-', "").to_ascii_lowercase())
                .unwrap_or_else(|| format!("name:{}", name.to_lowercase()));
            if !f.actors.iter().any(|(id, _)| id == &key) {
                f.actors.push((key, name));
            }
            if f.actors.len() == 12 {
                break;
            }
        }
        f
    }

    // Weighted overlap with the three closest watched movies. A cast
    // match is more specific than a genre. Cap each contribution so long
    // cast lists and heavily tagged movies cannot dominate.
    fn affinity(&self, watched: &[Self]) -> (usize, Option<&str>, Option<&str>) {
        let mut neighbors = Vec::new();
        for seed in watched {
            let genres: Vec<_> = self
                .genres
                .iter()
                .filter(|g| {
                    seed.genres
                        .iter()
                        .any(|other| g.eq_ignore_ascii_case(other))
                })
                .take(3)
                .collect();
            let actors: Vec<_> = self
                .actors
                .iter()
                .filter(|(id, _)| seed.actors.iter().any(|(other, _)| other == id))
                .take(2)
                .collect();
            let score = genres.len() * 2 + actors.len() * 5;
            if score > 0 {
                neighbors.push((
                    score,
                    genres.first().map(|g| g.as_str()),
                    actors.first().map(|a| a.1.as_str()),
                ));
            }
        }
        neighbors.sort_by_key(|row| std::cmp::Reverse(row.0));
        neighbors.truncate(3);
        (
            neighbors.iter().map(|n| n.0).sum(),
            neighbors.iter().find_map(|n| n.1),
            neighbors.iter().find_map(|n| n.2),
        )
    }
}

fn movies(state: &State, played: bool) -> Result<Vec<Value>, String> {
    let (sort, limit) = if played {
        ("DatePlayed", 16)
    } else {
        ("Random", 48)
    };
    let query=format!("Recursive=true&IncludeItemTypes=Movie&EnableUserData=true&Fields=Genres,People,Overview&IsPlayed={played}&SortBy={sort}&SortOrder=Descending&Limit={limit}");
    let mut response = servers::media_list(state, &query).map_err(|_| UNAVAILABLE)?;
    let rows = response["Items"].as_array_mut().ok_or(UNAVAILABLE)?;
    let mut seen = HashSet::new();
    let now = time::OffsetDateTime::now_utc().unix_timestamp();
    Ok(rows
        .drain(..)
        .take(limit)
        .filter(|m| {
            let Some(id) = m["Id"].as_str().filter(|s| media::valid_id(s)) else {
                return false;
            };
            let key = id.replace('-', "").to_ascii_lowercase();
            !key.is_empty()
                && m["Type"] == "Movie"
                && m["UserData"]["Played"] == played
                && m["IsMissing"] != true
                && m["IsVirtualItem"] != true
                && m["LocationType"] != "Virtual"
                && (played
                    || (!label(&m["Name"], 160).is_empty()
                        && m["UserData"]
                            .get("PlaybackPositionTicks")
                            .is_none_or(|v| v.as_u64() == Some(0))
                        && recommendations::timestamp(&m["PremiereDate"]).is_none_or(|t| t <= now)))
                && seen.insert(key)
        })
        .collect())
}

pub fn picks(state: &State, params: &Value) -> Result<Value, String> {
    if !params.as_object().is_some_and(|p| p.len() == 1) || !params["personalize"].is_boolean() {
        return Err("Choose whether to use viewing history.".into());
    }
    if !state.configured() || !media::valid_id(&state.config.user_id) || state.playing.is_some() {
        return Err("Return to Home to choose a movie.".into());
    }
    let user = account::current_user(state).map_err(|_| UNAVAILABLE)?;
    if !account::matches_account(state, &user) || user["Policy"]["EnableMediaPlayback"] != true {
        return Err("Movie picks require an active account with playback permission.".into());
    }
    let pool = movies(state, false)?;
    let mut history_failed = false;
    let watched: Vec<_> = if params["personalize"] == true && !pool.is_empty() {
        movies(state, true)
            .unwrap_or_else(|_| {
                history_failed = true;
                Vec::new()
            })
            .iter()
            .map(Features::read)
            .collect()
    } else {
        Vec::new()
    };
    let mut ranked = Vec::new();
    for movie in pool {
        let features = Features::read(&movie);
        let (score, genre, actor) = features.affinity(&watched);
        let minutes = movie["RunTimeTicks"]
            .as_u64()
            .filter(|n| *n > 0)
            .map(|n| n.div_ceil(600_000_000))
            .filter(|n| *n <= 1440);
        let rating = movie["CommunityRating"]
            .as_f64()
            .filter(|r| (0.0..=10.0).contains(r));
        let favorite = movie["UserData"]["IsFavorite"] == true;
        let actors: Vec<_> = features.actors.iter().map(|(_, name)| name).collect();
        let row = json!({"id":movie["Id"],"type":"Movie","title":label(&movie["Name"],160),
            "year":movie["ProductionYear"].as_u64().filter(|n|(1880..=2200).contains(n)),
            "minutes":minutes,"rating":rating,"favorite":favorite,
            "overview":label(&movie["Overview"],340),"images":media::image_urls(state,&movie,false),
            "genres":features.genres,"actors":actors,"matchGenre":genre,"matchActor":actor});
        ranked.push((
            score + usize::from(favorite) * 3,
            rating.unwrap_or(0.0),
            row,
        ));
    }
    ranked.sort_by(|a, b| b.0.cmp(&a.0).then_with(|| b.1.total_cmp(&a.1)));
    let items: Vec<_> = ranked.into_iter().map(|(_, _, row)| row).collect();
    Ok(json!({"items":items,"historyFailed":history_failed,"hasHistory":!watched.is_empty()}))
}
