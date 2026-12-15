pub mod export_zip;
pub mod fonts;
pub mod git_repo;
pub mod synctex;
pub mod tectonic;
pub mod updater;

use base64::engine::general_purpose::STANDARD as BASE64;
use base64::Engine;
use std::fs;
use std::path::PathBuf;
use std::sync::Arc;
use tauri::Manager;

use crate::export_zip::{export_submission_zip, ExportBundleResult};
use crate::fonts::{delete_managed_font, fonts_root_dir, import_font_file, list_managed_fonts, ManagedFont};
use crate::git_repo::{
    connect_repo, create_project, detect_gh_cli_token, fetch_remote_status, import_figure_file,
    list_project_history, open_project_files, restore_project_commit, save_and_commit_project,
    save_clipboard_figure_bytes, sync_repo, AcademicProjectDescriptor, CommitSyncResponse,
    ConnectRepoResponse, GitCommitRecord, GitHubWorkspaceManifest, GitRepoConnection,
    GitSyncStatus, ProjectFilesPayload,
};
use crate::synctex::{backward_lookup, forward_lookup, SyncTeXBox, SyncTeXIndex};
use crate::tectonic::{locate_tectonic_binary, CompileResult, EngineInfo, TectonicCompiler};
use crate::updater::{check_github_release, ReleaseUpdateInfo};

#[tauri::command]
fn get_engine_info(app: tauri::AppHandle) -> EngineInfo {
    let resource_dir = app.path().resource_dir().ok();
    let found = locate_tectonic_binary(resource_dir.as_deref());
    EngineInfo {
        available: found.is_some(),
        path: found.map(|p| p.display().to_string()),
        platform: std::env::consts::OS.to_string(),
    }
}

#[tauri::command]
async fn compile_latex(
    app: tauri::AppHandle,
    compiler: tauri::State<'_, Arc<TectonicCompiler>>,
    source: String,
    bib_content: Option<String>,
    document_path: Option<String>,
    force_full: Option<bool>,
    draft_mode: Option<bool>,
) -> Result<CompileResult, String> {
    let resource_dir = app.path().resource_dir().ok();
    let doc_dir = document_path
        .as_deref()
        .map(PathBuf::from)
        .and_then(|p| p.parent().map(|parent| parent.to_path_buf()));
    let fonts_dir = fonts_root_dir().ok();
    let compiler_arc = compiler.inner().clone();
    let full = force_full.unwrap_or(false);
    let draft = draft_mode.unwrap_or(false);

    tauri::async_runtime::spawn_blocking(move || {
        compiler_arc.compile(
            &source,
            bib_content.as_deref(),
            doc_dir.as_deref(),
            resource_dir.as_deref(),
            fonts_dir.as_deref(),
            full,
            draft,
        )
    })
    .await
    .map_err(|e| format!("Compile task panicked: {e}"))
}

#[tauri::command]
fn read_compiled_pdf(
    compiler: tauri::State<'_, Arc<TectonicCompiler>>,
) -> Result<tauri::ipc::Response, String> {
    let bytes = compiler
        .latest_pdf_bytes()
        .ok_or_else(|| "No compiled PDF is currently cached.".to_string())?;
    Ok(tauri::ipc::Response::new(bytes.as_ref().clone()))
}

#[tauri::command]
fn export_compiled_pdf(
    path: String,
    compiler: tauri::State<'_, Arc<TectonicCompiler>>,
) -> Result<(), String> {
    let bytes = compiler
        .latest_pdf_bytes()
        .ok_or_else(|| "No compiled PDF is available to export.".to_string())?;
    fs::write(&path, bytes.as_slice()).map_err(|e| format!("Failed to export PDF to {path}: {e}"))
}

#[tauri::command]
fn read_text_file(path: String) -> Result<String, String> {
    fs::read_to_string(&path).map_err(|e| format!("Failed to read {path}: {e}"))
}

#[tauri::command]
fn write_text_file(path: String, content: String) -> Result<(), String> {
    fs::write(&path, content).map_err(|e| format!("Failed to write {path}: {e}"))
}

#[tauri::command]
fn export_pdf_bytes(path: String, pdf_base64: String) -> Result<(), String> {
    let bytes = BASE64
        .decode(pdf_base64.trim())
        .map_err(|e| format!("Invalid PDF payload: {e}"))?;
    fs::write(&path, bytes).map_err(|e| format!("Failed to export PDF to {path}: {e}"))
}

#[tauri::command]
fn synctex_forward(
    compiler: tauri::State<'_, Arc<TectonicCompiler>>,
    line: usize,
    index: Option<SyncTeXIndex>,
) -> Option<SyncTeXBox> {
    if let Some(ref idx) = index {
        return forward_lookup(idx, line);
    }
    let cached = compiler.current_synctex();
    forward_lookup(&cached, line)
}

#[tauri::command]
fn synctex_backward(
    compiler: tauri::State<'_, Arc<TectonicCompiler>>,
    page: usize,
    x: f64,
    y: f64,
    index: Option<SyncTeXIndex>,
) -> Option<usize> {
    if let Some(ref idx) = index {
        return backward_lookup(idx, page, x, y);
    }
    let cached = compiler.current_synctex();
    backward_lookup(&cached, page, x, y)
}

// MARK: - Submission Bundle Export

#[tauri::command]
fn export_submission_bundle(
    source: String,
    bib_content: String,
    main_file_name: String,
    destination_zip: String,
    document_path: Option<String>,
    strip_comments: bool,
    anonymize: bool,
) -> Result<ExportBundleResult, String> {
    let doc_dir = document_path
        .as_deref()
        .map(PathBuf::from)
        .and_then(|p| p.parent().map(|parent| parent.to_path_buf()));
    export_submission_zip(
        &source,
        &bib_content,
        &main_file_name,
        &PathBuf::from(destination_zip),
        doc_dir.as_deref(),
        strip_comments,
        anonymize,
    )
}

// MARK: - Custom Font Library

#[tauri::command]
fn list_fonts() -> Result<Vec<ManagedFont>, String> {
    list_managed_fonts()
}

#[tauri::command]
fn import_font(source_path: String) -> Result<ManagedFont, String> {
    import_font_file(&PathBuf::from(source_path))
}

#[tauri::command]
fn remove_font(file_name: String) -> Result<(), String> {
    delete_managed_font(&file_name)
}

// MARK: - Figures & CrossRef Academic Lookup

#[tauri::command]
fn import_figure(source_path: String, document_path: Option<String>) -> Result<String, String> {
    let dest_dir = document_path
        .as_deref()
        .map(PathBuf::from)
        .and_then(|p| p.parent().map(|parent| parent.to_path_buf()))
        .unwrap_or_else(|| std::env::temp_dir().join("LaTeXaP-TempFigures"));
    import_figure_file(&PathBuf::from(source_path), &dest_dir)
}

#[tauri::command]
fn save_clipboard_figure(
    base64_data: String,
    file_name: String,
    document_path: Option<String>,
) -> Result<String, String> {
    let dest_dir = document_path
        .as_deref()
        .map(PathBuf::from)
        .and_then(|p| p.parent().map(|parent| parent.to_path_buf()))
        .unwrap_or_else(|| std::env::temp_dir().join("LaTeXaP-TempFigures"));
    save_clipboard_figure_bytes(&base64_data, &file_name, &dest_dir)
}

#[tauri::command]
async fn search_crossref(query: String) -> Result<serde_json::Value, String> {
    let trimmed = query.trim();
    if trimmed.is_empty() {
        return Ok(serde_json::json!([]));
    }
    let client = reqwest::Client::builder()
        .user_agent("LaTeXaP-Desktop/0.3.8.1 (mailto:latexap@example.com)")
        .build()
        .map_err(|e| format!("HTTP client error: {e}"))?;

    let url = if trimmed.starts_with("10.") && trimmed.contains('/') {
        format!("https://api.crossref.org/works/{trimmed}")
    } else {
        format!(
            "https://api.crossref.org/works?query={}&rows=8",
            trimmed.replace(' ', "+")
        )
    };

    let resp = client
        .get(&url)
        .send()
        .await
        .map_err(|e| format!("CrossRef lookup failed: {e}"))?;
    if !resp.status().is_success() {
        return Err(format!("CrossRef returned HTTP {}", resp.status()));
    }
    resp.json::<serde_json::Value>()
        .await
        .map_err(|e| format!("Invalid CrossRef response: {e}"))
}

// MARK: - GitHub Multi-Project Storage

#[tauri::command]
fn git_detect_gh_cli() -> bool {
    detect_gh_cli_token().is_some()
}

#[tauri::command]
async fn git_connect_repo(
    remote_url: String,
    branch: String,
    auth_method: String,
    token: Option<String>,
    auto_push_on_save: bool,
    include_pdfs_in_commits: bool,
) -> Result<ConnectRepoResponse, String> {
    tauri::async_runtime::spawn_blocking(move || {
        connect_repo(
            &remote_url,
            &branch,
            &auth_method,
            token.as_deref(),
            auto_push_on_save,
            include_pdfs_in_commits,
        )
    })
    .await
    .map_err(|e| format!("Git connect task panicked: {e}"))?
}

#[tauri::command]
async fn git_create_project(
    connection: GitRepoConnection,
    display_name: String,
    main_content: String,
    bib_content: String,
) -> Result<(AcademicProjectDescriptor, GitHubWorkspaceManifest, GitSyncStatus), String> {
    tauri::async_runtime::spawn_blocking(move || {
        create_project(&connection, &display_name, &main_content, &bib_content)
    })
    .await
    .map_err(|e| format!("Git create project panicked: {e}"))?
}

#[tauri::command]
fn git_open_project(
    connection: GitRepoConnection,
    project: AcademicProjectDescriptor,
) -> Result<ProjectFilesPayload, String> {
    open_project_files(&connection, &project)
}

#[tauri::command]
async fn git_save_and_commit(
    compiler: tauri::State<'_, Arc<TectonicCompiler>>,
    connection: GitRepoConnection,
    project: AcademicProjectDescriptor,
    main_tex: String,
    bib_content: String,
    compiled_pdf_base64: Option<String>,
    custom_message: Option<String>,
    push_immediately: bool,
) -> Result<CommitSyncResponse, String> {
    let cached_pdf = compiler.latest_pdf_bytes();
    tauri::async_runtime::spawn_blocking(move || {
        save_and_commit_project(
            &connection,
            &project,
            &main_tex,
            &bib_content,
            cached_pdf.as_deref().map(Vec::as_slice),
            compiled_pdf_base64.as_deref(),
            custom_message.as_deref(),
            push_immediately,
        )
    })
    .await
    .map_err(|e| format!("Git commit panicked: {e}"))?
}

#[tauri::command]
async fn git_sync_repo(
    connection: GitRepoConnection,
    active_project: Option<AcademicProjectDescriptor>,
    unsaved_main_tex: Option<String>,
    unsaved_bib: Option<String>,
) -> Result<(GitSyncStatus, GitHubWorkspaceManifest, Option<ProjectFilesPayload>), String> {
    tauri::async_runtime::spawn_blocking(move || {
        sync_repo(
            &connection,
            active_project.as_ref(),
            unsaved_main_tex.as_deref(),
            unsaved_bib.as_deref(),
        )
    })
    .await
    .map_err(|e| format!("Git sync panicked: {e}"))?
}

#[tauri::command]
async fn git_fetch_remote_status(
    connection: GitRepoConnection,
    allow_fast_forward: bool,
) -> Result<(GitSyncStatus, bool), String> {
    tauri::async_runtime::spawn_blocking(move || {
        fetch_remote_status(&connection, allow_fast_forward)
    })
    .await
    .map_err(|e| format!("Git fetch panicked: {e}"))?
}

#[tauri::command]
async fn git_project_history(
    connection: GitRepoConnection,
    project: AcademicProjectDescriptor,
) -> Result<Vec<GitCommitRecord>, String> {
    tauri::async_runtime::spawn_blocking(move || list_project_history(&connection, &project))
        .await
        .map_err(|e| format!("Git history panicked: {e}"))?
}

#[tauri::command]
async fn git_restore_commit(
    connection: GitRepoConnection,
    project: AcademicProjectDescriptor,
    commit_sha: String,
) -> Result<(GitSyncStatus, ProjectFilesPayload), String> {
    tauri::async_runtime::spawn_blocking(move || {
        restore_project_commit(&connection, &project, &commit_sha)
    })
    .await
    .map_err(|e| format!("Git restore panicked: {e}"))?
}

// MARK: - Release Updater

#[tauri::command]
async fn check_for_update() -> Result<ReleaseUpdateInfo, String> {
    check_github_release(env!("CARGO_PKG_VERSION")).await
}

#[cfg_attr(mobile, tauri::mobile_entry_point)]
pub fn run() {
    tauri::Builder::default()
        .manage(Arc::new(TectonicCompiler::new()))
        .plugin(tauri_plugin_dialog::init())
        .plugin(tauri_plugin_fs::init())
        .invoke_handler(tauri::generate_handler![
            get_engine_info,
            compile_latex,
            read_compiled_pdf,
            export_compiled_pdf,
            read_text_file,
            write_text_file,
            export_pdf_bytes,
            synctex_forward,
            synctex_backward,
            export_submission_bundle,
            list_fonts,
            import_font,
            remove_font,
            import_figure,
            save_clipboard_figure,
            search_crossref,
            git_detect_gh_cli,
            git_connect_repo,
            git_create_project,
            git_open_project,
            git_save_and_commit,
            git_sync_repo,
            git_fetch_remote_status,
            git_project_history,
            git_restore_commit,
            check_for_update
        ])
        .run(tauri::generate_context!())
        .expect("error while running LaTeXaP Desktop");
}
