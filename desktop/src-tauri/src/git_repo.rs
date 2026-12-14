use base64::engine::general_purpose::STANDARD as BASE64;
use base64::Engine;
use chrono::Local;
use keyring::Entry;
use serde::{Deserialize, Serialize};
use std::fs;
use std::path::{Path, PathBuf};
use std::process::Command;
use uuid::Uuid;

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct AcademicProjectDescriptor {
    pub id: String,
    pub slug: String,
    pub display_name: String,
    pub relative_path: String,
    pub main_tex_file: String,
    pub bib_file: String,
    pub updated_at: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct GitHubWorkspaceManifest {
    pub schema_version: u32,
    pub repo_full_name: String,
    pub default_branch: String,
    pub projects: Vec<AcademicProjectDescriptor>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct GitRepoConnection {
    pub id: String,
    pub owner: String,
    pub repo_name: String,
    pub remote_url: String,
    pub branch: String,
    pub auth_method: String, // "personalAccessToken" | "sshKey" | "ghCLI"
    pub local_folder_name: String,
    pub auto_push_on_save: bool,
    pub include_pdfs_in_commits: bool,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct GitSyncStatus {
    pub state: String, // "idle" | "offlinePendingPush" | "conflict" | "failed"
    pub ahead: usize,
    pub behind: usize,
    pub conflicted_files: Vec<String>,
    pub message: Option<String>,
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

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ConnectRepoResponse {
    pub connection: GitRepoConnection,
    pub repo_path: String,
    pub manifest: GitHubWorkspaceManifest,
    pub sync_status: GitSyncStatus,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ProjectFilesPayload {
    pub main_tex: String,
    pub bib_content: String,
    pub project_dir: String,
    pub main_tex_path: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct CommitSyncResponse {
    pub committed: bool,
    pub sync_status: GitSyncStatus,
    pub manifest: GitHubWorkspaceManifest,
    pub reloaded_main_tex: Option<String>,
    pub reloaded_bib_content: Option<String>,
    pub rebased_remote_updates: bool,
}

const KEYRING_SERVICE: &str = "com.latexap.studio.github";

pub fn repositories_root_dir() -> Result<PathBuf, String> {
    let base = dirs::data_local_dir()
        .or_else(dirs::home_dir)
        .ok_or_else(|| "Unable to determine local app data directory.".to_string())?;
    let dir = base.join("LaTeXaP").join("Repositories");
    fs::create_dir_all(&dir).map_err(|e| format!("Failed to create Repositories dir: {e}"))?;
    Ok(dir)
}

pub fn save_token(account: &str, token: &str) -> Result<(), String> {
    if token.trim().is_empty() {
        return Ok(());
    }
    let entry = Entry::new(KEYRING_SERVICE, account)
        .map_err(|e| format!("Credential store init error: {e}"))?;
    entry
        .set_password(token.trim())
        .map_err(|e| format!("Failed to store token in OS credential manager: {e}"))
}

pub fn load_token(account: &str) -> Option<String> {
    Entry::new(KEYRING_SERVICE, account)
        .ok()
        .and_then(|e| e.get_password().ok())
        .filter(|s| !s.trim().is_empty())
}

pub fn detect_gh_cli_token() -> Option<String> {
    let mut cmd = Command::new(if cfg!(windows) { "gh.exe" } else { "gh" });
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
    for ch in raw.trim().to_lowercase().chars() {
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
        return Some((owner.clone(), repo.clone(), format!("git@github.com:{owner}/{repo}.git")));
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

fn latex_gitignore(include_pdfs: bool) -> String {
    let base = "# LaTeX / Tectonic build artifacts\n*.aux\n*.bbl\n*.bcf\n*.blg\n*.fdb_latexmk\n*.fls\n*.idx\n*.ilg\n*.ind\n*.lof\n*.log\n*.lot\n*.out\n*.run.xml\n*.synctex.gz\n*.toc\n.DS_Store\n";
    if include_pdfs {
        base.to_string()
    } else {
        format!("{base}*.pdf\n")
    }
}

#[cfg(windows)]
fn create_askpass_script(dir: &Path) -> Result<PathBuf, String> {
    let p = dir.join("askpass.cmd");
    let body = "@echo off\r\necho %1 | findstr /I \"Username\" >nul\r\nif %errorlevel%==0 (\r\n  echo x-access-token\r\n) else (\r\n  echo %LATEXAP_GIT_TOKEN%\r\n)\r\n";
    fs::write(&p, body).map_err(|e| format!("Failed to write askpass.cmd: {e}"))?;
    Ok(p)
}

#[cfg(not(windows))]
fn create_askpass_script(dir: &Path) -> Result<PathBuf, String> {
    use std::os::unix::fs::PermissionsExt;
    let p = dir.join("askpass.sh");
    let body = "#!/bin/sh\ncase \"$1\" in\n  *Username*) printf '%s\\n' 'x-access-token' ;;\n  *) printf '%s\\n' \"$LATEXAP_GIT_TOKEN\" ;;\nesac\n";
    fs::write(&p, body).map_err(|e| format!("Failed to write askpass.sh: {e}"))?;
    let _ = fs::set_permissions(&p, fs::Permissions::from_mode(0o700));
    Ok(p)
}

struct GitOut {
    code: i32,
    stdout: String,
    stderr: String,
}

fn run_git(args: &[&str], cwd: &Path, token: Option<&str>) -> Result<GitOut, String> {
    let git_bin = if cfg!(windows) { "git.exe" } else { "git" };
    let mut cmd = Command::new(git_bin);
    cmd.current_dir(cwd)
        .args(args)
        .env("GIT_TERMINAL_PROMPT", "0")
        .env("GCM_INTERACTIVE", "never");

    #[cfg(windows)]
    {
        use std::os::windows::process::CommandExt;
        cmd.creation_flags(0x0800_0000);
    }

    // Ephemeral askpass script so PATs never appear in args or .git/config
    let mut askpass_dir: Option<PathBuf> = None;
    if let Some(tok) = token.filter(|t| !t.trim().is_empty()) {
        let dir = std::env::temp_dir().join(format!("latexap-askpass-{}", Uuid::new_v4()));
        fs::create_dir_all(&dir).map_err(|e| format!("Failed to create askpass temp dir: {e}"))?;
        let script_path = create_askpass_script(&dir)?;
        cmd.env("GIT_ASKPASS", &script_path)
            .env("LATEXAP_GIT_TOKEN", tok.trim());
        askpass_dir = Some(dir);
    }

    let output = cmd
        .output()
        .map_err(|e| format!("Failed to run git (is Git installed on PATH?): {e}"));

    if let Some(dir) = askpass_dir {
        let _ = fs::remove_dir_all(dir);
    }

    let out = output?;
    let mut stdout = String::from_utf8_lossy(&out.stdout).into_owned();
    let mut stderr = String::from_utf8_lossy(&out.stderr).into_owned();
    if let Some(tok) = token.filter(|t| !t.is_empty()) {
        stdout = stdout.replace(tok, "[REDACTED]");
        stderr = stderr.replace(tok, "[REDACTED]");
    }
    Ok(GitOut {
        code: out.status.code().unwrap_or(-1),
        stdout,
        stderr,
    })
}

fn effective_token(conn: &GitRepoConnection, explicit: Option<&str>) -> Option<String> {
    if let Some(tok) = explicit.filter(|s| !s.trim().is_empty()) {
        return Some(tok.trim().to_string());
    }
    match conn.auth_method.as_str() {
        "ghCLI" => detect_gh_cli_token().or_else(|| load_token(&format!("{}/{}", conn.owner, conn.repo_name))),
        "personalAccessToken" => load_token(&format!("{}/{}", conn.owner, conn.repo_name))
            .or_else(|| load_token("github.com")),
        _ => None,
    }
}

fn ahead_behind(repo_dir: &Path, branch: &str) -> (usize, usize) {
    if let Ok(out) = run_git(
        &["rev-list", "--left-right", "--count", "HEAD...@{upstream}"],
        repo_dir,
        None,
    ) {
        if out.code == 0 {
            let parts: Vec<&str> = out.stdout.split_whitespace().collect();
            if parts.len() == 2 {
                let ahead = parts[0].parse().unwrap_or(0);
                let behind = parts[1].parse().unwrap_or(0);
                return (ahead, behind);
            }
        }
    }
    let _ = branch;
    (0, 0)
}

fn conflicted_files(repo_dir: &Path) -> Vec<String> {
    run_git(&["diff", "--name-only", "--diff-filter=U"], repo_dir, None)
        .ok()
        .map(|o| {
            o.stdout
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
                projects: vec![],
            })
    } else {
        GitHubWorkspaceManifest {
            schema_version: 1,
            repo_full_name: repo_full_name.to_string(),
            default_branch: default_branch.to_string(),
            projects: vec![],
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
                        updated_at: Local::now().to_rfc3339(),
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
    auth_method: &str,
    explicit_token: Option<&str>,
    auto_push_on_save: bool,
    include_pdfs_in_commits: bool,
) -> Result<ConnectRepoResponse, String> {
    let (owner, repo_name, normalized_url) = parse_remote_url(remote_url)
        .ok_or_else(|| "Enter a valid GitHub repository URL (https://github.com/owner/repo or owner/repo).".to_string())?;
    let branch_clean = if branch.trim().is_empty() {
        "main"
    } else {
        branch.trim()
    };

    let full_name = format!("{owner}/{repo_name}");
    if let Some(tok) = explicit_token.filter(|s| !s.trim().is_empty()) {
        let _ = save_token(&full_name, tok);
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
        auth_method: auth_method.to_string(),
        local_folder_name: local_folder.clone(),
        auto_push_on_save,
        include_pdfs_in_commits,
    };

    let root = repositories_root_dir()?;
    let repo_dir = root.join(&local_folder);
    let tok = effective_token(&conn, explicit_token);

    let sync_status = if repo_dir.join(".git").is_dir() {
        let _ = run_git(
            &["remote", "set-url", "origin", &normalized_url],
            &repo_dir,
            tok.as_deref(),
        );
        sync_repo_internal(&repo_dir, branch_clean, tok.as_deref())
    } else {
        if repo_dir.exists() {
            let _ = fs::remove_dir_all(&repo_dir);
        }
        let res = run_git(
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
            let fallback = run_git(
                &["clone", "--", &normalized_url, &repo_dir.display().to_string()],
                &root,
                tok.as_deref(),
            )?;
            if fallback.code != 0 {
                return Err(format!("Failed to clone repository: {}", fallback.stderr.trim()));
            }
            let _ = run_git(&["checkout", "-B", branch_clean], &repo_dir, tok.as_deref());
        }
        GitSyncStatus {
            state: "idle".to_string(),
            ahead: 0,
            behind: 0,
            conflicted_files: vec![],
            message: Some("Connected repository.".to_string()),
        }
    };

    let gitignore_path = repo_dir.join(".gitignore");
    if !gitignore_path.is_file() {
        let _ = fs::write(&gitignore_path, latex_gitignore(include_pdfs_in_commits));
    }

    let manifest = discover_projects(&repo_dir, &full_name, branch_clean)?;
    Ok(ConnectRepoResponse {
        connection: conn,
        repo_path: repo_dir.display().to_string(),
        manifest,
        sync_status,
    })
}

pub fn create_project(
    conn: &GitRepoConnection,
    display_name: &str,
    main_content: &str,
    bib_content: &str,
) -> Result<(AcademicProjectDescriptor, GitHubWorkspaceManifest, GitSyncStatus), String> {
    let repo_dir = repositories_root_dir()?.join(&conn.local_folder_name);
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
        updated_at: now,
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

    let full_name = format!("{}/{}", conn.owner, conn.repo_name);
    let mut manifest = discover_projects(&repo_dir, &full_name, &conn.branch)?;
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
    let _ = run_git(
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
    let _ = run_git(&["commit", "-m", &msg], &repo_dir, None);

    let status = if conn.auto_push_on_save {
        push_with_rebase(&repo_dir, &conn.branch, tok.as_deref())
    } else {
        let (ahead, behind) = ahead_behind(&repo_dir, &conn.branch);
        GitSyncStatus {
            state: "idle".to_string(),
            ahead,
            behind,
            conflicted_files: vec![],
            message: Some("Created project locally.".to_string()),
        }
    };

    Ok((project, manifest, status))
}

pub fn open_project_files(
    conn: &GitRepoConnection,
    project: &AcademicProjectDescriptor,
) -> Result<ProjectFilesPayload, String> {
    let repo_dir = repositories_root_dir()?.join(&conn.local_folder_name);
    let project_dir = repo_dir.join("projects").join(&project.slug);
    let main_path = project_dir.join(&project.main_tex_file);
    let bib_path = project_dir.join(&project.bib_file);
    let main_tex = fs::read_to_string(&main_path).unwrap_or_default();
    let bib_content = fs::read_to_string(&bib_path).unwrap_or_default();
    Ok(ProjectFilesPayload {
        main_tex,
        bib_content,
        project_dir: project_dir.display().to_string(),
        main_tex_path: main_path.display().to_string(),
    })
}

pub fn save_and_commit_project(
    conn: &GitRepoConnection,
    project: &AcademicProjectDescriptor,
    main_tex: &str,
    bib_content: &str,
    compiled_pdf_bytes: Option<&[u8]>,
    compiled_pdf_base64: Option<&str>,
    custom_message: Option<&str>,
    push_immediately: bool,
) -> Result<CommitSyncResponse, String> {
    let repo_dir = repositories_root_dir()?.join(&conn.local_folder_name);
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
        let pdf_path = main_path.with_extension("pdf");
        if let Some(bytes) = compiled_pdf_bytes {
            let _ = fs::write(&pdf_path, bytes);
        } else if let Some(b64) = compiled_pdf_base64 {
            if let Ok(bytes) = BASE64.decode(b64.trim()) {
                let _ = fs::write(&pdf_path, bytes);
            }
        }
    }

    let tok = effective_token(conn, None);
    let status_check = run_git(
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

    let full_name = format!("{}/{}", conn.owner, conn.repo_name);
    if status_check.stdout.trim().is_empty() {
        let (ahead, behind) = ahead_behind(&repo_dir, &conn.branch);
        let manifest = discover_projects(&repo_dir, &full_name, &conn.branch)?;
        return Ok(CommitSyncResponse {
            committed: false,
            sync_status: GitSyncStatus {
                state: "idle".to_string(),
                ahead,
                behind,
                conflicted_files: vec![],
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

    let mut manifest = discover_projects(&repo_dir, &full_name, &conn.branch)?;
    if let Some(item) = manifest.projects.iter_mut().find(|p| p.slug == project.slug) {
        *item = updated;
    }
    let _ = fs::write(
        repo_dir.join(".latexap-workspace.json"),
        serde_json::to_string_pretty(&manifest).unwrap_or_default(),
    );

    let _ = run_git(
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
        .map(|s| s.trim())
        .filter(|s| !s.is_empty())
        .unwrap_or(&default_msg);
    let commit_out = run_git(&["commit", "-m", msg], &repo_dir, None)?;
    if commit_out.code != 0 && !commit_out.stdout.contains("nothing to commit") {
        return Err(format!("Git commit failed: {}", commit_out.stderr.trim()));
    }

    let sync_status = if push_immediately {
        push_with_rebase(&repo_dir, &conn.branch, tok.as_deref())
    } else {
        let (ahead, behind) = ahead_behind(&repo_dir, &conn.branch);
        GitSyncStatus {
            state: "idle".to_string(),
            ahead,
            behind,
            conflicted_files: vec![],
            message: Some(format!("Committed locally: {msg}")),
        }
    };

    // Reload from disk if push_with_rebase merged remote edits into the open project
    let mut reloaded_main = None;
    let mut reloaded_bib = None;
    let mut rebased_remote_updates = false;
    if sync_status.state != "conflict" {
        let disk_main = fs::read_to_string(&main_path).unwrap_or_else(|_| main_tex.to_string());
        let disk_bib = fs::read_to_string(&bib_path).unwrap_or_else(|_| bib_content.to_string());
        if disk_main != main_tex || disk_bib != bib_content {
            reloaded_main = Some(disk_main);
            reloaded_bib = Some(disk_bib);
            rebased_remote_updates = true;
        }
    }

    let refreshed_manifest = discover_projects(&repo_dir, &full_name, &conn.branch)?;
    Ok(CommitSyncResponse {
        committed: true,
        sync_status,
        manifest: refreshed_manifest,
        reloaded_main_tex: reloaded_main,
        reloaded_bib_content: reloaded_bib,
        rebased_remote_updates,
    })
}

fn push_with_rebase(repo_dir: &Path, branch: &str, token: Option<&str>) -> GitSyncStatus {
    let Ok(push_res) = run_git(&["push", "-u", "origin", "--", branch], repo_dir, token) else {
        return GitSyncStatus {
            state: "failed".to_string(),
            ahead: 1,
            behind: 0,
            conflicted_files: vec![],
            message: Some("Failed to run git push.".to_string()),
        };
    };
    if push_res.code == 0 {
        return GitSyncStatus {
            state: "idle".to_string(),
            ahead: 0,
            behind: 0,
            conflicted_files: vec![],
            message: Some("Synced with GitHub.".to_string()),
        };
    }

    let err = push_res.stderr.to_lowercase();
    if err.contains("could not resolve host") || err.contains("unable to access") {
        let (ahead, behind) = ahead_behind(repo_dir, branch);
        return GitSyncStatus {
            state: "offlinePendingPush".to_string(),
            ahead: ahead.max(1),
            behind,
            conflicted_files: vec![],
            message: Some("Offline — commit saved locally.".to_string()),
        };
    }

    if err.contains("fetch first") || err.contains("non-fast-forward") || err.contains("rejected") {
        if let Ok(pull_res) = run_git(
            &["pull", "--rebase", "--autostash", "origin", branch],
            repo_dir,
            token,
        ) {
            if pull_res.code != 0 {
                let conflicts = conflicted_files(repo_dir);
                let _ = run_git(&["rebase", "--abort"], repo_dir, None);
                if !conflicts.is_empty() {
                    return GitSyncStatus {
                        state: "conflict".to_string(),
                        ahead: 1,
                        behind: 1,
                        conflicted_files: conflicts,
                        message: Some("Merge conflict with remote edits.".to_string()),
                    };
                }
                return GitSyncStatus {
                    state: "failed".to_string(),
                    ahead: 1,
                    behind: 1,
                    conflicted_files: vec![],
                    message: Some(pull_res.stderr.trim().to_string()),
                };
            }
            if let Ok(retry) = run_git(&["push", "-u", "origin", "--", branch], repo_dir, token) {
                if retry.code == 0 {
                    return GitSyncStatus {
                        state: "idle".to_string(),
                        ahead: 0,
                        behind: 0,
                        conflicted_files: vec![],
                        message: Some("Rebased & synced with GitHub.".to_string()),
                    };
                }
            }
        }
    }

    GitSyncStatus {
        state: "failed".to_string(),
        ahead: 1,
        behind: 0,
        conflicted_files: vec![],
        message: Some(push_res.stderr.trim().to_string()),
    }
}

fn sync_repo_internal(repo_dir: &Path, branch: &str, token: Option<&str>) -> GitSyncStatus {
    let Ok(fetch_res) = run_git(&["fetch", "origin", "--", branch], repo_dir, token) else {
        return GitSyncStatus {
            state: "failed".to_string(),
            ahead: 0,
            behind: 0,
            conflicted_files: vec![],
            message: Some("Failed to run git fetch.".to_string()),
        };
    };
    if fetch_res.code != 0 {
        let lower = fetch_res.stderr.to_lowercase();
        if lower.contains("could not resolve host") || lower.contains("unable to access") {
            let (ahead, behind) = ahead_behind(repo_dir, branch);
            return GitSyncStatus {
                state: "offlinePendingPush".to_string(),
                ahead,
                behind,
                conflicted_files: vec![],
                message: Some("Offline.".to_string()),
            };
        }
    }

    let (_, behind) = ahead_behind(repo_dir, branch);
    if behind > 0 {
        if let Ok(pull_res) = run_git(
            &["pull", "--rebase", "--autostash", "origin", branch],
            repo_dir,
            token,
        ) {
            if pull_res.code != 0 {
                let conflicts = conflicted_files(repo_dir);
                let _ = run_git(&["rebase", "--abort"], repo_dir, None);
                if !conflicts.is_empty() {
                    return GitSyncStatus {
                        state: "conflict".to_string(),
                        ahead: 1,
                        behind,
                        conflicted_files: conflicts,
                        message: Some("Conflicting edits detected on GitHub.".to_string()),
                    };
                }
                return GitSyncStatus {
                    state: "failed".to_string(),
                    ahead: 0,
                    behind,
                    conflicted_files: vec![],
                    message: Some(pull_res.stderr.trim().to_string()),
                };
            }
        }
    }

    let (ahead_after, _) = ahead_behind(repo_dir, branch);
    if ahead_after > 0 {
        return push_with_rebase(repo_dir, branch, token);
    }

    GitSyncStatus {
        state: "idle".to_string(),
        ahead: 0,
        behind: 0,
        conflicted_files: vec![],
        message: Some("Synced with GitHub.".to_string()),
    }
}

pub fn sync_repo(
    conn: &GitRepoConnection,
    active_project: Option<&AcademicProjectDescriptor>,
    unsaved_main_tex: Option<&str>,
    unsaved_bib: Option<&str>,
) -> Result<(GitSyncStatus, GitHubWorkspaceManifest, Option<ProjectFilesPayload>), String> {
    let repo_dir = repositories_root_dir()?.join(&conn.local_folder_name);

    // Flush unsaved edits to disk first so `git pull --rebase --autostash` preserves them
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
    let full_name = format!("{}/{}", conn.owner, conn.repo_name);
    let manifest = discover_projects(&repo_dir, &full_name, &conn.branch)?;
    let files = if let Some(proj) = active_project {
        open_project_files(conn, proj).ok()
    } else {
        None
    };
    Ok((status, manifest, files))
}

pub fn fetch_remote_status(
    conn: &GitRepoConnection,
    allow_fast_forward: bool,
) -> Result<(GitSyncStatus, bool), String> {
    let repo_dir = repositories_root_dir()?.join(&conn.local_folder_name);
    let tok = effective_token(conn, None);
    let fetch_res = run_git(&["fetch", "origin", "--", &conn.branch], &repo_dir, tok.as_deref())?;
    if fetch_res.code != 0 {
        let (ahead, behind) = ahead_behind(&repo_dir, &conn.branch);
        return Ok((
            GitSyncStatus {
                state: if ahead > 0 {
                    "offlinePendingPush".to_string()
                } else {
                    "idle".to_string()
                },
                ahead,
                behind,
                conflicted_files: vec![],
                message: None,
            },
            false,
        ));
    }

    let (ahead, behind) = ahead_behind(&repo_dir, &conn.branch);
    if allow_fast_forward && ahead == 0 && behind > 0 {
        let dirty = run_git(&["status", "--porcelain=v1", "-uall"], &repo_dir, None)
            .map(|o| !o.stdout.trim().is_empty())
            .unwrap_or(true);
        if !dirty {
            if let Ok(ff) = run_git(
                &["pull", "--ff-only", "origin", &conn.branch],
                &repo_dir,
                tok.as_deref(),
            ) {
                if ff.code == 0 {
                    return Ok((
                        GitSyncStatus {
                            state: "idle".to_string(),
                            ahead: 0,
                            behind: 0,
                            conflicted_files: vec![],
                            message: Some(format!("Synced {behind} new commit(s) from GitHub.")),
                        },
                        true,
                    ));
                }
            }
        }
    }

    Ok((
        GitSyncStatus {
            state: "idle".to_string(),
            ahead,
            behind,
            conflicted_files: vec![],
            message: None,
        },
        false,
    ))
}

pub fn list_project_history(
    conn: &GitRepoConnection,
    project: &AcademicProjectDescriptor,
) -> Result<Vec<GitCommitRecord>, String> {
    let repo_dir = repositories_root_dir()?.join(&conn.local_folder_name);
    let out = run_git(
        &[
            "log",
            "-n",
            "40",
            "--date=short",
            "--pretty=format:%H|%h|%an|%ad|%s",
            "--",
            &project.relative_path,
        ],
        &repo_dir,
        None,
    )?;
    if out.code != 0 {
        return Ok(vec![]);
    }
    let mut records = Vec::new();
    for line in out.stdout.lines() {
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

pub fn restore_project_commit(
    conn: &GitRepoConnection,
    project: &AcademicProjectDescriptor,
    commit_sha: &str,
) -> Result<(GitSyncStatus, ProjectFilesPayload), String> {
    if !commit_sha.chars().all(|c| c.is_ascii_hexdigit()) || commit_sha.len() < 7 {
        return Err("Invalid commit SHA.".to_string());
    }
    let repo_dir = repositories_root_dir()?.join(&conn.local_folder_name);
    let _ = run_git(
        &["checkout", commit_sha, "--", &project.relative_path],
        &repo_dir,
        None,
    )?;
    let _ = run_git(&["add", "-A", "--", &project.relative_path], &repo_dir, None)?;
    let msg = format!(
        "Restore {} to {}",
        project.display_name,
        &commit_sha[..7.min(commit_sha.len())]
    );
    let _ = run_git(&["commit", "-m", &msg], &repo_dir, None)?;
    let tok = effective_token(conn, None);
    let status = if conn.auto_push_on_save {
        push_with_rebase(&repo_dir, &conn.branch, tok.as_deref())
    } else {
        let (ahead, behind) = ahead_behind(&repo_dir, &conn.branch);
        GitSyncStatus {
            state: "idle".to_string(),
            ahead,
            behind,
            conflicted_files: vec![],
            message: Some(msg),
        }
    };
    let files = open_project_files(conn, project)?;
    Ok((status, files))
}

pub fn import_figure_file(
    source_path: &Path,
    dest_dir: &Path,
) -> Result<String, String> {
    if !source_path.is_file() {
        return Err("Selected image file does not exist.".to_string());
    }
    let figures_dir = dest_dir.join("figures");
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

pub fn save_clipboard_figure_bytes(
    base64_data: &str,
    file_name: &str,
    dest_dir: &Path,
) -> Result<String, String> {
    let bytes = BASE64
        .decode(base64_data.trim())
        .map_err(|e| format!("Invalid clipboard image data: {e}"))?;
    if bytes.is_empty() || bytes.len() > 50 * 1024 * 1024 {
        return Err("Clipboard image is empty or exceeds the 50 MB safety limit.".to_string());
    }
    let figures_dir = dest_dir.join("figures");
    fs::create_dir_all(&figures_dir)
        .map_err(|e| format!("Failed to create figures directory: {e}"))?;
    let trimmed = file_name.trim();
    let with_ext = if trimmed.is_empty() {
        "pasted-figure.png".to_string()
    } else if trimmed.contains('.') {
        trimmed.to_string()
    } else {
        format!("{trimmed}.png")
    };
    let safe_name: String = with_ext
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
    fs::write(&dest, bytes).map_err(|e| format!("Failed to save clipboard figure: {e}"))?;
    Ok(format!("figures/{safe_name}"))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parses_github_urls_and_slugifies_names() {
        assert_eq!(
            parse_remote_url("jameslloyd/latex-papers"),
            Some((
                "jameslloyd".to_string(),
                "latex-papers".to_string(),
                "https://github.com/jameslloyd/latex-papers.git".to_string()
            ))
        );
        assert_eq!(
            parse_remote_url("git@github.com:octocat/thesis.git"),
            Some((
                "octocat".to_string(),
                "thesis".to_string(),
                "git@github.com:octocat/thesis.git".to_string()
            ))
        );
        assert_eq!(slugify_project_name("CS 229: Final Paper!"), "cs-229-final-paper");
    }
}
