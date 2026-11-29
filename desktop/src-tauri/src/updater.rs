use serde::{Deserialize, Serialize};

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct ReleaseUpdateInfo {
    pub current_version: String,
    pub latest_version: String,
    pub update_available: bool,
    pub release_url: String,
    pub windows_installer_url: Option<String>,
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

pub async fn check_github_release(current_version: &str) -> Result<ReleaseUpdateInfo, String> {
    let client = reqwest::Client::builder()
        .user_agent("LaTeXaP-Desktop")
        .build()
        .map_err(|e| format!("HTTP client error: {e}"))?;

    let resp = client
        .get("https://api.github.com/repos/jameslloyd/LaTeXaP/releases/latest")
        .send()
        .await
        .map_err(|e| format!("Network error checking updates: {e}"))?;

    if !resp.status().is_success() {
        return Err(format!("GitHub API returned status {}", resp.status()));
    }

    let payload: GitHubReleasePayload = resp
        .json()
        .await
        .map_err(|e| format!("Failed to parse release JSON: {e}"))?;

    let latest = payload.tag_name.trim_start_matches(['v', 'V']).to_string();
    let windows_installer_url = payload
        .assets
        .iter()
        .find(|a| a.name.to_lowercase().ends_with(".exe"))
        .map(|a| a.browser_download_url.clone());

    Ok(ReleaseUpdateInfo {
        current_version: current_version.to_string(),
        latest_version: latest.clone(),
        update_available: is_newer_version(&latest, current_version),
        release_url: payload.html_url,
        windows_installer_url,
        release_notes: payload.body.unwrap_or_default(),
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn compares_semver_versions_correctly() {
        assert!(is_newer_version("v0.3.5", "0.3.4"));
        assert!(is_newer_version("0.4.0", "0.3.9"));
        assert!(!is_newer_version("v0.3.4", "0.3.4"));
        assert!(!is_newer_version("0.3.3", "0.3.4"));
    }
}
