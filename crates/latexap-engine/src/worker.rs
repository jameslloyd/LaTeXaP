//! Lock-free latest-wins background compilation & CoreGraphics PDF preparation worker.
//!
//! Coalesces rapid keystrokes in an O(1) pending slot so the 120fps `egui` UI thread never
//! blocks on TeX compilation or PDF document parsing, and invokes a zero-latency repaint
//! callback the instant new PDF bytes + page geometries are ready.

use crate::pdf_macos::CoreGraphicsPdf;
use crate::synctex::SyncTeXIndex;
use crate::tectonic_engine::{CompileResult, EngineBackendMode, TectonicCompiler};
use crossbeam_channel::{unbounded, Receiver, Sender};
use parking_lot::{Condvar, Mutex};
use std::path::PathBuf;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::Arc;
use std::thread::{self, JoinHandle};

#[derive(Debug, Clone)]
pub struct CompileRequest {
    pub source: String,
    pub bib_content: Option<String>,
    pub document_dir: Option<PathBuf>,
    pub resource_dir: Option<PathBuf>,
    pub fonts_dir: Option<PathBuf>,
    pub force_full: bool,
    pub draft_mode: bool,
}

#[derive(Clone)]
pub struct CompletedBuild {
    pub result: CompileResult,
    pub pdf: Option<CoreGraphicsPdf>,
    pub synctex: Arc<SyncTeXIndex>,
}

struct PendingSlot {
    pending: Option<(u64, CompileRequest)>,
    shutdown: bool,
}

pub struct BackgroundEngineWorker {
    compiler: Arc<TectonicCompiler>,
    slot: Arc<(Mutex<PendingSlot>, Condvar)>,
    result_rx: Receiver<CompletedBuild>,
    is_compiling: Arc<AtomicBool>,
    handle: Option<JoinHandle<()>>,
}

impl BackgroundEngineWorker {
    pub fn spawn(repaint_callback: Option<Arc<dyn Fn() + Send + Sync>>) -> Self {
        let compiler = Arc::new(TectonicCompiler::new());
        let slot = Arc::new((
            Mutex::new(PendingSlot {
                pending: None,
                shutdown: false,
            }),
            Condvar::new(),
        ));
        let (result_tx, result_rx): (Sender<CompletedBuild>, Receiver<CompletedBuild>) =
            unbounded();
        let is_compiling = Arc::new(AtomicBool::new(false));

        let worker_compiler = compiler.clone();
        let worker_slot = slot.clone();
        let worker_busy = is_compiling.clone();

        let handle = thread::Builder::new()
            .name("latexap-tectonic-worker".to_string())
            .spawn(move || {
                loop {
                    let (gen, req) = {
                        let (lock, cvar) = &*worker_slot;
                        let mut guard = lock.lock();
                        while guard.pending.is_none() && !guard.shutdown {
                            cvar.wait(&mut guard);
                        }
                        if guard.shutdown {
                            break;
                        }
                        guard.pending.take().unwrap()
                    };

                    worker_busy.store(true, Ordering::SeqCst);
                    if let Some(ref cb) = repaint_callback {
                        cb();
                    }

                    let res = worker_compiler.compile_for_generation(
                        gen,
                        &req.source,
                        req.bib_content.as_deref(),
                        req.document_dir.as_deref(),
                        req.resource_dir.as_deref(),
                        req.fonts_dir.as_deref(),
                        req.force_full,
                        req.draft_mode,
                    );

                    if !res.cancelled {
                        let pdf = if res.success {
                            worker_compiler
                                .latest_pdf_bytes()
                                .and_then(|bytes| CoreGraphicsPdf::from_arc_bytes(bytes).ok())
                        } else {
                            None
                        };
                        let synctex = if res.success {
                            worker_compiler.current_synctex()
                        } else {
                            Arc::new(SyncTeXIndex::default())
                        };

                        let _ = result_tx.send(CompletedBuild {
                            result: res,
                            pdf,
                            synctex,
                        });
                    }

                    worker_busy.store(false, Ordering::SeqCst);
                    if let Some(ref cb) = repaint_callback {
                        cb();
                    }
                }
            })
            .expect("failed to spawn latexap-tectonic-worker thread");

        Self {
            compiler,
            slot,
            result_rx,
            is_compiling,
            handle: Some(handle),
        }
    }

    /// Enqueues a build in O(1), overwriting any unstarted stale request and immediately
    /// killing any in-flight subprocess Tectonic pass.
    pub fn submit(&self, req: CompileRequest) {
        let gen = self.compiler.bump_generation_and_cancel();
        let (lock, cvar) = &*self.slot;
        let mut guard = lock.lock();
        guard.pending = Some((gen, req));
        cvar.notify_one();
    }

    pub fn cancel(&self) {
        let _ = self.compiler.bump_generation_and_cancel();
        let (lock, _) = &*self.slot;
        lock.lock().pending = None;
    }

    pub fn poll_latest(&self) -> Option<CompletedBuild> {
        let mut latest = None;
        while let Ok(msg) = self.result_rx.try_recv() {
            latest = Some(msg);
        }
        latest
    }

    pub fn is_compiling(&self) -> bool {
        self.is_compiling.load(Ordering::SeqCst)
    }

    pub fn set_mode(&self, mode: EngineBackendMode) {
        self.compiler.set_mode(mode);
    }

    pub fn mode(&self) -> EngineBackendMode {
        self.compiler.mode()
    }

    pub fn compiler(&self) -> &Arc<TectonicCompiler> {
        &self.compiler
    }
}

impl Drop for BackgroundEngineWorker {
    fn drop(&mut self) {
        self.cancel();
        {
            let (lock, cvar) = &*self.slot;
            lock.lock().shutdown = true;
            cvar.notify_all();
        }
        if let Some(h) = self.handle.take() {
            let _ = h.join();
        }
    }
}
