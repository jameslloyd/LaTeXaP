#![cfg_attr(all(windows, not(debug_assertions)), windows_subsystem = "windows")]
//! Native Rust Multi-Platform (`eframe` + `wgpu` on Metal / DirectX 12 / Vulkan) LaTeXaP Studio entrypoint.

mod editor_pane;
#[cfg(target_os = "macos")]
mod macos_menu;
mod menu_commands;
mod modals;
mod panels;
mod pdf_pane;
mod ribbon;
mod state;
mod vector_icons;

use crate::{
    menu_commands::MenuCommand,
    state::{ActiveBuffer, StudioApp},
};
use std::time::Instant;

impl eframe::App for StudioApp {
    fn save(&mut self, storage: &mut dyn eframe::Storage) {
        eframe::set_value(storage, "latexap_rust_settings", &self.settings);
    }

    fn raw_input_hook(&mut self, ctx: &egui::Context, raw_input: &mut egui::RawInput) {
        while let Ok(cmd) = self.menu_rx.try_recv() {
            match cmd {
                MenuCommand::Cut
                | MenuCommand::Copy
                | MenuCommand::Paste
                | MenuCommand::SelectAll => {
                    // Ensure the active code editor receives focus if no other text field is focused
                    if ctx.memory(|m| m.focused().is_none()) {
                        let editor_id = egui::Id::unique(match self.active_buffer {
                            ActiveBuffer::MainTex => "latexap_main_tex_editor",
                            ActiveBuffer::ReferencesBib => "latexap_bib_editor",
                        });
                        ctx.memory_mut(|m| m.request_focus(editor_id));
                    }
                    match cmd {
                        MenuCommand::Cut => raw_input.events.push(egui::Event::Cut),
                        MenuCommand::Copy => raw_input.events.push(egui::Event::Copy),
                        MenuCommand::Paste => {
                            if let Ok(mut cb) = arboard::Clipboard::new() {
                                if let Ok(text) = cb.get_text() {
                                    let normalized = text.replace("\r\n", "\n");
                                    if !normalized.is_empty() {
                                        raw_input.events.push(egui::Event::Paste(normalized));
                                    }
                                }
                            }
                        }
                        MenuCommand::SelectAll => {
                            raw_input.events.push(egui::Event::Key {
                                key: egui::Key::A,
                                physical_key: Some(egui::Key::A),
                                pressed: true,
                                repeat: false,
                                modifiers: egui::Modifiers::COMMAND,
                            });
                        }
                        _ => {}
                    }
                }
                other => self.pending_menu_commands.push(other),
            }
        }
    }

    fn ui(&mut self, ui: &mut egui::Ui, _frame: &mut eframe::Frame) {
        self.frame_started_at = Instant::now();
        let ctx = ui.ctx().clone();
        let is_light = self.settings.theme.is_light();
        let surface_bg = if is_light {
            egui::Color32::WHITE
        } else {
            egui::Color32::from_rgb(0x16, 0x1B, 0x28)
        };
        let panel_bg = if is_light {
            egui::Color32::from_rgb(0xF8, 0xFA, 0xFC)
        } else {
            egui::Color32::from_rgb(0x11, 0x16, 0x22)
        };
        let border_col = if is_light {
            egui::Color32::from_rgb(0xE2, 0xE8, 0xF0)
        } else {
            egui::Color32::from_rgb(0x28, 0x31, 0x46)
        };

        // 0. Dispatch top menu bar commands (`File`, `Edit`, `Typeset & LaTeX3`, `View`, `GitHub`, `Help`)
        self.process_pending_menu_commands(&ctx);

        // 1. Poll background Tectonic compiler, PDF rasterizer ready state, and async Git/CrossRef/LLM tasks
        self.poll_async_messages(&ctx);

        // 2. Dispatch global shortcuts (`Cmd/Ctrl+B`, `Cmd/Ctrl+S`, `Shift+Cmd/Ctrl+N`, etc.)
        self.handle_global_shortcuts(&ctx);

        // 2b. Compact In-Window Top Application Menu Bar on Windows & Linux (macOS uses native AppKit NSMenu)
        #[cfg(not(target_os = "macos"))]
        egui::Panel::top("latexap_win_linux_menubar")
            .exact_size(24.0)
            .frame(
                egui::Frame::NONE
                    .fill(panel_bg)
                    .inner_margin(egui::Margin::symmetric(8, 2))
                    .stroke(egui::Stroke::new(1.0, border_col)),
            )
            .show(ui, |ui| {
                crate::menu_commands::render_cross_platform_menubar(ui, &self.menu_tx);
            });

        // 3. Outer Top 2-Tier Office/Studio Ribbon Panel (edge-to-edge zero outer padding)
        egui::Panel::top("latexap_ribbon_panel")
            .frame(egui::Frame::NONE)
            .show(ui, |ui| {
                self.render_ribbon(ui);
            });

        // 4. Outer Bottom Classic Office Status Bar
        egui::Panel::bottom("latexap_status_bar_panel")
            .exact_size(26.0)
            .frame(
                egui::Frame::NONE
                    .fill(surface_bg)
                    .inner_margin(egui::Margin::symmetric(10, 3))
                    .stroke(egui::Stroke::new(1.0, border_col)),
            )
            .show(ui, |ui| {
                self.render_status_bar(ui);
            });

        // 5. Collapsible Left Sidebar (Outline, Packages, Snippets, BibTeX, Fonts, GitHub Projects, Templates)
        let mut sidebar_open = self.show_sidebar;
        egui::Panel::left("latexap_left_sidebar")
            .resizable(true)
            .default_size(250.0)
            .size_range(180.0..=420.0)
            .frame(
                egui::Frame::NONE
                    .fill(panel_bg)
                    .inner_margin(egui::Margin::symmetric(8, 6))
                    .stroke(egui::Stroke::new(1.0, border_col)),
            )
            .show_collapsible(ui, &mut sidebar_open, |ui| {
                self.render_left_sidebar(ui);
            });
        self.show_sidebar = sidebar_open;

        // 6. Collapsible Right Native GPU PDF Preview
        let mut pdf_open = self.show_pdf_preview;
        egui::Panel::right("latexap_right_pdf_pane")
            .resizable(true)
            .default_size(580.0)
            .size_range(260.0..=1400.0)
            .frame(
                egui::Frame::NONE
                    .fill(surface_bg)
                    .inner_margin(egui::Margin::symmetric(6, 5))
                    .stroke(egui::Stroke::new(1.0, border_col)),
            )
            .show_collapsible(ui, &mut pdf_open, |ui| {
                self.render_pdf_pane(ui);
            });
        self.show_pdf_preview = pdf_open;

        // 7. Collapsible Bottom Console Drawer (Diagnostics + 1-Click Auto-Fix, Expl3 Linter, Pre-Flight, Suggestions, Transcript, Perf HUD)
        let prev_console = self.show_console;
        let mut console_open = prev_console;
        egui::Panel::bottom("latexap_bottom_console")
            .resizable(true)
            .default_size(185.0)
            .size_range(110.0..=460.0)
            .frame(
                egui::Frame::NONE
                    .fill(panel_bg)
                    .inner_margin(egui::Margin::symmetric(10, 6))
                    .stroke(egui::Stroke::new(1.0, border_col)),
            )
            .show_collapsible(ui, &mut console_open, |ui| {
                self.render_console_drawer(ui);
            });
        if self.show_console == prev_console {
            self.show_console = console_open;
        }

        // 8. Central High-Performance Syntax-Highlighted LaTeX3 / BibTeX Editor
        egui::CentralPanel::default()
            .frame(
                egui::Frame::NONE
                    .fill(surface_bg)
                    .inner_margin(egui::Margin::symmetric(6, 5)),
            )
            .show(ui, |ui| {
                self.render_editor_pane(ui);
            });

        // 9. Floating Studio Modals
        self.render_modals(&ctx);

        self.telemetry.last_frame_ms = self.frame_started_at.elapsed().as_secs_f32() * 1000.0;
    }
}

fn load_app_icon() -> Option<egui::IconData> {
    let png_bytes = include_bytes!("../../../Resources/AppIcon-1024.png");
    eframe::icon_data::from_png_bytes(png_bytes).ok()
}

fn main() -> eframe::Result {
    let title = if cfg!(target_os = "macos") {
        "LaTeXaP — Native Rust & Metal LaTeX3 Studio"
    } else {
        "LaTeXaP — Native Rust LaTeX3 Studio"
    };
    let mut viewport = egui::ViewportBuilder::default()
        .with_title(title)
        .with_inner_size([1440.0, 900.0])
        .with_min_inner_size([960.0, 620.0]);

    if let Some(icon) = load_app_icon() {
        viewport = viewport.with_icon(std::sync::Arc::new(icon));
    }

    let options = eframe::NativeOptions {
        viewport,
        ..Default::default()
    };

    eframe::run_native(
        "LaTeXaP",
        options,
        Box::new(|cc| Ok(Box::new(StudioApp::new(cc)))),
    )
}
