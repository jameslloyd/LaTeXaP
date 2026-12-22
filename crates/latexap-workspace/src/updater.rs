//! GitHub Releases auto-update checker across macOS (`.app` zip), Windows (`Setup.exe` / `.zip`), and Linux (`.deb` / `.tar.gz`).

use serde::{Deserialize, Serialize};
use std::time::Duration;

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct ReleaseUpdateInfo {
    pub current_version: String,
    pub latest_version: String,
    pub update_available: bool,
    pub release_url: String,
    /// Platform-matched direct asset download URL (`LaTeXaP-macOS.zip`, `LaTeXaP-Windows-x64-Setup.exe`, or `LaTeXaP-Linux-x64.tar.gz`).
    pub macos_zip_url: Option<String>,
    pub release_notes: String,
}

#[derive(Debug, Deserialize)]
struct GitHubReleasePayload {
    tag_name: String,
    html_url: String,
    body: Option<String>,
    assets: Vec<GitHubAssetPayload>,
}

#[derive(Debug, Deserialize)]
struct GitHubAssetPayload {
    name: String,
    browser_download_url: String,
}

pub fn is_newer_version(latest: &str, current: &str) -> bool {
    let parse = |s: &str| -> Vec<u64> {
        s.trim()
            .trim_start_matches(['v', 'V'])
            .split('.')
            .filter_map(|p| p.parse::<u64>().ok())
            .collect()
    };
    let a = parse(latest);
    let b = parse(current);
    let len = a.len().max(b.len());
    for i in 0..len {
        let av = *a.get(i).unwrap_or(&0);
        let bv = *b.get(i).unwrap_or(&0);
        if av != bv {
            return av > bv;
        }
    }
    false
}

fn pick_platform_asset_url(assets: &[GitHubAssetPayload]) -> Option<String> {
    #[cfg(target_os = "macos")]
    {
        assets
            .iter()
            .find(|a| a.name.eq_ignore_ascii_case("LaTeXaP-macOS.zip"))
            .or_else(|| {
                assets.iter().find(|a| {
                    let n = a.name.to_ascii_lowercase();
                    n.contains("macos") && n.ends_with(".zip")
                })
            })
            .map(|a| a.browser_download_url.clone())
    }
    #[cfg(target_os = "windows")]
    {
        assets
            .iter()
            .find(|a| a.name.eq_ignore_ascii_case("LaTeXaP-Windows-x64-Setup.exe"))
            .or_else(|| {
                assets.iter().find(|a| {
                    let n = a.name.to_ascii_lowercase();
                    n.contains("windows") && (n.ends_with(".exe") || n.ends_with(".zip"))
                })
            })
            .map(|a| a.browser_download_url.clone())
    }
    #[cfg(not(any(target_os = "macos", target_os = "windows")))]
    {
        assets
            .iter()
            .find(|a| a.name.eq_ignore_ascii_case("LaTeXaP-Linux-x64.tar.gz"))
            .or_else(|| {
                assets.iter().find(|a| {
                    let n = a.name.to_ascii_lowercase();
                    n.contains("linux") && (n.ends_with(".tar.gz") || n.ends_with(".deb") || n.ends_with(".appimage"))
                })
            })
            .map(|a| a.browser_download_url.clone())
    }
}

pub fn check_github_release_blocking(current_version: &str) -> Result<ReleaseUpdateInfo, String> {
    let ua = format!("LaTeXaP-Rust-{}/{current_version}", std::env::consts::OS);
    let client = reqwest::blocking::Client::builder()
        .timeout(Duration::from_secs(8))
        .user_agent(ua)
        .build()
        .map_err(|e| format!("HTTP client error: {e}"))?;

    let resp = client
        .get("https://api.github.com/repos/jameslloyd/LaTeXaP/releases/latest")
        .send()
        .map_err(|e| format!("Network error checking updates: {e}"))?;

    if !resp.status().is_success() {
        return Err(format!("GitHub API returned status {}", resp.status()));
    }

    let payload: GitHubReleasePayload = resp
        .json()
        .map_err(|e| format!("Failed to parse release JSON: {e}"))?;

    let latest = payload.tag_name.trim_start_matches(['v', 'V']).to_string();
    let asset_url = pick_platform_asset_url(&payload.assets);

    Ok(ReleaseUpdateInfo {
        current_version: current_version.to_string(),
        latest_version: latest.clone(),
        update_available: is_newer_version(&latest, current_version),
        release_url: payload.html_url,
        macos_zip_url: asset_url,
        release_notes: payload.body.unwrap_or_default(),
    })
}
