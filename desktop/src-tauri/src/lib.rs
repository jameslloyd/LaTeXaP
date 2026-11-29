pub mod synctex;
pub mod tectonic;

use base64::engine::general_purpose::STANDARD as BASE64;
use base64::Engine;
use std::fs;
use std::path::PathBuf;
use tauri::Manager;

use crate::synctex::{backward_lookup, forward_lookup, SyncTeXBox, SyncTeXIndex};
use crate::tectonic::{compile_latex_source, locate_tectonic_binary, CompileResult, EngineInfo};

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
    source: String,
    document_path: Option<String>,
) -> Result<CompileResult, String> {
    let resource_dir = app.path().resource_dir().ok();
    let doc_dir = document_path
        .as_deref()
        .map(PathBuf::from)
        .and_then(|p| p.parent().map(|parent| parent.to_path_buf()));

    tauri::async_runtime::spawn_blocking(move || {
        compile_latex_source(&source, doc_dir.as_deref(), resource_dir.as_deref())
    })
    .await
    .map_err(|e| format!("Compile task panicked: {e}"))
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
fn synctex_forward(index: SyncTeXIndex, line: usize) -> Option<SyncTeXBox> {
    forward_lookup(&index, line)
}

#[tauri::command]
fn synctex_backward(index: SyncTeXIndex, page: usize, x: f64, y: f64) -> Option<usize> {
    backward_lookup(&index, page, x, y)
}

#[cfg_attr(mobile, tauri::mobile_entry_point)]
pub fn run() {
    tauri::Builder::default()
        .plugin(tauri_plugin_dialog::init())
        .plugin(tauri_plugin_fs::init())
        .invoke_handler(tauri::generate_handler![
            get_engine_info,
            compile_latex,
            read_text_file,
            write_text_file,
            export_pdf_bytes,
            synctex_forward,
            synctex_backward
        ])
        .run(tauri::generate_context!())
        .expect("error while running LaTeXaP Desktop");
}
