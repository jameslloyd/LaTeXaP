//! Custom Font Library (`~/Library/Application Support/LaTeXaP/Fonts/`),
//! `fonts.json` manifest management, system font discovery, and idempotent XeTeX `fontspec` preamble injection.

use chrono::Utc;
use latexap_core::linter::strip_comment_fast;
use serde::{Deserialize, Serialize};
use std::fs;
use std::path::{Path, PathBuf};
use uuid::Uuid;

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub struct CustomFontRecord {
    pub id: String,
    pub display_name: String,
    pub family_name: String,
    pub post_script_name: String,
    pub style_name: String,
    pub file_name: String,
    pub format: String, // "ttf" | "otf" | "ttc"
    pub file_size_bytes: u64,
    pub is_monospace: bool,
    pub added_at: String,
}

impl CustomFontRecord {
    pub fn full_path(&self, root: &Path) -> PathBuf {
        root.join(&self.file_name)
    }
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct FontLibraryManifest {
    pub schema_version: u32,
    pub fonts: Vec<CustomFontRecord>,
}

impl Default for FontLibraryManifest {
    fn default() -> Self {
        Self {
            schema_version: 1,
            fonts: Vec::new(),
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum LaTeXFontRole {
    Main,
    Sans,
    Mono,
    CustomFamily,
}

impl LaTeXFontRole {
    pub const ALL: [LaTeXFontRole; 4] = [Self::Main, Self::Sans, Self::Mono, Self::CustomFamily];

    pub const fn display_name(self) -> &'static str {
        match self {
            Self::Main => "Main Serif (\\setmainfont)",
            Self::Sans => "Sans-Serif (\\setsansfont)",
            Self::Mono => "Monospace (\\setmonofont)",
            Self::CustomFamily => "Custom Macro (\\newfontfamily)",
        }
    }
}

pub fn fonts_root_dir() -> Result<PathBuf, String> {
    let base = dirs::data_dir()
        .or_else(dirs::home_dir)
        .ok_or_else(|| "Unable to resolve macOS Application Support directory.".to_string())?;
    let dir = base.join("LaTeXaP").join("Fonts");
    fs::create_dir_all(&dir).map_err(|e| format!("Failed to create Fonts directory: {e}"))?;
    Ok(dir)
}

pub fn load_managed_fonts() -> Result<Vec<CustomFontRecord>, String> {
    let root = fonts_root_dir()?;
    let manifest_path = root.join("fonts.json");
    let mut manifest = if manifest_path.is_file() {
        fs::read_to_string(&manifest_path)
            .ok()
            .and_then(|s| serde_json::from_str::<FontLibraryManifest>(&s).ok())
            .unwrap_or_default()
    } else {
        FontLibraryManifest::default()
    };

    // Retain only records whose font file still exists on disk
    manifest.fonts.retain(|f| root.join(&f.file_name).is_file());

    // Auto-discover any `.ttf` / `.otf` / `.ttc` dropped directly into `~/Library/Application Support/LaTeXaP/Fonts/`
    if let Ok(entries) = fs::read_dir(&root) {
        for entry in entries.flatten() {
            let p = entry.path();
            if !p.is_file() {
                continue;
            }
            let ext = p
                .extension()
                .and_then(|s| s.to_str())
                .unwrap_or("")
                .to_ascii_lowercase();
            if !matches!(ext.as_str(), "ttf" | "otf" | "ttc") {
                continue;
            }
            let fname = p
                .file_name()
                .and_then(|s| s.to_str())
                .unwrap_or("")
                .to_string();
            if fname.is_empty() || manifest.fonts.iter().any(|f| f.file_name == fname) {
                continue;
            }
            let stem = p
                .file_stem()
                .and_then(|s| s.to_str())
                .unwrap_or(&fname)
                .to_string();
            let display = stem.replace(['_', '-'], " ");
            let lower = display.to_ascii_lowercase();
            let is_mono = lower.contains("mono") || lower.contains("code") || lower.contains("courier");
            let size = entry.metadata().map(|m| m.len()).unwrap_or(0);
            manifest.fonts.push(CustomFontRecord {
                id: Uuid::new_v4().to_string(),
                display_name: display.clone(),
                family_name: display,
                post_script_name: stem,
                style_name: "Regular".to_string(),
                file_name: fname,
                format: ext,
                file_size_bytes: size,
                is_monospace: is_mono,
                added_at: Utc::now().to_rfc3339(),
            });
        }
    }

    manifest
        .fonts
        .sort_by(|a, b| a.display_name.to_lowercase().cmp(&b.display_name.to_lowercase()));
    let _ = save_font_manifest(&root, &manifest);
    Ok(manifest.fonts)
}

fn save_font_manifest(root: &Path, manifest: &FontLibraryManifest) -> Result<(), String> {
    let json = serde_json::to_string_pretty(manifest)
        .map_err(|e| format!("Failed to serialize fonts.json: {e}"))?;
    fs::write(root.join("fonts.json"), json)
        .map_err(|e| format!("Failed to write fonts.json: {e}"))
}

pub fn import_font_file(source_path: &Path) -> Result<CustomFontRecord, String> {
    let meta = fs::symlink_metadata(source_path)
        .map_err(|_| "Selected font file does not exist.".to_string())?;
    if meta.file_type().is_symlink() || !meta.is_file() {
        return Err("Refusing to import symbolic link or directory.".to_string());
    }
    if meta.len() == 0 || meta.len() > 64 * 1024 * 1024 {
        return Err("Font file must be between 1 B and 64 MB.".to_string());
    }

    let ext = source_path
        .extension()
        .and_then(|s| s.to_str())
        .unwrap_or("")
        .to_ascii_lowercase();
    if !matches!(ext.as_str(), "ttf" | "otf" | "ttc") {
        return Err("Only .ttf, .otf, and .ttc font files are supported.".to_string());
    }

    let stem_raw = source_path
        .file_stem()
        .and_then(|s| s.to_str())
        .ok_or_else(|| "Invalid font filename.".to_string())?;
    let mut safe_stem = String::new();
    let mut prev_dash = false;
    for ch in stem_raw.chars() {
        if ch.is_ascii_alphanumeric() {
            safe_stem.push(ch);
            prev_dash = false;
        } else if !prev_dash && !safe_stem.is_empty() {
            safe_stem.push('-');
            prev_dash = true;
        }
    }
    let safe_stem = safe_stem.trim_matches('-');
    let clean_stem = if safe_stem.is_empty() { "CustomFont" } else { safe_stem };

    let root = fonts_root_dir()?;
    let mut fonts = load_managed_fonts()?;

    let mut file_name = format!("{clean_stem}.{ext}");
    if root.join(&file_name).exists() {
        let short_id = &Uuid::new_v4().to_string()[..8];
        file_name = format!("{clean_stem}-{short_id}.{ext}");
    }

    let dest = root.join(&file_name);
    fs::copy(source_path, &dest).map_err(|e| format!("Failed to copy font into library: {e}"))?;

    let display_name = clean_stem.replace('-', " ");
    let is_mono = display_name.to_ascii_lowercase().contains("mono")
        || display_name.to_ascii_lowercase().contains("code");

    let record = CustomFontRecord {
        id: Uuid::new_v4().to_string(),
        display_name: display_name.clone(),
        family_name: display_name,
        post_script_name: clean_stem.to_string(),
        style_name: "Regular".to_string(),
        file_name,
        format: ext,
        file_size_bytes: meta.len(),
        is_monospace: is_mono,
        added_at: Utc::now().to_rfc3339(),
    };

    fonts.push(record.clone());
    save_font_manifest(
        &root,
        &FontLibraryManifest {
            schema_version: 1,
            fonts,
        },
    )?;

    Ok(record)
}

pub fn rename_managed_font(font_id: &str, new_display_name: &str) -> Result<Vec<CustomFontRecord>, String> {
    let trimmed = new_display_name.trim();
    if trimmed.is_empty() {
        return Err("Display name cannot be empty.".to_string());
    }
    let root = fonts_root_dir()?;
    let mut fonts = load_managed_fonts()?;
    if let Some(f) = fonts.iter_mut().find(|f| f.id == font_id) {
        f.display_name = trimmed.to_string();
    }
    save_font_manifest(
        &root,
        &FontLibraryManifest {
            schema_version: 1,
            fonts: fonts.clone(),
        },
    )?;
    Ok(fonts)
}

pub fn delete_managed_font(font_id: &str) -> Result<Vec<CustomFontRecord>, String> {
    let root = fonts_root_dir()?;
    let mut fonts = load_managed_fonts()?;
    if let Some(pos) = fonts.iter().position(|f| f.id == font_id) {
        let removed = fonts.remove(pos);
        if !removed.file_name.contains('/') && !removed.file_name.contains("..") {
            let p = root.join(&removed.file_name);
            if p.is_file() {
                let _ = fs::remove_file(p);
            }
        }
        save_font_manifest(
            &root,
            &FontLibraryManifest {
                schema_version: 1,
                fonts: fonts.clone(),
            },
        )?;
    }
    Ok(fonts)
}

pub fn is_font_referenced_in_source(source: &str, file_name: &str) -> bool {
    source.contains(file_name)
}

/// Idempotently injects `\usepackage{fontspec}` and sets/replaces `\setmainfont`, `\setsansfont`,
/// `\setmonofont`, or `\newfontfamily\<cmd>` inside the document preamble.
pub fn apply_fontspec_declaration(
    source: &str,
    role: LaTeXFontRole,
    font_target: &str,
    custom_macro_name: &str,
) -> String {
    let clean_macro: String = custom_macro_name
        .chars()
        .filter(|c| c.is_ascii_alphabetic())
        .collect();
    let macro_cmd = if clean_macro.is_empty() {
        "customfont".to_string()
    } else {
        clean_macro
    };

    let (cmd_prefix, decl_line) = match role {
        LaTeXFontRole::Main => ("\\setmainfont", format!("\\setmainfont{{{font_target}}}")),
        LaTeXFontRole::Sans => ("\\setsansfont", format!("\\setsansfont{{{font_target}}}")),
        LaTeXFontRole::Mono => ("\\setmonofont", format!("\\setmonofont{{{font_target}}}")),
        LaTeXFontRole::CustomFamily => (
            "\\newfontfamily",
            format!("\\newfontfamily\\{macro_cmd}{{{font_target}}}"),
        ),
    };

    let mut lines: Vec<String> = source.split('\n').map(str::to_string).collect();
    let preamble_end = lines
        .iter()
        .position(|l| strip_comment_fast(l).contains("\\begin{document}"))
        .unwrap_or(lines.len());

    // 1. Ensure `\usepackage{fontspec}` exists in preamble
    let mut fontspec_line_idx = lines[..preamble_end].iter().position(|l| {
        let active = strip_comment_fast(l);
        active.contains("\\usepackage") && active.contains("fontspec")
    });

    let mut actual_preamble_end = preamble_end;
    if fontspec_line_idx.is_none() {
        let insert_at = lines[..actual_preamble_end]
            .iter()
            .position(|l| strip_comment_fast(l).contains("\\documentclass"))
            .map(|i| i + 1)
            .unwrap_or(0);
        lines.insert(insert_at, "\\usepackage{fontspec}".to_string());
        fontspec_line_idx = Some(insert_at);
        actual_preamble_end += 1;
    }

    // 2. Replace existing matching declaration in-place if present
    let existing_idx = lines[..actual_preamble_end].iter().position(|l| {
        let active = strip_comment_fast(l).trim_start();
        if role == LaTeXFontRole::CustomFamily {
            active.starts_with(&format!("\\newfontfamily\\{macro_cmd}"))
        } else {
            active.starts_with(&format!("{cmd_prefix}{{"))
                || active.starts_with(&format!("{cmd_prefix}["))
        }
    });

    if let Some(idx) = existing_idx {
        lines[idx] = decl_line;
    } else {
        let last_font_decl = lines[..actual_preamble_end].iter().rposition(|l| {
            let active = strip_comment_fast(l).trim_start();
            active.starts_with("\\setmainfont")
                || active.starts_with("\\setsansfont")
                || active.starts_with("\\setmonofont")
                || active.starts_with("\\newfontfamily")
        });
        let insert_at = last_font_decl
            .or(fontspec_line_idx)
            .map(|i| i + 1)
            .unwrap_or(actual_preamble_end);
        lines.insert(insert_at, decl_line);
    }

    lines.join("\n")
}

#[derive(Debug, Clone)]
pub struct SystemFontEntry {
    pub family_name: String,
    pub file_path: PathBuf,
    pub format: String,
    pub is_monospace: bool,
}

fn collect_font_files_recursive(dir: &Path, depth: usize, out: &mut Vec<PathBuf>) {
    if depth > 3 {
        return;
    }
    let Ok(entries) = fs::read_dir(dir) else {
        return;
    };
    for entry in entries.flatten() {
        let p = entry.path();
        if p.is_dir() {
            collect_font_files_recursive(&p, depth + 1, out);
        } else if p.is_file() {
            out.push(p);
        }
    }
}

fn platform_system_font_dirs() -> Vec<PathBuf> {
    let mut dirs = Vec::new();
    #[cfg(target_os = "macos")]
    {
        dirs.push(PathBuf::from("/System/Library/Fonts"));
        dirs.push(PathBuf::from("/System/Library/Fonts/Supplemental"));
        dirs.push(PathBuf::from("/Library/Fonts"));
        if let Some(home) = dirs::home_dir() {
            dirs.push(home.join("Library/Fonts"));
        }
    }
    #[cfg(target_os = "windows")]
    {
        let windir = std::env::var("WINDIR").unwrap_or_else(|_| "C:\\Windows".to_string());
        dirs.push(PathBuf::from(windir).join("Fonts"));
        if let Some(local_data) = dirs::data_local_dir() {
            dirs.push(local_data.join("Microsoft\\Windows\\Fonts"));
        }
    }
    #[cfg(not(any(target_os = "macos", target_os = "windows")))]
    {
        dirs.push(PathBuf::from("/usr/share/fonts"));
        dirs.push(PathBuf::from("/usr/local/share/fonts"));
        if let Some(data) = dirs::data_local_dir() {
            dirs.push(data.join("fonts"));
        }
        if let Some(home) = dirs::home_dir() {
            dirs.push(home.join(".local/share/fonts"));
            dirs.push(home.join(".fonts"));
        }
    }
    dirs
}

/// Discovers installed system font families across macOS, Windows, and Linux font directories,
/// grouping style variants (`Bold`, `Italic`, etc.) into clean XeTeX `fontspec`-compatible family names.
pub fn discover_macos_system_fonts() -> Vec<SystemFontEntry> {
    let dirs = platform_system_font_dirs();
    let mut font_files = Vec::with_capacity(512);
    for dir in &dirs {
        collect_font_files_recursive(dir, 0, &mut font_files);
    }

    // Map lowercase family -> best representative regular font file
    let mut by_family: std::collections::BTreeMap<String, (SystemFontEntry, u8)> =
        std::collections::BTreeMap::new();

    for p in font_files {
        let Some(fname) = p.file_name().and_then(|s| s.to_str()) else {
            continue;
        };
        // Skip hidden internal UI fonts (`.SFNS...`), LastResort, and symbol/dingbat helpers
        if fname.starts_with('.')
            || fname.starts_with("LastResort")
            || fname.starts_with("Keyboard")
            || fname.starts_with("Apple Color Emoji")
            || fname.starts_with("Apple Braille")
            || fname.starts_with("Symbol")
            || fname.starts_with("Webdings")
            || fname.starts_with("Wingdings")
            || fname.starts_with("ZapfDingbats")
            || fname.eq_ignore_ascii_case("segmdl2.ttf")
            || fname.eq_ignore_ascii_case("marlett.ttf")
        {
            continue;
        }
        let ext = p
            .extension()
            .and_then(|s| s.to_str())
            .unwrap_or("")
            .to_ascii_lowercase();
        if !matches!(ext.as_str(), "ttf" | "otf" | "ttc") {
            continue;
        }

        let stem = p.file_stem().and_then(|s| s.to_str()).unwrap_or(fname);
        if stem.starts_with("SFNS") {
            // Map SFNSMono cleanly; skip raw SFNS display internals that XeTeX restricts by name
            if stem == "SFNSMono" {
                by_family.insert(
                    "sf mono".to_string(),
                    (
                        SystemFontEntry {
                            family_name: "SF Mono".to_string(),
                            file_path: p,
                            format: ext,
                            is_monospace: true,
                        },
                        0,
                    ),
                );
            }
            continue;
        }

        // Normalize common Windows abbreviated font stems (`consola` -> `Consolas`, `cour` -> `Courier New`, `segoeui` -> `Segoe UI`)
        let normalized_stem = match stem.to_ascii_lowercase().as_str() {
            "consola" => "Consolas",
            "consolab" => "Consolas Bold",
            "consolai" => "Consolas Italic",
            "consolaz" => "Consolas Bold Italic",
            "cour" => "Courier New",
            "lucon" => "Lucida Console",
            "segoeui" => "Segoe UI",
            "times" => "Times New Roman",
            _ => stem,
        };

        let (family_name, style_penalty) = clean_macos_family_and_rank(normalized_stem);
        if family_name.len() < 2 {
            continue;
        }
        let key = family_name.to_ascii_lowercase();
        let is_mono = key.contains("mono")
            || key.contains("courier")
            || key.contains("menlo")
            || key.contains("monaco")
            || key.contains("consolas")
            || key.contains("cascadia")
            || key.contains("inconsolata")
            || key.contains("fira code")
            || key.contains("hack")
            || key.contains("code")
            || key.contains("console");

        let replace = match by_family.get(&key) {
            None => true,
            Some((_, existing_penalty)) => style_penalty < *existing_penalty,
        };
        if replace {
            by_family.insert(
                key,
                (
                    SystemFontEntry {
                        family_name,
                        file_path: p,
                        format: ext,
                        is_monospace: is_mono,
                    },
                    style_penalty,
                ),
            );
        }
    }

    by_family.into_values().map(|(entry, _)| entry).collect()
}

fn clean_macos_family_and_rank(stem: &str) -> (String, u8) {
    // Convert CamelCase filenames like `AmericanTypewriter` or `GillSans` or `TimesNewRoman` when no spaces exist
    let spaced = if !stem.contains(' ') && !stem.contains('-') && !stem.contains('_') {
        let mut s = String::with_capacity(stem.len() + 4);
        let chars: Vec<char> = stem.chars().collect();
        for (i, &ch) in chars.iter().enumerate() {
            if i > 0
                && ch.is_ascii_uppercase()
                && (chars[i - 1].is_ascii_lowercase()
                    || (i + 1 < chars.len()
                        && chars[i - 1].is_ascii_uppercase()
                        && chars[i + 1].is_ascii_lowercase()))
            {
                s.push(' ');
            }
            s.push(ch);
        }
        s
    } else {
        stem.replace('_', " ")
    };

    // Strip trailing style suffixes (` Bold Italic`, `-Regular`, ` Bold`, ` Italic`, ` Narrow`, etc.)
    let mut base = spaced.trim().to_string();
    let mut penalty = 0u8;
    for (suffix, pen) in [
        ("-Regular", 0u8),
        (" Regular", 0),
        ("-Roman", 0),
        (" Roman", 0),
        (" Bold Italic", 3),
        ("-BoldItalic", 3),
        (" Bold Oblique", 3),
        (" Bold", 2),
        ("-Bold", 2),
        (" Italic", 2),
        ("-Italic", 2),
        (" Oblique", 2),
        ("-Light", 1),
        (" Light", 1),
        ("-Medium", 1),
        (" Medium", 1),
        (" Black", 3),
    ] {
        if let Some(stripped) = base.strip_suffix(suffix) {
            if !stripped.trim().is_empty() {
                base = stripped.trim().trim_end_matches('-').trim().to_string();
                penalty = pen;
                break;
            }
        }
    }

    (base, penalty)
}

/// Discovers native OS monospaced font files (macOS, Windows, Linux) so users can switch the code editor font cleanly.
pub fn discover_macos_monospace_fonts() -> Vec<(String, PathBuf)> {
    let sys = discover_macos_system_fonts();
    let mut out: Vec<(String, PathBuf)> = sys
        .into_iter()
        .filter(|f| f.is_monospace)
        .map(|f| (f.family_name, f.file_path))
        .collect();
    if out.is_empty() {
        for &(name, path_str) in &[
            ("SF Mono", "/System/Library/Fonts/SFNSMono.ttf"),
            ("Menlo", "/System/Library/Fonts/Menlo.ttc"),
            ("Monaco", "/System/Library/Fonts/Monaco.ttf"),
            ("Courier New", "/System/Library/Fonts/Supplemental/Courier New.ttf"),
            ("Cascadia Mono", "C:\\Windows\\Fonts\\CascadiaMono.ttf"),
            ("Consolas", "C:\\Windows\\Fonts\\consola.ttf"),
            ("DejaVu Sans Mono", "/usr/share/fonts/truetype/dejavu/DejaVuSansMono.ttf"),
            ("Liberation Mono", "/usr/share/fonts/truetype/liberation/LiberationMono-Regular.ttf"),
        ] {
            let p = PathBuf::from(path_str);
            if p.is_file() {
                out.push((name.to_string(), p));
            }
        }
    }
    out
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn fontspec_injection_is_idempotent() {
        let base = "\\documentclass{article}\n\\begin{document}\nHi\n\\end{document}";
        let once = apply_fontspec_declaration(base, LaTeXFontRole::Main, "LibertinusSerif.otf", "");
        assert!(once.contains("\\usepackage{fontspec}"));
        assert!(once.contains("\\setmainfont{LibertinusSerif.otf}"));

        let twice = apply_fontspec_declaration(&once, LaTeXFontRole::Main, "EBGaramond.otf", "");
        assert_eq!(twice.matches("\\usepackage{fontspec}").count(), 1);
        assert_eq!(twice.matches("\\setmainfont").count(), 1);
        assert!(twice.contains("\\setmainfont{EBGaramond.otf}"));
    }

    #[test]
    fn discovers_macos_system_fonts_catalog() {
        let fonts = discover_macos_system_fonts();
        // Headless CI containers on Linux may have minimal font packages installed, while macOS/Windows desktops have >20
        if cfg!(any(target_os = "macos", target_os = "windows")) {
            assert!(
                fonts.len() > 10,
                "expected > 10 system font families, got {}",
                fonts.len()
            );
            assert!(
                fonts.iter().any(|f| f.is_monospace),
                "expected at least one monospaced system font"
            );
        }
    }
}
