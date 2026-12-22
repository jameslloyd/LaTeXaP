//! Instant Rust `LaTeXCommitDiffSummarizer` + Apple Silicon Local AI Commit Suggestion Engine
//! supporting:
//! 1. Managed GGUF presets (`Qwen 2.5 1.5B`, `Qwen 2.5 0.5B`, `Qwen 3 0.6B`) on Apple Silicon Metal (`llama.cpp` `-ngl 99`)
//! 2. Zero-download Local Ollama reuse on `http://127.0.0.1:11434`
//! 3. Sub-millisecond deterministic LaTeX semantic diff analyzer (`§ Section`, `+N BibTeX`, `Math`, `Figures`, `Tables`)

use latexap_core::linter::{extract_outline, OutlineItemKind};
use rustc_hash::FxHashSet;
use serde::{Deserialize, Serialize};
use std::fs;
use std::path::PathBuf;
use std::process::Command;
use std::time::Duration;

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize, Default)]
pub enum LocalLlmBackend {
    #[default]
    Automatic,
    ManagedGguf,
    LocalOllama,
    HeuristicOnly,
}

impl LocalLlmBackend {
    pub const ALL: [LocalLlmBackend; 4] = [
        Self::Automatic,
        Self::ManagedGguf,
        Self::LocalOllama,
        Self::HeuristicOnly,
    ];

    pub const fn label(self) -> &'static str {
        match self {
            Self::Automatic => "Automatic (Metal GGUF -> Ollama -> Diff Analyzer)",
            Self::ManagedGguf => "Apple Silicon Metal GGUF (llama.cpp)",
            Self::LocalOllama => "Local Ollama (127.0.0.1:11434)",
            Self::HeuristicOnly => "Instant LaTeX Diff Analyzer (<0.2 ms)",
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize, Default)]
pub enum GgufModelPreset {
    #[default]
    Qwen25_0_5B,
    Qwen3_0_6B,
    Qwen25_1_5B,
}

impl GgufModelPreset {
    pub const ALL: [GgufModelPreset; 3] = [
        Self::Qwen25_0_5B,
        Self::Qwen3_0_6B,
        Self::Qwen25_1_5B,
    ];

    pub const fn display_name(self) -> &'static str {
        match self {
            Self::Qwen25_0_5B => "Qwen 2.5 0.5B Instruct (468 MB — Fast)",
            Self::Qwen3_0_6B => "Qwen 3 0.6B (378 MB — Compact)",
            Self::Qwen25_1_5B => "Qwen 2.5 1.5B Instruct (1.04 GB — Highest Quality)",
        }
    }

    pub const fn file_name(self) -> &'static str {
        match self {
            Self::Qwen25_0_5B => "qwen2.5-0.5b-instruct-q4_k_m.gguf",
            Self::Qwen3_0_6B => "Qwen3-0.6B-Q4_K_M.gguf",
            Self::Qwen25_1_5B => "qwen2.5-1.5b-instruct-q4_k_m.gguf",
        }
    }

    pub const fn download_url(self) -> &'static str {
        match self {
            Self::Qwen25_0_5B => "https://huggingface.co/Qwen/Qwen2.5-0.5B-Instruct-GGUF/resolve/main/qwen2.5-0.5b-instruct-q4_k_m.gguf",
            Self::Qwen3_0_6B => "https://huggingface.co/unsloth/Qwen3-0.6B-GGUF/resolve/main/Qwen3-0.6B-Q4_K_M.gguf",
            Self::Qwen25_1_5B => "https://huggingface.co/Qwen/Qwen2.5-1.5B-Instruct-GGUF/resolve/main/qwen2.5-1.5b-instruct-q4_k_m.gguf",
        }
    }

    pub const fn uses_no_think(self) -> bool {
        matches!(self, Self::Qwen3_0_6B)
    }

    pub fn local_path(self) -> Option<PathBuf> {
        Some(local_llm_models_dir().ok()?.join(self.file_name()))
    }

    pub fn is_installed(self) -> bool {
        self.local_path().is_some_and(|p| p.is_file())
    }
}

pub fn local_llm_root_dir() -> Result<PathBuf, String> {
    let base = dirs::data_dir()
        .or_else(dirs::home_dir)
        .ok_or_else(|| "Unable to resolve Application Support directory.".to_string())?;
    let dir = base.join("LaTeXaP").join("LocalLLM");
    fs::create_dir_all(&dir).map_err(|e| format!("Failed to create LocalLLM dir: {e}"))?;
    Ok(dir)
}

pub fn local_llm_models_dir() -> Result<PathBuf, String> {
    let dir = local_llm_root_dir()?.join("models");
    fs::create_dir_all(&dir).map_err(|e| format!("Failed to create models dir: {e}"))?;
    Ok(dir)
}

#[derive(Debug, Clone)]
pub struct LaTeXDiffSummary {
    pub badges: Vec<String>,
    pub heuristic_subject: String,
    pub prompt_context: String,
}

/// Analyzes old vs new `.tex` and `.bib` buffers in < 200 µs to extract semantic academic badges
/// (`§ Section`, `+N BibTeX`, `Figures`, `Math`, `Tables`, `Preamble`) and a clean commit subject.
pub fn summarize_latex_changes(
    old_tex: &str,
    new_tex: &str,
    old_bib: &str,
    new_bib: &str,
) -> LaTeXDiffSummary {
    let old_lines: FxHashSet<&str> = old_tex.lines().map(str::trim).filter(|l| !l.is_empty()).collect();
    let outline = extract_outline(new_tex);

    let mut touched_sections: Vec<String> = Vec::new();
    let mut added_cites = 0usize;
    let mut added_figs = 0usize;
    let mut touched_math = false;
    let mut touched_table = false;
    let mut touched_preamble = false;
    let mut diff_preview = String::with_capacity(1024);

    let begin_doc_line = new_tex
        .lines()
        .position(|l| l.contains("\\begin{document}"))
        .map(|i| i + 1)
        .unwrap_or(0);

    for (idx, raw) in new_tex.lines().enumerate() {
        let trimmed = raw.trim();
        if trimmed.is_empty() || old_lines.contains(trimmed) {
            continue;
        }
        let line_no = idx + 1;
        if diff_preview.len() < 2_200 {
            let clipped: String = trimmed.chars().take(180).collect();
            diff_preview.push_str("+ ");
            diff_preview.push_str(&clipped);
            diff_preview.push('\n');
        }

        if begin_doc_line > 0 && line_no < begin_doc_line {
            touched_preamble = true;
        } else if let Some(sec) = nearest_section(&outline, line_no) {
            if !touched_sections.contains(&sec) {
                touched_sections.push(sec);
            }
        }

        if trimmed.contains("\\cite")
            || trimmed.contains("\\parencite")
            || trimmed.contains("\\textcite")
            || trimmed.contains("\\autocite")
        {
            added_cites += 1;
        }
        if trimmed.contains("\\includegraphics") {
            added_figs += 1;
        }
        if trimmed.contains("\\begin{equation")
            || trimmed.contains("\\begin{align")
            || trimmed.contains('$')
        {
            touched_math = true;
        }
        if trimmed.contains("\\begin{table") || trimmed.contains("\\toprule") {
            touched_table = true;
        }
    }

    let old_bib_keys: FxHashSet<&str> = old_bib
        .lines()
        .filter(|l| l.trim_start().starts_with('@'))
        .collect();
    let added_bib_count = new_bib
        .lines()
        .filter(|l| l.trim_start().starts_with('@') && !old_bib_keys.contains(l))
        .count();

    let mut badges = Vec::new();
    for sec in touched_sections.iter().take(3) {
        badges.push(format!("§ {sec}"));
    }
    if added_bib_count > 0 {
        badges.push(format!("+{added_bib_count} BibTeX"));
    }
    if added_cites > 0 {
        badges.push(format!("+{added_cites} Cites"));
    }
    if added_figs > 0 {
        badges.push(format!("+{added_figs} Figures"));
    }
    if touched_table {
        badges.push("Table".to_string());
    }
    if touched_math {
        badges.push("Math".to_string());
    }
    if touched_preamble {
        badges.push("Preamble".to_string());
    }

    let heuristic_subject = build_heuristic_subject(
        &touched_sections,
        added_bib_count,
        added_cites,
        added_figs,
        touched_table,
        touched_math,
        touched_preamble,
    );

    let prompt_context = format!(
        "Semantic changes: {}\nModified lines:\n{}",
        if badges.is_empty() {
            "Minor prose edits".to_string()
        } else {
            badges.join(", ")
        },
        diff_preview
    );

    LaTeXDiffSummary {
        badges,
        heuristic_subject,
        prompt_context,
    }
}

fn nearest_section(outline: &[latexap_core::linter::OutlineItem], line_no: usize) -> Option<String> {
    outline
        .iter()
        .rev()
        .find(|item| {
            item.line <= line_no
                && matches!(
                    item.kind,
                    OutlineItemKind::Chapter
                        | OutlineItemKind::Section
                        | OutlineItemKind::Subsection
                        | OutlineItemKind::BeamerFrame
                )
        })
        .map(|i| i.title.clone())
}

#[allow(clippy::too_many_arguments)]
fn build_heuristic_subject(
    sections: &[String],
    added_bib: usize,
    added_cites: usize,
    added_figs: usize,
    touched_table: bool,
    touched_math: bool,
    touched_preamble: bool,
) -> String {
    let raw = if let Some(sec) = sections.first() {
        if added_bib > 0 {
            format!("Revisions: Update {sec} and add {added_bib} BibTeX entries")
        } else if added_figs > 0 {
            format!("Figures: Add {added_figs} figure(s) in {sec}")
        } else if touched_table {
            format!("Tables: Update data table in {sec}")
        } else if touched_math {
            format!("Math: Refine equations in {sec}")
        } else if sections.len() > 1 {
            format!("Revisions: Update {sec} and {}", sections[1])
        } else {
            format!("Revisions: Update {sec}")
        }
    } else if added_bib > 0 {
        format!("Citations: Add {added_bib} entry(s) to references.bib")
    } else if added_cites > 0 {
        "Citations: Update manuscript citation references".to_string()
    } else if touched_preamble {
        "Preamble: Update document packages and typography".to_string()
    } else {
        "Draft: Refine manuscript prose".to_string()
    };

    truncate_commit_subject(&raw)
}

const COMMIT_SYSTEM_PROMPT: &str = "\
You write concise, specific Git commit messages for academic LaTeX papers.
Rules:
1. Output ONLY the commit message (one single-line imperative subject <= 72 characters).
2. Start with a clear category prefix when appropriate: Revisions:, Draft:, Citations:, Figures:, Math:, Tables:, or Fix:.
3. Name the specific LaTeX section, citation key, figure, or equation changed.
4. Do NOT wrap in quotes or markdown backticks, and do NOT include explanations.";

/// Generates a commit message using the chosen backend, falling back cleanly to the instant diff analyzer.
pub fn generate_commit_suggestion(
    summary: &LaTeXDiffSummary,
    backend: LocalLlmBackend,
    preset: GgufModelPreset,
) -> (String, &'static str) {
    match backend {
        LocalLlmBackend::HeuristicOnly => {
            return (summary.heuristic_subject.clone(), "LaTeX Diff Analyzer");
        }
        LocalLlmBackend::ManagedGguf => {
            if let Some(msg) = try_llama_cpp_metal(summary, preset) {
                return (msg, "Metal GGUF (llama.cpp)");
            }
        }
        LocalLlmBackend::LocalOllama => {
            if let Some(msg) = try_local_ollama(summary) {
                return (msg, "Local Ollama");
            }
        }
        LocalLlmBackend::Automatic => {
            if let Some(msg) = try_llama_cpp_metal(summary, preset) {
                return (msg, "Metal GGUF (llama.cpp)");
            }
            if let Some(msg) = try_local_ollama(summary) {
                return (msg, "Local Ollama");
            }
        }
    }

    (summary.heuristic_subject.clone(), "LaTeX Diff Analyzer")
}

fn try_llama_cpp_metal(summary: &LaTeXDiffSummary, preset: GgufModelPreset) -> Option<String> {
    let model_path = preset.local_path().filter(|p| p.is_file())?;
    let llama_bin = locate_llama_cli()?;
    let directive = if preset.uses_no_think() { " /no_think" } else { "" };
    let chatml = format!(
        "<|im_start|>system\n{COMMIT_SYSTEM_PROMPT}<|im_end|>\n<|im_start|>user\nWrite a single-line Git commit message (max 72 chars) for these LaTeX project changes:{directive}\n\n{}<|im_end|>\n<|im_start|>assistant\n",
        summary.prompt_context
    );

    let mut cmd = Command::new(llama_bin);
    #[cfg(windows)]
    {
        use std::os::windows::process::CommandExt;
        cmd.creation_flags(0x0800_0000);
    }
    let out = cmd
        .args([
            "-m",
            &model_path.display().to_string(),
            "-p",
            &chatml,
            "-n",
            "72",
            "-c",
            "2048",
            "-ngl",
            "99",
            "--temp",
            "0.2",
            "--no-display-prompt",
            "-r",
            "<|im_end|>",
        ])
        .output()
        .ok()?;

    if !out.status.success() {
        return None;
    }
    let raw = String::from_utf8_lossy(&out.stdout);
    sanitize_llm_commit_output(&raw)
}

fn locate_llama_cli() -> Option<PathBuf> {
    let exe_suffix = std::env::consts::EXE_SUFFIX;
    if let Ok(root) = local_llm_root_dir() {
        for rel in [
            format!("runtime/llama-b13539/build/bin/llama-completion{exe_suffix}"),
            format!("runtime/llama-b13539/llama-completion{exe_suffix}"),
            format!("runtime/llama-b13539/llama-cli{exe_suffix}"),
            format!("runtime/llama-completion{exe_suffix}"),
            format!("runtime/llama-cli{exe_suffix}"),
        ] {
            let p = root.join(rel);
            if p.is_file() {
                return Some(p);
            }
        }
    }
    if let Ok(path_var) = std::env::var("PATH") {
        for dir in std::env::split_paths(&path_var) {
            for name in ["llama-completion", "llama-cli"] {
                let p = dir.join(format!("{name}{exe_suffix}"));
                if p.is_file() {
                    return Some(p);
                }
            }
        }
    }
    #[cfg(not(windows))]
    for sys in [
        "/opt/homebrew/bin/llama-completion",
        "/opt/homebrew/bin/llama-cli",
        "/usr/local/bin/llama-completion",
        "/usr/local/bin/llama-cli",
        "/usr/bin/llama-cli",
    ] {
        let p = PathBuf::from(sys);
        if p.is_file() {
            return Some(p);
        }
    }
    None
}

fn try_local_ollama(summary: &LaTeXDiffSummary) -> Option<String> {
    let client = reqwest::blocking::Client::builder()
        .timeout(Duration::from_millis(1200))
        .build()
        .ok()?;

    let tags_resp = client.get("http://127.0.0.1:11434/api/tags").send().ok()?;
    if !tags_resp.status().is_success() {
        return None;
    }
    let tags_json: serde_json::Value = tags_resp.json().ok()?;
    let models = tags_json.get("models")?.as_array()?;

    let chosen_model = models
        .iter()
        .filter_map(|m| m.get("name")?.as_str())
        .filter(|name| !name.to_ascii_lowercase().contains("embed"))
        .min_by_key(|name| {
            let l = name.to_ascii_lowercase();
            if l.contains("qwen") {
                0
            } else if l.contains("llama") {
                1
            } else if l.contains("gemma") || l.contains("phi") || l.contains("mistral") {
                2
            } else {
                3
            }
        })?;

    let gen_client = reqwest::blocking::Client::builder()
        .timeout(Duration::from_secs(6))
        .build()
        .ok()?;
    let is_qwen3 = chosen_model.to_ascii_lowercase().contains("qwen3");
    let directive = if is_qwen3 { " /no_think" } else { "" };

    let gen_resp = gen_client
        .post("http://127.0.0.1:11434/api/generate")
        .json(&serde_json::json!({
            "model": chosen_model,
            "system": COMMIT_SYSTEM_PROMPT,
            "prompt": format!("Write a single-line Git commit message (max 72 chars) for these LaTeX project changes:{directive}\n\n{}", summary.prompt_context),
            "stream": false,
            "keep_alive": "2m",
            "options": {
                "temperature": 0.2,
                "num_predict": 72
            }
        }))
        .send()
        .ok()?;

    let gen_json: serde_json::Value = gen_resp.json().ok()?;
    let raw = gen_json.get("response")?.as_str()?;
    sanitize_llm_commit_output(raw)
}

pub fn download_gguf_preset_blocking(preset: GgufModelPreset) -> Result<PathBuf, String> {
    let dest = preset
        .local_path()
        .ok_or_else(|| "Unable to resolve GGUF models path.".to_string())?;
    if dest.is_file() {
        return Ok(dest);
    }

    let client = reqwest::blocking::Client::builder()
        .timeout(Duration::from_secs(600))
        .user_agent("LaTeXaP-Rust/0.6.2")
        .build()
        .map_err(|e| format!("HTTP client error: {e}"))?;

    let mut resp = client
        .get(preset.download_url())
        .send()
        .map_err(|e| format!("Model download failed: {e}"))?;
    if !resp.status().is_success() {
        return Err(format!("HuggingFace returned HTTP {}", resp.status()));
    }

    let tmp_dest = dest.with_extension("gguf.part");
    let mut file =
        fs::File::create(&tmp_dest).map_err(|e| format!("Failed to create model file: {e}"))?;
    std::io::copy(&mut resp, &mut file).map_err(|e| format!("Download write error: {e}"))?;
    fs::rename(&tmp_dest, &dest).map_err(|e| format!("Failed to finalize model file: {e}"))?;
    Ok(dest)
}

pub fn sanitize_llm_commit_output(raw: &str) -> Option<String> {
    let mut text = raw.to_string();
    // Strip `<think>...</think>` reasoning blocks
    while let Some(start) = text.find("<think>") {
        if let Some(end_rel) = text[start..].find("</think>") {
            text.replace_range(start..start + end_rel + "</think>".len(), "");
        } else {
            text.truncate(start);
            break;
        }
    }

    let first_line = text
        .lines()
        .map(str::trim)
        .find(|l| !l.is_empty() && !l.starts_with("```"))?;

    let cleaned = first_line
        .trim_matches(['"', '\'', '`', '*', '-'])
        .trim_start_matches("Commit message:")
        .trim_start_matches("commit message:")
        .trim_start_matches("Subject:")
        .trim()
        .trim_end_matches('.');

    if cleaned.len() < 4 {
        return None;
    }
    Some(truncate_commit_subject(cleaned))
}

fn truncate_commit_subject(s: &str) -> String {
    if s.chars().count() <= 72 {
        return s.to_string();
    }
    let clipped: String = s.chars().take(71).collect();
    if let Some(space) = clipped.rfind(' ') {
        if space > 40 {
            return format!("{}…", &clipped[..space]);
        }
    }
    format!("{clipped}…")
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn summarizes_latex_diff_into_semantic_badges_and_subject() {
        let old_tex = "\\documentclass{article}\n\\begin{document}\n\\section{Introduction}\nHello.\n\\end{document}";
        let new_tex = "\\documentclass{article}\n\\begin{document}\n\\section{Introduction}\nHello with new equation $E = mc^2$.\n\\end{document}";
        let old_bib = "";
        let new_bib = "@article{einstein1905,\n  title={Relativity}\n}\n";

        let summary = summarize_latex_changes(old_tex, new_tex, old_bib, new_bib);
        assert!(summary.badges.iter().any(|b| b == "§ Introduction"));
        assert!(summary.badges.iter().any(|b| b == "+1 BibTeX"));
        assert!(summary.badges.iter().any(|b| b == "Math"));
        assert!(summary.heuristic_subject.contains("Introduction"));
    }

    #[test]
    fn sanitizes_qwen_think_blocks_and_quotes() {
        let raw = "<think>\nLet's craft a concise commit subject.\n</think>\n\"Revisions: Refine Lyapunov proof in Problem Formulation.\"";
        let clean = sanitize_llm_commit_output(raw).unwrap();
        assert_eq!(clean, "Revisions: Refine Lyapunov proof in Problem Formulation");
    }
}
