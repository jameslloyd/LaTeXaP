#[cfg(any(not(target_os = "macos"), test))]
pub mod pdf_hayro;
#[cfg(target_os = "macos")]
pub mod pdf_macos;
pub mod synctex;
pub mod tectonic_engine;
pub mod worker;

use serde::{Deserialize, Serialize};

#[derive(Debug, Clone, Copy, Serialize, Deserialize)]
pub struct PdfPageGeometry {
    /// 1-based page number.
    pub page_number: u32,
    /// Display width in 72-DPI PDF points (after page rotation).
    pub width_pt: f32,
    /// Display height in 72-DPI PDF points (after page rotation).
    pub height_pt: f32,
    pub rotation_deg: i32,
}

#[derive(Debug, Clone)]
pub struct RasterizedPdfPage {
    pub page_number: u32,
    pub width_px: u32,
    pub height_px: u32,
    pub width_pt: f32,
    pub height_pt: f32,
    /// Premultiplied RGBA pixels (`len == width_px * height_px * 4`), ready for `egui::ColorImage::from_rgba_premultiplied`.
    pub rgba_premultiplied: Vec<u8>,
    pub render_micros: u64,
}

#[cfg(target_os = "macos")]
pub use pdf_macos::CoreGraphicsPdf;
#[cfg(not(target_os = "macos"))]
pub use pdf_hayro::HayroPdf as CoreGraphicsPdf;

pub use synctex::{SyncTeXBox, SyncTeXIndex};
pub use tectonic_engine::{
    apply_draft_class_option, compute_preamble_hash, compute_structure_hash,
    locate_tectonic_binary, parse_diagnostics, strip_tex_comment, CompileResult,
    DiagnosticSeverity, EngineBackendMode, EngineInfo, LaTeXDiagnostic, TectonicCompiler,
};
pub use worker::{BackgroundEngineWorker, CompileRequest, CompletedBuild};

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn full_pipeline_tectonic_to_pdf_backends_and_synctex() {
        let compiler = TectonicCompiler::new();
        let doc1 = r#"\documentclass{article}
\begin{document}
\section{High Performance Rust}\label{sec:rust}
Hello from embedded Tectonic and cross-platform SIMD PDF rendering in Section~\ref{sec:rust}!
\end{document}
"#;
        let res1 = compiler.compile(doc1, None, None, None, None, false, false);
        assert!(
            res1.success,
            "First compile failed ({}): {}",
            res1.engine_description, res1.log_output
        );
        #[cfg(feature = "in-process-tectonic")]
        assert!(res1.used_in_process, "Expected in-process Tectonic execution");

        let pdf_bytes = compiler
            .latest_pdf_bytes()
            .expect("Expected compiled PDF bytes in RAM");

        // 1. Verify active OS PDF backend (`CoreGraphics` on macOS, `hayro` on Windows/Linux)
        let os_pdf = CoreGraphicsPdf::from_arc_bytes(pdf_bytes.clone())
            .expect("Native PDF backend failed to open PDF");
        assert_eq!(os_pdf.page_count(), 1);

        let raster = os_pdf
            .render_page(1, 2.0, 4096)
            .expect("Native PDF rasterization failed");
        assert!(raster.width_px > 1000 && raster.height_px > 1400);

        let mid_byte = (raster.height_px as usize / 2) * (raster.width_px as usize * 4);
        let top_dark_pixels = raster.rgba_premultiplied[..mid_byte]
            .chunks_exact(4)
            .filter(|px| px[0] < 128 && px[1] < 128 && px[2] < 128)
            .count();
        assert!(
            top_dark_pixels > 200,
            "Expected crisp dark text pixels in top half of rendered page, got {top_dark_pixels}"
        );

        // 2. Also verify pure-Rust `hayro` SIMD PDF rasterizer directly (even when running tests on macOS!)
        let hayro_pdf = pdf_hayro::HayroPdf::from_arc_bytes(pdf_bytes)
            .expect("Pure-Rust hayro PDF parser failed to open Tectonic PDF");
        assert_eq!(hayro_pdf.page_count(), 1);
        let hayro_raster = hayro_pdf
            .render_page(1, 2.0, 4096)
            .expect("Pure-Rust hayro PDF rasterizer failed");
        assert!(hayro_raster.width_px > 1000 && hayro_raster.height_px > 1400);
        let hayro_mid =
            (hayro_raster.height_px as usize / 2) * (hayro_raster.width_px as usize * 4);
        let hayro_dark_pixels = hayro_raster.rgba_premultiplied[..hayro_mid]
            .chunks_exact(4)
            .filter(|px| px[0] < 128 && px[1] < 128 && px[2] < 128)
            .count();
        assert!(
            hayro_dark_pixels > 200,
            "Expected crisp dark text pixels from hayro rasterizer, got {hayro_dark_pixels}"
        );

        // 3. Verify incremental single-pass fast rebuild (`PassSetting::Tex` / `reruns = 0`)
        let doc2 = r#"\documentclass{article}
\begin{document}
\section{High Performance Rust}\label{sec:rust}
Updated prose paragraph in single-pass incremental mode in Section~\ref{sec:rust}!
\end{document}
"#;
        let res2 = compiler.compile(doc2, None, None, None, None, false, false);
        assert!(res2.success, "Incremental compile failed: {}", res2.log_output);
        assert!(res2.fast_pass, "Expected fast single-pass incremental compile");
        assert_eq!(res2.pdf_revision, 2);

        // 4. Verify bidirectional SyncTeX lookup from compiled output
        let sync = compiler.current_synctex();
        assert!(!sync.is_empty(), "Expected non-empty SyncTeX index");
        let fwd = sync.forward_lookup(4).expect("Expected forward SyncTeX box");
        assert_eq!(fwd.page, 1);
        let back = sync
            .backward_lookup(1, fwd.x + 8.0, fwd.y + 4.0)
            .expect("Expected backward SyncTeX line");
        assert!((3..=5).contains(&back), "Unexpected backward line: {back}");
    }
}
