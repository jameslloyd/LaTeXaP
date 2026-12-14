use regex::Regex;
use serde::{Deserialize, Serialize};
use std::collections::hash_map::DefaultHasher;
use std::fs;
use std::hash::{Hash, Hasher};
use std::io::Read;
use std::path::{Path, PathBuf};
use std::process::{Child, Command, Stdio};
use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::{Arc, Mutex};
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
    pub cancelled: bool,
    pub pdf_revision: u64,
    pub has_pdf: bool,
    pub has_synctex: bool,
    pub fast_pass: bool,
    pub log_output: String,
    pub diagnostics: Vec<LaTeXDiagnostic>,
    pub duration_ms: u64,
    pub engine_path: Option<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct EngineInfo {
    pub available: bool,
    pub path: Option<String>,
    pub platform: String,
}

#[derive(Default)]
struct IncrementalBuildState {
    preamble_hash: Option<u64>,
    bib_hash: Option<u64>,
    structure_hash: Option<u64>,
    document_dir: Option<PathBuf>,
    last_succeeded: bool,
    pdf_revision: u64,
    latest_pdf_bytes: Option<Arc<Vec<u8>>>,
    synctex_path: Option<PathBuf>,
    synctex_revision_parsed: Option<u64>,
    cached_synctex: Arc<SyncTeXIndex>,
}

/// Thread-safe incremental Tectonic compiler that:
/// 1. Persists intermediate `.aux` / `.bbl` / `.toc` files across live edits
/// 2. Runs single-pass `--only-cached --pass tex --reruns 0` when preamble & cross-ref tokens haven't changed
/// 3. Cancels superseded in-flight Tectonic processes immediately on rapid typing
/// 4. Caches compiled PDF bytes & lazily parses SyncTeX on demand in Rust (eliminating JSON Base64 IPC overhead)
pub struct TectonicCompiler {
    workspace_dir: PathBuf,
    generation: AtomicU64,
    active_child: Mutex<Option<Arc<Mutex<Child>>>>,
    compile_mutex: Mutex<()>,
    state: Mutex<IncrementalBuildState>,
}

impl Default for TectonicCompiler {
    fn default() -> Self {
        Self::new()
    }
}

impl Drop for TectonicCompiler {
    fn drop(&mut self) {
        self.cancel_active_process();
        let _ = fs::remove_dir_all(&self.workspace_dir);
    }
}

impl TectonicCompiler {
    pub fn new() -> Self {
        let workspace_dir =
            std::env::temp_dir().join(format!("latexap-workspace-{}", Uuid::new_v4()));
        let _ = fs::create_dir_all(&workspace_dir);
        Self {
            workspace_dir,
            generation: AtomicU64::new(0),
            active_child: Mutex::new(None),
            compile_mutex: Mutex::new(()),
            state: Mutex::new(IncrementalBuildState::default()),
        }
    }

    pub fn cancel_active_process(&self) {
        if let Ok(mut slot) = self.active_child.lock() {
            if let Some(child_arc) = slot.take() {
                if let Ok(mut child) = child_arc.lock() {
                    let _ = child.kill();
                }
            }
        }
    }

    pub fn latest_pdf_bytes(&self) -> Option<Arc<Vec<u8>>> {
        self.state
            .lock()
            .ok()
            .and_then(|s| s.latest_pdf_bytes.clone())
    }

    /// Lazily parses and caches `main.synctex.gz` only when forward/backward SyncTeX is invoked.
    pub fn current_synctex(&self) -> Arc<SyncTeXIndex> {
        let (needs_parse, path_opt, rev) = {
            let Ok(guard) = self.state.lock() else {
                return Arc::new(SyncTeXIndex::default());
            };
            let rev = guard.pdf_revision;
            if guard.synctex_revision_parsed == Some(rev) {
                return guard.cached_synctex.clone();
            }
            (true, guard.synctex_path.clone(), rev)
        };

        if needs_parse {
            let parsed = path_opt
                .as_deref()
                .filter(|p| p.is_file())
                .and_then(|p| parse_synctex_file(p).ok())
                .unwrap_or_default();
            let arc = Arc::new(parsed);
            if let Ok(mut guard) = self.state.lock() {
                if guard.pdf_revision == rev {
                    guard.cached_synctex = arc.clone();
                    guard.synctex_revision_parsed = Some(rev);
                }
            }
            return arc;
        }

        Arc::new(SyncTeXIndex::default())
    }

    pub fn compile(
        &self,
        source: &str,
        bib_content: Option<&str>,
        document_dir: Option<&Path>,
        resource_dir: Option<&Path>,
        fonts_dir: Option<&Path>,
        force_full: bool,
        draft_mode: bool,
    ) -> CompileResult {
        let started = Instant::now();
        let my_gen = self.generation.fetch_add(1, Ordering::SeqCst) + 1;
        // Immediately terminate any superseded Tectonic child process so we don't wait behind stale runs
        self.cancel_active_process();

        let _serialize_guard = match self.compile_mutex.lock() {
            Ok(g) => g,
            Err(poisoned) => poisoned.into_inner(),
        };

        if self.generation.load(Ordering::SeqCst) != my_gen {
            return self.cancelled_result(started, None);
        }

        let Some(tectonic_bin) = locate_tectonic_binary(resource_dir) else {
            return CompileResult {
                success: false,
                cancelled: false,
                pdf_revision: self.current_revision(),
                has_pdf: false,
                has_synctex: false,
                fast_pass: false,
                log_output: "Tectonic engine not found. Bundle tectonic.exe in resources/bin/ or install Tectonic on your PATH.".to_string(),
                diagnostics: vec![LaTeXDiagnostic {
                    severity: DiagnosticSeverity::Error,
                    line: None,
                    message: "Tectonic engine binary could not be located.".to_string(),
                }],
                duration_ms: started.elapsed().as_millis() as u64,
                engine_path: None,
            };
        };

        let engine_path_str = Some(tectonic_bin.display().to_string());
        let build_dir = &self.workspace_dir;
        if let Err(e) = fs::create_dir_all(build_dir) {
            return CompileResult {
                success: false,
                cancelled: false,
                pdf_revision: self.current_revision(),
                has_pdf: false,
                has_synctex: false,
                fast_pass: false,
                log_output: format!("Failed to prepare build directory: {e}"),
                diagnostics: vec![LaTeXDiagnostic {
                    severity: DiagnosticSeverity::Error,
                    line: None,
                    message: format!("Failed to prepare build directory: {e}"),
                }],
                duration_ms: started.elapsed().as_millis() as u64,
                engine_path: engine_path_str,
            };
        }

        let effective_source = if draft_mode {
            apply_draft_class_option(source)
        } else {
            source.to_string()
        };

        let effective_bib = resolve_bib_content(bib_content, document_dir);
        let preamble_h = compute_preamble_hash(&effective_source, draft_mode);
        let bib_h = compute_text_hash(effective_bib.as_deref().unwrap_or(""));
        let structure_h = compute_structure_hash(&effective_source);
        let doc_dir_owned = document_dir.map(Path::to_path_buf);

        let (preamble_changed, bib_changed, structure_changed, doc_dir_changed, prev_ok) = {
            let guard = self.state.lock().unwrap_or_else(|p| p.into_inner());
            (
                guard.preamble_hash != Some(preamble_h),
                guard.bib_hash != Some(bib_h),
                guard.structure_hash != Some(structure_h),
                guard.document_dir != doc_dir_owned,
                guard.last_succeeded,
            )
        };

        // Clean stale auxiliary files only when switching document/preamble or forcing a clean full build
        if preamble_changed || doc_dir_changed {
            clean_auxiliary_files(build_dir, "main");
        }

        // Write references.bib only when bibliography content changed or file is missing
        let bib_dest = build_dir.join("references.bib");
        match effective_bib.as_deref() {
            Some(bib_str) if !bib_str.trim().is_empty() => {
                if bib_changed || !bib_dest.is_file() {
                    let _ = fs::write(&bib_dest, bib_str);
                }
            }
            _ => {
                if bib_dest.is_file() {
                    let _ = fs::remove_file(&bib_dest);
                }
            }
        }

        let main_tex = build_dir.join("main.tex");
        if let Err(e) = fs::write(&main_tex, &effective_source) {
            return CompileResult {
                success: false,
                cancelled: false,
                pdf_revision: self.current_revision(),
                has_pdf: false,
                has_synctex: false,
                fast_pass: false,
                log_output: format!("Failed to write main.tex: {e}"),
                diagnostics: vec![LaTeXDiagnostic {
                    severity: DiagnosticSeverity::Error,
                    line: None,
                    message: format!("Failed to write main.tex: {e}"),
                }],
                duration_ms: started.elapsed().as_millis() as u64,
                engine_path: engine_path_str,
            };
        }

        let aux_exists = build_dir.join("main.aux").is_file();
        let can_fast_pass = !force_full
            && prev_ok
            && aux_exists
            && !preamble_changed
            && !bib_changed
            && !structure_changed
            && !doc_dir_changed;
        let use_only_cached = prev_ok && !preamble_changed;

        let mut used_fast_pass = can_fast_pass;
        let mut run_res = self.invoke_tectonic(
            &tectonic_bin,
            build_dir,
            &main_tex,
            document_dir,
            fonts_dir,
            used_fast_pass,
            use_only_cached,
            my_gen,
        );

        // Automatic fallback: if `--only-cached` missed a newly referenced file in body text
        // or single-pass hit a corrupted `.aux`, retry once with a full default pass.
        if let Ok((ref status, _, ref stderr)) = run_res {
            if self.generation.load(Ordering::SeqCst) != my_gen {
                return self.cancelled_result(started, engine_path_str);
            }
            if !status.success() && (use_only_cached || used_fast_pass) && should_retry_full_compile(stderr) {
                used_fast_pass = false;
                run_res = self.invoke_tectonic(
                    &tectonic_bin,
                    build_dir,
                    &main_tex,
                    document_dir,
                    fonts_dir,
                    false,
                    false,
                    my_gen,
                );
            }
        }

        if self.generation.load(Ordering::SeqCst) != my_gen {
            return self.cancelled_result(started, engine_path_str);
        }

        match run_res {
            Ok((status, stdout, stderr)) => {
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

                let pdf_bytes = if status.success() && pdf_path.is_file() {
                    fs::read(&pdf_path).ok()
                } else {
                    None
                };

                let success = status.success() && pdf_bytes.is_some();
                let has_synctex = success && synctex_path.is_file();

                let mut guard = self.state.lock().unwrap_or_else(|p| p.into_inner());
                if success {
                    guard.preamble_hash = Some(preamble_h);
                    guard.bib_hash = Some(bib_h);
                    guard.structure_hash = Some(structure_h);
                    guard.document_dir = doc_dir_owned;
                    guard.last_succeeded = true;
                    guard.pdf_revision += 1;
                    guard.latest_pdf_bytes = pdf_bytes.map(Arc::new);
                    guard.synctex_path = if has_synctex {
                        Some(synctex_path)
                    } else {
                        None
                    };
                    guard.synctex_revision_parsed = None;
                } else {
                    guard.last_succeeded = false;
                }

                CompileResult {
                    success,
                    cancelled: false,
                    pdf_revision: guard.pdf_revision,
                    has_pdf: success,
                    has_synctex,
                    fast_pass: success && used_fast_pass,
                    log_output: combined_log,
                    diagnostics,
                    duration_ms: started.elapsed().as_millis() as u64,
                    engine_path: engine_path_str,
                }
            }
            Err(e) => CompileResult {
                success: false,
                cancelled: false,
                pdf_revision: self.current_revision(),
                has_pdf: false,
                has_synctex: false,
                fast_pass: false,
                log_output: format!("Failed to execute Tectonic: {e}"),
                diagnostics: vec![LaTeXDiagnostic {
                    severity: DiagnosticSeverity::Error,
                    line: None,
                    message: format!("Failed to launch Tectonic: {e}"),
                }],
                duration_ms: started.elapsed().as_millis() as u64,
                engine_path: engine_path_str,
            },
        }
    }

    #[allow(clippy::too_many_arguments)]
    fn invoke_tectonic(
        &self,
        tectonic_bin: &Path,
        build_dir: &Path,
        main_tex: &Path,
        document_dir: Option<&Path>,
        fonts_dir: Option<&Path>,
        fast_pass: bool,
        only_cached: bool,
        my_gen: u64,
    ) -> Result<(std::process::ExitStatus, String, String), std::io::Error> {
        let mut cmd = Command::new(tectonic_bin);
        cmd.current_dir(build_dir)
            .arg("-X")
            .arg("--color")
            .arg("never")
            .arg("compile")
            .arg("--keep-intermediates")
            .arg("--synctex")
            .arg("--keep-logs");

        if only_cached {
            cmd.arg("--only-cached");
        }
        if fast_pass {
            cmd.arg("--pass").arg("tex").arg("--reruns").arg("0");
        }

        // Reference figure/input directories directly via `-Z search-path` instead of copying files
        if let Some(doc_dir) = document_dir {
            if is_valid_search_dir(doc_dir) {
                cmd.arg("-Z")
                    .arg(format!("search-path={}", doc_dir.display()));
            }
        }
        let temp_figs = std::env::temp_dir().join("LaTeXaP-TempFigures");
        if is_valid_search_dir(&temp_figs) {
            cmd.arg("-Z")
                .arg(format!("search-path={}", temp_figs.display()));
        }

        cmd.arg("--outdir").arg(build_dir).arg(main_tex);
        cmd.stdout(Stdio::piped()).stderr(Stdio::piped());

        if let Some(fdir) = fonts_dir {
            cmd.env("OSFONTDIR", fdir);
        }

        #[cfg(windows)]
        {
            use std::os::windows::process::CommandExt;
            const CREATE_NO_WINDOW: u32 = 0x0800_0000;
            cmd.creation_flags(CREATE_NO_WINDOW);
        }

        let mut child = cmd.spawn()?;
        let mut stdout_pipe = child.stdout.take();
        let mut stderr_pipe = child.stderr.take();

        let shared_child = Arc::new(Mutex::new(child));
        {
            let mut slot = self.active_child.lock().unwrap_or_else(|p| p.into_inner());
            if self.generation.load(Ordering::SeqCst) != my_gen {
                if let Ok(mut c) = shared_child.lock() {
                    let _ = c.kill();
                }
            } else {
                *slot = Some(shared_child.clone());
            }
        }

        let mut stdout_bytes = Vec::new();
        let mut stderr_bytes = Vec::new();
        std::thread::scope(|s| {
            let out_handle = s.spawn(|| {
                let mut buf = Vec::new();
                if let Some(ref mut pipe) = stdout_pipe {
                    let _ = pipe.read_to_end(&mut buf);
                }
                buf
            });
            let err_handle = s.spawn(|| {
                let mut buf = Vec::new();
                if let Some(ref mut pipe) = stderr_pipe {
                    let _ = pipe.read_to_end(&mut buf);
                }
                buf
            });
            stdout_bytes = out_handle.join().unwrap_or_default();
            stderr_bytes = err_handle.join().unwrap_or_default();
        });

        let status = {
            let mut c = shared_child.lock().unwrap_or_else(|p| p.into_inner());
            c.wait()?
        };

        {
            let mut slot = self.active_child.lock().unwrap_or_else(|p| p.into_inner());
            if let Some(ref active) = *slot {
                if Arc::ptr_eq(active, &shared_child) {
                    *slot = None;
                }
            }
        }

        Ok((
            status,
            String::from_utf8_lossy(&stdout_bytes).into_owned(),
            String::from_utf8_lossy(&stderr_bytes).into_owned(),
        ))
    }

    fn current_revision(&self) -> u64 {
        self.state
            .lock()
            .map(|s| s.pdf_revision)
            .unwrap_or(0)
    }

    fn cancelled_result(&self, started: Instant, engine_path: Option<String>) -> CompileResult {
        CompileResult {
            success: false,
            cancelled: true,
            pdf_revision: self.current_revision(),
            has_pdf: false,
            has_synctex: false,
            fast_pass: false,
            log_output: String::new(),
            diagnostics: Vec::new(),
            duration_ms: started.elapsed().as_millis() as u64,
            engine_path,
        }
    }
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

/// Stateless one-shot helper preserved for standalone callers/tests.
pub fn compile_latex_source(
    source: &str,
    bib_content: Option<&str>,
    document_dir: Option<&Path>,
    resource_dir: Option<&Path>,
    fonts_dir: Option<&Path>,
) -> CompileResult {
    let compiler = TectonicCompiler::new();
    compiler.compile(
        source,
        bib_content,
        document_dir,
        resource_dir,
        fonts_dir,
        true,
        false,
    )
}

fn is_valid_search_dir(dir: &Path) -> bool {
    let Ok(meta) = fs::symlink_metadata(dir) else {
        return false;
    };
    if meta.file_type().is_symlink() || !meta.is_dir() {
        return false;
    }
    let s = dir.to_string_lossy();
    !s.is_empty() && !s.contains('\n') && !s.contains('\r') && !s.contains('\0')
}

fn clean_auxiliary_files(build_dir: &Path, stem: &str) {
    for ext in [
        "aux", "bbl", "bcf", "blg", "log", "out", "run.xml", "toc", "lof", "lot",
    ] {
        let _ = fs::remove_file(build_dir.join(format!("{stem}.{ext}")));
    }
}

fn resolve_bib_content(bib_content: Option<&str>, document_dir: Option<&Path>) -> Option<String> {
    if let Some(bib) = bib_content {
        if !bib.trim().is_empty() {
            return Some(bib.to_string());
        }
    }
    if let Some(doc_dir) = document_dir {
        let disk_bib = doc_dir.join("references.bib");
        if disk_bib.is_file() {
            if let Ok(content) = fs::read_to_string(disk_bib) {
                if !content.trim().is_empty() {
                    return Some(content);
                }
            }
        }
    }
    None
}

fn strip_tex_comment(line: &str) -> &str {
    let bytes = line.as_bytes();
    let mut i = 0;
    while i < bytes.len() {
        if bytes[i] == b'%' {
            let mut backslashes = 0usize;
            let mut j = i;
            while j > 0 && bytes[j - 1] == b'\\' {
                backslashes += 1;
                j -= 1;
            }
            if backslashes % 2 == 0 {
                return &line[..i];
            }
        }
        i += 1;
    }
    line
}

fn compute_text_hash(text: &str) -> u64 {
    let mut hasher = DefaultHasher::new();
    text.trim().hash(&mut hasher);
    hasher.finish()
}

pub fn compute_preamble_hash(source: &str, draft_mode: bool) -> u64 {
    let mut hasher = DefaultHasher::new();
    draft_mode.hash(&mut hasher);
    let preamble = match source.find("\\begin{document}") {
        Some(idx) => &source[..idx],
        None => source,
    };
    for line in preamble.lines() {
        let clean = strip_tex_comment(line).trim();
        if !clean.is_empty() {
            clean.hash(&mut hasher);
        }
    }
    hasher.finish()
}

/// Hashes all commands that mutate or depend on `.aux` / `.bbl` / `.toc` so we know when
/// a single-pass `--pass tex --reruns 0` build is guaranteed to preserve accurate references.
pub fn compute_structure_hash(source: &str) -> u64 {
    const STRUCTURAL_PREFIXES: &[&str] = &[
        "\\cite",
        "\\nocite",
        "\\parencite",
        "\\textcite",
        "\\autocite",
        "\\footcite",
        "\\bibliography",
        "\\printbibliography",
        "\\addbibresource",
        "\\label",
        "\\ref",
        "\\eqref",
        "\\pageref",
        "\\autoref",
        "\\cref",
        "\\Cref",
        "\\section",
        "\\subsection",
        "\\subsubsection",
        "\\chapter",
        "\\part",
        "\\caption",
        "\\tableofcontents",
        "\\listoffigures",
        "\\listoftables",
        "\\input",
        "\\include",
        "\\bibitem",
    ];

    let mut hasher = DefaultHasher::new();
    let body = match source.find("\\begin{document}") {
        Some(idx) => &source[idx..],
        None => source,
    };

    for raw_line in body.lines() {
        let line = strip_tex_comment(raw_line);
        let mut search_from = 0usize;
        while let Some(rel_bs) = line[search_from..].find('\\') {
            let pos = search_from + rel_bs;
            let tail = &line[pos..];
            if STRUCTURAL_PREFIXES.iter().any(|p| tail.starts_with(p)) {
                // Hash up to the closing `}` on this line (or end of command token)
                let token_end = tail
                    .find('}')
                    .map(|idx| idx + 1)
                    .unwrap_or_else(|| tail.len().min(96));
                tail[..token_end].trim().hash(&mut hasher);
                search_from = pos + token_end.max(1);
            } else {
                search_from = pos + 1;
            }
        }
    }
    hasher.finish()
}

/// Injects the `draft` option into `\documentclass` on the exact same line (zero added newlines)
/// so diagnostic line numbers and SyncTeX coordinates remain 100% unchanged.
pub fn apply_draft_class_option(source: &str) -> String {
    let mut out = String::with_capacity(source.len() + 16);
    let mut injected = false;

    for (idx, line) in source.split('\n').enumerate() {
        if idx > 0 {
            out.push('\n');
        }
        if !injected {
            let active = strip_tex_comment(line);
            if let Some(pos) = active.find("\\documentclass") {
                let after = pos + "\\documentclass".len();
                let rest = &line[after..];
                let trimmed_rest = rest.trim_start_matches([' ', '\t']);
                let ws_len = rest.len() - trimmed_rest.len();
                if let Some(inside) = trimmed_rest.strip_prefix('[') {
                    out.push_str(&line[..after + ws_len]);
                    out.push_str("[draft,");
                    out.push_str(inside);
                    injected = true;
                    continue;
                } else if trimmed_rest.starts_with('{') {
                    out.push_str(&line[..after + ws_len]);
                    out.push_str("[draft]");
                    out.push_str(trimmed_rest);
                    injected = true;
                    continue;
                }
            }
        }
        out.push_str(line);
    }

    out
}

fn should_retry_full_compile(stderr: &str) -> bool {
    let lower = stderr.to_lowercase();
    lower.contains("only-cached")
        || lower.contains("not found in cache")
        || lower.contains("cannot fetch")
        || lower.contains("network")
        || lower.contains("file ended while scanning use of")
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

    #[test]
    fn draft_option_injection_preserves_line_count() {
        let src1 = "\\documentclass{article}\n\\begin{document}\nHello\n\\end{document}";
        let out1 = apply_draft_class_option(src1);
        assert!(out1.starts_with("\\documentclass[draft]{article}\n"));
        assert_eq!(src1.lines().count(), out1.lines().count());

        let src2 = "% comment \\documentclass{book}\n\\documentclass[11pt,twocolumn]{article}\n\\begin{document}\nHi\n\\end{document}";
        let out2 = apply_draft_class_option(src2);
        assert!(out2.contains("\\documentclass[draft,11pt,twocolumn]{article}"));
        assert_eq!(src2.lines().count(), out2.lines().count());
    }

    #[test]
    fn structure_and_preamble_hashes_detect_crossref_changes_only() {
        let base = "\\documentclass{article}\n\\usepackage{amsmath}\n\\begin{document}\n\\section{Intro}\\label{sec:intro}\nProse one. See \\ref{sec:intro} and \\cite{knuth84}.\n\\end{document}";
        let prose_edit = "\\documentclass{article}\n\\usepackage{amsmath}\n\\begin{document}\n\\section{Intro}\\label{sec:intro}\nUpdated prose paragraph! See \\ref{sec:intro} and \\cite{knuth84}.\n\\end{document}";
        let cite_edit = "\\documentclass{article}\n\\usepackage{amsmath}\n\\begin{document}\n\\section{Intro}\\label{sec:intro}\nProse one. See \\ref{sec:intro} and \\cite{lamport94}.\n\\end{document}";

        assert_eq!(
            compute_preamble_hash(base, false),
            compute_preamble_hash(prose_edit, false)
        );
        assert_eq!(
            compute_structure_hash(base),
            compute_structure_hash(prose_edit)
        );
        assert_ne!(
            compute_structure_hash(base),
            compute_structure_hash(cite_edit)
        );
    }

    #[test]
    fn incremental_compiler_reuses_intermediates_on_prose_edits() {
        if locate_tectonic_binary(None).is_none() {
            return;
        }
        let compiler = TectonicCompiler::new();
        let doc1 = "\\documentclass{article}\n\\begin{document}\n\\section{Intro}\\label{sec:intro}\nHello Section~\\ref{sec:intro}.\n\\end{document}";
        let res1 = compiler.compile(doc1, None, None, None, None, false, false);
        assert!(res1.success, "first compile failed: {}", res1.log_output);
        assert!(!res1.fast_pass);
        assert!(compiler.latest_pdf_bytes().is_some());

        let doc2 = "\\documentclass{article}\n\\begin{document}\n\\section{Intro}\\label{sec:intro}\nUpdated prose in Section~\\ref{sec:intro}.\n\\end{document}";
        let res2 = compiler.compile(doc2, None, None, None, None, false, false);
        assert!(res2.success, "second compile failed: {}", res2.log_output);
        assert!(res2.fast_pass);
        assert_eq!(res2.pdf_revision, 2);

        // Lazy SyncTeX parsing works on demand
        let sync = compiler.current_synctex();
        assert!(!sync.boxes.is_empty());
    }
}
