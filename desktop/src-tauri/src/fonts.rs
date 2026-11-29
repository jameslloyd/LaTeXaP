use serde::{Deserialize, Serialize};
use std::fs;
use std::path::{Path, PathBuf};

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct ManagedFont {
    pub id: String,
    pub display_name: String,
    pub file_name: String,
    pub path: String,
    pub size_bytes: u64,
}

pub fn fonts_root_dir() -> Result<PathBuf, String> {
    let base = dirs::data_local_dir()
        .or_else(dirs::home_dir)
        .ok_or_else(|| "Unable to determine local app data directory.".to_string())?;
    let dir = base.join("LaTeXaP").join("Fonts");
    fs::create_dir_all(&dir).map_err(|e| format!("Failed to create Fonts directory: {e}"))?;
    Ok(dir)
}

pub fn list_managed_fonts() -> Result<Vec<ManagedFont>, String> {
    let dir = fonts_root_dir()?;
    let mut fonts = Vec::new();
    let entries = fs::read_dir(&dir).map_err(|e| format!("Failed to read Fonts directory: {e}"))?;
    for entry in entries.flatten() {
        let path = entry.path();
        if !path.is_file() {
            continue;
        }
        let ext = path
            .extension()
            .and_then(|s| s.to_str())
            .unwrap_or("")
            .to_lowercase();
        if !matches!(ext.as_str(), "ttf" | "otf" | "ttc") {
            continue;
        }
        let file_name = path
            .file_name()
            .and_then(|s| s.to_str())
            .unwrap_or("font")
            .to_string();
        let display_name = path
            .file_stem()
            .and_then(|s| s.to_str())
            .unwrap_or(&file_name)
            .replace(['_', '-'], " ");
        let size_bytes = entry.metadata().map(|m| m.len()).unwrap_or(0);
        fonts.push(ManagedFont {
            id: file_name.clone(),
            display_name,
            file_name,
            path: path.display().to_string(),
            size_bytes,
        });
    }
    fonts.sort_by(|a, b| a.display_name.to_lowercase().cmp(&b.display_name.to_lowercase()));
    Ok(fonts)
}

pub fn import_font_file(source_path: &Path) -> Result<ManagedFont, String> {
    if !source_path.is_file() {
        return Err("Selected font file does not exist.".to_string());
    }
    let ext = source_path
        .extension()
        .and_then(|s| s.to_str())
        .unwrap_or("")
        .to_lowercase();
    if !matches!(ext.as_str(), "ttf" | "otf" | "ttc") {
        return Err("Only .ttf, .otf, and .ttc font files are supported.".to_string());
    }
    let raw_name = source_path
        .file_name()
        .and_then(|s| s.to_str())
        .ok_or_else(|| "Invalid font filename.".to_string())?;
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

    let dir = fonts_root_dir()?;
    let dest = dir.join(&safe_name);
    fs::copy(source_path, &dest).map_err(|e| format!("Failed to copy font: {e}"))?;
    let size_bytes = fs::metadata(&dest).map(|m| m.len()).unwrap_or(0);
    let display_name = dest
        .file_stem()
        .and_then(|s| s.to_str())
        .unwrap_or(&safe_name)
        .replace(['_', '-'], " ");
    Ok(ManagedFont {
        id: safe_name.clone(),
        display_name,
        file_name: safe_name,
        path: dest.display().to_string(),
        size_bytes,
    })
}

pub fn delete_managed_font(file_name: &str) -> Result<(), String> {
    if file_name.contains('/') || file_name.contains('\\') || file_name.contains("..") {
        return Err("Invalid font filename.".to_string());
    }
    let target = fonts_root_dir()?.join(file_name);
    if target.is_file() {
        fs::remove_file(&target).map_err(|e| format!("Failed to delete font: {e}"))?;
    }
    Ok(())
}
