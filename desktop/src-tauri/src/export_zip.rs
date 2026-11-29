use regex::Regex;
use serde::{Deserialize, Serialize};
use std::fs::{self, File};
use std::io::Write;
use std::path::{Path, PathBuf};
use zip::write::SimpleFileOptions;
use zip::CompressionMethod;
use zip::ZipWriter;

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct ExportBundleResult {
    pub zip_path: String,
    pub included_files: Vec<String>,
    pub warnings: Vec<String>,
}

pub fn strip_latex_comments(source: &str) -> String {
    let mut out = String::with_capacity(source.len());
    for line in source.lines() {
        let mut escaped = false;
        let mut cut = line.len();
        for (idx, ch) in line.char_indices() {
            if escaped {
                escaped = false;
                continue;
            }
            if ch == '\\' {
                escaped = true;
            } else if ch == '%' {
                cut = idx;
                break;
            }
        }
        let trimmed = &line[..cut];
        if cut < line.len() && trimmed.trim().is_empty() {
            continue;
        }
        out.push_str(trimmed.trim_end());
        out.push('\n');
    }
    out
}

pub fn anonymize_latex_source(source: &str) -> String {
    let author_re = Regex::new(r"\\author(?:\[[^\]]*\])?\{[^}]*\}").unwrap();
    let mut res = author_re
        .replace_all(source, r"\author{Anonymous Author(s)}")
        .into_owned();
    if !res.contains(r"\usepackage{lineno}") && res.contains(r"\begin{document}") {
        res = res.replacen(
            r"\begin{document}",
            "\\usepackage{lineno}\n\\begin{document}\n\\linenumbers",
            1,
        );
    }
    res
}

pub fn export_submission_zip(
    source: &str,
    bib_content: &str,
    main_file_name: &str,
    destination_zip: &Path,
    document_dir: Option<&Path>,
    strip_comments: bool,
    anonymize: bool,
) -> Result<ExportBundleResult, String> {
    let mut processed = source.to_string();
    if strip_comments {
        processed = strip_latex_comments(&processed);
    }
    if anonymize {
        processed = anonymize_latex_source(&processed);
    }

    let safe_main = Path::new(main_file_name)
        .file_name()
        .and_then(|s| s.to_str())
        .unwrap_or("main.tex");

    let file =
        File::create(destination_zip).map_err(|e| format!("Failed to create zip archive: {e}"))?;
    let mut zip = ZipWriter::new(file);
    let options = SimpleFileOptions::default().compression_method(CompressionMethod::Deflated);

    let mut included_files = Vec::new();
    let mut warnings = Vec::new();

    zip.start_file(safe_main, options)
        .map_err(|e| format!("Zip write error: {e}"))?;
    zip.write_all(processed.as_bytes())
        .map_err(|e| format!("Zip write error: {e}"))?;
    included_files.push(safe_main.to_string());

    if !bib_content.trim().is_empty() {
        zip.start_file("references.bib", options)
            .map_err(|e| format!("Zip write error: {e}"))?;
        zip.write_all(bib_content.as_bytes())
            .map_err(|e| format!("Zip write error: {e}"))?;
        included_files.push("references.bib".to_string());
    }

    // Collect referenced relative figures inside document_dir/figures/
    if let Some(doc_dir) = document_dir {
        let fig_re = Regex::new(r"\\includegraphics(?:\[[^\]]*\])?\{([^}]+)\}").unwrap();
        for caps in fig_re.captures_iter(&processed) {
            let rel = caps[1].trim().replace('\\', "/");
            if rel.starts_with('/') || rel.contains("..") || rel.contains(':') {
                warnings.push(format!("Skipped unsafe/absolute figure path: {rel}"));
                continue;
            }
            let candidate = resolve_figure_path(doc_dir, &rel);
            if let Some(src_path) = candidate {
                if let Ok(bytes) = fs::read(&src_path) {
                    let archive_name = src_path
                        .strip_prefix(doc_dir)
                        .ok()
                        .map(|p| p.to_string_lossy().replace('\\', "/"))
                        .unwrap_or(rel.clone());
                    if !included_files.contains(&archive_name) {
                        zip.start_file(&archive_name, options)
                            .map_err(|e| format!("Zip write error: {e}"))?;
                        zip.write_all(&bytes)
                            .map_err(|e| format!("Zip write error: {e}"))?;
                        included_files.push(archive_name);
                    }
                }
            } else {
                warnings.push(format!("Referenced figure not found: {rel}"));
            }
        }
    }

    zip.finish()
        .map_err(|e| format!("Failed to finalize zip archive: {e}"))?;

    Ok(ExportBundleResult {
        zip_path: destination_zip.display().to_string(),
        included_files,
        warnings,
    })
}

fn resolve_figure_path(doc_dir: &Path, rel: &str) -> Option<PathBuf> {
    let direct = doc_dir.join(rel);
    if direct.is_file() {
        return Some(direct);
    }
    for ext in ["png", "jpg", "jpeg", "pdf", "svg"] {
        let with_ext = doc_dir.join(format!("{rel}.{ext}"));
        if with_ext.is_file() {
            return Some(with_ext);
        }
    }
    None
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn strips_comments_and_anonymizes_author() {
        let src = "\\documentclass{article}\n\\author{Jane Doe}\n\\begin{document}\n% hidden note\nValue is 50\\% ok.\n\\end{document}\n";
        let stripped = strip_latex_comments(src);
        assert!(!stripped.contains("hidden note"));
        assert!(stripped.contains(r"50\% ok."));

        let anon = anonymize_latex_source(&stripped);
        assert!(anon.contains(r"\author{Anonymous Author(s)}"));
        assert!(anon.contains(r"\linenumbers"));
    }
}
