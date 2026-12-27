//! Permission-aware poster actions. Mutations always require explicit confirmation.
use crate::{
    details::fetch_item, http_error, http_get, media, notify, present_item, string_of, State,
};
use serde_json::{json, Value};
use std::io::Read;
use std::path::PathBuf;
use std::time::{Duration, SystemTime, UNIX_EPOCH};

const EDIT_FIELDS: &[&str] = &[
    "Name",
    "OriginalTitle",
    "SortName",
    "ForcedSortName",
    "Overview",
    "Taglines",
    "Genres",
    "Tags",
    "Studios",
    "People",
    "ProviderIds",
    "ProductionYear",
    "PremiereDate",
    "EndDate",
    "OfficialRating",
    "CustomRating",
    "CommunityRating",
    "CriticRating",
    "IndexNumber",
    "ParentIndexNumber",
    "IndexNumberEnd",
    "PreferredMetadataLanguage",
    "PreferredMetadataCountryCode",
    "LockedFields",
    "LockData",
    "DisplayOrder",
];

pub(crate) fn encode(s: &str) -> String {
    s.bytes()
        .map(|c| {
            if c.is_ascii_alphanumeric() || b"-_.~".contains(&c) {
                (c as char).to_string()
            } else {
                format!("%{c:02X}")
            }
        })
        .collect()
}
fn authorization(state: &State) -> String {
    format!(
        "MediaBrowser Token=\"{}\"",
        state.token.as_deref().unwrap_or_default()
    )
}
fn action_error(error: ureq::Error) -> String {
    match error {
        ureq::Error::Status(400, _) => {
            "Jellyfin rejected the action. Check the fields, values, or selected file.".into()
        }
        ureq::Error::Status(401, _) => "Your session expired. Sign in again.".into(),
        ureq::Error::Status(403, _) => "Your account is not allowed to perform this action.".into(),
        ureq::Error::Status(404, _) => "Jellyfin could not find this item or resource.".into(),
        other => http_error(other),
    }
}
fn send(state: &State, method: &str, path: &str, body: Option<&Value>) -> Result<Value, String> {
    let req = ureq::request(method, &format!("{}{path}", state.config.server))
        .set("Authorization", &authorization(state))
        .timeout(Duration::from_secs(60));
    let response = if let Some(body) = body {
        req.send_json(body.clone())
    } else {
        req.call()
    }
    .map_err(action_error)?;
    if response.status() == 204 || response.header("Content-Length") == Some("0") {
        return Ok(json!({}));
    }
    let mut text = String::new();
    response
        .into_reader()
        .take(8 * 1024 * 1024 + 1)
        .read_to_string(&mut text)
        .map_err(|e| e.to_string())?;
    if text.len() > 8 * 1024 * 1024 {
        return Err("The server response is too large.".into());
    }
    if text.trim().is_empty() {
        Ok(json!({}))
    } else {
        serde_json::from_str(&text).map_err(|_| "The server did not return valid JSON.".into())
    }
}
fn confirmed(params: &Value) -> Result<(), String> {
    if params["confirmed"] == true {
        Ok(())
    } else {
        Err("Confirm this action before changing server content.".into())
    }
}
fn image_type(params: &Value) -> Result<String, String> {
    let kind = string_of(params, "imageType");
    if [
        "Primary",
        "Art",
        "Backdrop",
        "Banner",
        "Logo",
        "Thumb",
        "Disc",
        "Box",
        "Screenshot",
        "Menu",
        "BoxRear",
    ]
    .contains(&kind.as_str())
    {
        Ok(kind)
    } else {
        Err("Invalid image type.".into())
    }
}
fn index(params: &Value, key: &str) -> Result<u64, String> {
    params[key]
        .as_u64()
        .filter(|i| *i < 10000)
        .ok_or_else(|| "Invalid index.".into())
}
fn language(params: &Value) -> Result<String, String> {
    let lang = string_of(params, "language").to_lowercase();
    if lang.len() == 3 && lang.bytes().all(|c| c.is_ascii_lowercase()) {
        Ok(lang)
    } else {
        Err("Enter a three-letter language code, for example ell or eng.".into())
    }
}
pub(crate) fn base64(bytes: &[u8]) -> String {
    const ABC: &[u8] = b"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
    let mut out = String::with_capacity(bytes.len().div_ceil(3) * 4);
    for chunk in bytes.chunks(3) {
        let a = chunk[0] as usize;
        let b = chunk.get(1).copied().unwrap_or(0) as usize;
        let c = chunk.get(2).copied().unwrap_or(0) as usize;
        out.push(ABC[a >> 2] as char);
        out.push(ABC[((a & 3) << 4) | (b >> 4)] as char);
        out.push(if chunk.len() > 1 {
            ABC[((b & 15) << 2) | (c >> 6)] as char
        } else {
            '='
        });
        out.push(if chunk.len() > 2 {
            ABC[c & 63] as char
        } else {
            '='
        });
    }
    out
}
pub(crate) fn upload_file(params: &Value, limit: u64) -> Result<(Vec<u8>, String), String> {
    let path = PathBuf::from(string_of(params, "path"));
    if !path.is_absolute() {
        return Err("Choose a local file first.".into());
    }
    let file = std::fs::File::open(&path).map_err(|e| format!("Cannot open selected file: {e}"))?;
    if !file.metadata().map_err(|e| e.to_string())?.is_file() {
        return Err("Choose a regular file.".into());
    }
    let mut bytes = Vec::new();
    file.take(limit + 1)
        .read_to_end(&mut bytes)
        .map_err(|e| e.to_string())?;
    if bytes.len() as u64 > limit {
        return Err("The selected file is too large.".into());
    }
    let ext = path
        .extension()
        .and_then(|s| s.to_str())
        .unwrap_or("")
        .to_lowercase();
    Ok((bytes, ext))
}
fn tracks(item: &Value) -> Vec<Value> {
    let source = item["MediaSources"]
        .as_array()
        .and_then(|s| s.first())
        .unwrap_or(item);
    let streams = source
        .get("MediaStreams")
        .or_else(|| item.get("MediaStreams"))
        .and_then(Value::as_array)
        .cloned()
        .unwrap_or_default();
    media::subtitle_tracks(&streams)
}

fn commands(item: &Value, policy: &Value) -> Vec<Value> {
    let admin = policy["IsAdministrator"] == true;
    let kind = string_of(item, "Type");
    let video = item["MediaType"] == "Video"
        || ["Movie", "Episode", "Series", "Season", "MusicVideo"].contains(&kind.as_str());
    let folder = item["IsFolder"] == true;
    let ordinary = ![
        "TvChannel",
        "Program",
        "Timer",
        "SeriesTimer",
        "UserView",
        "UserRootFolder",
    ]
    .contains(&kind.as_str());
    let mut out = Vec::new();
    let mut add = |id: &str, label: &str| out.push(json!({"id":id,"label":label}));
    if ordinary && (admin || policy["EnableCollectionManagement"] == true) {
        add("collection", "Add to collection");
    }
    if ordinary && video {
        add("playlist", "Add to playlist");
    }
    if !folder && item["CanDownload"] == true && policy["EnableContentDownloading"] != false {
        add("download", "Download");
    }
    if video && !folder && ordinary {
        add("link", "Copy Jellyfin Link");
    }
    if ordinary && item["CanDelete"] == true {
        add("delete", "Delete media");
    }
    if ordinary && admin {
        add("metadata", "Edit metadata");
        add("images", "Edit images");
    }
    if ordinary && video && !folder && (admin || policy["EnableSubtitleManagement"] == true) {
        add("subtitles", "Edit subtitles");
    }
    if admin
        && [
            "Movie",
            "Series",
            "BoxSet",
            "MusicVideo",
            "Book",
            "MusicAlbum",
            "MusicArtist",
        ]
        .contains(&kind.as_str())
    {
        add("identify", "Identify");
    }
    if !folder && video {
        add("info", "Media Info");
    }
    if ordinary && admin {
        add("refresh", "Refresh metadata");
    }
    out
}

pub fn request(state: &State, params: &Value) -> Result<Value, String> {
    request_inner(state, params, false)
}

// Called only after libraries::handle has resolved the current library UUID
// and checked its snapshot and administrator permission.
pub(crate) fn library_images(state: &State, params: &Value) -> Result<Value, String> {
    request_inner(state, params, true)
}

fn request_inner(state: &State, params: &Value, library_images: bool) -> Result<Value, String> {
    let id = string_of(params, "itemId");
    let item = fetch_item(state, &id)?;
    let user = http_get(
        &format!("{}/Users/Me", state.config.server),
        state.token.as_deref().unwrap_or_default(),
    )?;
    let options = commands(&item, &user["Policy"]);
    let action = string_of(params, "action");
    if action == "menu" {
        return Ok(json!({"commands":options, "item":present_item(state, &item)}));
    }
    let group = action.split('.').next().unwrap_or("");
    if library_images {
        if group != "images"
            || user["Policy"]["IsAdministrator"] != true
            || user["Policy"]["IsDisabled"] == true
        {
            return Err("Library images require an active administrator.".into());
        }
    } else if !options.iter().any(|c| c["id"] == group) {
        return Err("Your account cannot perform this action on this item.".into());
    }
    let token = state.token.as_deref().unwrap_or_default();
    let base = format!("/Items/{id}");
    match action.as_str() {
        "info" => crate::details::details(state, params),
        "link" => {
            Ok(json!({"url":format!("{}/web/index.html#!/details?id={id}",state.config.server)}))
        }
        "collection.list" | "playlist.list" => {
            let kind = if group == "collection" {
                "BoxSet"
            } else {
                "Playlist"
            };
            let url = format!("{}/Users/{}/Items?Recursive=true&IncludeItemTypes={kind}&SortBy=SortName&Limit=500", state.config.server,state.config.user_id);
            let response = http_get(&url, token)?;
            Ok(
                json!({"items":response["Items"].as_array().cloned().unwrap_or_default().iter().take(500).map(|v| json!({"id":v["Id"],"name":v["Name"]})).collect::<Vec<_>>()}),
            )
        }
        "collection.add" | "playlist.add" => {
            confirmed(params)?;
            let target = string_of(params, "targetId");
            let name = string_of(params, "name");
            if !target.is_empty() {
                if !media::valid_id(&target) {
                    return Err("Invalid destination ID.".into());
                }
                let path = if group == "collection" {
                    format!("/Collections/{target}/Items?ids={id}")
                } else {
                    format!(
                        "/Playlists/{target}/Items?ids={id}&userId={}",
                        state.config.user_id
                    )
                };
                send(state, "POST", &path, None)
            } else {
                if name.trim().is_empty() || name.len() > 256 {
                    return Err("Enter a name for the new destination.".into());
                }
                if group == "collection" {
                    send(
                        state,
                        "POST",
                        &format!("/Collections?name={}&ids={id}", encode(name.trim())),
                        None,
                    )
                } else {
                    send(
                        state,
                        "POST",
                        "/Playlists",
                        Some(
                            &json!({"Name":name.trim(),"Ids":[id],"UserId":state.config.user_id,"MediaType":"Video","IsPublic":false}),
                        ),
                    )
                }
            }
        }
        "metadata.get" => {
            let mut fields = json!({});
            for key in EDIT_FIELDS {
                fields[*key] = item[*key].clone();
            }
            Ok(json!({"fields":fields}))
        }
        "metadata.save" => {
            confirmed(params)?;
            let fields = params["fields"]
                .as_object()
                .ok_or("Invalid metadata fields.")?;
            let mut updated = item.clone();
            for (key, value) in fields {
                if !EDIT_FIELDS.contains(&key.as_str()) {
                    return Err(format!("This metadata field cannot be edited: {key}"));
                }
                updated[key] = value.clone();
            }
            if string_of(&updated, "Name").trim().is_empty() {
                return Err("Title cannot be empty.".into());
            }
            send(state, "POST", &base, Some(&updated))
        }
        "images.get" => {
            let response = http_get(&format!("{}{base}/Images", state.config.server), token)?;
            let list = response.as_array().cloned().unwrap_or_default();
            Ok(json!({"images":list.iter().take(200).filter_map(|v| {
                let kind=image_type(&json!({"imageType":v["ImageType"]})).ok()?;
                let index=v["ImageIndex"].as_u64().unwrap_or(0);
                let tag=string_of(v,"ImageTag");
                if tag.len()>128 || !tag.bytes().all(|b| b.is_ascii_alphanumeric() || matches!(b,b'-'|b'_')) {return None}
                let url=crate::relay::image(state,&format!("{base}/Images/{kind}/{index}?maxHeight=360&tag={tag}"));
                Some(json!({"type":kind,"index":index,"width":v["Width"],"height":v["Height"],"url":url}))
            }).collect::<Vec<_>>()}))
        }
        "images.search" => {
            let kind = image_type(params)?;
            let response = http_get(
                &format!(
                    "{}{base}/RemoteImages?type={kind}&includeAllLanguages=true&limit=60",
                    state.config.server
                ),
                token,
            )?;
            Ok(
                json!({"images":response["Images"].as_array().cloned().unwrap_or_default().into_iter().filter(|v| { let u=string_of(v,"Url");u.starts_with("https://")||u.starts_with("http://") }).take(60).collect::<Vec<_>>()}),
            )
        }
        "images.set" => {
            confirmed(params)?;
            let kind = image_type(params)?;
            let url = string_of(params, "url");
            if url.len() > 8192 || !(url.starts_with("http://") || url.starts_with("https://")) {
                return Err("Enter an HTTP(S) image URL.".into());
            }
            send(
                state,
                "POST",
                &format!(
                    "{base}/RemoteImages/Download?type={kind}&imageUrl={}",
                    encode(&url)
                ),
                None,
            )
        }
        "images.upload" => {
            confirmed(params)?;
            let kind = image_type(params)?;
            let (bytes, ext) = upload_file(params, 20 * 1024 * 1024)?;
            let mime = match ext.as_str() {
                "jpg" | "jpeg" => "image/jpeg",
                "png" => "image/png",
                "webp" => "image/webp",
                "gif" => "image/gif",
                _ => return Err("Choose a JPEG, PNG, WebP, or GIF image.".into()),
            };
            ureq::post(&format!("{}{base}/Images/{kind}", state.config.server))
                .set("Authorization", &authorization(state))
                .set("Content-Type", mime)
                .timeout(Duration::from_secs(60))
                .send_string(&base64(&bytes))
                .map_err(action_error)?;
            Ok(json!({}))
        }
        "images.delete" | "images.reorder" => {
            confirmed(params)?;
            let kind = image_type(params)?;
            let n = index(params, "index")?;
            if action == "images.delete" {
                send(state, "DELETE", &format!("{base}/Images/{kind}/{n}"), None)
            } else {
                let dest = index(params, "newIndex")?;
                send(
                    state,
                    "POST",
                    &format!("{base}/Images/{kind}/{n}/Index?newIndex={dest}"),
                    None,
                )
            }
        }
        "subtitles.get" => Ok(json!({"tracks":tracks(&item)})),
        "subtitles.search" => {
            let lang = language(params)?;
            let response = http_get(
                &format!(
                    "{}{base}/RemoteSearch/Subtitles/{lang}?isPerfectMatch=false",
                    state.config.server
                ),
                token,
            )?;
            Ok(
                json!({"results":response.as_array().cloned().unwrap_or_default().into_iter().take(100).collect::<Vec<_>>()}),
            )
        }
        "subtitles.download" => {
            confirmed(params)?;
            let remote = string_of(params, "subtitleId");
            if remote.is_empty() || remote.len() > 1024 {
                return Err("Invalid subtitle result.".into());
            }
            send(
                state,
                "POST",
                &format!("{base}/RemoteSearch/Subtitles/{}", encode(&remote)),
                None,
            )
        }
        "subtitles.upload" => {
            confirmed(params)?;
            let lang = language(params)?;
            let (bytes, ext) = upload_file(params, 10 * 1024 * 1024)?;
            if !["srt", "vtt", "ass", "ssa", "sub"].contains(&ext.as_str()) {
                return Err("Choose a subtitle file (SRT, VTT, ASS, SSA, or SUB).".into());
            }
            send(
                state,
                "POST",
                &format!("/Videos/{id}/Subtitles"),
                Some(
                    &json!({"Language":lang,"Format":ext,"IsForced":params["forced"]==true,"IsHearingImpaired":params["hearingImpaired"]==true,"Data":base64(&bytes)}),
                ),
            )
        }
        "subtitles.delete" => {
            confirmed(params)?;
            let n = index(params, "index")?;
            if !tracks(&item)
                .iter()
                .any(|t| t["index"].as_u64() == Some(n) && t["external"] == true)
            {
                return Err("Only external subtitle files can be deleted.".into());
            }
            send(
                state,
                "DELETE",
                &format!("/Videos/{id}/Subtitles/{n}"),
                None,
            )
        }
        "identify.search" => {
            let kind = string_of(&item, "Type");
            let name = string_of(params, "name");
            if name.len() > 512 {
                return Err("Search title is too long.".into());
            }
            let ids = params
                .get("providerIds")
                .filter(|v| v.is_object())
                .cloned()
                .unwrap_or_else(|| json!({}));
            send(state,"POST",&format!("/Items/RemoteSearch/{kind}"),Some(&json!({"ItemId":id,"SearchInfo":{"Name":name,"Year":params["year"],"ProviderIds":ids}})))
                .map(|v|json!({"results":v.as_array().cloned().unwrap_or_default().into_iter().take(100).collect::<Vec<_>>()}))
        }
        "identify.apply" => {
            confirmed(params)?;
            let result = params["result"]
                .as_object()
                .ok_or("Choose an identification result first.")?;
            let mut selected = json!({});
            for key in [
                "Name",
                "ProviderIds",
                "ProductionYear",
                "PremiereDate",
                "SearchProviderName",
                "ImageUrl",
                "Overview",
            ] {
                if let Some(v) = result.get(key) {
                    selected[key] = v.clone();
                }
            }
            if selected["ProviderIds"]
                .as_object()
                .is_none_or(|v| v.is_empty())
            {
                return Err("The identification result has no provider IDs.".into());
            }
            send(
                state,
                "POST",
                &format!(
                    "/Items/RemoteSearch/Apply/{id}?replaceAllImages={}",
                    params["replaceImages"] == true
                ),
                Some(&selected),
            )
        }
        "refresh" => {
            confirmed(params)?;
            let mode = if params["full"] == true {
                "FullRefresh"
            } else {
                "Default"
            };
            send(state,"POST",&format!("{base}/Refresh?metadataRefreshMode={mode}&imageRefreshMode={mode}&replaceAllMetadata={}&replaceAllImages={}",params["replaceMetadata"]==true,params["replaceImages"]==true),None)
        }
        "delete" => {
            confirmed(params)?;
            send(state, "DELETE", &base, None)
        }
        "download" => {
            confirmed(params)?;
            download(state, params, &item)
        }
        _ => Err("Unknown poster action.".into()),
    }
}

fn download(state: &State, params: &Value, item: &Value) -> Result<Value, String> {
    let target = PathBuf::from(string_of(params, "path"));
    if !target.is_absolute() || target.file_name().is_none() {
        return Err("Choose a local save filename.".into());
    }
    if target.exists() && params["overwrite"] != true {
        return Err("Confirm overwriting the existing download.".into());
    }
    let server = state.config.server.clone();
    let auth = authorization(state);
    let id = string_of(item, "Id");
    let title = string_of(item, "Name");
    let stamp = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map_err(|e| e.to_string())?
        .as_nanos();
    let partial = target.with_file_name(format!(".finarchy-{}-{stamp}.part", std::process::id()));
    let output = std::fs::OpenOptions::new()
        .write(true)
        .create_new(true)
        .open(&partial)
        .map_err(|e| format!("Cannot create download: {e}"))?;
    let overwrite = params["overwrite"] == true;
    let active_downloads = state.active_downloads.clone();
    active_downloads.fetch_add(1, std::sync::atomic::Ordering::Relaxed);
    std::thread::spawn(move || {
        let result = (|| -> Result<(), String> {
            let response = ureq::AgentBuilder::new()
                .redirects(0)
                .build()
                .get(&format!("{server}/Items/{id}/Download"))
                .set("Authorization", &auth)
                .timeout(Duration::from_secs(600))
                .call()
                .map_err(action_error)?;
            if response.status() != 200 {
                return Err("Jellyfin did not return the original file.".into());
            }
            let expected = response
                .header("Content-Length")
                .map(str::parse::<u64>)
                .transpose()
                .map_err(|_| "Invalid download size.")?;
            crate::download::copy(
                response.into_reader(),
                &output,
                expected,
                0,
                || false,
                |_| {},
            )?;
            if !overwrite && target.exists() {
                return Err(
                    "The destination appeared during the download; it was not overwritten.".into(),
                );
            }
            if overwrite {
                std::fs::rename(&partial, &target).map_err(|e| e.to_string())?;
            } else {
                std::fs::hard_link(&partial, &target).map_err(|e| e.to_string())?;
                std::fs::remove_file(&partial).map_err(|e| e.to_string())?;
            }
            Ok(())
        })();
        if result.is_err() {
            let _ = std::fs::remove_file(&partial);
        }
        active_downloads.fetch_sub(1, std::sync::atomic::Ordering::Release);
        notify(
            "task.finished",
            json!({"title":title,"error":result.err(),"message":"Download finished."}),
        );
    });
    Ok(json!({"started":true}))
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn encoding_matches_jellyfin_uploads() {
        assert_eq!(base64(b""), "");
        assert_eq!(base64(b"f"), "Zg==");
        assert_eq!(base64(b"fo"), "Zm8=");
        assert_eq!(base64(b"foo"), "Zm9v");
        assert_eq!(encode("a &/β"), "a%20%26%2F%CE%B2");
    }
    #[test]
    fn menu_obeys_permissions() {
        let item = json!({"Type":"Movie","MediaType":"Video","CanDelete":true,"CanDownload":true});
        let admin = commands(&item, &json!({"IsAdministrator":true}));
        assert_eq!(admin.len(), 11);
        let regular = commands(
            &item,
            &json!({"IsAdministrator":false,"EnableContentDownloading":false}),
        );
        assert!(!regular.iter().any(
            |x| ["metadata", "images", "identify", "refresh", "download"]
                .contains(&x["id"].as_str().unwrap())
        ));
        assert!(confirmed(&json!({})).is_err());
    }
}
