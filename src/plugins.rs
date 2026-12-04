//! Administrator plugin management. Never fetch archives or restart Jellyfin here.
use crate::{json, policy, State, Value};
use ring::digest::{digest, SHA256};
use std::io::Read;
use std::time::Duration;

fn request(
    state: &State,
    method: &str,
    path: &str,
    query: &[(&str, String)],
) -> Result<Value, String> {
    let mut req = ureq::AgentBuilder::new()
        .redirects(0)
        .timeout(Duration::from_secs(30))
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
    let response=req.call().map_err(|_| "Jellyfin could not complete the plugins request. Check permissions, repository availability and connection. Refresh before retrying a submitted change; it may already have applied.".to_string())?;
    if ![200, 201, 202, 204].contains(&response.status()) {
        return Err("Jellyfin redirected or rejected the plugins request. Refresh before retrying a change.".into());
    }
    let mut bytes = Vec::new();
    response
        .into_reader()
        .take(8 * 1024 * 1024 + 1)
        .read_to_end(&mut bytes)
        .map_err(|_| "Could not read plugin data. Refresh before retrying a change.".to_string())?;
    if bytes.len() > 8 * 1024 * 1024 {
        return Err("Plugins response is too large. Refresh before retrying a change.".into());
    }
    if bytes.is_empty() {
        return Ok(Value::Null);
    }
    serde_json::from_slice(&bytes)
        .map_err(|_| "Invalid plugins response. Refresh before retrying a change.".into())
}
fn administrator(state: &State) -> Result<(), String> {
    if !state.configured() {
        return Err("Not signed in.".into());
    }
    let user = request(state, "GET", "/Users/Me", &[])?;
    if user["Policy"]["IsAdministrator"] != true || user["Policy"]["IsDisabled"] == true {
        return Err("Plugin management requires an active administrator.".into());
    }
    Ok(())
}
fn text(value: &Value, key: &str, limit: usize) -> String {
    value[key]
        .as_str()
        .unwrap_or_default()
        .chars()
        .take(limit)
        .collect()
}
fn same_id(a: &str, b: &str) -> bool {
    a.replace('-', "").eq_ignore_ascii_case(&b.replace('-', ""))
}
fn version(s: &str) -> Option<[u32; 4]> {
    if s.is_empty() || s.len() > 64 {
        return None;
    }
    let mut result = [0; 4];
    let pieces: Vec<&str> = s.split('.').collect();
    if pieces.is_empty() || pieces.len() > 4 {
        return None;
    }
    for (i, piece) in pieces.iter().enumerate() {
        if piece.is_empty() || !piece.bytes().all(|b| b.is_ascii_digit()) {
            return None;
        }
        result[i] = piece.parse().ok()?;
    }
    Some(result)
}
fn revision(value: &Value) -> String {
    digest(&SHA256, &serde_json::to_vec(value).unwrap_or_default())
        .as_ref()
        .iter()
        .map(|b| format!("{b:02x}"))
        .collect()
}
fn installed_snapshot(plugin: &Value) -> Value {
    json!({"id":plugin["Id"],"name":plugin["Name"],"version":plugin["Version"],"status":plugin["Status"],"canUninstall":plugin["CanUninstall"]})
}
fn installed(state: &State) -> Result<Vec<Value>, String> {
    let data = request(state, "GET", "/Plugins", &[])?;
    let rows = data
        .as_array()
        .ok_or("Jellyfin returned an invalid installed-plugin list.")?;
    if rows.len() > 500 {
        return Err(
            "More than 500 installed plugin versions returned; pagination is not supported.".into(),
        );
    }
    if rows.iter().any(|p| {
        !p["Id"].as_str().is_some_and(policy::guid)
            || !p["Name"].is_string()
            || !p["Version"].is_string()
    }) {
        return Err("Jellyfin returned invalid plugin identity data.".into());
    }
    Ok(rows.clone())
}
fn catalog(state: &State) -> Result<Vec<Value>, String> {
    let data = request(state, "GET", "/Packages", &[])?;
    let rows = data
        .as_array()
        .ok_or("Jellyfin returned an invalid plugin catalog.")?;
    if rows.len() > 1000 {
        return Err("More than 1000 catalog entries returned; pagination is not supported.".into());
    }
    if rows
        .iter()
        .map(|p| p["versions"].as_array().map_or(0, Vec::len))
        .sum::<usize>()
        > 10000
    {
        return Err(
            "More than 10000 catalog releases returned; narrow the configured repositories.".into(),
        );
    }
    for row in rows {
        if !row["guid"].as_str().is_some_and(policy::guid)
            || !row["name"].as_str().is_some_and(|s| {
                !s.is_empty() && s.len() <= 512 && !s.chars().any(char::is_control)
            })
            || !row["versions"].as_array().is_some_and(|v| v.len() <= 256)
        {
            return Err(
                "Jellyfin returned invalid catalog identities or too many package versions.".into(),
            );
        }
    }
    Ok(rows.clone())
}
fn repositories(state: &State) -> Result<Vec<Value>, String> {
    let data = request(state, "GET", "/Repositories", &[])?;
    let rows = data
        .as_array()
        .filter(|r| r.len() <= 500)
        .ok_or("Jellyfin returned an invalid repository list.")?;
    Ok(rows.clone())
}
fn secure_host(raw: &str) -> Option<String> {
    let parsed = ureq::get(raw).request_url().ok()?;
    let url = parsed.as_url();
    if url.scheme() != "https"
        || !url.username().is_empty()
        || url.password().is_some()
        || url.fragment().is_some()
    {
        return None;
    }
    url.host_str().map(str::to_string)
}
fn matching_installed(rows: &[Value], guid: &str) -> Vec<Value> {
    let mut snapshots: Vec<Value> = rows
        .iter()
        .filter(|p| p["Id"].as_str().is_some_and(|s| same_id(s, guid)))
        .map(installed_snapshot)
        .collect();
    snapshots.sort_by_key(Value::to_string);
    snapshots
}
fn package_revision(package: &Value, v: &Value, rows: &[Value], server: &str) -> String {
    revision(
        &json!({"guid":package["guid"],"name":package["name"],"owner":package["owner"],"overview":package["overview"],"description":package["description"],"category":package["category"],"release":v,"installed":matching_installed(rows,package["guid"].as_str().unwrap_or_default()),"server":server}),
    )
}
fn release(
    package: &Value,
    v: &Value,
    rows: &[Value],
    server: &str,
    repositories: &[Value],
) -> Value {
    let number = v["version"].as_str().and_then(version);
    let compatible = number.is_some()
        && v["targetAbi"]
            .as_str()
            .and_then(version)
            .zip(version(server))
            .is_some_and(|(abi, current)| abi <= current);
    let source_ok = v["sourceUrl"].as_str().and_then(secure_host).is_some();
    let repository_host = v["repositoryUrl"].as_str().and_then(secure_host);
    let guid = package["guid"].as_str().unwrap_or_default();
    let matching: Vec<&Value> = rows
        .iter()
        .filter(|p| p["Id"].as_str().is_some_and(|s| same_id(s, guid)) && p["Status"] != "Deleted")
        .collect();
    let newest = matching
        .iter()
        .filter_map(|p| p["Version"].as_str().and_then(version))
        .max();
    let configured = repositories.iter().any(|r| {
        r["Enabled"] == true && r["Url"].as_str().is_some() && r["Url"] == v["repositoryUrl"]
    });
    let pending = rows.iter().any(|p| {
        p["Id"].as_str().is_some_and(|s| same_id(s, guid))
            && matches!(p["Status"].as_str(), Some("Restart" | "Deleted"))
    });
    let safe = compatible && source_ok && repository_host.is_some() && configured && !pending;
    json!({"version":text(v,"version",64),"targetAbi":text(v,"targetAbi",64),"minimumAbiMet":compatible,
        "repository":text(v,"repositoryName",512),"repositoryHost":repository_host.unwrap_or_default(),
        "timestamp":text(v,"timestamp",128),"changelog":text(v,"changelog",16384),
        "canInstall":safe&&matching.is_empty(),"canUpdate":safe&&matching.iter().all(|p|p["Version"].as_str().and_then(version).is_some())&&number.zip(newest).is_some_and(|(selected,current)|selected>current),
        "revision":package_revision(package,v,rows,server)})
}
fn encode_segment(s: &str) -> String {
    s.bytes()
        .map(|b| {
            if b.is_ascii_alphanumeric() || b"-._~".contains(&b) {
                (b as char).to_string()
            } else {
                format!("%{b:02X}")
            }
        })
        .collect()
}

pub fn handle(state: &State, params: &Value) -> Result<Value, String> {
    let action = params["action"].as_str().unwrap_or("list");
    if !["list", "catalog", "install", "update", "uninstall"].contains(&action) {
        return Err("Unknown plugins action.".into());
    }
    administrator(state)?;
    if !["list", "catalog"].contains(&action) && params["confirmed"] != true {
        return Err(
            "Confirm this plugin change first. Plugins run code on your Jellyfin server.".into(),
        );
    }
    let info = request(state, "GET", "/System/Info", &[])?;
    if !info.is_object() {
        return Err("Jellyfin returned invalid server information.".into());
    }
    let server = text(&info, "Version", 64);
    let rows = installed(state)?;
    if action == "list" {
        let plugins:Vec<Value>=rows.iter().map(|p|json!({"id":text(p,"Id",64),"name":text(p,"Name",512),"version":text(p,"Version",64),"status":text(p,"Status",128),"description":text(p,"Description",8192),"canUninstall":p["CanUninstall"]==true&&p["Status"]!="Deleted"&&p["Version"].as_str().and_then(version).is_some(),"revision":revision(&installed_snapshot(p))})).collect();
        administrator(state)?;
        return Ok(
            json!({"installed":plugins,"serverVersion":server,"restartPending":info["HasPendingRestart"]==true||rows.iter().any(|p|matches!(p["Status"].as_str(),Some("Restart"|"Deleted"))),"installingCount":info["InProgressInstallations"].as_array().map_or(0,Vec::len)}),
        );
    }
    if action == "uninstall" {
        let guid = params["pluginId"]
            .as_str()
            .filter(|s| policy::guid(s))
            .ok_or("Choose a valid plugin UUID.")?;
        let v = params["version"]
            .as_str()
            .filter(|s| version(s).is_some())
            .ok_or("Choose a valid installed plugin version.")?;
        let selected: Vec<&Value> = rows
            .iter()
            .filter(|p| {
                p["Id"].as_str().is_some_and(|s| same_id(s, guid))
                    && p["Version"].as_str() == Some(v)
            })
            .collect();
        if selected.len() != 1 {
            return Err(
                "The selected plugin/version changed or is ambiguous. Refresh installed plugins."
                    .into(),
            );
        }
        let p = selected[0];
        if p["CanUninstall"] != true || p["Status"] == "Deleted" {
            return Err("Jellyfin does not allow uninstalling this plugin.".into());
        }
        if params["revision"].as_str() != Some(&revision(&installed_snapshot(p))) {
            return Err("Installed plugin state changed. Refresh before uninstalling.".into());
        }
        if params["confirmName"].as_str() != p["Name"].as_str() {
            return Err("Type the exact plugin name to confirm uninstalling this version.".into());
        }
        administrator(state)?;
        request(state, "DELETE", &format!("/Plugins/{guid}/{v}"), &[])?;
        return Ok(
            json!({"ok":true,"message":"Uninstall request accepted. Refresh to verify status. A Jellyfin restart may be required; Finarchy will not restart it."}),
        );
    }
    let packages = catalog(state)?;
    let repositories = repositories(state)?;
    if action == "catalog" {
        let packages:Vec<Value>=packages.iter().map(|p|{
            let mut versions=p["versions"].as_array().unwrap().clone();
            versions.sort_by_key(|v|std::cmp::Reverse(v["version"].as_str().and_then(version)));
            let releases:Vec<Value>=versions.iter().map(|v|release(p,v,&rows,&server,&repositories)).collect();
            json!({"id":text(p,"guid",64),"name":text(p,"name",512),"owner":text(p,"owner",512),"category":text(p,"category",512),"overview":text(p,"overview",2048),"description":text(p,"description",8192),"versions":releases})
        }).collect();
        administrator(state)?;
        return Ok(json!({"catalog":packages,"serverVersion":server}));
    }
    let guid = params["pluginId"]
        .as_str()
        .filter(|s| policy::guid(s))
        .ok_or("Choose a valid catalog plugin UUID.")?;
    let chosen = params["version"]
        .as_str()
        .filter(|s| version(s).is_some())
        .ok_or("Choose a valid catalog version.")?;
    let expected = params["revision"]
        .as_str()
        .filter(|s| s.len() == 64 && s.bytes().all(|b| b.is_ascii_hexdigit()))
        .ok_or("Reload the catalog before installing.")?;
    let mut candidates = Vec::new();
    for p in &packages {
        if !p["guid"].as_str().is_some_and(|s| same_id(s, guid)) {
            continue;
        }
        for v in p["versions"].as_array().unwrap() {
            if v["version"].as_str() == Some(chosen)
                && package_revision(p, v, &rows, &server) == expected
            {
                candidates.push((p, v));
            }
        }
    }
    if candidates.len() != 1 {
        return Err("The selected package, source, installed state or server version changed. Reload the catalog before installing.".into());
    }
    let (package, v) = candidates[0];
    let allowed = release(package, v, &rows, &server, &repositories);
    if allowed[if action == "install" {
        "canInstall"
    } else {
        "canUpdate"
    }] != true
    {
        return Err("This release cannot be installed/updated here. Check installed versions, the declared minimum ABI and HTTPS repository/package sources. Downgrades/reinstalls are not supported.".into());
    }
    administrator(state)?;
    request(
        state,
        "POST",
        &format!(
            "/Packages/Installed/{}",
            encode_segment(package["name"].as_str().unwrap())
        ),
        &[
            ("assemblyGuid", guid.into()),
            ("version", chosen.into()),
            ("repositoryUrl", v["repositoryUrl"].as_str().unwrap().into()),
        ],
    )?;
    Ok(
        json!({"ok":true,"message":"Plugin install/update request accepted. Refresh installed plugins to verify status. A Jellyfin restart may be required; Finarchy will not restart it."}),
    )
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn release_checks_minimum_versions_and_keeps_source_credentials_private() {
        let package = json!({"guid":"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","name":"Synthetic plugin"});
        let v = json!({"version":"2.0.0.0","targetAbi":"12.0.0.0","repositoryUrl":"https://example.invalid/repo?token=private-token","repositoryName":"Synthetic repository","sourceUrl":"https://example.invalid/package.zip?token=private-source"});
        let repos = vec![json!({"Url":v["repositoryUrl"],"Enabled":true})];
        let view = release(&package, &v, &[], "12.4.0", &repos);
        assert_eq!(view["canInstall"], true);
        assert!(!view.to_string().contains("private-"));
        assert_eq!(
            release(&package, &v, &[], "11.0", &repos)["canInstall"],
            false
        );
        assert_eq!(
            release(&package, &v, &[], "unknown", &repos)["canInstall"],
            false
        );
        assert_eq!(
            release(&package, &v, &[], "12.4.0", &[])["canInstall"],
            false
        );
        assert!(secure_host("http://example.invalid/package").is_none());
        assert!(secure_host("https://user:password@example.invalid/package").is_none());
        assert_eq!(encode_segment("A & B/Γ"), "A%20%26%20B%2F%CE%93");
    }
    #[test]
    fn fingerprint_changes_when_package_source_or_installed_state_changes() {
        let package = json!({"guid":"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","name":"Synthetic plugin"});
        let mut v = json!({"version":"2.0","sourceUrl":"https://example.invalid/old.zip"});
        let old = package_revision(&package, &v, &[], "12.4.0");
        v["sourceUrl"] = json!("https://example.invalid/new.zip");
        assert_ne!(old, package_revision(&package, &v, &[], "12.4.0"));
        let installed = json!({"Id":"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","Name":"Synthetic plugin","Version":"1.0","Status":"Active","CanUninstall":true});
        assert_ne!(
            package_revision(&package, &v, &[], "12.4.0"),
            package_revision(&package, &v, &[installed], "12.4.0")
        );
    }
}
