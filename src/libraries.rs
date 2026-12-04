//! Native administrator library configuration. No global scan or file deletion.
use crate::{json, policy, State, Value};
use std::io::Read;
use std::time::Duration;

const TYPES: &[&str] = &[
    "movies",
    "tvshows",
    "music",
    "musicvideos",
    "homevideos",
    "books",
    "mixed",
    "boxsets",
];
const BOOLS: &[&str] = &[
    "Enabled",
    "EnableRealtimeMonitor",
    "EnablePhotos",
    "EnableLUFSScan",
    "EnableChapterImageExtraction",
    "ExtractChapterImagesDuringLibraryScan",
    "EnableTrickplayImageExtraction",
    "ExtractTrickplayImagesDuringLibraryScan",
    "SaveLocalMetadata",
    "EnableAutomaticSeriesGrouping",
    "EnableEmbeddedTitles",
    "EnableEmbeddedExtrasTitles",
    "EnableEmbeddedEpisodeInfos",
    "SkipSubtitlesIfEmbeddedSubtitlesPresent",
    "SkipSubtitlesIfAudioTrackMatches",
    "RequirePerfectSubtitleMatch",
    "SaveSubtitlesWithMedia",
    "SaveLyricsWithMedia",
    "SaveTrickplayWithMedia",
    "AutomaticallyAddToCollection",
];
const STRINGS: &[&str] = &[
    "PreferredMetadataLanguage",
    "MetadataCountryCode",
    "SeasonZeroDisplayName",
];
fn fields() -> Value {
    let mut fields: Vec<Value> = BOOLS
        .iter()
        .map(|key| json!({"key":key,"kind":"boolean","locked":false}))
        .collect();
    for key in STRINGS {
        fields.push(json!({"key":key,"kind":"text","locked":false,"nullable":true}));
    }
    fields.push(
        json!({"key":"AutomaticRefreshIntervalDays","kind":"integer","minimum":0,"locked":false}),
    );
    fields.push(json!({"key":"SubtitleDownloadLanguages","kind":"list","nullable":true,"locked":false,"help":"JSON array of subtitle language codes, for example [\"ell\",\"eng\"]. [] clears the list."}));
    fields.push(json!({"key":"AllowEmbeddedSubtitles","kind":"enum","locked":false,"choices":["AllowAll","AllowText","AllowImage","AllowNone"]}));
    json!(fields)
}
fn request(
    state: &State,
    method: &str,
    path: &str,
    query: &[(&str, String)],
    body: Option<Value>,
) -> Result<Value, String> {
    let mut req = ureq::AgentBuilder::new()
        .redirects(0)
        .timeout(Duration::from_secs(20))
        .build()
        .request(method, &format!("{}{path}", state.config.server))
        .set(
            "Authorization",
            &format!(
                "MediaBrowser Token=\"{}\"",
                state.token.as_deref().unwrap_or_default()
            ),
        )
        .set("Accept", "application/json");
    for (key, value) in query {
        req = req.query(key, value);
    }
    let response=match body { Some(body)=>req.send_json(body),None=>req.call() }
        .map_err(|_| "Jellyfin could not complete the library request. Check permissions and connection. Refresh before retrying a submitted change; it may already have applied.".to_string())?;
    if ![200, 201, 204].contains(&response.status()) {
        return Err("Jellyfin redirected or rejected the library request. Refresh before retrying a change.".into());
    }
    let mut bytes = Vec::new();
    response
        .into_reader()
        .take(2 * 1024 * 1024 + 1)
        .read_to_end(&mut bytes)
        .map_err(|_| {
            "Could not read library data. Refresh before retrying a change.".to_string()
        })?;
    if bytes.len() > 2 * 1024 * 1024 {
        return Err("Library response is too large. Refresh before retrying a change.".into());
    }
    if bytes.is_empty() {
        return Ok(Value::Null);
    }
    serde_json::from_slice(&bytes)
        .map_err(|_| "Invalid library response. Refresh before retrying a change.".into())
}
fn administrator(state: &State) -> Result<(), String> {
    if !state.configured() {
        return Err("Not signed in.".into());
    }
    let user = request(state, "GET", "/Users/Me", &[], None)?;
    if user["Policy"]["IsAdministrator"] != true || user["Policy"]["IsDisabled"] == true {
        return Err("Library management requires an active administrator.".into());
    }
    Ok(())
}
fn text(value: &Value, key: &str) -> String {
    value[key]
        .as_str()
        .unwrap_or_default()
        .chars()
        .take(512)
        .collect()
}
fn identity_pending(row: &Value) -> bool {
    row.get("ItemId")
        .is_none_or(|id| id.is_null() || id.as_str() == Some(""))
}
fn list(state: &State) -> Result<Vec<Value>, String> {
    let value = request(state, "GET", "/Library/VirtualFolders", &[], None)?;
    let rows = value
        .as_array()
        .ok_or("Jellyfin returned an invalid library list.")?;
    if rows.len() > 500 {
        return Err("More than 500 libraries returned; pagination is not supported yet.".into());
    }
    for row in rows {
        if !(identity_pending(row) || row["ItemId"].as_str().is_some_and(policy::guid))
            || !row["Name"].is_string()
            || !row["Locations"].as_array().is_some_and(|paths| {
                paths.len() <= 64
                    && paths
                        .iter()
                        .all(|p| p.as_str().is_some_and(|s| s.len() <= 2048))
            })
        {
            return Err("Jellyfin returned invalid library identifiers or folder paths.".into());
        }
    }
    Ok(rows.clone())
}
fn snapshot(row: &Value) -> Value {
    json!({"name":row["Name"],"type":row["CollectionType"],"paths":row["Locations"]})
}
fn summary(row: &Value) -> Value {
    json!({"id":text(row,"ItemId"),"identityPending":identity_pending(row),"name":text(row,"Name"),"type":text(row,"CollectionType"),"paths":row["Locations"],
        "status":text(row,"RefreshStatus"),"progress":row["RefreshProgress"].as_f64().filter(|n|n.is_finite()&&(0.0..=100.0).contains(n))})
}
fn cover(state: &State, id: &str) -> Result<String, String> {
    let response = ureq::AgentBuilder::new()
        .redirects(0)
        .timeout(std::time::Duration::from_secs(10))
        .build()
        .get(&format!(
            "{}/Items/{id}/Images/Primary",
            state.config.server
        ))
        .query("maxWidth", "480")
        .query("format", "Png")
        .set(
            "Authorization",
            &format!(
                "MediaBrowser Token=\"{}\"",
                state.token.as_deref().unwrap_or_default()
            ),
        )
        .call();
    let response = match response {
        Ok(response) if response.status() == 200 => response,
        Err(ureq::Error::Status(404, _)) => return Ok(String::new()),
        _ => return Err("Could not load this library image.".into()),
    };
    let mut bytes = Vec::new();
    response
        .into_reader()
        .take(1024 * 1024 + 1)
        .read_to_end(&mut bytes)
        .map_err(|_| "Could not read this library image.")?;
    if bytes.len() > 1024 * 1024
        || bytes.len() < 24
        || !bytes.starts_with(b"\x89PNG\r\n\x1a\n")
        || &bytes[12..16] != b"IHDR"
    {
        return Err("Invalid or oversized library image.".into());
    }
    let width = u32::from_be_bytes(bytes[16..20].try_into().unwrap());
    let height = u32::from_be_bytes(bytes[20..24].try_into().unwrap());
    if width == 0 || height == 0 || width > 2048 || height > 2048 {
        return Err("Library image dimensions are too large.".into());
    }
    Ok(format!(
        "data:image/png;base64,{}",
        crate::actions::base64(&bytes)
    ))
}
fn name(value: &Value) -> Result<&str, String> {
    value.as_str().filter(|s| !s.is_empty() && *s==s.trim() && s.len()<=256 && !s.chars().any(|c| c.is_control() || "/\\".contains(c)))
        .ok_or_else(|| "Enter a library name of 1–256 bytes without surrounding spaces, slashes or control characters.".into())
}
fn path(value: &Value) -> Result<&str, String> {
    let s = value
        .as_str()
        .filter(|s| {
            !s.is_empty() && s.len() <= 2048 && *s == s.trim() && !s.chars().any(char::is_control)
        })
        .ok_or("Enter an absolute server folder path of at most 2048 bytes.")?;
    let bytes = s.as_bytes();
    let absolute = s.starts_with('/')
        || s.starts_with("\\\\")
        || (bytes.len() > 3
            && bytes[0].is_ascii_alphabetic()
            && bytes[1] == b':'
            && b"/\\".contains(&bytes[2]));
    let parts: Vec<&str> = s.split(['/', '\\']).filter(|p| !p.is_empty()).collect();
    if !absolute
        || parts.is_empty()
        || (s.starts_with("\\\\") && parts.len() < 2)
        || parts.iter().any(|p| *p == ".." || *p == ".")
        || (parts.len() == 1 && parts[0].ends_with(':'))
    {
        return Err("Use an absolute server/container folder, not a URL, filesystem root, relative path or parent traversal.".into());
    }
    Ok(s)
}
fn merge_options(current: &Value, params: &Value) -> Result<Value, String> {
    let changes = params["changes"]
        .as_object()
        .filter(|m| !m.is_empty())
        .ok_or("Choose at least one library option change.")?;
    let expected = params["expectedOptions"]
        .as_object()
        .ok_or("Reload library options before editing.")?;
    let mut merged = current
        .as_object()
        .cloned()
        .ok_or("Jellyfin returned no library options.")?;
    let mut count = 0;
    for (key, value) in changes {
        let valid = if BOOLS.contains(&key.as_str()) {
            value.is_boolean()
        } else if STRINGS.contains(&key.as_str()) {
            value.is_null()
                || value
                    .as_str()
                    .is_some_and(|s| s.len() <= 256 && !s.chars().any(char::is_control))
        } else if key == "AutomaticRefreshIntervalDays" {
            value.as_i64().is_some_and(|n| (0..=36500).contains(&n))
        } else if key == "SubtitleDownloadLanguages" {
            value.is_null()
                || value.as_array().is_some_and(|a| {
                    a.len() <= 32
                        && a.iter().all(|v| {
                            v.as_str().is_some_and(|s| {
                                !s.is_empty()
                                    && s.len() <= 32
                                    && s.chars().all(|c| c.is_ascii_alphabetic() || c == '-')
                            })
                        })
                })
        } else if key == "AllowEmbeddedSubtitles" {
            value
                .as_str()
                .is_some_and(|s| ["AllowAll", "AllowText", "AllowImage", "AllowNone"].contains(&s))
        } else {
            return Err(format!("Unsupported library option: {key}"));
        };
        if !valid {
            return Err(format!("Invalid value for library option {key}."));
        }
        let old = merged.get(key).unwrap_or(&Value::Null);
        if old == value {
            continue;
        }
        if expected.get(key).unwrap_or(&Value::Null) != old {
            return Err(format!(
                "{key} changed on Jellyfin. Reload the library before saving."
            ));
        }
        merged.insert(key.clone(), value.clone());
        count += 1;
    }
    if count == 0 {
        return Err("No library option changes to save.".into());
    }
    Ok(Value::Object(merged))
}
pub fn handle(state: &State, params: &Value) -> Result<Value, String> {
    let action = params["action"].as_str().unwrap_or("list");
    if ![
        "list",
        "get",
        "create",
        "name.save",
        "options.save",
        "path.add",
        "path.remove",
        "scan",
        "remove",
        "images.get",
        "images.search",
        "images.upload",
        "images.set",
        "images.delete",
        "images.reorder",
        "cover",
    ]
    .contains(&action)
    {
        return Err("Unknown libraries action.".into());
    }
    administrator(state)?;
    let rows = list(state)?;
    if action == "list" {
        let rows: Vec<Value> = rows.iter().map(summary).collect();
        administrator(state)?;
        return Ok(json!({"libraries":rows,"collectionTypes":TYPES}));
    }
    if !["get", "cover", "images.get", "images.search"].contains(&action)
        && params["confirmed"] != true
    {
        return Err("Confirm this library change first.".into());
    }
    if action == "create" {
        let new_name = name(&params["name"])?;
        if rows.iter().any(|r| {
            r["Name"]
                .as_str()
                .is_some_and(|n| n.eq_ignore_ascii_case(new_name))
        }) {
            return Err("A library with that name already exists. Refresh the list.".into());
        }
        let kind = params["collectionType"]
            .as_str()
            .filter(|s| TYPES.contains(s))
            .ok_or("Choose a supported library content type.")?;
        let paths = params["paths"]
            .as_array()
            .filter(|p| !p.is_empty() && p.len() <= 64)
            .ok_or("Choose between 1 and 64 server folders.")?;
        let mut query = vec![
            ("name", new_name.into()),
            ("collectionType", kind.into()),
            ("refreshLibrary", "false".into()),
        ];
        let mut seen = std::collections::HashSet::new();
        for p in paths {
            let p = path(p)?;
            if !seen.insert(p) {
                return Err("Remove duplicate folder paths.".into());
            }
            query.push(("paths", p.into()));
        }
        administrator(state)?;
        request(
            state,
            "POST",
            "/Library/VirtualFolders",
            &query,
            Some(json!({})),
        )?;
        return Ok(
            json!({"ok":true,"message":"Library creation accepted. Review its settings, then explicitly request a scan."}),
        );
    }
    let id = params["libraryId"]
        .as_str()
        .filter(|s| policy::guid(s))
        .ok_or("Choose a valid library UUID.")?;
    let matches: Vec<&Value> = rows
        .iter()
        .filter(|r| {
            r["ItemId"].as_str().is_some_and(|s| {
                s.replace('-', "")
                    .eq_ignore_ascii_case(&id.replace('-', ""))
            })
        })
        .collect();
    if matches.len() != 1 {
        return Err(
            "The selected library no longer exists, has ambiguous identity, or is waiting for a server identifier. Refresh the library list."
                .into(),
        );
    }
    let row = matches[0];
    if action == "cover" {
        let image = cover(state, id)?;
        administrator(state)?;
        return Ok(json!({"image":image}));
    }
    if action == "get" {
        let mut options = json!({});
        for field in fields().as_array().unwrap() {
            let key = field["key"].as_str().unwrap();
            if let Some(v) = row["LibraryOptions"].get(key) {
                options[key] = v.clone();
            }
        }
        administrator(state)?;
        return Ok(
            json!({"library":summary(row),"expected":snapshot(row),"options":options,"optionFields":fields()}),
        );
    }
    if params["expected"] != snapshot(row) {
        return Err(
            "Library name, type or paths changed on Jellyfin. Reload before making changes.".into(),
        );
    }
    if action.starts_with("images.") {
        let mut args = params.clone();
        args["itemId"] = json!(id);
        administrator(state)?;
        return crate::actions::library_images(state, &args);
    }
    let current_name = row["Name"].as_str().unwrap();
    let base_query = vec![
        ("name", current_name.to_string()),
        ("refreshLibrary", "false".into()),
    ];
    let (method, endpoint, query, body) = match action {
        "name.save" => {
            let new_name = name(&params["name"])?;
            if new_name == current_name {
                return Err("Choose a different library name.".into());
            }
            if rows.iter().any(|r| {
                r["Name"]
                    .as_str()
                    .is_some_and(|n| n.eq_ignore_ascii_case(new_name))
            }) {
                return Err("A library with that name already exists.".into());
            }
            let mut query = base_query;
            query.push(("newName", new_name.into()));
            (
                "POST",
                "/Library/VirtualFolders/Name".to_string(),
                query,
                None,
            )
        }
        "options.save" => (
            "POST",
            "/Library/VirtualFolders/LibraryOptions".into(),
            vec![],
            Some(json!({"Id":id,"LibraryOptions":merge_options(&row["LibraryOptions"],params)?})),
        ),
        "path.add" | "path.remove" => {
            let folder = path(&params["path"])?;
            let exists = row["Locations"]
                .as_array()
                .unwrap()
                .iter()
                .any(|p| p.as_str() == Some(folder));
            if (action == "path.add" && exists) || (action == "path.remove" && !exists) {
                return Err(
                    "The folder list changed or already has the requested state. Reload it.".into(),
                );
            }
            if action == "path.add" && row["Locations"].as_array().unwrap().len() >= 64 {
                return Err("At most 64 folders are supported per library.".into());
            }
            if action == "path.add" {
                (
                    "POST",
                    "/Library/VirtualFolders/Paths".into(),
                    vec![("refreshLibrary", "false".into())],
                    Some(json!({"Name":current_name,"Path":folder})),
                )
            } else {
                let mut query = base_query;
                query.push(("path", folder.into()));
                (
                    "DELETE",
                    "/Library/VirtualFolders/Paths".into(),
                    query,
                    None,
                )
            }
        }
        "scan" => (
            "POST",
            format!("/Items/{id}/Refresh"),
            vec![
                ("metadataRefreshMode", "Default".into()),
                ("imageRefreshMode", "Default".into()),
                ("replaceAllMetadata", "false".into()),
                ("replaceAllImages", "false".into()),
            ],
            None,
        ),
        "remove" => {
            if params["confirmName"].as_str() != Some(current_name) {
                return Err("Type the exact library name to confirm removal.".into());
            }
            ("DELETE", "/Library/VirtualFolders".into(), base_query, None)
        }
        _ => unreachable!(),
    };
    administrator(state)?;
    request(state, method, &endpoint, &query, body)?;
    Ok(
        json!({"ok":true,"message":if action=="scan" {"Library refresh requested; this is not proof the scan has finished. Refresh to check reported status."} else {"Library change accepted. No automatic full-server scan was requested."}}),
    )
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn folders_are_server_paths_not_urls_or_traversals() {
        for s in ["/data/movies", "C:\\Media\\Movies", "\\\\server\\share"] {
            assert!(path(&json!(s)).is_ok(), "{s}");
        }
        for s in [
            "/",
            "C:\\",
            "../movies",
            "/data/../private",
            "https://host/media",
            "smb://user:password@host/share",
            "relative",
            "/data\nfolder",
        ] {
            assert!(path(&json!(s)).is_err(), "{s}");
        }
    }
    #[test]
    fn options_merge_preserves_providers_paths_and_requires_fresh_edited_values() {
        let current = json!({"EnableRealtimeMonitor":true,"FutureField":7,"PathInfos":[{"Path":"/data/movies"}],"TypeOptions":[{"Type":"Movie","MetadataFetchers":["Synthetic provider"]}]});
        let params = json!({"changes":{"EnableRealtimeMonitor":false},"expectedOptions":{"EnableRealtimeMonitor":true}});
        let merged = merge_options(&current, &params).unwrap();
        assert_eq!(merged["PathInfos"], current["PathInfos"]);
        assert_eq!(merged["FutureField"], 7);
        assert_eq!(merged["TypeOptions"], current["TypeOptions"]);
        assert!(merge_options(
            &current,
            &json!({"changes":{"PathInfos":[]},"expectedOptions":current})
        )
        .is_err());
        assert!(merge_options(&current,&json!({"changes":{"EnableRealtimeMonitor":false},"expectedOptions":{"EnableRealtimeMonitor":false}})).is_err());
    }
}
