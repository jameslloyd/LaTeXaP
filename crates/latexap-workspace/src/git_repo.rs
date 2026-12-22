//! GitHub Multi-Project Storage (`~/Library/Application Support/LaTeXaP/Repositories/`),
//! macOS Keychain (`com.latexap.studio.github`), `gh` CLI & SSH auth, `.latexap-workspace.json`,
//! background fetch & fast-forward, `--autostash` pull/push, commit history + snapshot/PDF preview,
//! safe forward-commit restore, and guided 3-way merge conflict resolution.

use chrono::Local;
use keyring::Entry;
use latexap_core::academic::RubricTargets;
use serde::{Deserialize, Serialize};
use std::fs;
#[cfg(unix)]
use std::os::unix::fs::PermissionsExt;
use std::path::{Path, PathBuf};
use std::process::Command;
use std::time::Duration;
use uuid::Uuid;

const KEYRING_SERVICE: &str = "com.latexap.studio.github";

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct AcademicProjectDescriptor {
    pub id: String,
    pub slug: String,
    pub display_name: String,
    pub relative_path: String,
    pub main_tex_file: String,
    pub bib_file: String,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub template_id: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub created_at: Option<String>,
    pub updated_at: String,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub rubric_targets: Option<RubricTargets>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct GitHubWorkspaceManifest {
    pub schema_version: u32,
    pub repo_full_name: String,
    pub default_branch: String,
    pub projects: Vec<AcademicProjectDescriptor>,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub enum GitAuthMethod {
    GhCli,
    PersonalAccessToken,
    SshKey,
}

impl GitAuthMethod {
    pub const ALL: [GitAuthMethod; 3] = [
        Self::GhCli,
        Self::PersonalAccessToken,
        Self::SshKey,
    ];

    pub const fn label(&self) -> &'static str {
        match self {
            Self::GhCli => "GitHub CLI (gh auth)",
            Self::PersonalAccessToken => "Personal Access Token (macOS Keychain)",
            Self::SshKey => "SSH Key (~/.ssh)",
        }
    }
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct GitRepoConnection {
    pub id: String,
    pub owner: String,
    pub repo_name: String,
    pub remote_url: String,
    pub branch: String,
    pub auth_method: GitAuthMethod,
    pub local_folder_name: String,
    pub auto_push_on_save: bool,
    pub include_pdfs_in_commits: bool,
}

impl GitRepoConnection {
    pub fn repo_dir(&self) -> Result<PathBuf, String> {
        Ok(repositories_root_dir()?.join(&self.local_folder_name))
    }

    pub fn full_name(&self) -> String {
        format!("{}/{}", self.owner, self.repo_name)
    }
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum SyncStateKind {
    Idle,
    OfflinePendingPush,
    Conflict,
    Failed,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct GitSyncStatus {
    pub state: SyncStateKind,
    pub ahead: usize,
    pub behind: usize,
    pub conflicted_files: Vec<String>,
    pub message: Option<String>,
}

impl Default for GitSyncStatus {
    fn default() -> Self {
        Self {
            state: SyncStateKind::Idle,
            ahead: 0,
            behind: 0,
            conflicted_files: Vec::new(),
            message: None,
        }
    }
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct GitCommitRecord {
    pub id: String,
    pub short_hash: String,
    pub message: String,
    pub author_name: String,
    pub date: String,
}

#[derive(Debug, Clone)]
pub struct CommitSnapshotPreview {
    pub commit_sha: String,
    pub main_tex: String,
    pub bib_content: String,
    pub diff_patch: String,
    pub pdf_bytes: Option<Vec<u8>>,
}

#[derive(Debug, Clone)]
pub struct ProjectFilesPayload {
    pub main_tex: String,
    pub bib_content: String,
    pub project_dir: PathBuf,
    pub main_tex_path: PathBuf,
}

#[derive(Debug, Clone)]
pub struct CommitSyncResponse {
    pub committed: bool,
    pub sync_status: GitSyncStatus,
    pub manifest: GitHubWorkspaceManifest,
    pub reloaded_main_tex: Option<String>,
    pub reloaded_bib_content: Option<String>,
    pub rebased_remote_updates: bool,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ConflictResolutionChoice {
    KeepMyLocal,
    UseGitHubVersion,
    KeepBothCopies,
}

pub fn repositories_root_dir() -> Result<PathBuf, String> {
    let base = dirs::data_dir()
        .or_else(dirs::home_dir)
        .ok_or_else(|| "Unable to resolve macOS Application Support directory.".to_string())?;
    let dir = base.join("LaTeXaP").join("Repositories");
    fs::create_dir_all(&dir).map_err(|e| format!("Failed to create Repositories dir: {e}"))?;
    Ok(dir)
}

pub fn save_keychain_token(account: &str, token: &str) -> Result<(), String> {
    if token.trim().is_empty() {
        return Ok(());
    }
    let entry = Entry::new(KEYRING_SERVICE, account)
        .map_err(|e| format!("macOS Keychain init error: {e}"))?;
    entry
        .set_password(token.trim())
        .map_err(|e| format!("Failed to store PAT in macOS Keychain: {e}"))
}

pub fn load_keychain_token(account: &str) -> Option<String> {
    Entry::new(KEYRING_SERVICE, account)
        .ok()
        .and_then(|e| e.get_password().ok())
        .filter(|s| !s.trim().is_empty())
}

pub fn detect_gh_cli_token() -> Option<String> {
    let mut cmd = Command::new("gh");
    cmd.args(["auth", "token"]);
    #[cfg(windows)]
    {
        use std::os::windows::process::CommandExt;
        cmd.creation_flags(0x0800_0000);
    }
    let out = cmd.output().ok()?;
    if out.status.success() {
        let tok = String::from_utf8_lossy(&out.stdout).trim().to_string();
        if !tok.is_empty() {
            return Some(tok);
        }
    }
    None
}

pub fn slugify_project_name(raw: &str) -> String {
    let mut slug = String::new();
    let mut prev_dash = false;
    for ch in raw.trim().to_ascii_lowercase().chars() {
        if ch.is_ascii_lowercase() || ch.is_ascii_digit() {
            slug.push(ch);
            prev_dash = false;
        } else if !prev_dash && !slug.is_empty() {
            slug.push('-');
            prev_dash = true;
        }
    }
    while slug.ends_with('-') {
        slug.pop();
    }
    if slug.len() > 64 {
        slug.truncate(64);
        while slug.ends_with('-') {
            slug.pop();
        }
    }
    if slug.is_empty() {
        "untitled-project".to_string()
    } else {
        slug
    }
}

pub fn parse_remote_url(raw: &str) -> Option<(String, String, String)> {
    let trimmed = raw.trim();
    if trimmed.is_empty() {
        return None;
    }
    if let Some(rest) = trimmed.strip_prefix("git@github.com:") {
        let mut parts = rest.split('/');
        let owner = parts.next()?.to_string();
        let repo = parts.next()?.trim_end_matches(".git").to_string();
        if owner.is_empty() || repo.is_empty() {
            return None;
        }
        return Some((
            owner.clone(),
            repo.clone(),
            format!("git@github.com:{owner}/{repo}.git"),
        ));
    }
    if let Some(rest) = trimmed
        .strip_prefix("https://github.com/")
        .or_else(|| trimmed.strip_prefix("http://github.com/"))
    {
        let mut parts = rest.split('/');
        let owner = parts.next()?.to_string();
        let repo = parts.next()?.trim_end_matches(".git").to_string();
        if owner.is_empty() || repo.is_empty() {
            return None;
        }
        return Some((
            owner.clone(),
            repo.clone(),
            format!("https://github.com/{owner}/{repo}.git"),
        ));
    }
    if !trimmed.contains(':') && !trimmed.contains(' ') {
        let parts: Vec<&str> = trimmed.split('/').collect();
        if parts.len() == 2 && !parts[0].is_empty() && !parts[1].is_empty() {
            let owner = parts[0].to_string();
            let repo = parts[1].trim_end_matches(".git").to_string();
            return Some((
                owner.clone(),
                repo.clone(),
                format!("https://github.com/{owner}/{repo}.git"),
            ));
        }
    }
    None
}

/// Creates a brand-new GitHub repository via REST API (using `gh` token or PAT) and returns its clone URL.
pub fn create_new_github_repository(
    repo_name: &str,
    is_private: bool,
    auth_method: &GitAuthMethod,
    explicit_pat: Option<&str>,
) -> Result<String, String> {
    let clean_name = slugify_project_name(repo_name);
    let token = explicit_pat
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .map(str::to_string)
        .or_else(|| match auth_method {
            GitAuthMethod::GhCli => detect_gh_cli_token(),
            GitAuthMethod::PersonalAccessToken => load_keychain_token("github.com"),
            GitAuthMethod::SshKey => detect_gh_cli_token(),
        })
        .ok_or_else(|| {
            "Authenticate with `gh auth login` or provide a Personal Access Token to create a new GitHub repository.".to_string()
        })?;

    let client = reqwest::blocking::Client::builder()
        .timeout(Duration::from_secs(12))
        .user_agent("LaTeXaP-Rust/0.6.2")
        .build()
        .map_err(|e| format!("HTTP client error: {e}"))?;

    let resp = client
        .post("https://api.github.com/user/repos")
        .header("Authorization", format!("Bearer {token}"))
        .header("Accept", "application/vnd.github+json")
        .json(&serde_json::json!({
            "name": clean_name,
            "private": is_private,
            "auto_init": true,
            "description": "LaTeXaP Multi-Project Academic Workspace"
        }))
        .send()
        .map_err(|e| format!("GitHub API error: {e}"))?;

    if !resp.status().is_success() {
        let body = resp.text().unwrap_or_default();
        return Err(format!("GitHub repository creation failed: {body}"));
    }
    let json: serde_json::Value = resp
        .json()
        .map_err(|e| format!("Invalid GitHub API response: {e}"))?;
    let clone_url = json
        .get(if *auth_method == GitAuthMethod::SshKey {
            "ssh_url"
        } else {
            "clone_url"
        })
        .and_then(|v| v.as_str())
        .ok_or_else(|| "Missing clone_url in GitHub response.".to_string())?
        .to_string();

    if let Some(full) = json.get("full_name").and_then(|v| v.as_str()) {
        let _ = save_keychain_token(full, &token);
    }
    Ok(clone_url)
}

fn latex_gitignore(include_pdfs: bool) -> String {
    let base = "# LaTeX / Tectonic build artifacts\n*.aux\n*.bbl\n*.bcf\n*.blg\n*.fdb_latexmk\n*.fls\n*.idx\n*.ilg\n*.ind\n*.lof\n*.log\n*.lot\n*.out\n*.run.xml\n*.synctex.gz\n*.toc\n.DS_Store\n";
    if include_pdfs {
        base.to_string()
    } else {
        format!("{base}*.pdf\n")
    }
}

fn create_askpass_script(dir: &Path) -> Result<PathBuf, String> {
    #[cfg(windows)]
    {
        let p = dir.join("askpass.cmd");
        let body = "@echo off\r\necho %~1 | findstr /I \"Username\" >nul\r\nif %ERRORLEVEL%==0 (\r\n  echo x-access-token\r\n) else (\r\n  echo %LATEXAP_GIT_TOKEN%\r\n)\r\n";
        fs::write(&p, body).map_err(|e| format!("Failed to write askpass.cmd: {e}"))?;
        return Ok(p);
    }
    #[cfg(not(windows))]
    {
        let p = dir.join("askpass.sh");
        let body = "#!/bin/sh\ncase \"$1\" in\n  *Username*) printf '%s\\n' 'x-access-token' ;;\n  *) printf '%s\\n' \"$LATEXAP_GIT_TOKEN\" ;;\nesac\n";
        fs::write(&p, body).map_err(|e| format!("Failed to write askpass.sh: {e}"))?;
        #[cfg(unix)]
        {
            let _ = fs::set_permissions(&p, fs::Permissions::from_mode(0o700));
        }
        Ok(p)
    }
}

pub struct GitCommandOutput {
    pub code: i32,
    pub stdout: Vec<u8>,
    pub stdout_text: String,
    pub stderr_text: String,
}

pub fn run_git_raw(args: &[&str], cwd: &Path, token: Option<&str>) -> Result<GitCommandOutput, String> {
    let mut cmd = Command::new("git");
    #[cfg(windows)]
    {
        use std::os::windows::process::CommandExt;
        cmd.creation_flags(0x0800_0000);
    }
    cmd.current_dir(cwd)
        .args(args)
        .env("GIT_TERMINAL_PROMPT", "0")
        .env("GCM_INTERACTIVE", "never");

    let mut askpass_dir: Option<PathBuf> = None;
    if let Some(tok) = token.filter(|t| !t.trim().is_empty()) {
        let dir = std::env::temp_dir().join(format!("latexap-askpass-{}", Uuid::new_v4()));
        fs::create_dir_all(&dir).map_err(|e| format!("Failed to create askpass dir: {e}"))?;
        let script = create_askpass_script(&dir)?;
        cmd.env("GIT_ASKPASS", &script)
            .env("LATEXAP_GIT_TOKEN", tok.trim());
        askpass_dir = Some(dir);
    }

    let output = cmd
        .output()
        .map_err(|e| format!("Failed to execute git: {e}"));

    if let Some(dir) = askpass_dir {
        let _ = fs::remove_dir_all(dir);
    }

    let out = output?;
    let mut stdout_text = String::from_utf8_lossy(&out.stdout).into_owned();
    let mut stderr_text = String::from_utf8_lossy(&out.stderr).into_owned();
    if let Some(tok) = token.filter(|t| !t.is_empty()) {
        stdout_text = stdout_text.replace(tok, "[REDACTED]");
        stderr_text = stderr_text.replace(tok, "[REDACTED]");
    }
    Ok(GitCommandOutput {
        code: out.status.code().unwrap_or(-1),
        stdout: out.stdout,
        stdout_text,
        stderr_text,
    })
}

fn effective_token(conn: &GitRepoConnection, explicit: Option<&str>) -> Option<String> {
    if let Some(tok) = explicit.filter(|s| !s.trim().is_empty()) {
        return Some(tok.trim().to_string());
    }
    match conn.auth_method {
        GitAuthMethod::GhCli => {
            detect_gh_cli_token().or_else(|| load_keychain_token(&conn.full_name()))
        }
        GitAuthMethod::PersonalAccessToken => {
            load_keychain_token(&conn.full_name()).or_else(|| load_keychain_token("github.com"))
        }
        GitAuthMethod::SshKey => None,
    }
}

fn ahead_behind(repo_dir: &Path) -> (usize, usize) {
    if let Ok(out) = run_git_raw(
        &["rev-list", "--left-right", "--count", "HEAD...@{upstream}"],
        repo_dir,
        None,
    ) {
        if out.code == 0 {
            let parts: Vec<&str> = out.stdout_text.split_whitespace().collect();
            if parts.len() == 2 {
                return (
                    parts[0].parse().unwrap_or(0),
                    parts[1].parse().unwrap_or(0),
                );
            }
        }
    }
    (0, 0)
}

fn conflicted_files(repo_dir: &Path) -> Vec<String> {
    run_git_raw(&["diff", "--name-only", "--diff-filter=U"], repo_dir, None)
        .ok()
        .map(|o| {
            o.stdout_text
                .lines()
                .map(|l| l.trim().to_string())
                .filter(|l| !l.is_empty())
                .collect()
        })
        .unwrap_or_default()
}

pub fn discover_projects(
    repo_dir: &Path,
    repo_full_name: &str,
    default_branch: &str,
) -> Result<GitHubWorkspaceManifest, String> {
    let manifest_path = repo_dir.join(".latexap-workspace.json");
    let mut manifest = if manifest_path.is_file() {
        fs::read_to_string(&manifest_path)
            .ok()
            .and_then(|s| serde_json::from_str::<GitHubWorkspaceManifest>(&s).ok())
            .unwrap_or(GitHubWorkspaceManifest {
                schema_version: 1,
                repo_full_name: repo_full_name.to_string(),
                default_branch: default_branch.to_string(),
                projects: Vec::new(),
            })
    } else {
        GitHubWorkspaceManifest {
            schema_version: 1,
            repo_full_name: repo_full_name.to_string(),
            default_branch: default_branch.to_string(),
            projects: Vec::new(),
        }
    };

    let projects_root = repo_dir.join("projects");
    if projects_root.is_dir() {
        if let Ok(entries) = fs::read_dir(&projects_root) {
            for entry in entries.flatten() {
                let p = entry.path();
                if !p.is_dir() {
                    continue;
                }
                let slug = p
                    .file_name()
                    .and_then(|s| s.to_str())
                    .unwrap_or("")
                    .to_string();
                if slug.is_empty() || manifest.projects.iter().any(|x| x.slug == slug) {
                    continue;
                }
                let proj_json = p.join("project.json");
                if let Ok(raw) = fs::read_to_string(&proj_json) {
                    if let Ok(mut desc) = serde_json::from_str::<AcademicProjectDescriptor>(&raw) {
                        desc.slug = slug.clone();
                        desc.relative_path = format!("projects/{slug}");
                        manifest.projects.push(desc);
                        continue;
                    }
                }
                if p.join("main.tex").is_file() {
                    manifest.projects.push(AcademicProjectDescriptor {
                        id: Uuid::new_v4().to_string(),
                        slug: slug.clone(),
                        display_name: slug.replace('-', " "),
                        relative_path: format!("projects/{slug}"),
                        main_tex_file: "main.tex".to_string(),
                        bib_file: "references.bib".to_string(),
                        template_id: None,
                        created_at: None,
                        updated_at: Local::now().to_rfc3339(),
                        rubric_targets: None,
                    });
                }
            }
        }
    }

    manifest
        .projects
        .sort_by(|a, b| b.updated_at.cmp(&a.updated_at));
    Ok(manifest)
}

pub fn connect_repo(
    remote_url: &str,
    branch: &str,
    auth_method: GitAuthMethod,
    explicit_token: Option<&str>,
    auto_push_on_save: bool,
    include_pdfs_in_commits: bool,
) -> Result<(GitRepoConnection, GitHubWorkspaceManifest, GitSyncStatus), String> {
    let (owner, repo_name, normalized_url) = parse_remote_url(remote_url).ok_or_else(|| {
        "Enter a valid GitHub repository URL (`https://github.com/owner/repo` or `owner/repo`)."
            .to_string()
    })?;
    let branch_clean = if branch.trim().is_empty() {
        "main"
    } else {
        branch.trim()
    };

    let full_name = format!("{owner}/{repo_name}");
    if let Some(tok) = explicit_token.filter(|s| !s.trim().is_empty()) {
        let _ = save_keychain_token(&full_name, tok);
    }

    let local_folder = format!(
        "{}-{}",
        slugify_project_name(&owner),
        slugify_project_name(&repo_name)
    );
    let conn = GitRepoConnection {
        id: Uuid::new_v4().to_string(),
        owner,
        repo_name,
        remote_url: normalized_url.clone(),
        branch: branch_clean.to_string(),
        auth_method,
        local_folder_name: local_folder.clone(),
        auto_push_on_save,
        include_pdfs_in_commits,
    };

    let root = repositories_root_dir()?;
    let repo_dir = root.join(&local_folder);
    let tok = effective_token(&conn, explicit_token);

    let sync_status = if repo_dir.join(".git").is_dir() {
        let _ = run_git_raw(
            &["remote", "set-url", "origin", &normalized_url],
            &repo_dir,
            tok.as_deref(),
        );
        sync_repo_internal(&repo_dir, branch_clean, tok.as_deref())
    } else {
        if repo_dir.exists() {
            let _ = fs::remove_dir_all(&repo_dir);
        }
        let res = run_git_raw(
            &[
                "clone",
                "--branch",
                branch_clean,
                "--",
                &normalized_url,
                &repo_dir.display().to_string(),
            ],
            &root,
            tok.as_deref(),
        )?;
        if res.code != 0 {
            let _ = fs::remove_dir_all(&repo_dir);
            let fallback = run_git_raw(
                &[
                    "clone",
                    "--",
                    &normalized_url,
                    &repo_dir.display().to_string(),
                ],
                &root,
                tok.as_deref(),
            )?;
            if fallback.code != 0 {
                return Err(format!(
                    "Failed to clone repository: {}",
                    fallback.stderr_text.trim()
                ));
            }
            let _ = run_git_raw(&["checkout", "-B", branch_clean], &repo_dir, tok.as_deref());
        }
        GitSyncStatus {
            state: SyncStateKind::Idle,
            ahead: 0,
            behind: 0,
            conflicted_files: Vec::new(),
            message: Some("Connected GitHub repository.".to_string()),
        }
    };

    let gitignore_path = repo_dir.join(".gitignore");
    if !gitignore_path.is_file() {
        let _ = fs::write(&gitignore_path, latex_gitignore(include_pdfs_in_commits));
    }

    let manifest = discover_projects(&repo_dir, &full_name, branch_clean)?;
    Ok((conn, manifest, sync_status))
}

pub fn create_project(
    conn: &GitRepoConnection,
    display_name: &str,
    main_content: &str,
    bib_content: &str,
) -> Result<(AcademicProjectDescriptor, GitHubWorkspaceManifest, GitSyncStatus), String> {
    let repo_dir = conn.repo_dir()?;
    let slug = slugify_project_name(display_name);
    let project_dir = repo_dir.join("projects").join(&slug);
    if project_dir.exists() {
        return Err(format!("Project '{slug}' already exists in this repository."));
    }
    fs::create_dir_all(project_dir.join("figures"))
        .map_err(|e| format!("Failed to create project folder: {e}"))?;

    let now = Local::now().to_rfc3339();
    let project = AcademicProjectDescriptor {
        id: Uuid::new_v4().to_string(),
        slug: slug.clone(),
        display_name: display_name.trim().to_string(),
        relative_path: format!("projects/{slug}"),
        main_tex_file: "main.tex".to_string(),
        bib_file: "references.bib".to_string(),
        template_id: None,
        created_at: Some(now.clone()),
        updated_at: now,
        rubric_targets: Some(RubricTargets::default()),
    };

    fs::write(project_dir.join("main.tex"), main_content)
        .map_err(|e| format!("Failed to write main.tex: {e}"))?;
    fs::write(project_dir.join("references.bib"), bib_content)
        .map_err(|e| format!("Failed to write references.bib: {e}"))?;
    fs::write(
        project_dir.join("project.json"),
        serde_json::to_string_pretty(&project).unwrap_or_default(),
    )
    .map_err(|e| format!("Failed to write project.json: {e}"))?;

    let mut manifest = discover_projects(&repo_dir, &conn.full_name(), &conn.branch)?;
    manifest.projects.retain(|p| p.slug != project.slug);
    manifest.projects.insert(0, project.clone());
    fs::write(
        repo_dir.join(".latexap-workspace.json"),
        serde_json::to_string_pretty(&manifest).unwrap_or_default(),
    )
    .map_err(|e| format!("Failed to write .latexap-workspace.json: {e}"))?;
    let _ = fs::write(
        repo_dir.join(".gitignore"),
        latex_gitignore(conn.include_pdfs_in_commits),
    );

    let tok = effective_token(conn, None);
    let _ = run_git_raw(
        &[
            "add",
            "-A",
            "--",
            &project.relative_path,
            ".latexap-workspace.json",
            ".gitignore",
        ],
        &repo_dir,
        tok.as_deref(),
    );
    let msg = format!("Initialize {}", project.display_name);
    let _ = run_git_raw(&["commit", "-m", &msg], &repo_dir, None);

    let status = if conn.auto_push_on_save {
        push_with_rebase(&repo_dir, &conn.branch, tok.as_deref())
    } else {
        let (ahead, behind) = ahead_behind(&repo_dir);
        GitSyncStatus {
            state: SyncStateKind::Idle,
            ahead,
            behind,
            conflicted_files: Vec::new(),
            message: Some("Created project locally.".to_string()),
        }
    };

    Ok((project, manifest, status))
}

pub fn open_project_files(
    conn: &GitRepoConnection,
    project: &AcademicProjectDescriptor,
) -> Result<ProjectFilesPayload, String> {
    let repo_dir = conn.repo_dir()?;
    let project_dir = repo_dir.join("projects").join(&project.slug);
    let main_path = project_dir.join(&project.main_tex_file);
    let bib_path = project_dir.join(&project.bib_file);
    let main_tex = fs::read_to_string(&main_path).unwrap_or_default();
    let bib_content = fs::read_to_string(&bib_path).unwrap_or_default();
    Ok(ProjectFilesPayload {
        main_tex,
        bib_content,
        project_dir,
        main_tex_path: main_path,
    })
}

pub fn save_and_commit_project(
    conn: &GitRepoConnection,
    project: &AcademicProjectDescriptor,
    main_tex: &str,
    bib_content: &str,
    compiled_pdf_bytes: Option<&[u8]>,
    custom_message: Option<&str>,
    push_immediately: bool,
) -> Result<CommitSyncResponse, String> {
    let repo_dir = conn.repo_dir()?;
    let project_dir = repo_dir.join("projects").join(&project.slug);
    fs::create_dir_all(&project_dir)
        .map_err(|e| format!("Failed to access project folder: {e}"))?;

    let main_path = project_dir.join(&project.main_tex_file);
    let bib_path = project_dir.join(&project.bib_file);
    fs::write(&main_path, main_tex).map_err(|e| format!("Failed to save main.tex: {e}"))?;
    fs::write(&bib_path, bib_content).map_err(|e| format!("Failed to save references.bib: {e}"))?;
    fs::write(
        repo_dir.join(".gitignore"),
        latex_gitignore(conn.include_pdfs_in_commits),
    )
    .map_err(|e| format!("Failed to update .gitignore: {e}"))?;

    if conn.include_pdfs_in_commits {
        if let Some(bytes) = compiled_pdf_bytes {
            let _ = fs::write(main_path.with_extension("pdf"), bytes);
        }
    }

    let status_check = run_git_raw(
        &[
            "status",
            "--porcelain=v1",
            "-uall",
            "--",
            &project.relative_path,
            ".latexap-workspace.json",
            ".gitignore",
        ],
        &repo_dir,
        None,
    )?;

    if status_check.stdout_text.trim().is_empty() {
        let (ahead, behind) = ahead_behind(&repo_dir);
        let manifest = discover_projects(&repo_dir, &conn.full_name(), &conn.branch)?;
        return Ok(CommitSyncResponse {
            committed: false,
            sync_status: GitSyncStatus {
                state: SyncStateKind::Idle,
                ahead,
                behind,
                conflicted_files: Vec::new(),
                message: Some("No changes to commit.".to_string()),
            },
            manifest,
            reloaded_main_tex: None,
            reloaded_bib_content: None,
            rebased_remote_updates: false,
        });
    }

    let mut updated = project.clone();
    updated.updated_at = Local::now().to_rfc3339();
    let _ = fs::write(
        project_dir.join("project.json"),
        serde_json::to_string_pretty(&updated).unwrap_or_default(),
    );

    let mut manifest = discover_projects(&repo_dir, &conn.full_name(), &conn.branch)?;
    if let Some(item) = manifest.projects.iter_mut().find(|p| p.slug == project.slug) {
        *item = updated;
    }
    let _ = fs::write(
        repo_dir.join(".latexap-workspace.json"),
        serde_json::to_string_pretty(&manifest).unwrap_or_default(),
    );

    let _ = run_git_raw(
        &[
            "add",
            "-A",
            "--",
            &project.relative_path,
            ".latexap-workspace.json",
            ".gitignore",
        ],
        &repo_dir,
        None,
    )?;

    let default_msg = format!(
        "Update {} — {}",
        project.display_name,
        Local::now().format("%Y-%m-%d %H:%M")
    );
    let msg = custom_message
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .unwrap_or(&default_msg);

    let commit_out = run_git_raw(&["commit", "-m", msg], &repo_dir, None)?;
    if commit_out.code != 0 && !commit_out.stdout_text.contains("nothing to commit") {
        return Err(format!(
            "Git commit failed: {}",
            commit_out.stderr_text.trim()
        ));
    }

    let tok = effective_token(conn, None);
    let sync_status = if push_immediately {
        push_with_rebase(&repo_dir, &conn.branch, tok.as_deref())
    } else {
        let (ahead, behind) = ahead_behind(&repo_dir);
        GitSyncStatus {
            state: SyncStateKind::Idle,
            ahead,
            behind,
            conflicted_files: Vec::new(),
            message: Some(format!("Committed locally: {msg}")),
        }
    };

    let mut reloaded_main = None;
    let mut reloaded_bib = None;
    let mut rebased = false;
    if sync_status.state != SyncStateKind::Conflict {
        let disk_main = fs::read_to_string(&main_path).unwrap_or_else(|_| main_tex.to_string());
        let disk_bib = fs::read_to_string(&bib_path).unwrap_or_else(|_| bib_content.to_string());
        if disk_main != main_tex || disk_bib != bib_content {
            reloaded_main = Some(disk_main);
            reloaded_bib = Some(disk_bib);
            rebased = true;
        }
    }

    let refreshed_manifest = discover_projects(&repo_dir, &conn.full_name(), &conn.branch)?;
    Ok(CommitSyncResponse {
        committed: true,
        sync_status,
        manifest: refreshed_manifest,
        reloaded_main_tex: reloaded_main,
        reloaded_bib_content: reloaded_bib,
        rebased_remote_updates: rebased,
    })
}

fn push_with_rebase(repo_dir: &Path, branch: &str, token: Option<&str>) -> GitSyncStatus {
    let Ok(push_res) = run_git_raw(&["push", "-u", "origin", "--", branch], repo_dir, token) else {
        return GitSyncStatus {
            state: SyncStateKind::Failed,
            ahead: 1,
            behind: 0,
            conflicted_files: Vec::new(),
            message: Some("Failed to invoke git push.".to_string()),
        };
    };
    if push_res.code == 0 {
        return GitSyncStatus {
            state: SyncStateKind::Idle,
            ahead: 0,
            behind: 0,
            conflicted_files: Vec::new(),
            message: Some("Synced with GitHub.".to_string()),
        };
    }

    let err = push_res.stderr_text.to_ascii_lowercase();
    if err.contains("could not resolve host") || err.contains("unable to access") {
        let (ahead, behind) = ahead_behind(repo_dir);
        return GitSyncStatus {
            state: SyncStateKind::OfflinePendingPush,
            ahead: ahead.max(1),
            behind,
            conflicted_files: Vec::new(),
            message: Some("Offline — commit saved locally.".to_string()),
        };
    }

    if err.contains("fetch first") || err.contains("non-fast-forward") || err.contains("rejected") {
        if let Ok(pull_res) = run_git_raw(
            &["pull", "--rebase", "--autostash", "origin", branch],
            repo_dir,
            token,
        ) {
            if pull_res.code != 0 {
                let conflicts = conflicted_files(repo_dir);
                if !conflicts.is_empty() {
                    return GitSyncStatus {
                        state: SyncStateKind::Conflict,
                        ahead: 1,
                        behind: 1,
                        conflicted_files: conflicts,
                        message: Some("Merge conflict with remote edits.".to_string()),
                    };
                }
                let _ = run_git_raw(&["rebase", "--abort"], repo_dir, None);
                return GitSyncStatus {
                    state: SyncStateKind::Failed,
                    ahead: 1,
                    behind: 1,
                    conflicted_files: Vec::new(),
                    message: Some(pull_res.stderr_text.trim().to_string()),
                };
            }
            if let Ok(retry) = run_git_raw(&["push", "-u", "origin", "--", branch], repo_dir, token)
            {
                if retry.code == 0 {
                    return GitSyncStatus {
                        state: SyncStateKind::Idle,
                        ahead: 0,
                        behind: 0,
                        conflicted_files: Vec::new(),
                        message: Some("Rebased & synced with GitHub.".to_string()),
                    };
                }
            }
        }
    }

    GitSyncStatus {
        state: SyncStateKind::Failed,
        ahead: 1,
        behind: 0,
        conflicted_files: Vec::new(),
        message: Some(push_res.stderr_text.trim().to_string()),
    }
}

fn sync_repo_internal(repo_dir: &Path, branch: &str, token: Option<&str>) -> GitSyncStatus {
    let Ok(fetch_res) = run_git_raw(&["fetch", "origin", "--", branch], repo_dir, token) else {
        return GitSyncStatus {
            state: SyncStateKind::Failed,
            ahead: 0,
            behind: 0,
            conflicted_files: Vec::new(),
            message: Some("Failed to run git fetch.".to_string()),
        };
    };
    if fetch_res.code != 0 {
        let lower = fetch_res.stderr_text.to_ascii_lowercase();
        if lower.contains("could not resolve host") || lower.contains("unable to access") {
            let (ahead, behind) = ahead_behind(repo_dir);
            return GitSyncStatus {
                state: SyncStateKind::OfflinePendingPush,
                ahead,
                behind,
                conflicted_files: Vec::new(),
                message: Some("Offline.".to_string()),
            };
        }
    }

    let (_, behind) = ahead_behind(repo_dir);
    if behind > 0 {
        if let Ok(pull_res) = run_git_raw(
            &["pull", "--rebase", "--autostash", "origin", branch],
            repo_dir,
            token,
        ) {
            if pull_res.code != 0 {
                let conflicts = conflicted_files(repo_dir);
                if !conflicts.is_empty() {
                    return GitSyncStatus {
                        state: SyncStateKind::Conflict,
                        ahead: 1,
                        behind,
                        conflicted_files: conflicts,
                        message: Some("Conflicting edits detected on GitHub.".to_string()),
                    };
                }
                let _ = run_git_raw(&["rebase", "--abort"], repo_dir, None);
                return GitSyncStatus {
                    state: SyncStateKind::Failed,
                    ahead: 0,
                    behind,
                    conflicted_files: Vec::new(),
                    message: Some(pull_res.stderr_text.trim().to_string()),
                };
            }
        }
    }

    let (ahead_after, _) = ahead_behind(repo_dir);
    if ahead_after > 0 {
        return push_with_rebase(repo_dir, branch, token);
    }

    GitSyncStatus {
        state: SyncStateKind::Idle,
        ahead: 0,
        behind: 0,
        conflicted_files: Vec::new(),
        message: Some("Synced with GitHub.".to_string()),
    }
}

pub fn sync_repo(
    conn: &GitRepoConnection,
    active_project: Option<&AcademicProjectDescriptor>,
    unsaved_main_tex: Option<&str>,
    unsaved_bib: Option<&str>,
) -> Result<(GitSyncStatus, GitHubWorkspaceManifest, Option<ProjectFilesPayload>), String> {
    let repo_dir = conn.repo_dir()?;
    if let Some(proj) = active_project {
        let project_dir = repo_dir.join("projects").join(&proj.slug);
        if let Some(tex) = unsaved_main_tex {
            let _ = fs::write(project_dir.join(&proj.main_tex_file), tex);
        }
        if let Some(bib) = unsaved_bib {
            let _ = fs::write(project_dir.join(&proj.bib_file), bib);
        }
    }
    let tok = effective_token(conn, None);
    let status = sync_repo_internal(&repo_dir, &conn.branch, tok.as_deref());
    let manifest = discover_projects(&repo_dir, &conn.full_name(), &conn.branch)?;
    let files = active_project.and_then(|p| open_project_files(conn, p).ok());
    Ok((status, manifest, files))
}

/// Non-intrusive 90-second background fetch: auto-fast-forwards when clean, otherwise reports `behind > 0`.
pub fn fetch_remote_status(
    conn: &GitRepoConnection,
    allow_fast_forward: bool,
) -> Result<(GitSyncStatus, bool), String> {
    let repo_dir = conn.repo_dir()?;
    let tok = effective_token(conn, None);
    let fetch_res = run_git_raw(&["fetch", "origin", "--", &conn.branch], &repo_dir, tok.as_deref())?;
    if fetch_res.code != 0 {
        let (ahead, behind) = ahead_behind(&repo_dir);
        return Ok((
            GitSyncStatus {
                state: if ahead > 0 {
                    SyncStateKind::OfflinePendingPush
                } else {
                    SyncStateKind::Idle
                },
                ahead,
                behind,
                conflicted_files: Vec::new(),
                message: None,
            },
            false,
        ));
    }

    let (ahead, behind) = ahead_behind(&repo_dir);
    if allow_fast_forward && ahead == 0 && behind > 0 {
        let dirty = run_git_raw(&["status", "--porcelain=v1", "-uall"], &repo_dir, None)
            .map(|o| !o.stdout_text.trim().is_empty())
            .unwrap_or(true);
        if !dirty {
            if let Ok(ff) = run_git_raw(
                &["pull", "--ff-only", "origin", &conn.branch],
                &repo_dir,
                tok.as_deref(),
            ) {
                if ff.code == 0 {
                    return Ok((
                        GitSyncStatus {
                            state: SyncStateKind::Idle,
                            ahead: 0,
                            behind: 0,
                            conflicted_files: Vec::new(),
                            message: Some(format!("Fast-forwarded {behind} remote commit(s).")),
                        },
                        true,
                    ));
                }
            }
        }
    }

    Ok((
        GitSyncStatus {
            state: SyncStateKind::Idle,
            ahead,
            behind,
            conflicted_files: Vec::new(),
            message: None,
        },
        false,
    ))
}

pub fn list_project_history(
    conn: &GitRepoConnection,
    project: &AcademicProjectDescriptor,
) -> Result<Vec<GitCommitRecord>, String> {
    let repo_dir = conn.repo_dir()?;
    let out = run_git_raw(
        &[
            "log",
            "-n",
            "50",
            "--date=short",
            "--pretty=format:%H|%h|%an|%ad|%s",
            "--",
            &project.relative_path,
        ],
        &repo_dir,
        None,
    )?;
    if out.code != 0 {
        return Ok(Vec::new());
    }
    let mut records = Vec::new();
    for line in out.stdout_text.lines() {
        let parts: Vec<&str> = line.splitn(5, '|').collect();
        if parts.len() == 5 {
            records.push(GitCommitRecord {
                id: parts[0].to_string(),
                short_hash: parts[1].to_string(),
                author_name: parts[2].to_string(),
                date: parts[3].to_string(),
                message: parts[4].to_string(),
            });
        }
    }
    Ok(records)
}

pub fn load_commit_snapshot(
    conn: &GitRepoConnection,
    project: &AcademicProjectDescriptor,
    commit_sha: &str,
) -> Result<CommitSnapshotPreview, String> {
    if !commit_sha.chars().all(|c| c.is_ascii_hexdigit()) || commit_sha.len() < 7 {
        return Err("Invalid commit SHA.".to_string());
    }
    let repo_dir = conn.repo_dir()?;
    let tex_spec = format!("{commit_sha}:{}/{}", project.relative_path, project.main_tex_file);
    let bib_spec = format!("{commit_sha}:{}/{}", project.relative_path, project.bib_file);
    let pdf_spec = format!("{commit_sha}:{}/main.pdf", project.relative_path);

    let main_tex = run_git_raw(&["show", &tex_spec], &repo_dir, None)
        .ok()
        .filter(|o| o.code == 0)
        .map(|o| o.stdout_text)
        .unwrap_or_default();
    let bib_content = run_git_raw(&["show", &bib_spec], &repo_dir, None)
        .ok()
        .filter(|o| o.code == 0)
        .map(|o| o.stdout_text)
        .unwrap_or_default();
    let pdf_bytes = run_git_raw(&["show", &pdf_spec], &repo_dir, None)
        .ok()
        .filter(|o| o.code == 0 && !o.stdout.is_empty())
        .map(|o| o.stdout);
    let diff_patch = run_git_raw(
        &["show", "--format=", "--unified=3", commit_sha, "--", &project.relative_path],
        &repo_dir,
        None,
    )
    .ok()
    .map(|o| o.stdout_text)
    .unwrap_or_default();

    Ok(CommitSnapshotPreview {
        commit_sha: commit_sha.to_string(),
        main_tex,
        bib_content,
        diff_patch,
        pdf_bytes,
    })
}

pub fn restore_project_commit(
    conn: &GitRepoConnection,
    project: &AcademicProjectDescriptor,
    commit_sha: &str,
) -> Result<(GitSyncStatus, ProjectFilesPayload), String> {
    if !commit_sha.chars().all(|c| c.is_ascii_hexdigit()) || commit_sha.len() < 7 {
        return Err("Invalid commit SHA.".to_string());
    }
    let repo_dir = conn.repo_dir()?;
    let _ = run_git_raw(
        &["checkout", commit_sha, "--", &project.relative_path],
        &repo_dir,
        None,
    )?;
    let _ = run_git_raw(&["add", "-A", "--", &project.relative_path], &repo_dir, None)?;
    let msg = format!(
        "Restore {} to {}",
        project.display_name,
        &commit_sha[..7.min(commit_sha.len())]
    );
    let _ = run_git_raw(&["commit", "-m", &msg], &repo_dir, None)?;
    let tok = effective_token(conn, None);
    let status = if conn.auto_push_on_save {
        push_with_rebase(&repo_dir, &conn.branch, tok.as_deref())
    } else {
        let (ahead, behind) = ahead_behind(&repo_dir);
        GitSyncStatus {
            state: SyncStateKind::Idle,
            ahead,
            behind,
            conflicted_files: Vec::new(),
            message: Some(msg),
        }
    };
    let files = open_project_files(conn, project)?;
    Ok((status, files))
}

/// Guided Merge Conflict Recovery: `KeepMyLocal`, `UseGitHubVersion`, or `KeepBothCopies`.
pub fn resolve_merge_conflict(
    conn: &GitRepoConnection,
    project: &AcademicProjectDescriptor,
    choice: ConflictResolutionChoice,
    local_tex_buffer: &str,
    local_bib_buffer: &str,
) -> Result<(GitSyncStatus, ProjectFilesPayload), String> {
    let repo_dir = conn.repo_dir()?;
    let project_dir = repo_dir.join("projects").join(&project.slug);
    let _ = run_git_raw(&["rebase", "--abort"], &repo_dir, None);
    let tok = effective_token(conn, None);

    match choice {
        ConflictResolutionChoice::KeepMyLocal => {
            fs::write(project_dir.join(&project.main_tex_file), local_tex_buffer)
                .map_err(|e| format!("Failed to write local main.tex: {e}"))?;
            fs::write(project_dir.join(&project.bib_file), local_bib_buffer)
                .map_err(|e| format!("Failed to write local references.bib: {e}"))?;
            let _ = run_git_raw(
                &["fetch", "origin", "--", &conn.branch],
                &repo_dir,
                tok.as_deref(),
            );
            let _ = run_git_raw(
                &["merge", "-s", "ours", &format!("origin/{}", conn.branch), "-m", "Resolve conflict: keep local manuscript"],
                &repo_dir,
                None,
            );
        }
        ConflictResolutionChoice::UseGitHubVersion => {
            let _ = run_git_raw(
                &["fetch", "origin", "--", &conn.branch],
                &repo_dir,
                tok.as_deref(),
            );
            let _ = run_git_raw(
                &["reset", "--hard", &format!("origin/{}", conn.branch)],
                &repo_dir,
                None,
            );
        }
        ConflictResolutionChoice::KeepBothCopies => {
            let backup_name = format!(
                "main-local-backup-{}.tex",
                Local::now().format("%Y%m%d-%H%M%S")
            );
            let _ = run_git_raw(
                &["fetch", "origin", "--", &conn.branch],
                &repo_dir,
                tok.as_deref(),
            );
            let _ = run_git_raw(
                &["reset", "--hard", &format!("origin/{}", conn.branch)],
                &repo_dir,
                None,
            );
            let _ = fs::write(project_dir.join(&backup_name), local_tex_buffer);
            let _ = run_git_raw(&["add", "-A", "--", &project.relative_path], &repo_dir, None);
            let _ = run_git_raw(
                &["commit", "-m", &format!("Preserve local backup {backup_name}")],
                &repo_dir,
                None,
            );
        }
    }

    let status = if conn.auto_push_on_save {
        push_with_rebase(&repo_dir, &conn.branch, tok.as_deref())
    } else {
        GitSyncStatus::default()
    };
    let files = open_project_files(conn, project)?;
    Ok((status, files))
}

pub fn stage_figure_file(source_path: &Path, dest_project_dir: &Path) -> Result<String, String> {
    if !source_path.is_file() {
        return Err("Selected image file does not exist.".to_string());
    }
    let figures_dir = dest_project_dir.join("figures");
    fs::create_dir_all(&figures_dir)
        .map_err(|e| format!("Failed to create figures directory: {e}"))?;
    let raw_name = source_path
        .file_name()
        .and_then(|s| s.to_str())
        .unwrap_or("figure.png");
    let safe_name: String = raw_name
        .chars()
        .map(|c| {
            if c.is_ascii_alphanumeric() || matches!(c, '.' | '-' | '_') {
                c
            } else {
                '_'
            }
        })
        .collect();
    let dest = figures_dir.join(&safe_name);
    fs::copy(source_path, &dest).map_err(|e| format!("Failed to copy figure: {e}"))?;
    Ok(format!("figures/{safe_name}"))
}
