//! Pure-Rust SIMD vector PDF rasterizer for Windows & Linux powered by `hayro` (`vello_cpu`).
//!
//! Zero C/C++ `.dll` or `.so` dependencies, `#![forbid(unsafe_code)]`, and multi-threaded
//! `rayon` page rasterization directly into premultiplied RGBA8 GPU texture buffers.

#![forbid(unsafe_code)]

use crate::{PdfPageGeometry, RasterizedPdfPage};
use hayro::{
    hayro_interpret::InterpreterSettings,
    hayro_syntax::Pdf,
    vello_cpu::color::palette::css::WHITE,
    PixmapSettings, RenderCache, RenderSettings,
};
use rayon::prelude::*;
use std::sync::Arc;
use std::time::Instant;

/// Thread-safe (`Clone + Send + Sync`) handle to an in-memory PDF backed by pure-Rust `hayro` (`vello_cpu` SIMD).
#[derive(Debug, Clone)]
pub struct HayroPdf {
    bytes: Arc<Vec<u8>>,
    pages: Arc<Vec<PdfPageGeometry>>,
}

impl HayroPdf {
    pub fn from_arc_bytes(bytes: Arc<Vec<u8>>) -> Result<Self, String> {
        if bytes.is_empty() {
            return Err("Empty PDF buffer.".to_string());
        }
        let pdf = Pdf::new(bytes.clone())
            .map_err(|e| format!("Failed to parse PDF document via hayro: {e:?}"))?;
        let pdf_pages = pdf.pages();
        let mut pages = Vec::with_capacity(pdf_pages.len());

        for (idx, page) in pdf_pages.iter().enumerate() {
            let (w_pt, h_pt) = page.render_dimensions();
            pages.push(PdfPageGeometry {
                page_number: (idx + 1) as u32,
                width_pt: w_pt.max(1.0),
                height_pt: h_pt.max(1.0),
                rotation_deg: 0,
            });
        }

        Ok(Self {
            bytes,
            pages: Arc::new(pages),
        })
    }

    #[inline]
    pub fn page_count(&self) -> usize {
        self.pages.len()
    }

    #[inline]
    pub fn pages(&self) -> &[PdfPageGeometry] {
        &self.pages
    }

    #[inline]
    pub fn raw_bytes(&self) -> &Arc<Vec<u8>> {
        &self.bytes
    }

    /// Rasterizes a single 1-based page at `pixels_per_pdf_point` (e.g. `zoom * screen_ppp`),
    /// clamping maximum pixel dimension to `max_dim_px` (e.g. `4096`) to stay within GPU texture limits.
    pub fn render_page(
        &self,
        page_1_based: u32,
        pixels_per_pdf_point: f32,
        max_dim_px: u32,
    ) -> Result<RasterizedPdfPage, String> {
        let started = Instant::now();
        if page_1_based == 0 {
            return Err("PDF page number must be 1-based.".to_string());
        }
        let pdf = Pdf::new(self.bytes.clone())
            .map_err(|e| format!("Failed to parse PDF document via hayro: {e:?}"))?;
        let pdf_pages = pdf.pages();
        let page = pdf_pages
            .get((page_1_based - 1) as usize)
            .ok_or_else(|| format!("PDF page {page_1_based} out of range."))?;

        let (disp_w_pt, disp_h_pt) = page.render_dimensions();
        let max_dim = max_dim_px.max(256).min(16_384) as f32;
        let requested_scale = pixels_per_pdf_point.clamp(0.2, 10.0);
        let max_allowed_scale = (max_dim / disp_w_pt.max(disp_h_pt).max(1.0)).min(10.0);
        let scale = requested_scale.min(max_allowed_scale);

        let cache = RenderCache::new();
        let pixmap = hayro::render(
            page,
            &cache,
            &InterpreterSettings::default(),
            &RenderSettings::default(),
            &PixmapSettings {
                x_scale: scale,
                y_scale: scale,
                bg_color: WHITE,
            },
        );

        let width_px = pixmap.width() as u32;
        let height_px = pixmap.height() as u32;
        let rgba_premultiplied = pixmap.data_as_u8_slice().to_vec();

        Ok(RasterizedPdfPage {
            page_number: page_1_based,
            width_px,
            height_px,
            width_pt: disp_w_pt,
            height_pt: disp_h_pt,
            rgba_premultiplied,
            render_micros: started.elapsed().as_micros() as u64,
        })
    }

    /// Rasterizes a batch of 1-based page numbers in parallel across CPU cores via `rayon`.
    pub fn render_pages_parallel(
        &self,
        page_numbers: &[u32],
        pixels_per_pdf_point: f32,
        max_dim_px: u32,
    ) -> Vec<Result<RasterizedPdfPage, String>> {
        page_numbers
            .par_iter()
            .map(|&page| self.render_page(page, pixels_per_pdf_point, max_dim_px))
            .collect()
    }
}
