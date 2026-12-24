//! Read-only, credential-free server branding. Never execute/import CustomCss.
use crate::{actions::base64, json, string_of, State, Value};
use std::{
    io::Read,
    net::{IpAddr, ToSocketAddrs},
    time::Duration,
};

const MAX_JSON: usize = 256 * 1024;
const MAX_LOGO: usize = 512 * 1024;

fn agent() -> ureq::Agent {
    ureq::AgentBuilder::new()
        .redirects(0)
        .timeout(Duration::from_secs(5))
        .build()
}
fn read(response: ureq::Response, limit: usize) -> Result<Vec<u8>, String> {
    if !(200..300).contains(&response.status()) {
        return Err("Branding response was not successful.".into());
    }
    let mut bytes = Vec::new();
    response
        .into_reader()
        .take(limit as u64 + 1)
        .read_to_end(&mut bytes)
        .map_err(|_| "Cannot read server branding.")?;
    if bytes.len() > limit {
        return Err("Server branding exceeds its size limit.".into());
    }
    Ok(bytes)
}
fn public_json(server: &str, path: &str) -> Result<Value, String> {
    let response = agent()
        .get(&format!("{server}{path}"))
        .call()
        .map_err(|_| "Cannot read server branding.")?;
    serde_json::from_slice(&read(response, MAX_JSON)?)
        .map_err(|_| "Invalid server branding.".into())
}

// Only inspect the familiar Jellyfin wordmark selector's direct background URL.
// Ignore @imports, all other selectors, scripts, data URLs and SVG content.
fn logo_url(server: &str, css: &str) -> Option<String> {
    let mut stripped = String::new();
    let mut rest = css;
    while let Some(start) = rest.find("/*") {
        stripped.push_str(&rest[..start]);
        let end = rest[start + 2..].find("*/")?;
        rest = &rest[start + 2 + end + 2..];
    }
    stripped.push_str(rest);
    let mut result = None;
    for (_, suffix) in stripped
        .match_indices(".pageTitleWithDefaultLogo")
        .map(|(i, s)| (i, &stripped[i + s.len()..]))
    {
        if suffix.starts_with(|c: char| c.is_ascii_alphanumeric() || c == '_' || c == '-') {
            continue;
        }
        let brace = suffix.find('{')?;
        if suffix[..brace].contains('}') {
            continue;
        }
        let block = suffix[brace + 1..].split('}').next()?;
        for declaration in block.split(';') {
            let Some((property, value)) = declaration.split_once(':') else {
                continue;
            };
            if !["background", "background-image"]
                .contains(&property.trim().to_ascii_lowercase().as_str())
            {
                continue;
            }
            let Some(start) = value.to_ascii_lowercase().find("url(") else {
                continue;
            };
            let raw = value[start + 4..]
                .split(')')
                .next()?
                .trim()
                .trim_matches(['\'', '"']);
            if let Some(url) = safe_logo_url(server, raw) {
                result = Some(url)
            }
        }
    }
    result
}
fn safe_logo_url(server: &str, raw: &str) -> Option<String> {
    if raw.len() > 2048 || raw.is_empty() || raw.chars().any(|c| c.is_control() || c == '\\') {
        return None;
    }
    let base = ureq::get(server).request_url().ok()?;
    let url = base.as_url().join(raw).ok()?;
    if !url.username().is_empty() || url.password().is_some() || url.fragment().is_some() {
        return None;
    }
    let same_origin = url.origin() == base.as_url().origin();
    if !same_origin {
        if url.scheme() != "https" {
            return None;
        }
        let host = url.host_str()?.trim_matches(['[', ']']);
        if host == "localhost"
            || host.ends_with(".localhost")
            || host.ends_with(".local")
            || host.ends_with(".internal")
        {
            return None;
        }
        if let Ok(ip) = host.parse::<IpAddr>() {
            if !public_ip(ip) {
                return None;
            }
        }
    }
    if !matches!(url.scheme(), "http" | "https") {
        return None;
    }
    Some(url.into())
}
fn public_ip(ip: IpAddr) -> bool {
    match ip {
        IpAddr::V4(ip) => {
            let o = ip.octets();
            !(ip.is_private()
                || ip.is_loopback()
                || ip.is_link_local()
                || ip.is_unspecified()
                || ip.is_broadcast()
                || ip.is_multicast()
                || o[0] == 0
                || o[0] >= 224
                || (o[0] == 100 && (64..=127).contains(&o[1]))
                || (o[0] == 198 && (18..=19).contains(&o[1])))
        }
        IpAddr::V6(ip) => ip
            .to_ipv4()
            .map(|v| public_ip(IpAddr::V4(v)))
            .unwrap_or_else(|| {
                !(ip.is_loopback()
                    || ip.is_unspecified()
                    || ip.is_unique_local()
                    || ip.is_unicast_link_local()
                    || ip.is_multicast())
            }),
    }
}
fn logo_data(server: &str, url: &str) -> Option<Vec<u8>> {
    // No Authorization, cookies or Referer, including for external public artwork.
    let base = ureq::get(server).request_url().ok()?;
    let target = ureq::get(url).request_url().ok()?;
    let client = if base.as_url().origin() == target.as_url().origin() {
        agent()
    } else {
        // Validate the actual resolved addresses too: CSS cannot redirect an image
        // request into loopback, a private network or Tailscale through DNS.
        ureq::AgentBuilder::new()
            .redirects(0)
            .timeout(Duration::from_secs(5))
            .resolver(|host: &str| {
                let addresses: Vec<_> = host
                    .to_socket_addrs()?
                    .filter(|a| public_ip(a.ip()))
                    .collect();
                if addresses.is_empty() {
                    Err(std::io::Error::other("No public artwork address."))
                } else {
                    Ok(addresses)
                }
            })
            .build()
    };
    let response = client.get(url).call().ok()?;
    let bytes = read(response, MAX_LOGO).ok()?;
    valid_png(&bytes).then_some(bytes)
}

pub(crate) fn valid_png(bytes: &[u8]) -> bool {
    // PNG is the native wordmark format; reject active SVG/HTML and huge rasters.
    if bytes.len() > MAX_LOGO
        || bytes.len() < 24
        || !bytes.starts_with(b"\x89PNG\r\n\x1a\n")
        || &bytes[12..16] != b"IHDR"
    {
        return false;
    }
    let width = u32::from_be_bytes(bytes[16..20].try_into().expect("bounded PNG header"));
    let height = u32::from_be_bytes(bytes[20..24].try_into().expect("bounded PNG header"));
    !(width == 0
        || height == 0
        || width > 4096
        || height > 4096
        || u64::from(width) * u64::from(height) > 8_000_000)
}

const MAX_CACHE: u64 = (MAX_LOGO * 4 + 4096) as u64;
fn cache_path(state: &State) -> std::path::PathBuf {
    let scope = json!([
        state.config.server,
        state.config.user_id,
        state.config.server_id
    ]);
    crate::data_dir().join(format!(
        "branding-{}.json",
        crate::local_store::digest(&scope.to_string())
    ))
}
fn cached(state: &State, server_id: &str) -> Option<Value> {
    if server_id.is_empty() {
        return None;
    }
    let cache = crate::local_store::read(&cache_path(state), MAX_CACHE).ok()??;
    if cache["serverId"].as_str()? != server_id {
        return None;
    }
    let values = cache["png"].as_array()?;
    if values.len() > MAX_LOGO {
        return None;
    }
    let bytes: Vec<u8> = values
        .iter()
        .map(|v| v.as_u64().and_then(|n| u8::try_from(n).ok()))
        .collect::<Option<_>>()?;
    if !valid_png(&bytes) {
        return None;
    }
    let name: String = string_of(&cache, "name")
        .chars()
        .filter(|c| !c.is_control())
        .take(128)
        .collect();
    Some(
        json!({"name":name,"logo":format!("data:image/png;base64,{}",base64(&bytes)),"logoUnavailable":true}),
    )
}
fn unavailable(state: &State, server_id: &str, name: &str) -> Value {
    cached(state, server_id)
        .map(|mut value| {
            if !name.is_empty() {
                value["name"] = json!(name);
            }
            value
        })
        .unwrap_or_else(|| json!({"name":name,"logo":"","logoUnavailable":true}))
}

pub fn get(state: &State) -> Result<Value, String> {
    if !state.configured() {
        return Err("Sign in before loading server branding.".into());
    }
    let info = match public_json(&state.config.server, "/System/Info/Public") {
        Ok(info) => info,
        Err(error) => return cached(state, &state.config.server_id).ok_or(error),
    };
    if !state.config.server_id.is_empty()
        && !state
            .config
            .server_id
            .eq_ignore_ascii_case(&string_of(&info, "Id"))
    {
        return Err("The server identity changed; branding was not loaded.".into());
    }
    let name: String = string_of(&info, "ServerName")
        .chars()
        .filter(|c| !c.is_control())
        .take(128)
        .collect();
    let server_id = string_of(&info, "Id");
    let config = match public_json(&state.config.server, "/Branding/Configuration") {
        Ok(config) => config,
        Err(_) => return Ok(unavailable(state, &server_id, &name)),
    };
    // A successful configuration explicitly without supported artwork removes the
    // old logo. Transport/decoding failures must NOT masquerade as its removal.
    let Some(url) = logo_url(&state.config.server, &string_of(&config, "CustomCss")) else {
        let _ = crate::local_store::write(&cache_path(state), &json!({"version":1}), MAX_CACHE);
        return Ok(json!({"name":name,"logo":""}));
    };
    let Some(bytes) = logo_data(&state.config.server, &url) else {
        return Ok(unavailable(state, &server_id, &name));
    };
    // Private, bounded, atomic, identity/route/account-scoped cache. No CSS, remote
    // URLs, signed query strings or authentication material are stored in it.
    let _ = crate::local_store::write(
        &cache_path(state),
        &json!({"version":1,"serverId":server_id,"name":name,"png":bytes}),
        MAX_CACHE,
    );
    Ok(json!({"name":name,"logo":format!("data:image/png;base64,{}",base64(&bytes))}))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn png_byte_and_dimension_limits_are_inclusive_and_bounded() {
        fn header(width: u32, height: u32) -> Vec<u8> {
            let mut bytes = vec![0; 24];
            bytes[..8].copy_from_slice(b"\x89PNG\r\n\x1a\n");
            bytes[12..16].copy_from_slice(b"IHDR");
            bytes[16..20].copy_from_slice(&width.to_be_bytes());
            bytes[20..24].copy_from_slice(&height.to_be_bytes());
            bytes
        }
        for (width, height) in [(1, 1), (4096, 1), (1, 4096), (4000, 2000), (2000, 4000)] {
            assert!(valid_png(&header(width, height)));
        }
        for (width, height) in [
            (0, 1),
            (1, 0),
            (4097, 1),
            (1, 4097),
            (4001, 2000),
            (2000, 4001),
            (u32::MAX, u32::MAX),
        ] {
            assert!(!valid_png(&header(width, height)));
        }
        let mut bytes = header(1, 1);
        assert!(!valid_png(&bytes[..23]));
        bytes[0] = 0;
        assert!(!valid_png(&bytes));
        bytes = header(1, 1);
        bytes[12] = 0;
        assert!(!valid_png(&bytes));
        bytes = header(1, 1);
        bytes.resize(MAX_LOGO, 0);
        assert!(valid_png(&bytes));
        bytes.push(0);
        assert!(!valid_png(&bytes));
    }

    #[test]
    fn extracts_only_direct_safe_wordmarks() {
        let server = "http://example.invalid/jellyfin/";
        assert_eq!(logo_url(server,"@import url('https://other.invalid/skin.css'); .pageTitleWithDefaultLogo { background-image:none; background:url('https://images.example.invalid/logo.png') no-repeat left center; }"),Some("https://images.example.invalid/logo.png".into()));
        assert_eq!(
            logo_url(
                server,
                ".other {background:url('https://images.example.invalid/no.png')}"
            ),
            None
        );
        assert_eq!(logo_url(server,"/* .pageTitleWithDefaultLogo {background:url('https://bad.invalid/x')} */ .pageTitleWithDefaultLogo {background-image:url('logo.png')}"),Some("http://example.invalid/jellyfin/logo.png".into()));
        for url in [
            "javascript:alert(1)",
            "data:image/svg+xml,x",
            "https://user:secret@example.invalid/logo.png",
            "http://other.invalid/logo.png",
            "https://127.0.0.1/logo.png",
            "https://[::1]/logo.png",
            "https://localhost/logo.png",
        ] {
            assert!(
                safe_logo_url(server, url).is_none(),
                "unsafe logo source accepted"
            )
        }
    }
}
