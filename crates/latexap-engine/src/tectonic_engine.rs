//! Dual-Mode High-Performance Incremental Tectonic Compiler.
//!
//! 1. **In-Process Embedded Tectonic (`tectonic 0.17.0` crate)**:
//!    Eliminates process creation overhead, reads `main.tex` straight from an in-memory buffer,
//!    reuses `.aux`/`.bbl`/`.toc` intermediates, and switches automatically to single-pass
//!    `PassSetting::Tex` (`reruns = 0`) on prose edits using NEON SIMD `xxh3_64` structural hashing.
//! 2. **Subprocess `tectonic` Fallback & Hard-Kill Engine**:
//!    Supports instant `SIGKILL` termination during rapid typing or infinite TeX macro loops,
//!    and bundles seamlessly inside `LaTeXaP.app/Contents/Resources/tectonic`.

use crate::synctex::{parse_synctex_bytes, parse_synctex_file, SyncTeXIndex};
use once_cell::sync::Lazy;
use parking_lot::Mutex;
use regex::Regex;
use serde::{Deserialize, Serialize};
use std::fs;
use std::io::Read;
use std::path::{Path, PathBuf};
use std::process::{Child, Command, Stdio};
use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::Arc;
use std::time::Instant;
use uuid::Uuid;
use xxhash_rust::xxh3::{xxh3_64, Xxh3};

static LINE_NUM_RE: Lazy<Regex> =
    Lazy::new(|| Regex::new(r"(?:^l\.(\d+)\s|on input line (\d+)|main\.tex:(\d+):)").unwrap());

#[derive(Debug, Clone, Copy, Serialize, Deserialize, PartialEq, Eq)]
pub enum EngineBackendMode {
    /// Prefer in-process Tectonic library when compiled in, falling back to subprocess binary if needed.
    Auto,
    /// Link and run `tectonic` directly in-process (zero process spawn overhead).
    InProcess,
    /// Spawn bundled/system `tectonic` executable (supports instant `SIGKILL` mid-pass).
    Subprocess,
}

impl Default for EngineBackendMode {
    fn default() -> Self {
        Self::Auto
    }
}

impl EngineBackendMode {
    pub fn label(self) -> &'static str {
        match self {
            Self::Auto => "Auto (In-Process Tectonic)",
            Self::InProcess => "In-Process Library",
            Self::Subprocess => "Subprocess Binary",
        }
    }
}

#[derive(Debug, Clone, Copy, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "lowercase")]
pub enum DiagnosticSeverity {
    Error,
    Warning,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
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
    pub used_in_process: bool,
    pub log_output: String,
    pub diagnostics: Vec<LaTeXDiagnostic>,
    pub duration_ms: u64,
    pub engine_description: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct EngineInfo {
    pub in_process_compiled: bool,
    pub binary_path: Option<String>,
    pub active_mode: EngineBackendMode,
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
    synctex_bytes: Option<Arc<Vec<u8>>>,
    synctex_path: Option<PathBuf>,
    synctex_revision_parsed: Option<u64>,
    cached_synctex: Arc<SyncTeXIndex>,
}

pub struct TectonicCompiler {
    workspace_dir: PathBuf,
    generation: AtomicU64,
    mode: Mutex<EngineBackendMode>,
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
            std::env::temp_dir().join(format!("latexap-rust-ws-{}", Uuid::new_v4()));
        let _ = fs::create_dir_all(&workspace_dir);
        Self {
            workspace_dir,
            generation: AtomicU64::new(0),
            mode: Mutex::new(EngineBackendMode::Auto),
            active_child: Mutex::new(None),
            compile_mutex: Mutex::new(()),
            state: Mutex::new(IncrementalBuildState::default()),
        }
    }

    pub fn set_mode(&self, mode: EngineBackendMode) {
        *self.mode.lock() = mode;
    }

    pub fn mode(&self) -> EngineBackendMode {
        *self.mode.lock()
    }

    pub fn engine_info(&self, resource_dir: Option<&Path>) -> EngineInfo {
        EngineInfo {
            in_process_compiled: cfg!(feature = "in-process-tectonic"),
            binary_path: locate_tectonic_binary(resource_dir).map(|p| p.display().to_string()),
            active_mode: self.mode(),
        }
    }

    pub fn cancel_active_process(&self) {
        if let Some(child_arc) = self.active_child.lock().take() {
            let _ = child_arc.lock().kill();
        }
    }

    pub fn bump_generation_and_cancel(&self) -> u64 {
        let gen = self.generation.fetch_add(1, Ordering::SeqCst) + 1;
        self.cancel_active_process();
        gen
    }

    pub fn latest_pdf_bytes(&self) -> Option<Arc<Vec<u8>>> {
        self.state.lock().latest_pdf_bytes.clone()
    }

    pub fn current_revision(&self) -> u64 {
        self.state.lock().pdf_revision
    }

    /// Lazily parses and caches `main.synctex.gz` (from RAM buffer or mmap disk) on demand.
    pub fn current_synctex(&self) -> Arc<SyncTeXIndex> {
        let (ram_bytes, path_opt, rev) = {
            let guard = self.state.lock();
            let rev = guard.pdf_revision;
            if guard.synctex_revision_parsed == Some(rev) {
                return guard.cached_synctex.clone();
            }
            (
                guard.synctex_bytes.clone(),
                guard.synctex_path.clone(),
                rev,
            )
        };

        let parsed = if let Some(bytes) = ram_bytes {
            parse_synctex_bytes(&bytes).unwrap_or_default()
        } else if let Some(path) = path_opt.as_deref().filter(|p| p.is_file()) {
            parse_synctex_file(path).unwrap_or_default()
        } else {
            SyncTeXIndex::default()
        };

        let arc = Arc::new(parsed);
        let mut guard = self.state.lock();
        if guard.pdf_revision == rev {
            guard.cached_synctex = arc.clone();
            guard.synctex_revision_parsed = Some(rev);
        }
        arc
    }

    #[allow(clippy::too_many_arguments)]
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
        let my_gen = self.bump_generation_and_cancel();
        self.compile_for_generation(
            my_gen,
            source,
            bib_content,
            document_dir,
            resource_dir,
            fonts_dir,
            force_full,
            draft_mode,
        )
    }

    #[allow(clippy::too_many_arguments)]
    pub fn compile_for_generation(
        &self,
        my_gen: u64,
        source: &str,
        bib_content: Option<&str>,
        document_dir: Option<&Path>,
        resource_dir: Option<&Path>,
        fonts_dir: Option<&Path>,
        force_full: bool,
        draft_mode: bool,
    ) -> CompileResult {
        let started = Instant::now();
        let _serialize_guard = self.compile_mutex.lock();

        if self.generation.load(Ordering::SeqCst) != my_gen {
            return self.cancelled_result(started, "Cancelled".to_string());
        }

        let build_dir = &self.workspace_dir;
        if let Err(e) = fs::create_dir_all(build_dir) {
            return self.error_result(started, format!("Failed to prepare build dir: {e}"));
        }

        let effective_source = if draft_mode {
            apply_draft_class_option(source)
        } else {
            source.to_string()
        };

        let effective_bib = resolve_bib_content(bib_content, document_dir);
        let preamble_h = compute_preamble_hash(&effective_source, draft_mode);
        let bib_h = xxh3_64(effective_bib.as_deref().unwrap_or("").trim().as_bytes());
        let structure_h = compute_structure_hash(&effective_source);
        let doc_dir_owned = document_dir.map(Path::to_path_buf);

        let (preamble_changed, bib_changed, structure_changed, doc_dir_changed, prev_ok) = {
            let guard = self.state.lock();
            (
                guard.preamble_hash != Some(preamble_h),
                guard.bib_hash != Some(bib_h),
                guard.structure_hash != Some(structure_h),
                guard.document_dir != doc_dir_owned,
                guard.last_succeeded,
            )
        };

        if force_full || preamble_changed || doc_dir_changed {
            clean_auxiliary_files(build_dir, "main");
        }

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

        let aux_exists = build_dir.join("main.aux").is_file();
        let can_fast_pass = !force_full
            && prev_ok
            && aux_exists
            && !preamble_changed
            && !bib_changed
            && !structure_changed
            && !doc_dir_changed;
        let use_only_cached = prev_ok && !preamble_changed;

        let chosen_mode = self.mode();
        let try_in_process = matches!(
            chosen_mode,
            EngineBackendMode::Auto | EngineBackendMode::InProcess
        ) && cfg!(feature = "in-process-tectonic");

        if try_in_process {
            #[cfg(feature = "in-process-tectonic")]
            {
                let mut used_fast = can_fast_pass;
                let mut ip_res = run_in_process_tectonic(
                    &effective_source,
                    build_dir,
                    document_dir,
                    fonts_dir,
                    used_fast,
                    use_only_cached,
                );

                if !ip_res.success
                    && (used_fast || use_only_cached)
                    && self.generation.load(Ordering::SeqCst) == my_gen
                {
                    used_fast = false;
                    ip_res = run_in_process_tectonic(
                        &effective_source,
                        build_dir,
                        document_dir,
                        fonts_dir,
                        false,
                        false,
                    );
                }

                if self.generation.load(Ordering::SeqCst) != my_gen {
                    return self.cancelled_result(
                        started,
                        "Tectonic 0.17.0 (In-Process)".to_string(),
                    );
                }

                // If in-process succeeded or user explicitly pinned InProcess, finalize immediately
                if ip_res.success || chosen_mode == EngineBackendMode::InProcess || locate_tectonic_binary(resource_dir).is_none() {
                    let diagnostics = parse_diagnostics(&ip_res.combined_log);
                    let mut guard = self.state.lock();
                    if ip_res.success {
                        guard.preamble_hash = Some(preamble_h);
                        guard.bib_hash = Some(bib_h);
                        guard.structure_hash = Some(structure_h);
                        guard.document_dir = doc_dir_owned;
                        guard.last_succeeded = true;
                        guard.pdf_revision += 1;
                        guard.latest_pdf_bytes = ip_res.pdf_bytes.map(Arc::new);
                        guard.synctex_bytes = ip_res.synctex_bytes.map(Arc::new);
                        guard.synctex_path = ip_res.synctex_disk_path;
                        guard.synctex_revision_parsed = None;
                    } else {
                        guard.last_succeeded = false;
                    }

                    let has_synctex = ip_res.success
                        && (guard.synctex_bytes.is_some() || guard.synctex_path.is_some());

                    return CompileResult {
                        success: ip_res.success,
                        cancelled: false,
                        pdf_revision: guard.pdf_revision,
                        has_pdf: ip_res.success,
                        has_synctex,
                        fast_pass: ip_res.success && used_fast,
                        used_in_process: true,
                        log_output: ip_res.combined_log,
                        diagnostics,
                        duration_ms: started.elapsed().as_millis() as u64,
                        engine_description: "Tectonic 0.17.0 (In-Process)".to_string(),
                    };
                }
            }
        }

        // Subprocess Tectonic execution path
        let Some(tectonic_bin) = locate_tectonic_binary(resource_dir) else {
            return self.error_result(
                started,
                "Tectonic engine binary not found and in-process engine unavailable.".to_string(),
            );
        };

        let engine_desc = format!("Tectonic CLI ({})", tectonic_bin.display());
        let main_tex = build_dir.join("main.tex");
        if let Err(e) = fs::write(&main_tex, &effective_source) {
            return self.error_result(started, format!("Failed to write main.tex: {e}"));
        }

        let mut used_fast_pass = can_fast_pass;
        let mut run_res = self.invoke_tectonic_subprocess(
            &tectonic_bin,
            build_dir,
            &main_tex,
            document_dir,
            fonts_dir,
            used_fast_pass,
            use_only_cached,
            my_gen,
        );

        if let Ok((ref status, _, ref stderr)) = run_res {
            if self.generation.load(Ordering::SeqCst) != my_gen {
                return self.cancelled_result(started, engine_desc);
            }
            if !status.success()
                && (use_only_cached || used_fast_pass)
                && should_retry_full_compile(stderr)
            {
                used_fast_pass = false;
                run_res = self.invoke_tectonic_subprocess(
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
            return self.cancelled_result(started, engine_desc);
        }

        match run_res {
            Ok((status, stdout, stderr)) => {
                let tex_log = fs::read_to_string(build_dir.join("main.log")).unwrap_or_default();
                let mut combined_log =
                    String::with_capacity(stdout.len() + stderr.len() + tex_log.len() + 64);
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

                let mut guard = self.state.lock();
                if success {
                    guard.preamble_hash = Some(preamble_h);
                    guard.bib_hash = Some(bib_h);
                    guard.structure_hash = Some(structure_h);
                    guard.document_dir = doc_dir_owned;
                    guard.last_succeeded = true;
                    guard.pdf_revision += 1;
                    guard.latest_pdf_bytes = pdf_bytes.map(Arc::new);
                    guard.synctex_bytes = None;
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
                    used_in_process: false,
                    log_output: combined_log,
                    diagnostics,
                    duration_ms: started.elapsed().as_millis() as u64,
                    engine_description: engine_desc,
                }
            }
            Err(e) => self.error_result(started, format!("Failed to launch Tectonic: {e}")),
        }
    }

    #[allow(clippy::too_many_arguments)]
    fn invoke_tectonic_subprocess(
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
        #[cfg(windows)]
        {
            use std::os::windows::process::CommandExt;
            const CREATE_NO_WINDOW: u32 = 0x0800_0000;
            cmd.creation_flags(CREATE_NO_WINDOW);
        }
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

        if let Some(doc_dir) = document_dir.filter(|d| is_valid_search_dir(d)) {
            cmd.arg("-Z")
                .arg(format!("search-path={}", doc_dir.display()));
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

        let mut child = cmd.spawn()?;
        let mut stdout_pipe = child.stdout.take();
        let mut stderr_pipe = child.stderr.take();

        let shared_child = Arc::new(Mutex::new(child));
        {
            let mut slot = self.active_child.lock();
            if self.generation.load(Ordering::SeqCst) != my_gen {
                let _ = shared_child.lock().kill();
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

        let status = shared_child.lock().wait()?;
        {
            let mut slot = self.active_child.lock();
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

    fn cancelled_result(&self, started: Instant, engine_description: String) -> CompileResult {
        CompileResult {
            success: false,
            cancelled: true,
            pdf_revision: self.current_revision(),
            has_pdf: false,
            has_synctex: false,
            fast_pass: false,
            used_in_process: false,
            log_output: String::new(),
            diagnostics: Vec::new(),
            duration_ms: started.elapsed().as_millis() as u64,
            engine_description,
        }
    }

    fn error_result(&self, started: Instant, msg: String) -> CompileResult {
        CompileResult {
            success: false,
            cancelled: false,
            pdf_revision: self.current_revision(),
            has_pdf: false,
            has_synctex: false,
            fast_pass: false,
            used_in_process: false,
            log_output: msg.clone(),
            diagnostics: vec![LaTeXDiagnostic {
                severity: DiagnosticSeverity::Error,
                line: None,
                message: msg,
            }],
            duration_ms: started.elapsed().as_millis() as u64,
            engine_description: "Unavailable".to_string(),
        }
    }
}

#[cfg(feature = "in-process-tectonic")]
struct InProcessOutcome {
    success: bool,
    pdf_bytes: Option<Vec<u8>>,
    synctex_bytes: Option<Vec<u8>>,
    synctex_disk_path: Option<PathBuf>,
    combined_log: String,
}

#[cfg(feature = "in-process-tectonic")]
#[derive(Default)]
struct CapturingStatusBackend {
    messages: String,
}

#[cfg(feature = "in-process-tectonic")]
impl tectonic::status::StatusBackend for CapturingStatusBackend {
    fn report(
        &mut self,
        kind: tectonic::status::MessageKind,
        args: std::fmt::Arguments,
        err: Option<&tectonic::Error>,
    ) {
        use std::fmt::Write;
        let prefix = match kind {
            tectonic::status::MessageKind::Note => "note: ",
            tectonic::status::MessageKind::Warning => "warning: ",
            tectonic::status::MessageKind::Error => "error: ",
        };
        let _ = writeln!(&mut self.messages, "{prefix}{args}");
        if let Some(e) = err {
            let _ = writeln!(&mut self.messages, "  caused by: {e}");
        }
    }

    fn dump_error_logs(&mut self, output: &[u8]) {
        self.messages.push_str(&String::from_utf8_lossy(output));
        self.messages.push('\n');
    }
}

#[cfg(feature = "in-process-tectonic")]
fn run_in_process_tectonic(
    effective_source: &str,
    build_dir: &Path,
    document_dir: Option<&Path>,
    fonts_dir: Option<&Path>,
    fast_pass: bool,
    only_cached: bool,
) -> InProcessOutcome {
    use tectonic::config::PersistentConfig;
    use tectonic::driver::{OutputFormat, PassSetting, ProcessingSessionBuilder};
    use tectonic::unstable_opts::UnstableOptions;

    if let Some(fdir) = fonts_dir {
        // Expose managed fonts folder (`~/Library/Application Support/LaTeXaP/Fonts`) to XeTeX/fontconfig
        std::env::set_var("OSFONTDIR", fdir);
    }

    let mut status = CapturingStatusBackend::default();
    let config = match PersistentConfig::open(false) {
        Ok(c) => c,
        Err(e) => {
            return InProcessOutcome {
                success: false,
                pdf_bytes: None,
                synctex_bytes: None,
                synctex_disk_path: None,
                combined_log: format!("error: failed to open Tectonic config: {e}"),
            };
        }
    };

    let bundle = match config.default_bundle(only_cached) {
        Ok(b) => b,
        Err(e) => {
            return InProcessOutcome {
                success: false,
                pdf_bytes: None,
                synctex_bytes: None,
                synctex_disk_path: None,
                combined_log: format!("error: failed to load Tectonic bundle: {e}"),
            };
        }
    };

    let format_cache_path = match config.format_cache_path() {
        Ok(p) => p,
        Err(e) => {
            return InProcessOutcome {
                success: false,
                pdf_bytes: None,
                synctex_bytes: None,
                synctex_disk_path: None,
                combined_log: format!("error: failed to resolve format cache path: {e}"),
            };
        }
    };

    let mut extra_paths = Vec::new();
    if let Some(doc_dir) = document_dir.filter(|d| is_valid_search_dir(d)) {
        extra_paths.push(doc_dir.to_path_buf());
    }
    let temp_figs = std::env::temp_dir().join("LaTeXaP-TempFigures");
    if is_valid_search_dir(&temp_figs) {
        extra_paths.push(temp_figs);
    }
    if let Some(fdir) = fonts_dir.filter(|d| is_valid_search_dir(d)) {
        extra_paths.push(fdir.to_path_buf());
    }

    let mut unstables = UnstableOptions::default();
    unstables.extra_search_paths = extra_paths;

    let mut sb = ProcessingSessionBuilder::default();
    sb.bundle(bundle)
        .primary_input_buffer(effective_source.as_bytes())
        .tex_input_name("main.tex")
        .filesystem_root(build_dir)
        .output_dir(build_dir)
        .format_name("latex")
        .format_cache_path(format_cache_path)
        .keep_intermediates(true)
        .keep_logs(true)
        .synctex(true)
        .print_stdout(false)
        .output_format(OutputFormat::Pdf)
        .unstables(unstables);

    if fast_pass {
        sb.pass(PassSetting::Tex).reruns(0);
    } else {
        sb.pass(PassSetting::Default);
    }

    let mut sess = match sb.create(&mut status) {
        Ok(s) => s,
        Err(e) => {
            return InProcessOutcome {
                success: false,
                pdf_bytes: None,
                synctex_bytes: None,
                synctex_disk_path: None,
                combined_log: format!("{}\nerror: {e}", status.messages),
            };
        }
    };

    let run_ok = sess.run(&mut status).is_ok();
    let mut mem_files = sess.into_file_data();

    let tex_log = mem_files
        .remove("main.log")
        .map(|f| String::from_utf8_lossy(&f.data).into_owned())
        .or_else(|| fs::read_to_string(build_dir.join("main.log")).ok())
        .unwrap_or_default();

    let mut combined_log = status.messages;
    if !tex_log.trim().is_empty() {
        combined_log.push_str("\n--- TeX Transcript (main.log) ---\n");
        combined_log.push_str(&tex_log);
    }

    let pdf_bytes = mem_files
        .remove("main.pdf")
        .map(|f| f.data)
        .or_else(|| fs::read(build_dir.join("main.pdf")).ok());

    let synctex_bytes = mem_files.remove("main.synctex.gz").map(|f| f.data);
    let synctex_disk_path = {
        let p = build_dir.join("main.synctex.gz");
        if p.is_file() {
            Some(p)
        } else {
            None
        }
    };

    let success = run_ok && pdf_bytes.as_ref().is_some_and(|b| !b.is_empty());

    InProcessOutcome {
        success,
        pdf_bytes,
        synctex_bytes,
        synctex_disk_path,
        combined_log,
    }
}

pub fn locate_tectonic_binary(resource_dir: Option<&Path>) -> Option<PathBuf> {
    let bin_name = if cfg!(windows) {
        "tectonic.exe"
    } else {
        "tectonic"
    };

    if let Some(res_dir) = resource_dir {
        for rel in [
            bin_name,
            if cfg!(windows) {
                "bin/tectonic.exe"
            } else {
                "bin/tectonic"
            },
            if cfg!(windows) {
                "resources/bin/tectonic.exe"
            } else {
                "resources/bin/tectonic"
            },
        ] {
            let cand = res_dir.join(rel);
            if cand.is_file() {
                return Some(cand);
            }
        }
    }

    // Check bundled binary relative to current executable across Windows, macOS, and Linux layouts:
    // - Windows: `<exe_dir>\tectonic.exe` or `<exe_dir>\resources\bin\tectonic.exe`
    // - macOS:   `<exe_dir>/../Resources/tectonic`
    // - Linux:   `<exe_dir>/tectonic` or `<exe_dir>/../lib/latexap/tectonic`
    if let Ok(exe) = std::env::current_exe() {
        if let Some(exe_dir) = exe.parent() {
            for rel in [
                bin_name,
                "../Resources/tectonic",
                "resources/tectonic.exe",
                "resources/bin/tectonic.exe",
                "../lib/latexap/tectonic",
            ] {
                let cand = exe_dir.join(rel);
                if cand.is_file() {
                    return Some(cand);
                }
            }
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
            let candidate = dir.join(bin_name);
            if candidate.is_file() {
                return Some(candidate);
            }
        }
    }

    #[cfg(not(windows))]
    for cand in [
        "/opt/homebrew/bin/tectonic",
        "/usr/local/bin/tectonic",
        "/usr/bin/tectonic",
    ] {
        let p = PathBuf::from(cand);
        if p.is_file() {
            return Some(p);
        }
    }

    None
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

pub fn strip_tex_comment(line: &str) -> &str {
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

/// NEON SIMD `xxh3_64` preamble hash (comment-stripped).
pub fn compute_preamble_hash(source: &str, draft_mode: bool) -> u64 {
    let mut hasher = Xxh3::new();
    hasher.update(&[draft_mode as u8]);
    let preamble = match source.find("\\begin{document}") {
        Some(idx) => &source[..idx],
        None => source,
    };
    for line in preamble.lines() {
        let clean = strip_tex_comment(line).trim();
        if !clean.is_empty() {
            hasher.update(clean.as_bytes());
            hasher.update(b"\n");
        }
    }
    hasher.digest()
}

/// NEON SIMD `xxh3_64` structural cross-reference hash so we know when a single-pass
/// `PassSetting::Tex` (`reruns = 0`) build is guaranteed to preserve accurate references.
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

    let mut hasher = Xxh3::new();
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
                let token_end = tail
                    .find('}')
                    .map(|idx| idx + 1)
                    .unwrap_or_else(|| tail.len().min(96));
                hasher.update(tail[..token_end].trim().as_bytes());
                hasher.update(b"\n");
                search_from = pos + token_end.max(1);
            } else {
                search_from = pos + 1;
            }
        }
    }
    hasher.digest()
}

/// Injects `[draft]` into `\documentclass` on the exact same line (zero added newlines)
/// so diagnostic line numbers and SyncTeX coordinates stay 100% identical.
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
            let mut line_num = extract_line_number(trimmed);

            for lookahead in lines.iter().skip(i + 1).take(4) {
                if line_num.is_none() {
                    line_num = extract_line_number(lookahead.trim());
                }
                if msg.len() < 160 && lookahead.trim().starts_with("l.") {
                    msg.push_str(" — ");
                    msg.push_str(lookahead.trim());
                    break;
                }
            }

            if !msg.is_empty()
                && !msg.starts_with("halted on potentially-recoverable error")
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
            let line_num = extract_line_number(trimmed);
            let msg = trimmed.trim_start_matches("warning:").trim().to_string();
            if !msg.is_empty()
                && !msg.starts_with("Accessing `")
                && !diagnostics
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

fn extract_line_number(text: &str) -> Option<usize> {
    let caps = LINE_NUM_RE.captures(text)?;
    caps.get(1)
        .or_else(|| caps.get(2))
        .or_else(|| caps.get(3))
        .and_then(|m| m.as_str().parse::<usize>().ok())
}
