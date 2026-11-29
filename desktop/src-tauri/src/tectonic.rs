use base64::engine::general_purpose::STANDARD as BASE64;
use base64::Engine;
use regex::Regex;
use serde::{Deserialize, Serialize};
use std::fs;
use std::path::{Path, PathBuf};
use std::process::Command;
use std::time::Instant;
use uuid::Uuid;

use crate::synctex::{parse_synctex_file, SyncTeXIndex};

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "lowercase")]
pub enum DiagnosticSeverity {
    Error,
    Warning,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct LaTeXDiagnostic {
    pub severity: DiagnosticSeverity,
    pub line: Option<usize>,
    pub message: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct CompileResult {
    pub success: bool,
    pub pdf_base64: Option<String>,
    pub log_output: String,
    pub diagnostics: Vec<LaTeXDiagnostic>,
    pub synctex: SyncTeXIndex,
    pub duration_ms: u64,
    pub engine_path: Option<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct EngineInfo {
    pub available: bool,
    pub path: Option<String>,
    pub platform: String,
}

/// Locates the Tectonic binary across:
/// 1. Bundled app resource directory (`bin/tectonic.exe` on Windows, `bin/tectonic` on macOS/Linux)
/// 2. `TECTONIC_PATH` environment variable
/// 3. System `PATH` and standard install directories
pub fn locate_tectonic_binary(resource_dir: Option<&Path>) -> Option<PathBuf> {
    let exe_name = if cfg!(windows) {
        "tectonic.exe"
    } else {
        "tectonic"
    };

    if let Some(res_dir) = resource_dir {
        let bundled = res_dir.join("bin").join(exe_name);
        if bundled.is_file() {
            return Some(bundled);
        }
        let direct = res_dir.join(exe_name);
        if direct.is_file() {
            return Some(direct);
        }
    }

    if let Ok(env_path) = std::env::var("TECTONIC_PATH") {
        let p = PathBuf::from(env_path);
        if p.is_file() {
            return Some(p);
        }
    }

    if let Ok(path_var) = std::env::var("PATH") {
        for dir in std::env::split_paths(&path_var) {
            let candidate = dir.join(exe_name);
            if candidate.is_file() {
                return Some(candidate);
            }
        }
    }

    let fallback_candidates: &[&str] = if cfg!(windows) {
        &[
            r"C:\Program Files\Tectonic\tectonic.exe",
            r"C:\ProgramData\chocolatey\bin\tectonic.exe",
        ]
    } else {
        &[
            "/opt/homebrew/bin/tectonic",
            "/usr/local/bin/tectonic",
            "/usr/bin/tectonic",
        ]
    };

    for cand in fallback_candidates {
        let p = PathBuf::from(cand);
        if p.is_file() {
            return Some(p);
        }
    }

    None
}

pub fn compile_latex_source(
    source: &str,
    bib_content: Option<&str>,
    document_dir: Option<&Path>,
    resource_dir: Option<&Path>,
    fonts_dir: Option<&Path>,
) -> CompileResult {
    let started = Instant::now();
    let Some(tectonic_bin) = locate_tectonic_binary(resource_dir) else {
        return CompileResult {
            success: false,
            pdf_base64: None,
            log_output: "Tectonic engine not found. Bundle tectonic.exe in resources/bin/ or install Tectonic on your PATH.".to_string(),
            diagnostics: vec![LaTeXDiagnostic {
                severity: DiagnosticSeverity::Error,
                line: None,
                message: "Tectonic engine binary could not be located.".to_string(),
            }],
            synctex: SyncTeXIndex::default(),
            duration_ms: started.elapsed().as_millis() as u64,
            engine_path: None,
        };
    };

    let build_dir = std::env::temp_dir().join(format!("latexap-build-{}", Uuid::new_v4()));
    if let Err(e) = fs::create_dir_all(&build_dir) {
        return CompileResult {
            success: false,
            pdf_base64: None,
            log_output: format!("Failed to create temporary build directory: {e}"),
            diagnostics: vec![LaTeXDiagnostic {
                severity: DiagnosticSeverity::Error,
                line: None,
                message: format!("Failed to create build directory: {e}"),
            }],
            synctex: SyncTeXIndex::default(),
            duration_ms: started.elapsed().as_millis() as u64,
            engine_path: Some(tectonic_bin.display().to_string()),
        };
    }

    // Copy relative assets if the document lives on disk (e.g. references.bib, figures/)
    if let Some(doc_dir) = document_dir {
        let bib_src = doc_dir.join("references.bib");
        if bib_src.is_file() {
            let _ = fs::copy(&bib_src, build_dir.join("references.bib"));
        }
        let figs_src = doc_dir.join("figures");
        if figs_src.is_dir() {
            let figs_dst = build_dir.join("figures");
            let _ = fs::create_dir_all(&figs_dst);
            if let Ok(entries) = fs::read_dir(&figs_src) {
                for entry in entries.flatten() {
                    let p = entry.path();
                    if p.is_file() {
                        if let Some(name) = p.file_name() {
                            let _ = fs::copy(&p, figs_dst.join(name));
                        }
                    }
                }
            }
        }
    }

    if let Some(bib) = bib_content {
        if !bib.trim().is_empty() {
            let _ = fs::write(build_dir.join("references.bib"), bib);
        }
    }

    let main_tex = build_dir.join("main.tex");
    if let Err(e) = fs::write(&main_tex, source) {
        let _ = fs::remove_dir_all(&build_dir);
        return CompileResult {
            success: false,
            pdf_base64: None,
            log_output: format!("Failed to write main.tex: {e}"),
            diagnostics: vec![LaTeXDiagnostic {
                severity: DiagnosticSeverity::Error,
                line: None,
                message: format!("Failed to write main.tex: {e}"),
            }],
            synctex: SyncTeXIndex::default(),
            duration_ms: started.elapsed().as_millis() as u64,
            engine_path: Some(tectonic_bin.display().to_string()),
        };
    }

    let mut cmd = Command::new(&tectonic_bin);
    cmd.current_dir(&build_dir)
        .arg("-X")
        .arg("compile")
        .arg("--synctex")
        .arg("--keep-logs")
        .arg("--outdir")
        .arg(&build_dir)
        .arg(&main_tex);

    if let Some(fdir) = fonts_dir {
        cmd.env("OSFONTDIR", fdir);
    }

    #[cfg(windows)]
    {
        use std::os::windows::process::CommandExt;
        const CREATE_NO_WINDOW: u32 = 0x0800_0000;
        cmd.creation_flags(CREATE_NO_WINDOW);
    }

    let output = cmd.output();
    let result = match output {
        Ok(out) => {
            let stdout = String::from_utf8_lossy(&out.stdout);
            let stderr = String::from_utf8_lossy(&out.stderr);
            let tex_log = fs::read_to_string(build_dir.join("main.log")).unwrap_or_default();

            let mut combined_log = String::new();
            if !stdout.trim().is_empty() {
                combined_log.push_str(&stdout);
                combined_log.push('\n');
            }
            if !stderr.trim().is_empty() {
                combined_log.push_str(&stderr);
                combined_log.push('\n');
            }
            if !tex_log.trim().is_empty() {
                combined_log.push_str("\n--- TeX Transcript (main.log) ---\n");
                combined_log.push_str(&tex_log);
            }

            let diagnostics = parse_diagnostics(&format!("{stderr}\n{tex_log}"));
            let pdf_path = build_dir.join("main.pdf");
            let synctex_path = build_dir.join("main.synctex.gz");

            let pdf_base64 = if out.status.success() && pdf_path.is_file() {
                fs::read(&pdf_path).ok().map(|bytes| BASE64.encode(bytes))
            } else {
                None
            };

            let synctex = if synctex_path.is_file() {
                parse_synctex_file(&synctex_path).unwrap_or_default()
            } else {
                SyncTeXIndex::default()
            };

            CompileResult {
                success: out.status.success() && pdf_base64.is_some(),
                pdf_base64,
                log_output: combined_log,
                diagnostics,
                synctex,
                duration_ms: started.elapsed().as_millis() as u64,
                engine_path: Some(tectonic_bin.display().to_string()),
            }
        }
        Err(e) => CompileResult {
            success: false,
            pdf_base64: None,
            log_output: format!("Failed to execute Tectonic: {e}"),
            diagnostics: vec![LaTeXDiagnostic {
                severity: DiagnosticSeverity::Error,
                line: None,
                message: format!("Failed to launch Tectonic: {e}"),
            }],
            synctex: SyncTeXIndex::default(),
            duration_ms: started.elapsed().as_millis() as u64,
            engine_path: Some(tectonic_bin.display().to_string()),
        },
    };

    let _ = fs::remove_dir_all(&build_dir);
    result
}

pub fn parse_diagnostics(log: &str) -> Vec<LaTeXDiagnostic> {
    let mut diagnostics: Vec<LaTeXDiagnostic> = Vec::new();
    let line_re = Regex::new(r"(?:^l\.(\d+)\s|on input line (\d+)|main\.tex:(\d+):)").ok();

    let lines: Vec<&str> = log.lines().collect();
    let mut i = 0;
    while i < lines.len() {
        let trimmed = lines[i].trim();
        if trimmed.starts_with("! ") || trimmed.starts_with("error:") {
            let mut msg = trimmed
                .trim_start_matches("! ")
                .trim_start_matches("error:")
                .trim()
                .to_string();
            let mut line_num = extract_line_number(trimmed, line_re.as_ref());

            // Look ahead a few lines for `l.42 ...`
            for lookahead in lines.iter().skip(i + 1).take(4) {
                if line_num.is_none() {
                    line_num = extract_line_number(lookahead.trim(), line_re.as_ref());
                }
                if msg.len() < 160 && lookahead.trim().starts_with("l.") {
                    msg.push_str(" — ");
                    msg.push_str(lookahead.trim());
                    break;
                }
            }

            if !msg.is_empty()
                && !diagnostics
                    .iter()
                    .any(|d| d.message == msg && d.line == line_num)
            {
                diagnostics.push(LaTeXDiagnostic {
                    severity: DiagnosticSeverity::Error,
                    line: line_num,
                    message: msg,
                });
            }
        } else if trimmed.contains("LaTeX Warning:") || trimmed.starts_with("warning:") {
            let line_num = extract_line_number(trimmed, line_re.as_ref());
            let msg = trimmed
                .trim_start_matches("warning:")
                .trim()
                .to_string();
            if !diagnostics
                .iter()
                .any(|d| d.message == msg && d.line == line_num)
            {
                diagnostics.push(LaTeXDiagnostic {
                    severity: DiagnosticSeverity::Warning,
                    line: line_num,
                    message: msg,
                });
            }
        }
        i += 1;
    }

    diagnostics
}

fn extract_line_number(text: &str, re: Option<&Regex>) -> Option<usize> {
    let re = re?;
    let caps = re.captures(text)?;
    caps.get(1)
        .or_else(|| caps.get(2))
        .or_else(|| caps.get(3))
        .and_then(|m| m.as_str().parse::<usize>().ok())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parses_latex_errors_and_warnings_with_line_numbers() {
        let sample_log = "\
! Undefined control sequence.
l.14 \\badmacro
              {test}
LaTeX Warning: Reference `fig:missing' on page 1 undefined on input line 27.
";
        let diags = parse_diagnostics(sample_log);
        assert_eq!(diags.len(), 2);
        assert_eq!(diags[0].severity, DiagnosticSeverity::Error);
        assert_eq!(diags[0].line, Some(14));
        assert!(diags[0].message.contains("Undefined control sequence"));
        assert_eq!(diags[1].severity, DiagnosticSeverity::Warning);
        assert_eq!(diags[1].line, Some(27));
    }
}
