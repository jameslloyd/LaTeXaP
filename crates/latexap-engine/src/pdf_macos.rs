//! Native macOS CoreGraphics (`CGPDFDocument`) high-speed vector PDF rasterizer.
//!
//! Links directly to Apple's `CoreGraphics.framework` and `CoreFoundation.framework`
//! with zero external shared-library dependencies, supporting multi-threaded Retina
//! page rasterization via `rayon` directly into premultiplied RGBA GPU texture buffers.

use crate::{PdfPageGeometry, RasterizedPdfPage};
use rayon::prelude::*;
use std::ffi::c_void;
use std::sync::Arc;
use std::time::Instant;

#[repr(C)]
#[derive(Debug, Clone, Copy)]
struct CGPoint {
    x: f64,
    y: f64,
}

#[repr(C)]
#[derive(Debug, Clone, Copy)]
struct CGSize {
    width: f64,
    height: f64,
}

#[repr(C)]
#[derive(Debug, Clone, Copy)]
struct CGRect {
    origin: CGPoint,
    size: CGSize,
}

type CFAllocatorRef = *const c_void;
type CFDataRef = *const c_void;
type CFTypeRef = *const c_void;
type CGDataProviderRef = *mut c_void;
type CGPDFDocumentRef = *mut c_void;
type CGPDFPageRef = *mut c_void;
type CGColorSpaceRef = *mut c_void;
type CGContextRef = *mut c_void;

const K_CGPDF_MEDIA_BOX: i32 = 0;
const K_CGPDF_CROP_BOX: i32 = 1;
// kCGImageAlphaPremultipliedLast (1) | kCGBitmapByteOrder32Big (4 << 12) => RGBA bytes in memory
const K_CGBITMAP_RGBA_PREMULTIPLIED: u32 = 1 | (4 << 12);
const K_CG_INTERPOLATION_HIGH: i32 = 3;

#[link(name = "CoreFoundation", kind = "framework")]
extern "C" {
    fn CFDataCreate(allocator: CFAllocatorRef, bytes: *const u8, length: isize) -> CFDataRef;
    fn CFRelease(cf: CFTypeRef);
}

#[link(name = "CoreGraphics", kind = "framework")]
extern "C" {
    fn CGDataProviderCreateWithCFData(data: CFDataRef) -> CGDataProviderRef;
    fn CGDataProviderRelease(provider: CGDataProviderRef);

    fn CGPDFDocumentCreateWithProvider(provider: CGDataProviderRef) -> CGPDFDocumentRef;
    fn CGPDFDocumentRelease(document: CGPDFDocumentRef);
    fn CGPDFDocumentGetNumberOfPages(document: CGPDFDocumentRef) -> usize;
    fn CGPDFDocumentGetPage(document: CGPDFDocumentRef, page_number: usize) -> CGPDFPageRef;

    fn CGPDFPageGetBoxRect(page: CGPDFPageRef, box_type: i32) -> CGRect;
    fn CGPDFPageGetRotationAngle(page: CGPDFPageRef) -> i32;

    fn CGColorSpaceCreateDeviceRGB() -> CGColorSpaceRef;
    fn CGColorSpaceRelease(space: CGColorSpaceRef);

    fn CGBitmapContextCreate(
        data: *mut c_void,
        width: usize,
        height: usize,
        bits_per_component: usize,
        bytes_per_row: usize,
        space: CGColorSpaceRef,
        bitmap_info: u32,
    ) -> CGContextRef;
    fn CGContextRelease(c: CGContextRef);

    fn CGContextSetRGBFillColor(c: CGContextRef, red: f64, green: f64, blue: f64, alpha: f64);
    fn CGContextFillRect(c: CGContextRef, rect: CGRect);
    fn CGContextSetInterpolationQuality(c: CGContextRef, quality: i32);
    fn CGContextSetAllowsAntialiasing(c: CGContextRef, allows: bool);
    fn CGContextSetShouldAntialias(c: CGContextRef, should: bool);
    fn CGContextSetAllowsFontSmoothing(c: CGContextRef, allows: bool);
    fn CGContextSetShouldSmoothFonts(c: CGContextRef, should: bool);
    fn CGContextSaveGState(c: CGContextRef);
    fn CGContextRestoreGState(c: CGContextRef);
    fn CGContextTranslateCTM(c: CGContextRef, tx: f64, ty: f64);
    fn CGContextScaleCTM(c: CGContextRef, sx: f64, sy: f64);
    fn CGContextRotateCTM(c: CGContextRef, angle: f64);
    fn CGContextDrawPDFPage(c: CGContextRef, page: CGPDFPageRef);
}

struct ScopedPdfDoc(CGPDFDocumentRef);

impl Drop for ScopedPdfDoc {
    fn drop(&mut self) {
        if !self.0.is_null() {
            unsafe { CGPDFDocumentRelease(self.0) };
        }
    }
}

impl ScopedPdfDoc {
    fn from_bytes(bytes: &[u8]) -> Result<Self, String> {
        if bytes.is_empty() {
            return Err("Empty PDF buffer.".to_string());
        }
        unsafe {
            let cf_data = CFDataCreate(std::ptr::null(), bytes.as_ptr(), bytes.len() as isize);
            if cf_data.is_null() {
                return Err("CFDataCreate failed for PDF bytes.".to_string());
            }
            let provider = CGDataProviderCreateWithCFData(cf_data);
            CFRelease(cf_data);
            if provider.is_null() {
                return Err("CGDataProviderCreateWithCFData failed.".to_string());
            }
            let doc = CGPDFDocumentCreateWithProvider(provider);
            CGDataProviderRelease(provider);
            if doc.is_null() {
                return Err("CGPDFDocumentCreateWithProvider failed (invalid PDF).".to_string());
            }
            Ok(Self(doc))
        }
    }
}

/// Thread-safe (`Clone + Send + Sync`) handle to an in-memory PDF backed by CoreGraphics.
#[derive(Debug, Clone)]
pub struct CoreGraphicsPdf {
    bytes: Arc<Vec<u8>>,
    pages: Arc<Vec<PdfPageGeometry>>,
}

impl CoreGraphicsPdf {
    pub fn from_arc_bytes(bytes: Arc<Vec<u8>>) -> Result<Self, String> {
        let doc = ScopedPdfDoc::from_bytes(&bytes)?;
        let count = unsafe { CGPDFDocumentGetNumberOfPages(doc.0) };
        let mut pages = Vec::with_capacity(count);

        for idx in 1..=count {
            let page_ref = unsafe { CGPDFDocumentGetPage(doc.0, idx) };
            if page_ref.is_null() {
                continue;
            }
            let box_rect = effective_page_box(page_ref);
            let rot = unsafe { CGPDFPageGetRotationAngle(page_ref) }.rem_euclid(360);
            let (w_pt, h_pt) = if rot == 90 || rot == 270 {
                (box_rect.size.height as f32, box_rect.size.width as f32)
            } else {
                (box_rect.size.width as f32, box_rect.size.height as f32)
            };
            pages.push(PdfPageGeometry {
                page_number: idx as u32,
                width_pt: w_pt.max(1.0),
                height_pt: h_pt.max(1.0),
                rotation_deg: rot,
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

    /// Rasterizes a single 1-based page at `pixels_per_pdf_point` (e.g. `zoom * retina_ppp`).
    /// Automatically clamps maximum pixel dimension to `max_dim_px` (e.g. `4096`) to stay within Metal texture limits.
    pub fn render_page(
        &self,
        page_1_based: u32,
        pixels_per_pdf_point: f32,
        max_dim_px: u32,
    ) -> Result<RasterizedPdfPage, String> {
        let started = Instant::now();
        let doc = ScopedPdfDoc::from_bytes(&self.bytes)?;
        let page_ref = unsafe { CGPDFDocumentGetPage(doc.0, page_1_based as usize) };
        if page_ref.is_null() {
            return Err(format!("PDF page {page_1_based} out of range."));
        }

        let crop = effective_page_box(page_ref);
        let rot = unsafe { CGPDFPageGetRotationAngle(page_ref) }.rem_euclid(360);
        let (disp_w_pt, disp_h_pt) = if rot == 90 || rot == 270 {
            (crop.size.height, crop.size.width)
        } else {
            (crop.size.width, crop.size.height)
        };

        let max_dim = max_dim_px.max(256) as f64;
        let requested_scale = (pixels_per_pdf_point as f64).clamp(0.2, 10.0);
        let max_allowed_scale = (max_dim / disp_w_pt.max(disp_h_pt).max(1.0)).min(10.0);
        let scale = requested_scale.min(max_allowed_scale);

        let width_px = ((disp_w_pt * scale).round() as usize).max(1);
        let height_px = ((disp_h_pt * scale).round() as usize).max(1);
        let bytes_per_row = width_px * 4;
        let mut buffer = vec![255u8; bytes_per_row * height_px];

        unsafe {
            let color_space = CGColorSpaceCreateDeviceRGB();
            if color_space.is_null() {
                return Err("CGColorSpaceCreateDeviceRGB failed.".to_string());
            }
            let ctx = CGBitmapContextCreate(
                buffer.as_mut_ptr() as *mut c_void,
                width_px,
                height_px,
                8,
                bytes_per_row,
                color_space,
                K_CGBITMAP_RGBA_PREMULTIPLIED,
            );
            CGColorSpaceRelease(color_space);
            if ctx.is_null() {
                return Err("CGBitmapContextCreate failed.".to_string());
            }

            // Fill crisp white paper background
            CGContextSetRGBFillColor(ctx, 1.0, 1.0, 1.0, 1.0);
            CGContextFillRect(
                ctx,
                CGRect {
                    origin: CGPoint { x: 0.0, y: 0.0 },
                    size: CGSize {
                        width: width_px as f64,
                        height: height_px as f64,
                    },
                },
            );

            CGContextSetInterpolationQuality(ctx, K_CG_INTERPOLATION_HIGH);
            CGContextSetAllowsAntialiasing(ctx, true);
            CGContextSetShouldAntialias(ctx, true);
            CGContextSetAllowsFontSmoothing(ctx, true);
            CGContextSetShouldSmoothFonts(ctx, true);

            CGContextSaveGState(ctx);
            let sx = (width_px as f64) / disp_w_pt.max(1.0);
            let sy = (height_px as f64) / disp_h_pt.max(1.0);
            CGContextScaleCTM(ctx, sx, sy);

            match rot {
                90 => {
                    CGContextTranslateCTM(ctx, 0.0, disp_h_pt);
                    CGContextRotateCTM(ctx, -std::f64::consts::FRAC_PI_2);
                }
                180 => {
                    CGContextTranslateCTM(ctx, disp_w_pt, disp_h_pt);
                    CGContextRotateCTM(ctx, std::f64::consts::PI);
                }
                270 => {
                    CGContextTranslateCTM(ctx, disp_w_pt, 0.0);
                    CGContextRotateCTM(ctx, std::f64::consts::FRAC_PI_2);
                }
                _ => {}
            }
            CGContextTranslateCTM(ctx, -crop.origin.x, -crop.origin.y);
            CGContextDrawPDFPage(ctx, page_ref);
            CGContextRestoreGState(ctx);
            CGContextRelease(ctx);
        }

        Ok(RasterizedPdfPage {
            page_number: page_1_based,
            width_px: width_px as u32,
            height_px: height_px as u32,
            width_pt: disp_w_pt as f32,
            height_pt: disp_h_pt as f32,
            rgba_premultiplied: buffer,
            render_micros: started.elapsed().as_micros() as u64,
        })
    }

    /// Rasterizes a batch of 1-based page numbers in parallel across Apple Silicon cores via `rayon`.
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

fn effective_page_box(page_ref: CGPDFPageRef) -> CGRect {
    unsafe {
        let crop = CGPDFPageGetBoxRect(page_ref, K_CGPDF_CROP_BOX);
        if crop.size.width > 1.0 && crop.size.height > 1.0 {
            crop
        } else {
            CGPDFPageGetBoxRect(page_ref, K_CGPDF_MEDIA_BOX)
        }
    }
}
