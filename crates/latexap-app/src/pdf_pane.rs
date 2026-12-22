//! Native CoreGraphics -> Metal (`wgpu`) GPU PDF Preview Pane
//! with viewport-culled Retina page rasterization, LRU VRAM texture caching,
//! trackpad pinch-to-zoom, Fit-to-Width, and Bidirectional SyncTeX (`Cmd-Click` / Double-Click + Follow Cursor).

use crate::state::{to_color32, PdfTextureCacheKey, StudioApp};
use latexap_core::themes::EditorColorPalette;

impl StudioApp {
    pub fn render_pdf_pane(&mut self, ui: &mut egui::Ui) {
        let pal = self.settings.theme.palette();

        // 1. PDF Preview Header Bar (matching original LaTeXaP Studio pane header)
        ui.horizontal(|ui| {
            let (icon_rect, _) = ui.allocate_exact_size(egui::vec2(15.0, 15.0), egui::Sense::hover());
            crate::vector_icons::paint_icon(
                ui.painter(),
                icon_rect,
                crate::vector_icons::RibbonIcon::DocRichText,
                to_color32(EditorColorPalette::SUCCESS_TEAL),
            );
            ui.label(egui::RichText::new("Live PDF Preview").strong());
            ui.label(
                egui::RichText::new("(⌘-Click in PDF to jump to source line)")
                    .small()
                    .weak(),
            );

            ui.with_layout(egui::Layout::right_to_left(egui::Align::Center), |ui| {
                if ui.small_button("+").on_hover_text("Zoom In (Opt+Cmd++)").clicked() {
                    self.pdf_fit_to_width = false;
                    self.pdf_zoom = (self.pdf_zoom + 0.15).min(4.0);
                }
                let zoom_badge = if self.pdf_fit_to_width {
                    format!("Fit ({:.0}%)", self.pdf_zoom * 100.0)
                } else {
                    format!("{:.0}%", self.pdf_zoom * 100.0)
                };
                if ui
                    .small_button(zoom_badge)
                    .on_hover_text("Click to snap Fit-to-Width (Opt+Cmd+0)")
                    .clicked()
                {
                    self.pdf_fit_to_width = true;
                }
                if ui.small_button("−").on_hover_text("Zoom Out (Opt+Cmd+-)").clicked() {
                    self.pdf_fit_to_width = false;
                    self.pdf_zoom = (self.pdf_zoom - 0.15).max(0.25);
                }
            });
        });

        ui.separator();

        // Handle macOS trackpad pinch-to-zoom when pointer hovers over PDF pane
        if ui.rect_contains_pointer(ui.available_rect_before_wrap()) {
            let zoom_delta = ui.input(|i| i.zoom_delta());
            if (zoom_delta - 1.0).abs() > 0.001 {
                self.pdf_fit_to_width = false;
                self.pdf_zoom = (self.pdf_zoom * zoom_delta).clamp(0.25, 4.0);
            }
        }

        let Some(pdf) = self.current_pdf.clone() else {
            ui.centered_and_justified(|ui| {
                if self.engine_worker.is_compiling() {
                    ui.horizontal(|ui| {
                        ui.spinner();
                        ui.label("Typesetting LaTeX3 manuscript via embedded Tectonic...");
                    });
                } else {
                    ui.label("Press ▶ Compile (Cmd+B) to render PDF preview.");
                }
            });
            return;
        };

        let avail_width = (ui.available_width() - 28.0).max(160.0);
        if self.pdf_fit_to_width {
            if let Some(first) = pdf.pages().first() {
                self.pdf_zoom = (avail_width / first.width_pt.max(1.0)).clamp(0.25, 4.0);
            }
        }

        let effective_zoom = self.pdf_zoom.clamp(0.25, 4.0);
        let ppp = ui.ctx().pixels_per_point().max(1.0);
        let pdf_revision = self
            .latest_compile
            .as_ref()
            .map(|c| c.pdf_revision)
            .unwrap_or(1);
        let quantized_scale = ((effective_zoom * ppp) * 20.0).round().max(4.0) as u32;
        let raster_scale = (quantized_scale as f32) / 20.0;

        let canvas_bg = if pal.is_light {
            egui::Color32::from_rgb(0xE2, 0xE8, 0xF0)
        } else {
            egui::Color32::from_rgb(0x0B, 0x0E, 0x14)
        };

        let mut backward_jump_line: Option<usize> = None;

        egui::Frame::NONE.fill(canvas_bg).show(ui, |ui| {
            egui::ScrollArea::both()
                .id_salt("pdf_preview_scroll")
                .auto_shrink([false, false])
                .show(ui, |ui| {
                    ui.vertical_centered(|ui| {
                        ui.add_space(12.0);

                        for page in pdf.pages() {
                            let disp_size = egui::vec2(
                                page.width_pt * effective_zoom,
                                page.height_pt * effective_zoom,
                            );
                            let (page_rect, resp) =
                                ui.allocate_exact_size(disp_size, egui::Sense::click());

                            // Drop shadow + crisp white page card
                            ui.painter().rect_filled(
                                page_rect.translate(egui::vec2(0.0, 2.0)),
                                2.0,
                                egui::Color32::from_black_alpha(55),
                            );
                            ui.painter()
                                .rect_filled(page_rect, 1.0, egui::Color32::WHITE);

                            // Viewport culling: only rasterize & upload Metal textures for visible pages!
                            if ui.is_rect_visible(page_rect) {
                                let key = PdfTextureCacheKey {
                                    revision: pdf_revision,
                                    page_number: page.page_number,
                                    quantized_scale,
                                };

                                if !self.pdf_textures.contains(&key) {
                                    if let Ok(raster) =
                                        pdf.render_page(page.page_number, raster_scale, 4096)
                                    {
                                        self.telemetry.last_pdf_raster_micros =
                                            raster.render_micros;
                                        let img = egui::ColorImage::from_rgba_premultiplied(
                                            [
                                                raster.width_px as usize,
                                                raster.height_px as usize,
                                            ],
                                            &raster.rgba_premultiplied,
                                        );
                                        let tex = ui.ctx().load_texture(
                                            format!(
                                                "pdf_rev{}_p{}_s{}",
                                                pdf_revision, page.page_number, quantized_scale
                                            ),
                                            img,
                                            egui::TextureOptions::LINEAR,
                                        );
                                        self.pdf_textures.put(key, tex);
                                    }
                                }

                                if let Some(tex) = self.pdf_textures.get(&key) {
                                    ui.painter().image(
                                        tex.id(),
                                        page_rect,
                                        egui::Rect::from_min_max(
                                            egui::pos2(0.0, 0.0),
                                            egui::pos2(1.0, 1.0),
                                        ),
                                        egui::Color32::WHITE,
                                    );
                                }
                            }

                            // Forward SyncTeX highlight pulse & auto-scroll
                            let mut clear_sync = false;
                            if let Some(ref mut hl) = self.sync_highlight {
                                if hl.target.page == page.page_number {
                                    let elapsed_ms = hl.triggered_at.elapsed().as_millis() as f32;
                                    if elapsed_ms < 2400.0 {
                                        let fade = (1.0 - (elapsed_ms / 2400.0)).clamp(0.0, 1.0);
                                        let sx = page_rect.width() / page.width_pt.max(1.0);
                                        let sy = page_rect.height() / page.height_pt.max(1.0);
                                        let box_rect = egui::Rect::from_min_size(
                                            egui::pos2(
                                                page_rect.min.x + hl.target.x * sx,
                                                page_rect.min.y + hl.target.y * sy,
                                            ),
                                            egui::vec2(
                                                (hl.target.width * sx).max(24.0),
                                                (hl.target.height * sy).max(14.0),
                                            ),
                                        );

                                        if hl.request_scroll {
                                            hl.request_scroll = false;
                                            ui.scroll_to_rect(box_rect, Some(egui::Align::Center));
                                        }

                                        let fill = egui::Color32::from_rgba_unmultiplied(
                                            38,
                                            166,
                                            154,
                                            (88.0 * fade) as u8,
                                        );
                                        let border = egui::Color32::from_rgba_unmultiplied(
                                            0,
                                            137,
                                            123,
                                            (235.0 * fade) as u8,
                                        );
                                        ui.painter().rect_filled(box_rect, 3.0, fill);
                                        ui.painter().rect_stroke(
                                            box_rect,
                                            3.0,
                                            egui::Stroke::new(2.0, border),
                                            egui::StrokeKind::Outside,
                                        );
                                        ui.ctx().request_repaint_after(
                                            std::time::Duration::from_millis(32),
                                        );
                                    } else {
                                        clear_sync = true;
                                    }
                                }
                            }
                            if clear_sync {
                                self.sync_highlight = None;
                            }

                            // Backward SyncTeX: Cmd-Click or Double-Click anywhere on rendered PDF page
                            let cmd_held = ui.input(|i| i.modifiers.command);
                            if (resp.clicked() && cmd_held) || resp.double_clicked() {
                                if let Some(ptr) = resp.interact_pointer_pos() {
                                    let x_pt = ((ptr.x - page_rect.min.x)
                                        / page_rect.width().max(1.0))
                                        * page.width_pt;
                                    let y_pt = ((ptr.y - page_rect.min.y)
                                        / page_rect.height().max(1.0))
                                        * page.height_pt;
                                    if let Some(src_line) = self.current_synctex.backward_lookup(
                                        page.page_number,
                                        x_pt,
                                        y_pt,
                                    ) {
                                        backward_jump_line = Some(src_line as usize);
                                    }
                                }
                            }

                            resp.on_hover_text(format!(
                                "Page {} of {} — Cmd-Click or Double-Click to jump to LaTeX source line",
                                page.page_number,
                                pdf.page_count()
                            ));

                            ui.add_space(14.0);
                        }
                    });
                });
        });

        self.telemetry.cached_gpu_pages = self.pdf_textures.len();

        if let Some(line) = backward_jump_line {
            self.jump_editor_to_line(line);
            self.show_toast(format!("SyncTeX → Jumped to source line {line}"));
        }
    }
}
