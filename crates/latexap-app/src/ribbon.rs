//! 1:1 Native Rust & Metal port of `RibbonToolbarView.swift`:
//! - Two-tier surface hierarchy (top borderless Tab Strip with 2.5px Indigo capsule underline + recessed lower Ribbon Deck)
//! - Tall `58×48` (`7px` radius) vertical Icon-Over-Label Office cards rendered with crisp SF-Symbol vector geometry
//! - True Microsoft Office Split Buttons (`New ▾`, `Export ▾`), Dropdown Popup Cards (`egui::Popup::menu`),
//!   floating top-right capsule badges, 48px vertical group dividers, and centered uppercase group titles.

use crate::state::{
    clamp_char_boundary, to_color32, ActiveBuffer, ConsoleTab, InlineBarMode, RibbonTab,
    SidebarTab, StudioApp, VisualToolTab,
};
use crate::vector_icons::{paint_chevron_down, paint_icon, RibbonIcon};
use egui::{
    pos2, vec2, Align, Align2, Color32, CornerRadius, FontId, Id, Layout, Popup, Rect, Response,
    RichText, Sense, Stroke, StrokeKind, Ui,
};
use latexap_core::{
    academic::{BibEntry, PreflightSeverity},
    find_spell::SpellLanguage,
    templates::{
        apply_biblatex_style, insert_in_preamble, BibliographyStylePreset, CTAN_FONT_PRESETS,
        STARTER_TEMPLATES,
    },
    themes::{EditorColorPalette, EditorTheme},
};
use latexap_engine::{DiagnosticSeverity, EngineBackendMode};
use latexap_workspace::git_repo::SyncStateKind;

#[derive(Clone, Copy)]
struct RibbonPalette {
    is_light: bool,
    tab_strip_bg: Color32,
    deck_bg: Color32,
    border: Color32,
    text_primary: Color32,
    text_muted: Color32,
    group_caption: Color32,
    hover_bg: Color32,
    hover_border: Color32,
    brand_accent: Color32,
    teal: Color32,
    green: Color32,
    amber: Color32,
    red: Color32,
    blue: Color32,
}

impl RibbonPalette {
    fn for_theme(is_light: bool) -> Self {
        if is_light {
            Self {
                is_light: true,
                tab_strip_bg: Color32::from_rgb(0xFF, 0xFF, 0xFF),
                deck_bg: Color32::from_rgb(0xF3, 0xF6, 0xFA),
                border: Color32::from_rgb(0xE2, 0xE8, 0xF0),
                text_primary: Color32::from_rgb(0x0F, 0x17, 0x2A),
                text_muted: Color32::from_rgb(0x47, 0x55, 0x69),
                group_caption: Color32::from_rgb(0x64, 0x74, 0x8B),
                hover_bg: Color32::from_rgba_unmultiplied(15, 23, 42, 16),
                hover_border: Color32::from_rgb(0xCB, 0xD5, 0xE1),
                brand_accent: Color32::from_rgb(0x39, 0x49, 0xAB),
                teal: Color32::from_rgb(0x00, 0x89, 0x7B),
                green: Color32::from_rgb(0x16, 0xA3, 0x4A),
                amber: Color32::from_rgb(0xD9, 0x77, 0x06),
                red: Color32::from_rgb(0xEF, 0x44, 0x44),
                blue: Color32::from_rgb(0x25, 0x63, 0xEB),
            }
        } else {
            Self {
                is_light: false,
                tab_strip_bg: Color32::from_rgb(0x16, 0x1B, 0x28),
                deck_bg: Color32::from_rgb(0x0F, 0x13, 0x1D),
                border: Color32::from_rgb(0x28, 0x31, 0x46),
                text_primary: Color32::from_rgb(0xE2, 0xE8, 0xF0),
                text_muted: Color32::from_rgb(0x94, 0xA3, 0xB8),
                group_caption: Color32::from_rgb(0x64, 0x74, 0x8B),
                hover_bg: Color32::from_rgba_unmultiplied(148, 163, 184, 24),
                hover_border: Color32::from_rgb(0x33, 0x41, 0x55),
                brand_accent: Color32::from_rgb(0x79, 0x86, 0xCB),
                teal: Color32::from_rgb(0x4D, 0xB6, 0xAC),
                green: Color32::from_rgb(0x22, 0xC5, 0x5E),
                amber: Color32::from_rgb(0xF5, 0x9E, 0x0B),
                red: Color32::from_rgb(0xEF, 0x44, 0x44),
                blue: Color32::from_rgb(0x60, 0xA5, 0xFA),
            }
        }
    }
}

#[derive(Clone, Copy)]
enum CardVisualState {
    Normal,
    Prominent,
    Active(Color32),
}

struct RibbonCardSpec<'a> {
    title: &'a str,
    icon: RibbonIcon,
    state: CardVisualState,
    badge: Option<(&'a str, Color32)>,
    has_dropdown: bool,
    disabled: bool,
    tooltip: &'a str,
}

impl RibbonTab {
    const fn icon(self) -> RibbonIcon {
        match self {
            Self::Home => RibbonIcon::TabHome,
            Self::Insert => RibbonIcon::TabInsert,
            Self::Design => RibbonIcon::TabDesign,
            Self::ReviewAndGitHub => RibbonIcon::TabReviewShield,
            Self::View => RibbonIcon::TabViewPanels,
        }
    }
}

impl StudioApp {
    pub fn handle_global_shortcuts(&mut self, ctx: &egui::Context) {
        let mut do_new = false;
        let mut do_wizard = false;
        let mut do_open = false;
        let mut do_save = false;
        let mut do_commit_dialog = false;
        let mut do_export_pdf = false;
        let mut do_export_zip = false;
        let mut do_compile = false;
        let mut do_sync_pdf = false;
        let mut do_toggle_follow = false;
        let mut do_cite = false;
        let mut do_find = false;
        let mut do_replace = false;
        let mut do_comment = false;
        let mut do_spell_bar = false;
        let mut do_toggle_spell = false;
        let mut do_fonts = false;
        let mut do_github = false;
        let mut do_history = false;
        let mut do_toggle_console = false;
        let mut do_toggle_pdf = false;
        let mut do_font_inc = false;
        let mut do_font_dec = false;
        let mut do_zoom_in = false;
        let mut do_zoom_out = false;
        let mut do_zoom_fit = false;
        let mut do_undo = false;
        let mut do_redo = false;
        let mut do_toggle_wrap = false;

        ctx.input_mut(|i| {
            if i.consume_key(egui::Modifiers::COMMAND | egui::Modifiers::SHIFT, egui::Key::N) {
                do_wizard = true;
            } else if i.consume_key(egui::Modifiers::COMMAND, egui::Key::N) {
                do_new = true;
            }
            if i.consume_key(egui::Modifiers::COMMAND, egui::Key::O) {
                do_open = true;
            }
            if i.consume_key(egui::Modifiers::COMMAND | egui::Modifiers::ALT, egui::Key::S) {
                do_commit_dialog = true;
            } else if i.consume_key(egui::Modifiers::COMMAND, egui::Key::S) {
                do_save = true;
            }
            if i.consume_key(
                egui::Modifiers::COMMAND | egui::Modifiers::SHIFT | egui::Modifiers::ALT,
                egui::Key::E,
            ) {
                do_export_zip = true;
            } else if i.consume_key(egui::Modifiers::COMMAND | egui::Modifiers::SHIFT, egui::Key::E)
            {
                do_export_pdf = true;
            }
            if i.consume_key(egui::Modifiers::COMMAND, egui::Key::B) {
                do_compile = true;
            }
            if i.consume_key(egui::Modifiers::COMMAND | egui::Modifiers::SHIFT, egui::Key::J) {
                do_sync_pdf = true;
            }
            if i.consume_key(egui::Modifiers::COMMAND | egui::Modifiers::ALT, egui::Key::J) {
                do_toggle_follow = true;
            }
            if i.consume_key(egui::Modifiers::COMMAND | egui::Modifiers::SHIFT, egui::Key::K) {
                do_cite = true;
            }
            if i.consume_key(egui::Modifiers::COMMAND | egui::Modifiers::SHIFT, egui::Key::F) {
                do_fonts = true;
            } else if i.consume_key(egui::Modifiers::COMMAND | egui::Modifiers::ALT, egui::Key::F) {
                do_replace = true;
            } else if i.consume_key(egui::Modifiers::COMMAND, egui::Key::F) {
                do_find = true;
            }
            if i.consume_key(egui::Modifiers::COMMAND, egui::Key::Slash) {
                do_comment = true;
            }
            if i.consume_key(
                egui::Modifiers::COMMAND | egui::Modifiers::SHIFT,
                egui::Key::Semicolon,
            ) {
                do_spell_bar = true;
            } else if i.consume_key(
                egui::Modifiers::COMMAND | egui::Modifiers::ALT,
                egui::Key::Semicolon,
            ) {
                do_toggle_spell = true;
            }
            if i.consume_key(egui::Modifiers::COMMAND | egui::Modifiers::SHIFT, egui::Key::G) {
                do_github = true;
            }
            if i.consume_key(egui::Modifiers::COMMAND | egui::Modifiers::ALT, egui::Key::H) {
                do_history = true;
            }
            if i.consume_key(egui::Modifiers::COMMAND | egui::Modifiers::SHIFT, egui::Key::L) {
                do_toggle_console = true;
            }
            if i.consume_key(egui::Modifiers::COMMAND | egui::Modifiers::SHIFT, egui::Key::P) {
                do_toggle_pdf = true;
            }
            if i.consume_key(egui::Modifiers::COMMAND | egui::Modifiers::ALT, egui::Key::Plus)
                || i.consume_key(egui::Modifiers::COMMAND | egui::Modifiers::ALT, egui::Key::Equals)
            {
                do_zoom_in = true;
            } else if i.consume_key(egui::Modifiers::COMMAND, egui::Key::Plus)
                || i.consume_key(egui::Modifiers::COMMAND, egui::Key::Equals)
            {
                do_font_inc = true;
            }
            if i.consume_key(egui::Modifiers::COMMAND | egui::Modifiers::ALT, egui::Key::Minus) {
                do_zoom_out = true;
            } else if i.consume_key(egui::Modifiers::COMMAND, egui::Key::Minus) {
                do_font_dec = true;
            }
            if i.consume_key(egui::Modifiers::COMMAND | egui::Modifiers::ALT, egui::Key::Num0) {
                do_zoom_fit = true;
            }
            if i.consume_key(egui::Modifiers::COMMAND | egui::Modifiers::SHIFT, egui::Key::Z) {
                do_redo = true;
            } else if i.consume_key(egui::Modifiers::COMMAND, egui::Key::Z) {
                do_undo = true;
            } else if i.consume_key(egui::Modifiers::ALT, egui::Key::Z) {
                do_toggle_wrap = true;
            }
        });

        if do_toggle_wrap {
            self.settings.word_wrap = !self.settings.word_wrap;
        }

        if do_undo {
            self.undo();
        }
        if do_redo {
            self.redo();
        }

        if do_new {
            self.action_new_blank();
        }
        if do_wizard {
            self.show_paper_wizard = true;
        }
        if do_open {
            self.action_open_file();
        }
        if do_save {
            self.action_save(false);
        }
        if do_commit_dialog {
            self.action_save(true);
        }
        if do_export_pdf {
            self.action_export_pdf();
        }
        if do_export_zip {
            self.show_export_zip_modal = true;
        }
        if do_compile {
            self.trigger_compile(true);
        }
        if do_sync_pdf {
            self.trigger_forward_synctex();
        }
        if do_toggle_follow {
            self.settings.follow_cursor = !self.settings.follow_cursor;
            if self.settings.follow_cursor {
                self.trigger_forward_synctex();
            }
        }
        if do_cite {
            self.show_citation_modal = true;
        }
        if do_find {
            self.inline_bar = if self.inline_bar == InlineBarMode::Find {
                InlineBarMode::Hidden
            } else {
                self.focus_find_input = true;
                InlineBarMode::Find
            };
            self.refresh_find_matches();
        }
        if do_replace {
            self.inline_bar = if self.inline_bar == InlineBarMode::FindReplace {
                InlineBarMode::Hidden
            } else {
                self.focus_find_input = true;
                InlineBarMode::FindReplace
            };
            self.refresh_find_matches();
        }
        if do_comment {
            self.toggle_line_comment();
        }
        if do_spell_bar {
            self.inline_bar = if self.inline_bar == InlineBarMode::SpellCheck {
                InlineBarMode::Hidden
            } else {
                self.settings.spellcheck_enabled = true;
                self.refresh_static_analysis(true);
                InlineBarMode::SpellCheck
            };
        }
        if do_toggle_spell {
            self.settings.spellcheck_enabled = !self.settings.spellcheck_enabled;
            self.refresh_static_analysis(true);
        }
        if do_fonts {
            self.show_font_manager_modal = true;
        }
        if do_github {
            self.show_github_modal = true;
        }
        if do_history {
            self.open_history_modal();
        }
        if do_toggle_console {
            self.show_console = !self.show_console;
        }
        if do_toggle_pdf {
            self.show_pdf_preview = !self.show_pdf_preview;
        }
        if do_font_inc {
            self.settings.editor_font_size = (self.settings.editor_font_size + 1.0).min(24.0);
        }
        if do_font_dec {
            self.settings.editor_font_size = (self.settings.editor_font_size - 1.0).max(10.0);
        }
        if do_zoom_in {
            self.pdf_fit_to_width = false;
            self.pdf_zoom = (self.pdf_zoom + 0.15).min(4.0);
        }
        if do_zoom_out {
            self.pdf_fit_to_width = false;
            self.pdf_zoom = (self.pdf_zoom - 0.15).max(0.25);
        }
        if do_zoom_fit {
            self.pdf_fit_to_width = true;
        }
    }

    pub fn toggle_line_comment(&mut self) {
        self.record_undo_snapshot();
        let buf = match self.active_buffer {
            ActiveBuffer::MainTex => &mut self.tex_source,
            ActiveBuffer::ReferencesBib => &mut self.bib_source,
        };
        let pos = clamp_char_boundary(buf, self.cursor_byte);
        let line_start = buf[..pos].rfind('\n').map(|p| p + 1).unwrap_or(0);
        let line_end = buf[pos..]
            .find('\n')
            .map(|p| pos + p)
            .unwrap_or(buf.len());
        let line = &buf[line_start..line_end];
        let trimmed = line.trim_start();
        let ws_len = line.len() - trimmed.len();
        if let Some(uncommented) = trimmed.strip_prefix("% ") {
            let new_line = format!("{}{uncommented}", &line[..ws_len]);
            buf.replace_range(line_start..line_end, &new_line);
        } else if let Some(uncommented) = trimmed.strip_prefix('%') {
            let new_line = format!("{}{uncommented}", &line[..ws_len]);
            buf.replace_range(line_start..line_end, &new_line);
        } else {
            buf.insert_str(line_start + ws_len, "% ");
        }
        self.on_buffer_mutated();
    }

    pub fn open_history_modal(&mut self) {
        let (Some(conn), Some(proj)) = (self.repo_connection.clone(), self.active_project.clone())
        else {
            self.show_toast("Connect a GitHub project first (Shift+Cmd+G) to browse commit history.");
            return;
        };
        self.show_history_modal = true;
        self.selected_commit_preview = None;
        let tx = self.async_tx.clone();
        std::thread::spawn(move || {
            let res = latexap_workspace::git_repo::list_project_history(&conn, &proj);
            let _ = tx.send(crate::state::AsyncJobMessage::GitHistoryLoaded(res));
        });
    }

    pub fn render_ribbon(&mut self, ui: &mut egui::Ui) {
        let rp = RibbonPalette::for_theme(self.settings.theme.is_light());
        ui.spacing_mut().item_spacing = vec2(0.0, 0.0);

        // Optional Remote Updates / Conflict Banner
        self.render_git_alert_banner(ui, &rp);

        // ====================================================================
        // Tier 1: Top Ribbon Tab Strip (`ribbonTabStrip` in RibbonToolbarView)
        // ====================================================================
        egui::Frame::NONE
            .fill(rp.tab_strip_bg)
            .inner_margin(egui::Margin {
                left: 10,
                right: 10,
                top: 3,
                bottom: 0,
            })
            .show(ui, |ui| {
                ui.horizontal(|ui| {
                    ui.spacing_mut().item_spacing.x = 2.0;

                    for tab in RibbonTab::ALL {
                        let is_active = self.active_ribbon_tab == tab && self.ribbon_expanded;
                        if paint_ribbon_tab_button(ui, tab, is_active, &rp).clicked() {
                            if self.active_ribbon_tab == tab {
                                self.ribbon_expanded = !self.ribbon_expanded;
                            } else {
                                self.active_ribbon_tab = tab;
                                self.ribbon_expanded = true;
                            }
                        }
                    }

                    // Right-aligned Status Capsules, GitHub Repo Pill, and Collapse Chevron
                    ui.with_layout(Layout::right_to_left(Align::Center), |ui| {
                        ui.spacing_mut().item_spacing.x = 8.0;

                        // Collapse / Expand vector chevron (`24×22`)
                        let (chev_rect, chev_resp) =
                            ui.allocate_exact_size(vec2(24.0, 22.0), Sense::click());
                        if chev_resp.hovered() {
                            ui.painter().rect_filled(
                                chev_rect,
                                CornerRadius::same(5),
                                rp.hover_bg,
                            );
                        }
                        paint_chevron_down(
                            ui.painter(),
                            chev_rect.center(),
                            4.5,
                            rp.text_muted,
                            self.ribbon_expanded,
                        );
                        if chev_resp
                            .on_hover_text(if self.ribbon_expanded {
                                "Collapse Ribbon Bar"
                            } else {
                                "Expand Ribbon Bar"
                            })
                            .clicked()
                        {
                            self.ribbon_expanded = !self.ribbon_expanded;
                        }

                        // Active GitHub Repo / Project Capsule Pill
                        if let Some(ref conn) = self.repo_connection {
                            let label = self
                                .active_project
                                .as_ref()
                                .map(|p| format!("{} / {}", conn.repo_name, p.display_name))
                                .unwrap_or_else(|| conn.full_name());
                            let status_col = match self.git_sync_status.state {
                                SyncStateKind::Idle
                                    if self.git_sync_status.ahead == 0
                                        && self.git_sync_status.behind == 0 =>
                                {
                                    rp.green
                                }
                                SyncStateKind::Conflict | SyncStateKind::Failed => rp.red,
                                _ => rp.amber,
                            };
                            if paint_capsule_pill(
                                ui,
                                &label,
                                status_col,
                                rp.hover_bg,
                                rp.border,
                                rp.text_muted,
                            )
                            .on_hover_text(
                                "Active GitHub Repository & Project — click to open Review & GitHub tab",
                            )
                            .clicked()
                            {
                                self.active_ribbon_tab = RibbonTab::ReviewAndGitHub;
                                self.ribbon_expanded = true;
                            }
                        }

                        // Live PDF Ready / Compiling Status Pill (matching original studio bar!)
                        if self.engine_worker.is_compiling() {
                            let _ = paint_capsule_pill(
                                ui,
                                "Compiling LaTeX3...",
                                rp.blue,
                                rp.blue.gamma_multiply(0.14),
                                rp.blue.gamma_multiply(0.38),
                                rp.blue,
                            );
                        } else if let Some(ref res) = self.latest_compile {
                            let pages = self.current_pdf.as_ref().map(|p| p.page_count()).unwrap_or(0);
                            if res.success {
                                let text = format!(
                                    "PDF Ready ({}p • {} ms{})",
                                    pages,
                                    res.duration_ms,
                                    if res.fast_pass { " ⚡" } else { "" }
                                );
                                let _ = paint_capsule_pill(
                                    ui,
                                    &text,
                                    rp.green,
                                    rp.green.gamma_multiply(0.14),
                                    rp.green.gamma_multiply(0.38),
                                    if rp.is_light {
                                        Color32::from_rgb(0x15, 0x80, 0x3D)
                                    } else {
                                        Color32::from_rgb(0x4A, 0xDE, 0x80)
                                    },
                                );
                            } else {
                                let errs = res
                                    .diagnostics
                                    .iter()
                                    .filter(|d| d.severity == DiagnosticSeverity::Error)
                                    .count()
                                    .max(1);
                                let _ = paint_capsule_pill(
                                    ui,
                                    &format!("{errs} TeX Error(s)"),
                                    rp.red,
                                    rp.red.gamma_multiply(0.15),
                                    rp.red.gamma_multiply(0.42),
                                    rp.red,
                                );
                            }
                        }

                        // Transient toast notification
                        if let Some(ref banner) = self.busy_banner {
                            ui.spinner();
                            ui.label(RichText::new(banner).size(11.0).color(rp.text_muted));
                        } else if let Some((ref msg, ts)) = self.status_toast {
                            if ts.elapsed().as_secs() < 4 {
                                ui.label(RichText::new(msg).size(11.0).color(rp.teal));
                            }
                        }
                    });
                });
            });

        // 1px Hairline Border below Tab Strip
        paint_horizontal_hairline(ui, rp.border);

        if !self.ribbon_expanded {
            return;
        }

        // ====================================================================
        // Tier 2: Lower Ribbon Deck (`ribbon-deck` with 58×48 Icon-Over-Label Cards)
        // ====================================================================
        egui::Frame::NONE
            .fill(rp.deck_bg)
            .inner_margin(egui::Margin {
                left: 12,
                right: 12,
                top: 6,
                bottom: 5,
            })
            .show(ui, |ui| {
                egui::ScrollArea::horizontal()
                    .id_salt("office_ribbon_deck_scroll")
                    .scroll_bar_visibility(egui::scroll_area::ScrollBarVisibility::AlwaysHidden)
                    .show(ui, |ui| {
                        ui.horizontal(|ui| {
                            ui.spacing_mut().item_spacing.x = 10.0;
                            match self.active_ribbon_tab {
                                RibbonTab::Home => self.render_deck_home(ui, &rp),
                                RibbonTab::Insert => self.render_deck_insert(ui, &rp),
                                RibbonTab::Design => self.render_deck_design(ui, &rp),
                                RibbonTab::ReviewAndGitHub => self.render_deck_review_github(ui, &rp),
                                RibbonTab::View => self.render_deck_view(ui, &rp),
                            }
                        });
                    });
            });

        paint_horizontal_hairline(ui, rp.border);
    }

    fn render_git_alert_banner(&mut self, ui: &mut egui::Ui, rp: &RibbonPalette) {
        if self.git_sync_status.state == SyncStateKind::Conflict {
            egui::Frame::NONE
                .fill(rp.red.gamma_multiply(0.14))
                .inner_margin(egui::Margin::symmetric(12, 4))
                .show(ui, |ui| {
                    ui.horizontal(|ui| {
                        ui.spacing_mut().item_spacing.x = 8.0;
                        ui.colored_label(
                            rp.red,
                            "Merge Conflict Detected with GitHub — Compilation paused:",
                        );
                        for (label, choice) in [
                            (
                                "Keep My Local Version",
                                latexap_workspace::git_repo::ConflictResolutionChoice::KeepMyLocal,
                            ),
                            (
                                "Use GitHub Version",
                                latexap_workspace::git_repo::ConflictResolutionChoice::UseGitHubVersion,
                            ),
                            (
                                "Keep Both Copies",
                                latexap_workspace::git_repo::ConflictResolutionChoice::KeepBothCopies,
                            ),
                        ] {
                            if ui.small_button(label).clicked() {
                                if let (Some(ref conn), Some(ref proj)) =
                                    (self.repo_connection.clone(), self.active_project.clone())
                                {
                                    if let Ok((st, files)) =
                                        latexap_workspace::git_repo::resolve_merge_conflict(
                                            conn,
                                            proj,
                                            choice,
                                            &self.tex_source,
                                            &self.bib_source,
                                        )
                                    {
                                        self.git_sync_status = st;
                                        self.tex_source = files.main_tex.clone();
                                        self.bib_source = files.bib_content.clone();
                                        self.saved_tex_snapshot = files.main_tex;
                                        self.saved_bib_snapshot = files.bib_content;
                                        self.refresh_static_analysis(true);
                                        self.trigger_compile(true);
                                    }
                                }
                            }
                        }
                    });
                });
            paint_horizontal_hairline(ui, rp.border);
        } else if self.git_sync_status.behind > 0 {
            egui::Frame::NONE
                .fill(rp.blue.gamma_multiply(0.12))
                .inner_margin(egui::Margin::symmetric(12, 4))
                .show(ui, |ui| {
                    ui.horizontal(|ui| {
                        ui.spacing_mut().item_spacing.x = 8.0;
                        ui.colored_label(
                            rp.blue,
                            format!(
                                "{} remote commit(s) available on GitHub.",
                                self.git_sync_status.behind
                            ),
                        );
                        if ui.small_button("Pull & Sync (--autostash)").clicked() {
                            self.trigger_manual_git_sync();
                        }
                    });
                });
            paint_horizontal_hairline(ui, rp.border);
        }
    }

    // ========================================================================
    // 1. HOME TAB (`File` | `Typeset` | `Quick Insert` | `Editing`)
    // ========================================================================
    fn render_deck_home(&mut self, ui: &mut egui::Ui, rp: &RibbonPalette) {
        // Group: FILE
        render_section_group(ui, "File", rp, |ui| {
            // Split Button: Top clicks New Blank (`⌘N`), bottom chevron opens Wizard & Starter Templates!
            let (primary_clicked, menu_resp) = paint_split_ribbon_card(
                ui,
                "home_new_split",
                RibbonCardSpec {
                    title: "New",
                    icon: RibbonIcon::DocPlus,
                    state: CardVisualState::Normal,
                    badge: None,
                    has_dropdown: true,
                    disabled: false,
                    tooltip: "Create a new blank document (Cmd+N) or click ▾ for Paper Wizard & Starter Templates",
                },
                rp,
            );
            if primary_clicked {
                self.action_new_blank();
            }
            Popup::menu(&menu_resp).show(|ui| {
                ui.set_min_width(240.0);
                if ui.button("New Blank Document (⌘N)").clicked() {
                    self.action_new_blank();
                }
                if ui.button("Academic Paper Setup Wizard... (⇧⌘N)").clicked() {
                    self.show_paper_wizard = true;
                }
                ui.separator();
                ui.label(RichText::new("Starter Templates").small().weak());
                for tmpl in STARTER_TEMPLATES {
                    if ui
                        .button(format!("{}  ·  {}", tmpl.name, tmpl.category.label()))
                        .on_hover_text(tmpl.subtitle)
                        .clicked()
                    {
                        self.action_load_template(tmpl.id);
                    }
                }
            });

            if paint_ribbon_card(
                ui,
                RibbonCardSpec {
                    title: "Open",
                    icon: RibbonIcon::Folder,
                    state: CardVisualState::Normal,
                    badge: None,
                    has_dropdown: false,
                    disabled: false,
                    tooltip: "Open an existing .tex file (Cmd+O)",
                },
                rp,
            )
            .clicked()
            {
                self.action_open_file();
            }

            let save_title = if self.repo_connection.is_some() && self.active_project.is_some() {
                "Save & Sync"
            } else {
                "Save"
            };
            if paint_ribbon_card(
                ui,
                RibbonCardSpec {
                    title: save_title,
                    icon: RibbonIcon::SaveDown,
                    state: CardVisualState::Normal,
                    badge: self.is_dirty.then_some(("•", rp.amber)),
                    has_dropdown: false,
                    disabled: false,
                    tooltip: "Save .tex document or Save & Commit active GitHub project (Cmd+S)",
                },
                rp,
            )
            .clicked()
            {
                self.action_save(false);
            }

            let (export_primary, export_menu_resp) = paint_split_ribbon_card(
                ui,
                "home_export_split",
                RibbonCardSpec {
                    title: "Export",
                    icon: RibbonIcon::ExportUpDoc,
                    state: CardVisualState::Normal,
                    badge: None,
                    has_dropdown: true,
                    disabled: false,
                    tooltip: "Export compiled PDF (Shift+Cmd+E) or click ▾ for Submission Bundle (.zip)",
                },
                rp,
            );
            if export_primary {
                self.action_export_pdf();
            }
            Popup::menu(&export_menu_resp).show(|ui| {
                ui.set_min_width(240.0);
                if ui.button("Export Compiled PDF... (⇧⌘E)").clicked() {
                    self.action_export_pdf();
                }
                if ui
                    .button("Export Submission Bundle (.zip)... (⌥⇧⌘E)")
                    .clicked()
                {
                    self.show_export_zip_modal = true;
                }
            });
        });

        paint_group_divider(ui, rp);

        // Group: TYPESET
        render_section_group(ui, "Typeset", rp, |ui| {
            let compiling = self.engine_worker.is_compiling();
            if paint_ribbon_card(
                ui,
                RibbonCardSpec {
                    title: if compiling { "Compiling" } else { "Compile" },
                    icon: RibbonIcon::PlayFill,
                    state: CardVisualState::Prominent,
                    badge: None,
                    has_dropdown: false,
                    disabled: false,
                    tooltip: "Run full Tectonic LaTeX3 compilation now (Cmd+B)",
                },
                rp,
            )
            .clicked()
            {
                self.trigger_compile(true);
            }

            let auto_on = self.settings.auto_compile;
            if paint_ribbon_card(
                ui,
                RibbonCardSpec {
                    title: if auto_on { "Auto: ON" } else { "Auto: OFF" },
                    icon: if auto_on {
                        RibbonIcon::Bolt
                    } else {
                        RibbonIcon::BoltSlash
                    },
                    state: if auto_on {
                        CardVisualState::Active(rp.green)
                    } else {
                        CardVisualState::Normal
                    },
                    badge: None,
                    has_dropdown: false,
                    disabled: false,
                    tooltip: "Toggle automatic incremental single-pass live PDF compilation while typing",
                },
                rp,
            )
            .clicked()
            {
                self.settings.auto_compile = !self.settings.auto_compile;
            }

            if paint_ribbon_card(
                ui,
                RibbonCardSpec {
                    title: "Fast Draft",
                    icon: RibbonIcon::Gauge,
                    state: if self.settings.draft_mode {
                        CardVisualState::Active(rp.amber)
                    } else {
                        CardVisualState::Normal
                    },
                    badge: None,
                    has_dropdown: false,
                    disabled: false,
                    tooltip: "Fast Draft Mode: injects line-preserving [draft] to skip heavy figures while typing",
                },
                rp,
            )
            .clicked()
            {
                self.settings.draft_mode = !self.settings.draft_mode;
                self.trigger_compile(false);
            }

            if paint_ribbon_card(
                ui,
                RibbonCardSpec {
                    title: "Sync PDF",
                    icon: RibbonIcon::SyncLR,
                    state: CardVisualState::Normal,
                    badge: None,
                    has_dropdown: false,
                    disabled: false,
                    tooltip: "Forward SyncTeX: Jump PDF preview to the current editor line (Shift+Cmd+J)",
                },
                rp,
            )
            .clicked()
            {
                self.trigger_forward_synctex();
            }

            if paint_ribbon_card(
                ui,
                RibbonCardSpec {
                    title: "Follow Cursor",
                    icon: RibbonIcon::Scope,
                    state: if self.settings.follow_cursor {
                        CardVisualState::Active(rp.teal)
                    } else {
                        CardVisualState::Normal
                    },
                    badge: None,
                    has_dropdown: false,
                    disabled: false,
                    tooltip: "Auto-SyncTeX: Automatically jump PDF preview to follow editor cursor movements (Opt+Cmd+J)",
                },
                rp,
            )
            .clicked()
            {
                self.settings.follow_cursor = !self.settings.follow_cursor;
                if self.settings.follow_cursor {
                    self.trigger_forward_synctex();
                }
            }
        });

        paint_group_divider(ui, rp);

        // Group: QUICK INSERT
        render_section_group(ui, "Quick Insert", rp, |ui| {
            if paint_ribbon_card(
                ui,
                RibbonCardSpec {
                    title: "Cite",
                    icon: RibbonIcon::QuoteBubble,
                    state: if self.show_citation_modal {
                        CardVisualState::Active(rp.brand_accent)
                    } else {
                        CardVisualState::Normal
                    },
                    badge: None,
                    has_dropdown: false,
                    disabled: false,
                    tooltip: "Open Quick Citation Picker & CrossRef / DOI / arXiv Lookup (Shift+Cmd+K)",
                },
                rp,
            )
            .clicked()
            {
                self.show_citation_modal = !self.show_citation_modal;
            }

            if paint_ribbon_card(
                ui,
                RibbonCardSpec {
                    title: "Figure",
                    icon: RibbonIcon::PhotoPlus,
                    state: if self.show_figure_modal {
                        CardVisualState::Active(rp.brand_accent)
                    } else {
                        CardVisualState::Normal
                    },
                    badge: None,
                    has_dropdown: false,
                    disabled: false,
                    tooltip: "Insert single or side-by-side figure into relative figures/ folder",
                },
                rp,
            )
            .clicked()
            {
                self.show_figure_modal = !self.show_figure_modal;
            }

            if paint_ribbon_card(
                ui,
                RibbonCardSpec {
                    title: "Math & Tables",
                    icon: RibbonIcon::FunctionFx,
                    state: if self.show_visual_tools_modal {
                        CardVisualState::Active(rp.brand_accent)
                    } else {
                        CardVisualState::Normal
                    },
                    badge: None,
                    has_dropdown: false,
                    disabled: false,
                    tooltip: "Open Visual Math Palette, Matrix Builder, Booktabs Table Grid & PGFPlots Chart Builder",
                },
                rp,
            )
            .clicked()
            {
                self.show_visual_tools_modal = !self.show_visual_tools_modal;
            }
        });

        paint_group_divider(ui, rp);

        // Group: EDITING
        render_section_group(ui, "Editing", rp, |ui| {
            if paint_ribbon_card(
                ui,
                RibbonCardSpec {
                    title: "Find",
                    icon: RibbonIcon::Magnifier,
                    state: if self.inline_bar == InlineBarMode::Find {
                        CardVisualState::Active(rp.brand_accent)
                    } else {
                        CardVisualState::Normal
                    },
                    badge: None,
                    has_dropdown: false,
                    disabled: false,
                    tooltip: "Find text or Regular Expression in the active editor buffer (Cmd+F)",
                },
                rp,
            )
            .clicked()
            {
                self.inline_bar = if self.inline_bar == InlineBarMode::Find {
                    InlineBarMode::Hidden
                } else {
                    self.focus_find_input = true;
                    InlineBarMode::Find
                };
                self.refresh_find_matches();
            }

            if paint_ribbon_card(
                ui,
                RibbonCardSpec {
                    title: "Replace",
                    icon: RibbonIcon::ReplaceCycle,
                    state: if self.inline_bar == InlineBarMode::FindReplace {
                        CardVisualState::Active(rp.brand_accent)
                    } else {
                        CardVisualState::Normal
                    },
                    badge: None,
                    has_dropdown: false,
                    disabled: false,
                    tooltip: "Find & Replace text or Regular Expression in the active buffer (Opt+Cmd+F)",
                },
                rp,
            )
            .clicked()
            {
                self.inline_bar = if self.inline_bar == InlineBarMode::FindReplace {
                    InlineBarMode::Hidden
                } else {
                    self.focus_find_input = true;
                    InlineBarMode::FindReplace
                };
                self.refresh_find_matches();
            }

            if paint_ribbon_card(
                ui,
                RibbonCardSpec {
                    title: "Comment %",
                    icon: RibbonIcon::Percent,
                    state: CardVisualState::Normal,
                    badge: None,
                    has_dropdown: false,
                    disabled: false,
                    tooltip: "Toggle % Line Comment on active line (Cmd+/)",
                },
                rp,
            )
            .clicked()
            {
                self.toggle_line_comment();
            }

            if paint_ribbon_card(
                ui,
                RibbonCardSpec {
                    title: "Word Wrap",
                    icon: RibbonIcon::TextWrap,
                    state: if self.settings.word_wrap {
                        CardVisualState::Active(rp.brand_accent)
                    } else {
                        CardVisualState::Normal
                    },
                    badge: None,
                    has_dropdown: false,
                    disabled: false,
                    tooltip: "Toggle soft Word Wrap in the editor pane (Opt+Z)",
                },
                rp,
            )
            .clicked()
            {
                self.settings.word_wrap = !self.settings.word_wrap;
            }

            let spell_short = match self.settings.spell_language {
                SpellLanguage::EnGb => "Spelling (EN-GB)",
                SpellLanguage::EnUs => "Spelling (EN-US)",
            };
            let spell_count_str = self.spell_issues.len().to_string();
            let spell_badge = (self.settings.spellcheck_enabled && !self.spell_issues.is_empty())
                .then_some((spell_count_str.as_str(), rp.amber));

            if paint_ribbon_card(
                ui,
                RibbonCardSpec {
                    title: spell_short,
                    icon: RibbonIcon::SpellAbc,
                    state: if self.inline_bar == InlineBarMode::SpellCheck {
                        CardVisualState::Active(rp.brand_accent)
                    } else {
                        CardVisualState::Normal
                    },
                    badge: spell_badge,
                    has_dropdown: false,
                    disabled: false,
                    tooltip: "Open Prose Spell Checker & US->UK Orthography Bar (Shift+Cmd+;)",
                },
                rp,
            )
            .clicked()
            {
                self.inline_bar = if self.inline_bar == InlineBarMode::SpellCheck {
                    InlineBarMode::Hidden
                } else {
                    self.settings.spellcheck_enabled = true;
                    self.refresh_static_analysis(true);
                    InlineBarMode::SpellCheck
                };
            }
        });
    }

    // ========================================================================
    // 2. INSERT TAB (`Mathematics & Data` | `Media & Citations` | `Structure & LaTeX3`)
    // ========================================================================
    fn render_deck_insert(&mut self, ui: &mut egui::Ui, rp: &RibbonPalette) {
        render_section_group(ui, "Mathematics & Data", rp, |ui| {
            for (title, icon, tab, tip) in [
                (
                    "Math Palette",
                    RibbonIcon::FunctionFx,
                    VisualToolTab::MathPalette,
                    "Open Math Symbols & Equation Templates",
                ),
                (
                    "Matrix",
                    RibbonIcon::Matrix3x3,
                    VisualToolTab::Matrix,
                    "Open Interactive Matrix Builder (pmatrix, bmatrix, vmatrix)",
                ),
                (
                    "Table Grid",
                    RibbonIcon::TableCells,
                    VisualToolTab::TableGrid,
                    "Open 2D Spreadsheet & CSV Booktabs Table Editor",
                ),
                (
                    "Chart",
                    RibbonIcon::ChartLine,
                    VisualToolTab::ChartBuilder,
                    "Open pgfplots Line, Bar & Scatter Chart Builder",
                ),
            ] {
                if paint_ribbon_card(
                    ui,
                    RibbonCardSpec {
                        title,
                        icon,
                        state: if self.show_visual_tools_modal && self.visual_tool_tab == tab {
                            CardVisualState::Active(rp.brand_accent)
                        } else {
                            CardVisualState::Normal
                        },
                        badge: None,
                        has_dropdown: false,
                        disabled: false,
                        tooltip: tip,
                    },
                    rp,
                )
                .clicked()
                {
                    self.visual_tool_tab = tab;
                    self.show_visual_tools_modal = true;
                }
            }
        });

        paint_group_divider(ui, rp);

        render_section_group(ui, "Media & Citations", rp, |ui| {
            if paint_ribbon_card(
                ui,
                RibbonCardSpec {
                    title: "Figure",
                    icon: RibbonIcon::PhotoPlus,
                    state: CardVisualState::Normal,
                    badge: None,
                    has_dropdown: false,
                    disabled: false,
                    tooltip: "Open Figure Assistant to stage and insert PNG/JPG/PDF figures",
                },
                rp,
            )
            .clicked()
            {
                self.show_figure_modal = true;
            }

            if paint_ribbon_card(
                ui,
                RibbonCardSpec {
                    title: "Citation",
                    icon: RibbonIcon::QuoteBubble,
                    state: CardVisualState::Normal,
                    badge: None,
                    has_dropdown: false,
                    disabled: false,
                    tooltip: "Insert citation or search CrossRef / DOI / arXiv (Shift+Cmd+K)",
                },
                rp,
            )
            .clicked()
            {
                self.show_citation_modal = true;
            }

            if paint_ribbon_card(
                ui,
                RibbonCardSpec {
                    title: "New .bib",
                    icon: RibbonIcon::DocPlus,
                    state: CardVisualState::Normal,
                    badge: None,
                    has_dropdown: false,
                    disabled: false,
                    tooltip: "Add a structured BibTeX entry to references.bib",
                },
                rp,
            )
            .clicked()
            {
                self.editing_bib_entry = BibEntry::default();
                self.editing_bib_original_key = None;
                self.show_bib_editor_modal = true;
            }

            if paint_ribbon_card(
                ui,
                RibbonCardSpec {
                    title: "Import .bib",
                    icon: RibbonIcon::TrayDown,
                    state: CardVisualState::Normal,
                    badge: None,
                    has_dropdown: false,
                    disabled: false,
                    tooltip: "Import entries from an external .bib file",
                },
                rp,
            )
            .clicked()
            {
                if let Some(p) = rfd::FileDialog::new()
                    .add_filter("BibTeX", &["bib"])
                    .pick_file()
                {
                    if let Ok(content) = std::fs::read_to_string(&p) {
                        let mut merged = self.bib_entries.clone();
                        for entry in latexap_core::academic::parse_bibtex(&content) {
                            if !merged.iter().any(|e| e.key == entry.key) {
                                merged.push(entry);
                            }
                        }
                        self.update_bib_entries_into_buffer(merged);
                        self.show_toast("Imported BibTeX entries.");
                    }
                }
            }
        });

        paint_group_divider(ui, rp);

        render_section_group(ui, "Structure & LaTeX3", rp, |ui| {
            if paint_ribbon_card(
                ui,
                RibbonCardSpec {
                    title: "Paper Wizard",
                    icon: RibbonIcon::WandStars,
                    state: CardVisualState::Normal,
                    badge: None,
                    has_dropdown: false,
                    disabled: false,
                    tooltip: "Configure a new APA, IEEE, ACM, MLA, Thesis, or Lab Report (Shift+Cmd+N)",
                },
                rp,
            )
            .clicked()
            {
                self.show_paper_wizard = true;
            }

            let blocks_resp = paint_ribbon_card(
                ui,
                RibbonCardSpec {
                    title: "Blocks",
                    icon: RibbonIcon::CurlyBraces,
                    state: CardVisualState::Normal,
                    badge: None,
                    has_dropdown: true,
                    disabled: false,
                    tooltip: "Insert common LaTeX sections, multi-line equations, or expl3 blocks",
                },
                rp,
            );
            Popup::menu(&blocks_resp).show(|ui| {
                ui.set_min_width(250.0);
                for (label, snippet) in [
                    ("\\section{...}", "\n\\section{Section Title}\n"),
                    ("\\subsection{...}", "\n\\subsection{Subsection Title}\n"),
                    (
                        "Numbered Equation (\\begin{equation})",
                        "\n\\begin{equation}\\label{eq:sample}\n  E = mc^2\n\\end{equation}\n",
                    ),
                    (
                        "Multi-Line Aligned Equations (\\begin{align})",
                        "\n\\begin{align}\n  f(x) &= (x + 1)^2 \\\\\n       &= x^2 + 2x + 1\n\\end{align}\n",
                    ),
                    (
                        "LaTeX3 Block (\\ExplSyntaxOn ... \\ExplSyntaxOff)",
                        "\n\\ExplSyntaxOn\n\n\\ExplSyntaxOff\n",
                    ),
                ] {
                    if ui.button(label).clicked() {
                        self.insert_at_cursor(snippet);
                    }
                }
            });

            if paint_ribbon_card(
                ui,
                RibbonCardSpec {
                    title: "Packages",
                    icon: RibbonIcon::PackageCube,
                    state: if self.show_sidebar && self.sidebar_tab == SidebarTab::Packages {
                        CardVisualState::Active(rp.brand_accent)
                    } else {
                        CardVisualState::Normal
                    },
                    badge: None,
                    has_dropdown: false,
                    disabled: false,
                    tooltip: "Browse & insert CTAN packages in the sidebar",
                },
                rp,
            )
            .clicked()
            {
                self.show_sidebar = true;
                self.sidebar_tab = SidebarTab::Packages;
            }

            if paint_ribbon_card(
                ui,
                RibbonCardSpec {
                    title: "Snippets",
                    icon: RibbonIcon::SnippetsSquare,
                    state: if self.show_sidebar && self.sidebar_tab == SidebarTab::Snippets {
                        CardVisualState::Active(rp.brand_accent)
                    } else {
                        CardVisualState::Normal
                    },
                    badge: None,
                    has_dropdown: false,
                    disabled: false,
                    tooltip: "Browse LaTeX3 (expl3 / xparse) snippets in the sidebar",
                },
                rp,
            )
            .clicked()
            {
                self.show_sidebar = true;
                self.sidebar_tab = SidebarTab::Snippets;
            }
        });
    }

    // ========================================================================
    // 3. DESIGN TAB (`Document Typography` | `Editor Appearance`)
    // ========================================================================
    fn render_deck_design(&mut self, ui: &mut egui::Ui, rp: &RibbonPalette) {
        let ctx = ui.ctx().clone();

        render_section_group(ui, "Document Typography", rp, |ui| {
            if paint_ribbon_card(
                ui,
                RibbonCardSpec {
                    title: "Font Manager",
                    icon: RibbonIcon::TypographyAa,
                    state: if self.show_font_manager_modal {
                        CardVisualState::Active(rp.brand_accent)
                    } else {
                        CardVisualState::Normal
                    },
                    badge: None,
                    has_dropdown: false,
                    disabled: false,
                    tooltip: "Manage custom & system fonts and apply XeTeX fontspec roles (Shift+Cmd+F)",
                },
                rp,
            )
            .clicked()
            {
                self.show_font_manager_modal = true;
            }

            if paint_ribbon_card(
                ui,
                RibbonCardSpec {
                    title: "Import Font",
                    icon: RibbonIcon::FolderPlus,
                    state: CardVisualState::Normal,
                    badge: None,
                    has_dropdown: false,
                    disabled: false,
                    tooltip: "Import a local .ttf, .otf, or .ttc font file",
                },
                rp,
            )
            .clicked()
            {
                if let Some(p) = rfd::FileDialog::new()
                    .add_filter("Font Files", &["ttf", "otf", "ttc"])
                    .pick_file()
                {
                    match latexap_workspace::fonts::import_font_file(&p) {
                        Ok(rec) => {
                            self.managed_fonts =
                                latexap_workspace::fonts::load_managed_fonts().unwrap_or_default();
                            self.install_custom_egui_fonts(&ctx);
                            self.show_toast(format!("Imported font: {}", rec.display_name));
                        }
                        Err(e) => self.show_toast(e),
                    }
                }
            }

            let ctan_resp = paint_ribbon_card(
                ui,
                RibbonCardSpec {
                    title: "CTAN Fonts",
                    icon: RibbonIcon::BookClosed,
                    state: CardVisualState::Normal,
                    badge: None,
                    has_dropdown: true,
                    disabled: false,
                    tooltip: "Apply a one-click CTAN document font package to your preamble",
                },
                rp,
            );
            Popup::menu(&ctan_resp).show(|ui| {
                ui.set_min_width(230.0);
                for preset in CTAN_FONT_PRESETS {
                    if ui
                        .button(preset.name)
                        .on_hover_text(preset.description)
                        .clicked()
                    {
                        let updated = insert_in_preamble(&self.tex_source, preset.preamble_lines);
                        self.set_tex_with_undo(updated);
                        self.trigger_compile(true);
                    }
                }
            });

            let bib_resp = paint_ribbon_card(
                ui,
                RibbonCardSpec {
                    title: "Bib Style",
                    icon: RibbonIcon::BooksVertical,
                    state: CardVisualState::Normal,
                    badge: None,
                    has_dropdown: true,
                    disabled: false,
                    tooltip: "Switch document bibliography style (APA, IEEE, ACM, MLA, Chicago, Nature)",
                },
                rp,
            );
            Popup::menu(&bib_resp).show(|ui| {
                ui.set_min_width(210.0);
                for style in BibliographyStylePreset::ALL {
                    if ui.button(style.display_name()).clicked() {
                        let updated = apply_biblatex_style(&self.tex_source, style);
                        self.set_tex_with_undo(updated);
                        self.trigger_compile(true);
                    }
                }
            });

            let has_emph_alias = self.tex_source.contains("\\let\\emph\\textit");
            if paint_ribbon_card(
                ui,
                RibbonCardSpec {
                    title: "\\emph→\\textit",
                    icon: RibbonIcon::ItalicI,
                    state: if has_emph_alias {
                        CardVisualState::Active(rp.brand_accent)
                    } else {
                        CardVisualState::Normal
                    },
                    badge: None,
                    has_dropdown: false,
                    disabled: false,
                    tooltip: "Toggle \\let\\emph\\textit alias in document preamble",
                },
                rp,
            )
            .clicked()
            {
                let updated = if has_emph_alias {
                    self.tex_source
                        .replace("\\let\\emph\\textit\n", "")
                        .replace("\\let\\emph\\textit", "")
                } else {
                    insert_in_preamble(&self.tex_source, "\\let\\emph\\textit")
                };
                self.set_tex_with_undo(updated);
            }
        });

        paint_group_divider(ui, rp);

        render_section_group(ui, "Editor Appearance", rp, |ui| {
            let font_lbl = format!("{:.0}pt Font", self.settings.editor_font_size);
            let font_resp = paint_ribbon_card(
                ui,
                RibbonCardSpec {
                    title: &font_lbl,
                    icon: RibbonIcon::FontSize,
                    state: CardVisualState::Normal,
                    badge: None,
                    has_dropdown: true,
                    disabled: false,
                    tooltip: "Choose code editor monospaced font family",
                },
                rp,
            );
            Popup::menu(&font_resp).show(|ui| {
                ui.set_min_width(210.0);
                if ui
                    .selectable_label(
                        self.settings.editor_font_family == "Monospace",
                        "SF Mono (macOS Default)",
                    )
                    .clicked()
                {
                    self.settings.editor_font_family = "Monospace".to_string();
                    self.install_custom_egui_fonts(&ctx);
                }
                for (name, _) in self.macos_mono_fonts.clone() {
                    if ui
                        .selectable_label(self.settings.editor_font_family == name, &name)
                        .clicked()
                    {
                        self.settings.editor_font_family = name;
                        self.install_custom_egui_fonts(&ctx);
                    }
                }
                for rec in self.managed_fonts.clone() {
                    if ui
                        .selectable_label(
                            self.settings.editor_font_family == rec.display_name,
                            format!("{} (Custom)", rec.display_name),
                        )
                        .clicked()
                    {
                        self.settings.editor_font_family = rec.display_name;
                        self.install_custom_egui_fonts(&ctx);
                    }
                }
            });

            let theme_resp = paint_ribbon_card(
                ui,
                RibbonCardSpec {
                    title: self.settings.theme.short_name(),
                    icon: if self.settings.theme.is_light() {
                        RibbonIcon::Sun
                    } else {
                        RibbonIcon::Moon
                    },
                    state: CardVisualState::Normal,
                    badge: None,
                    has_dropdown: true,
                    disabled: false,
                    tooltip: "Switch Code Editor Theme (8 Light & Dark Palettes)",
                },
                rp,
            );
            Popup::menu(&theme_resp).show(|ui| {
                ui.set_min_width(190.0);
                ui.label(RichText::new("Light Themes").small().weak());
                for t in EditorTheme::LIGHT_THEMES {
                    if ui
                        .selectable_label(self.settings.theme == t, t.display_name())
                        .clicked()
                    {
                        self.settings.theme = t;
                        self.apply_theme_visuals(&ctx);
                    }
                }
                ui.separator();
                ui.label(RichText::new("Dark Themes").small().weak());
                for t in EditorTheme::DARK_THEMES {
                    if ui
                        .selectable_label(self.settings.theme == t, t.display_name())
                        .clicked()
                    {
                        self.settings.theme = t;
                        self.apply_theme_visuals(&ctx);
                    }
                }
            });

            if paint_ribbon_card(
                ui,
                RibbonCardSpec {
                    title: "Size −",
                    icon: RibbonIcon::FontSmaller,
                    state: CardVisualState::Normal,
                    badge: None,
                    has_dropdown: false,
                    disabled: self.settings.editor_font_size <= 10.0,
                    tooltip: "Decrease editor font size (Cmd+-)",
                },
                rp,
            )
            .clicked()
            {
                self.settings.editor_font_size = (self.settings.editor_font_size - 1.0).max(10.0);
            }

            if paint_ribbon_card(
                ui,
                RibbonCardSpec {
                    title: "Size +",
                    icon: RibbonIcon::FontLarger,
                    state: CardVisualState::Normal,
                    badge: None,
                    has_dropdown: false,
                    disabled: self.settings.editor_font_size >= 24.0,
                    tooltip: "Increase editor font size (Cmd++)",
                },
                rp,
            )
            .clicked()
            {
                self.settings.editor_font_size = (self.settings.editor_font_size + 1.0).min(24.0);
            }
        });
    }

    // ========================================================================
    // 4. REVIEW & GITHUB TAB (`Proofing & Quality` | `GitHub Version Control`)
    // ========================================================================
    fn render_deck_review_github(&mut self, ui: &mut egui::Ui, rp: &RibbonPalette) {
        let spell_count_s = self.spell_issues.len().to_string();
        let preflight_issues = self
            .preflight_report
            .items
            .iter()
            .filter(|i| i.severity != PreflightSeverity::Pass)
            .count();
        let preflight_s = preflight_issues.to_string();
        let diag_total = self.demystified_cards.len() + self.expl3_warnings.len();
        let diag_s = diag_total.to_string();
        let has_err = self.latest_compile.as_ref().is_some_and(|c| {
            c.diagnostics
                .iter()
                .any(|d| d.severity == DiagnosticSeverity::Error)
        });

        render_section_group(ui, "Proofing & Quality", rp, |ui| {
            if paint_ribbon_card(
                ui,
                RibbonCardSpec {
                    title: "Spellcheck",
                    icon: RibbonIcon::SpellAbc,
                    state: if self.settings.spellcheck_enabled {
                        CardVisualState::Active(rp.brand_accent)
                    } else {
                        CardVisualState::Normal
                    },
                    badge: (self.settings.spellcheck_enabled && !self.spell_issues.is_empty())
                        .then_some((spell_count_s.as_str(), rp.amber)),
                    has_dropdown: false,
                    disabled: false,
                    tooltip: "Toggle LaTeX-aware prose spellcheck (Opt+Cmd+;)",
                },
                rp,
            )
            .clicked()
            {
                self.settings.spellcheck_enabled = !self.settings.spellcheck_enabled;
                self.refresh_static_analysis(true);
            }

            let lang_short = match self.settings.spell_language {
                SpellLanguage::EnGb => "EN-GB",
                SpellLanguage::EnUs => "EN-US",
            };
            let lang_resp = paint_ribbon_card(
                ui,
                RibbonCardSpec {
                    title: lang_short,
                    icon: RibbonIcon::Globe,
                    state: CardVisualState::Normal,
                    badge: None,
                    has_dropdown: true,
                    disabled: false,
                    tooltip: "Choose Spellcheck Dictionary Language",
                },
                rp,
            );
            Popup::menu(&lang_resp).show(|ui| {
                ui.set_min_width(190.0);
                for lang in SpellLanguage::ALL {
                    if ui
                        .selectable_label(self.settings.spell_language == lang, lang.label())
                        .clicked()
                    {
                        self.settings.spell_language = lang;
                        self.refresh_static_analysis(true);
                    }
                }
            });

            if paint_ribbon_card(
                ui,
                RibbonCardSpec {
                    title: "Spelling Bar",
                    icon: RibbonIcon::BookClosed,
                    state: if self.inline_bar == InlineBarMode::SpellCheck {
                        CardVisualState::Active(rp.brand_accent)
                    } else {
                        CardVisualState::Normal
                    },
                    badge: None,
                    has_dropdown: false,
                    disabled: false,
                    tooltip: "Inspect spelling suggestions & learned dictionary (Shift+Cmd+;)",
                },
                rp,
            )
            .clicked()
            {
                self.inline_bar = if self.inline_bar == InlineBarMode::SpellCheck {
                    InlineBarMode::Hidden
                } else {
                    self.settings.spellcheck_enabled = true;
                    self.refresh_static_analysis(true);
                    InlineBarMode::SpellCheck
                };
            }

            if paint_ribbon_card(
                ui,
                RibbonCardSpec {
                    title: "Pre-Flight",
                    icon: if preflight_issues == 0 {
                        RibbonIcon::CheckSeal
                    } else {
                        RibbonIcon::Checklist
                    },
                    state: if self.show_console && self.console_tab == ConsoleTab::Preflight {
                        CardVisualState::Active(rp.brand_accent)
                    } else {
                        CardVisualState::Normal
                    },
                    badge: (preflight_issues > 0).then_some((preflight_s.as_str(), rp.amber)),
                    has_dropdown: false,
                    disabled: false,
                    tooltip: "Open 8-Point Academic Pre-Flight Checklist",
                },
                rp,
            )
            .clicked()
            {
                self.show_console = true;
                self.console_tab = ConsoleTab::Preflight;
            }

            if paint_ribbon_card(
                ui,
                RibbonCardSpec {
                    title: "Diagnostics",
                    icon: RibbonIcon::WarningTriangle,
                    state: if self.show_console {
                        CardVisualState::Active(rp.brand_accent)
                    } else {
                        CardVisualState::Normal
                    },
                    badge: (diag_total > 0).then_some((
                        diag_s.as_str(),
                        if has_err { rp.red } else { rp.amber },
                    )),
                    has_dropdown: false,
                    disabled: false,
                    tooltip: "Toggle Diagnostics, Auto-Fix & TeX Transcript Drawer (Shift+Cmd+L)",
                },
                rp,
            )
            .clicked()
            {
                self.show_console = !self.show_console;
            }

            if paint_ribbon_card(
                ui,
                RibbonCardSpec {
                    title: "Word Budget",
                    icon: RibbonIcon::BarChartDoc,
                    state: if self.show_rubric_modal {
                        CardVisualState::Active(rp.brand_accent)
                    } else {
                        CardVisualState::Normal
                    },
                    badge: None,
                    has_dropdown: false,
                    disabled: false,
                    tooltip: "Inspect word/page counts and configure rubric targets",
                },
                rp,
            )
            .clicked()
            {
                self.show_rubric_modal = !self.show_rubric_modal;
            }

            if paint_ribbon_card(
                ui,
                RibbonCardSpec {
                    title: "Student Mode",
                    icon: RibbonIcon::GradCap,
                    state: if self.settings.rubric.student_mode_hide_expl3 {
                        CardVisualState::Active(rp.brand_accent)
                    } else {
                        CardVisualState::Normal
                    },
                    badge: None,
                    has_dropdown: false,
                    disabled: false,
                    tooltip: "Hide advanced LaTeX3 programming metrics for standard academic writing",
                },
                rp,
            )
            .clicked()
            {
                self.settings.rubric.student_mode_hide_expl3 =
                    !self.settings.rubric.student_mode_hide_expl3;
            }
        });

        paint_group_divider(ui, rp);

        let has_repo = self.repo_connection.is_some();
        let has_proj = self.active_project.is_some();

        render_section_group(ui, "GitHub Version Control", rp, |ui| {
            if paint_ribbon_card(
                ui,
                RibbonCardSpec {
                    title: if has_repo {
                        "Repo Settings"
                    } else {
                        "Connect Repo"
                    },
                    icon: RibbonIcon::CloudDrive,
                    state: if self.show_github_modal {
                        CardVisualState::Active(rp.brand_accent)
                    } else {
                        CardVisualState::Normal
                    },
                    badge: None,
                    has_dropdown: false,
                    disabled: false,
                    tooltip: "Connect or configure GitHub Multi-Project Repository (Shift+Cmd+G)",
                },
                rp,
            )
            .clicked()
            {
                self.show_github_modal = true;
            }

            if paint_ribbon_card(
                ui,
                RibbonCardSpec {
                    title: "Commit...",
                    icon: RibbonIcon::GitBranch,
                    state: CardVisualState::Normal,
                    badge: None,
                    has_dropdown: false,
                    disabled: !has_repo || !has_proj,
                    tooltip: "Save & Commit with On-Device AI Commit Suggestion (Opt+Cmd+S)",
                },
                rp,
            )
            .clicked()
            {
                self.action_save(true);
            }

            if paint_ribbon_card(
                ui,
                RibbonCardSpec {
                    title: "Sync GitHub",
                    icon: RibbonIcon::SyncArrowsCircle,
                    state: CardVisualState::Normal,
                    badge: None,
                    has_dropdown: false,
                    disabled: !has_repo,
                    tooltip: "Pull remote commits (--autostash) and push local commits to GitHub",
                },
                rp,
            )
            .clicked()
            {
                self.trigger_manual_git_sync();
            }

            if paint_ribbon_card(
                ui,
                RibbonCardSpec {
                    title: "History",
                    icon: RibbonIcon::ClockHistory,
                    state: CardVisualState::Normal,
                    badge: None,
                    has_dropdown: false,
                    disabled: !has_proj,
                    tooltip: "Browse Project Commit History, Diffs & Version Restore (Opt+Cmd+H)",
                },
                rp,
            )
            .clicked()
            {
                self.open_history_modal();
            }

            if paint_ribbon_card(
                ui,
                RibbonCardSpec {
                    title: "New Project",
                    icon: RibbonIcon::FolderPlus,
                    state: CardVisualState::Normal,
                    badge: None,
                    has_dropdown: false,
                    disabled: !has_repo,
                    tooltip: "Create a new isolated project inside projects/<slug>/",
                },
                rp,
            )
            .clicked()
            {
                self.show_github_modal = true;
            }

            if let Some(ref mut conn) = self.repo_connection {
                let inc = conn.include_pdfs_in_commits;
                if paint_ribbon_card(
                    ui,
                    RibbonCardSpec {
                        title: "Commit PDF",
                        icon: RibbonIcon::DocRichText,
                        state: if inc {
                            CardVisualState::Active(rp.blue)
                        } else {
                            CardVisualState::Normal
                        },
                        badge: None,
                        has_dropdown: false,
                        disabled: false,
                        tooltip: "Include compiled main.pdf in GitHub project commits on Save",
                    },
                    rp,
                )
                .clicked()
                {
                    conn.include_pdfs_in_commits = !conn.include_pdfs_in_commits;
                    self.settings.saved_repo_connection = Some(conn.clone());
                }
            }
        });
    }

    // ========================================================================
    // 5. VIEW TAB (`Workspace Panels` | `Editor Buffer` | `PDF Preview Zoom`)
    // ========================================================================
    fn render_deck_view(&mut self, ui: &mut egui::Ui, rp: &RibbonPalette) {
        render_section_group(ui, "Workspace Panels", rp, |ui| {
            if paint_ribbon_card(
                ui,
                RibbonCardSpec {
                    title: "Sidebar",
                    icon: RibbonIcon::SidebarLeft,
                    state: if self.show_sidebar {
                        CardVisualState::Active(rp.brand_accent)
                    } else {
                        CardVisualState::Normal
                    },
                    badge: None,
                    has_dropdown: false,
                    disabled: false,
                    tooltip: "Show or hide the left navigation sidebar",
                },
                rp,
            )
            .clicked()
            {
                self.show_sidebar = !self.show_sidebar;
            }

            if paint_ribbon_card(
                ui,
                RibbonCardSpec {
                    title: "PDF Preview",
                    icon: RibbonIcon::SidebarRight,
                    state: if self.show_pdf_preview {
                        CardVisualState::Active(rp.brand_accent)
                    } else {
                        CardVisualState::Normal
                    },
                    badge: None,
                    has_dropdown: false,
                    disabled: false,
                    tooltip: "Show or hide the right-hand Live PDF Preview pane (Shift+Cmd+P)",
                },
                rp,
            )
            .clicked()
            {
                self.show_pdf_preview = !self.show_pdf_preview;
            }

            if paint_ribbon_card(
                ui,
                RibbonCardSpec {
                    title: "Console",
                    icon: RibbonIcon::ConsoleBottom,
                    state: if self.show_console {
                        CardVisualState::Active(rp.brand_accent)
                    } else {
                        CardVisualState::Normal
                    },
                    badge: None,
                    has_dropdown: false,
                    disabled: false,
                    tooltip: "Show or hide the bottom Diagnostics & Performance HUD drawer (Shift+Cmd+L)",
                },
                rp,
            )
            .clicked()
            {
                self.show_console = !self.show_console;
            }

            for (title, icon, tab) in [
                ("Projects", RibbonIcon::Folder, SidebarTab::Projects),
                ("Outline", RibbonIcon::OutlineList, SidebarTab::Outline),
                ("BibTeX", RibbonIcon::BooksVertical, SidebarTab::BibTeX),
                ("Templates", RibbonIcon::DocOnDoc, SidebarTab::Templates),
            ] {
                let active = self.show_sidebar && self.sidebar_tab == tab;
                if paint_ribbon_card(
                    ui,
                    RibbonCardSpec {
                        title,
                        icon,
                        state: if active {
                            CardVisualState::Active(rp.brand_accent)
                        } else {
                            CardVisualState::Normal
                        },
                        badge: None,
                        has_dropdown: false,
                        disabled: false,
                        tooltip: "Open panel in left sidebar",
                    },
                    rp,
                )
                .clicked()
                {
                    self.show_sidebar = true;
                    self.sidebar_tab = tab;
                }
            }
        });

        paint_group_divider(ui, rp);

        render_section_group(ui, "Editor Buffer", rp, |ui| {
            if paint_ribbon_card(
                ui,
                RibbonCardSpec {
                    title: "Main .tex",
                    icon: RibbonIcon::CodeSlash,
                    state: if self.active_buffer == ActiveBuffer::MainTex {
                        CardVisualState::Active(rp.brand_accent)
                    } else {
                        CardVisualState::Normal
                    },
                    badge: None,
                    has_dropdown: false,
                    disabled: false,
                    tooltip: "Switch editor buffer to main LaTeX manuscript",
                },
                rp,
            )
            .clicked()
            {
                self.active_buffer = ActiveBuffer::MainTex;
            }

            if paint_ribbon_card(
                ui,
                RibbonCardSpec {
                    title: "Bib .bib",
                    icon: RibbonIcon::BooksVertical,
                    state: if self.active_buffer == ActiveBuffer::ReferencesBib {
                        CardVisualState::Active(rp.brand_accent)
                    } else {
                        CardVisualState::Normal
                    },
                    badge: None,
                    has_dropdown: false,
                    disabled: false,
                    tooltip: "Switch editor buffer to references.bib",
                },
                rp,
            )
            .clicked()
            {
                self.active_buffer = ActiveBuffer::ReferencesBib;
            }

            if paint_ribbon_card(
                ui,
                RibbonCardSpec {
                    title: "Word Wrap",
                    icon: RibbonIcon::TextWrap,
                    state: if self.settings.word_wrap {
                        CardVisualState::Active(rp.brand_accent)
                    } else {
                        CardVisualState::Normal
                    },
                    badge: None,
                    has_dropdown: false,
                    disabled: false,
                    tooltip: "Toggle soft Word Wrap in the editor pane (Opt+Z)",
                },
                rp,
            )
            .clicked()
            {
                self.settings.word_wrap = !self.settings.word_wrap;
            }
        });

        paint_group_divider(ui, rp);

        render_section_group(ui, "PDF Preview Zoom", rp, |ui| {
            if paint_ribbon_card(
                ui,
                RibbonCardSpec {
                    title: "Zoom Out",
                    icon: RibbonIcon::MagnifierMinus,
                    state: CardVisualState::Normal,
                    badge: None,
                    has_dropdown: false,
                    disabled: !self.show_pdf_preview,
                    tooltip: "Zoom Out PDF Preview (Opt+Cmd+-)",
                },
                rp,
            )
            .clicked()
            {
                self.pdf_fit_to_width = false;
                self.pdf_zoom = (self.pdf_zoom - 0.15).max(0.25);
            }

            let zoom_lbl = if self.pdf_fit_to_width {
                format!("Fit ({:.0}%)", self.pdf_zoom * 100.0)
            } else {
                format!("{:.0}%", self.pdf_zoom * 100.0)
            };
            if paint_ribbon_card(
                ui,
                RibbonCardSpec {
                    title: &zoom_lbl,
                    icon: RibbonIcon::MagnifierFit,
                    state: if self.show_pdf_preview && self.pdf_fit_to_width {
                        CardVisualState::Active(rp.brand_accent)
                    } else {
                        CardVisualState::Normal
                    },
                    badge: None,
                    has_dropdown: false,
                    disabled: !self.show_pdf_preview,
                    tooltip: "Reset PDF Preview to Auto-Fit Width (Opt+Cmd+0)",
                },
                rp,
            )
            .clicked()
            {
                self.pdf_fit_to_width = true;
            }

            if paint_ribbon_card(
                ui,
                RibbonCardSpec {
                    title: "Zoom In",
                    icon: RibbonIcon::MagnifierPlus,
                    state: CardVisualState::Normal,
                    badge: None,
                    has_dropdown: false,
                    disabled: !self.show_pdf_preview,
                    tooltip: "Zoom In PDF Preview (Opt+Cmd++)",
                },
                rp,
            )
            .clicked()
            {
                self.pdf_fit_to_width = false;
                self.pdf_zoom = (self.pdf_zoom + 0.15).min(4.0);
            }

            let eng_resp = paint_ribbon_card(
                ui,
                RibbonCardSpec {
                    title: "Engine",
                    icon: RibbonIcon::EngineCpu,
                    state: CardVisualState::Normal,
                    badge: None,
                    has_dropdown: true,
                    disabled: false,
                    tooltip: "Switch Tectonic execution backend (In-Process Library vs Subprocess CLI)",
                },
                rp,
            );
            Popup::menu(&eng_resp).show(|ui| {
                ui.set_min_width(220.0);
                for m in [
                    EngineBackendMode::Auto,
                    EngineBackendMode::InProcess,
                    EngineBackendMode::Subprocess,
                ] {
                    if ui
                        .selectable_label(self.settings.engine_mode == m, m.label())
                        .clicked()
                    {
                        self.settings.engine_mode = m;
                        self.engine_worker.set_mode(m);
                    }
                }
                ui.separator();
                if ui.button("Check for App Updates...").clicked() {
                    let tx = self.async_tx.clone();
                    std::thread::spawn(move || {
                        let res = latexap_workspace::updater::check_github_release_blocking(
                            env!("CARGO_PKG_VERSION"),
                        );
                        let _ = tx.send(crate::state::AsyncJobMessage::UpdateCheckFinished(res));
                    });
                }
            });
        });
    }

    pub fn trigger_manual_git_sync(&mut self) {
        let Some(conn) = self.repo_connection.clone() else {
            self.show_github_modal = true;
            return;
        };
        let proj = self.active_project.clone();
        let tex = Some(self.tex_source.clone());
        let bib = Some(self.bib_source.clone());
        let tx = self.async_tx.clone();
        self.busy_banner = Some("Syncing with GitHub...".to_string());
        std::thread::spawn(move || {
            let res = latexap_workspace::git_repo::sync_repo(
                &conn,
                proj.as_ref(),
                tex.as_deref(),
                bib.as_deref(),
            );
            let _ = tx.send(crate::state::AsyncJobMessage::GitSyncResult(res));
        });
    }
}

// ============================================================================
// Custom Painted Office / SwiftUI Ribbon Primitives
// ============================================================================

fn paint_ribbon_tab_button(
    ui: &mut Ui,
    tab: RibbonTab,
    is_active: bool,
    rp: &RibbonPalette,
) -> Response {
    let font_id = FontId::proportional(12.5);
    let galley = ui.painter().layout_no_wrap(
        tab.title().to_string(),
        font_id.clone(),
        if is_active {
            rp.text_primary
        } else {
            rp.text_muted
        },
    );
    let width = 10.0 + 13.0 + 5.0 + galley.size().x + 10.0;
    let height = 28.0;
    let (rect, resp) = ui.allocate_exact_size(vec2(width, height), Sense::click());

    if resp.hovered() && !is_active {
        ui.painter().rect_filled(
            rect,
            CornerRadius {
                nw: 6,
                ne: 6,
                sw: 0,
                se: 0,
            },
            rp.hover_bg,
        );
    }

    let icon_col = if is_active {
        rp.brand_accent
    } else if resp.hovered() {
        rp.text_primary
    } else {
        rp.text_muted
    };
    let text_col = if is_active || resp.hovered() {
        rp.text_primary
    } else {
        rp.text_muted
    };

    let icon_rect = Rect::from_center_size(
        pos2(rect.min.x + 16.5, rect.center().y - 1.5),
        vec2(13.0, 13.0),
    );
    paint_icon(ui.painter(), icon_rect, tab.icon(), icon_col);

    ui.painter().text(
        pos2(icon_rect.max.x + 5.0, rect.center().y - 1.5),
        Align2::LEFT_CENTER,
        tab.title(),
        font_id,
        text_col,
    );

    // 2.5px Accent Capsule Underline along bottom edge
    if is_active {
        let cap = Rect::from_min_max(
            pos2(rect.min.x + 6.0, rect.max.y - 2.5),
            pos2(rect.max.x - 6.0, rect.max.y),
        );
        ui.painter()
            .rect_filled(cap, CornerRadius::same(2), rp.brand_accent);
    }

    let _ = to_color32(EditorColorPalette::SUCCESS_TEAL);
    resp.on_hover_text(format!(
        "{} Ribbon Tab (click active tab to collapse/expand)",
        tab.title()
    ))
}

fn render_section_group(
    ui: &mut Ui,
    title: &str,
    rp: &RibbonPalette,
    add_buttons: impl FnOnce(&mut Ui),
) {
    ui.vertical(|ui| {
        ui.spacing_mut().item_spacing = vec2(4.0, 3.0);
        let buttons_resp = ui.horizontal(|ui| {
            ui.spacing_mut().item_spacing.x = 4.0;
            add_buttons(ui);
        });
        let group_w = buttons_resp.response.rect.width().max(40.0);
        let (cap_rect, _) = ui.allocate_exact_size(vec2(group_w, 12.0), Sense::hover());
        ui.painter().text(
            cap_rect.center(),
            Align2::CENTER_CENTER,
            title.to_ascii_uppercase(),
            FontId::proportional(9.5),
            rp.group_caption,
        );
    });
}

fn paint_group_divider(ui: &mut Ui, rp: &RibbonPalette) {
    let (rect, _) = ui.allocate_exact_size(vec2(1.0, 56.0), Sense::hover());
    ui.painter().line_segment(
        [
            pos2(rect.center().x, rect.min.y + 3.0),
            pos2(rect.center().x, rect.min.y + 51.0),
        ],
        Stroke::new(1.0, rp.border),
    );
}

fn paint_ribbon_card(ui: &mut Ui, spec: RibbonCardSpec<'_>, rp: &RibbonPalette) -> Response {
    let font_id = FontId::proportional(10.8);
    let text_galley = ui
        .painter()
        .layout_no_wrap(spec.title.to_string(), font_id.clone(), rp.text_primary);
    let chevron_extra = if spec.has_dropdown { 10.0 } else { 0.0 };
    let width = (text_galley.size().x + chevron_extra + 16.0).max(56.0);
    let height = 47.0;

    let sense = if spec.disabled {
        Sense::hover()
    } else {
        Sense::click()
    };
    let (rect, resp) = ui.allocate_exact_size(vec2(width, height), sense);
    draw_ribbon_card_visuals(ui, rect, &resp, &spec, rp, None);

    if spec.tooltip.is_empty() {
        resp
    } else {
        resp.on_hover_text(spec.tooltip)
    }
}

/// True Microsoft Office / SwiftUI Split Button:
/// - Clicking the upper icon zone (`0..30px`) invokes the primary action directly.
/// - Clicking the lower label + `▾` zone (`30..47px`) toggles the attached `Popup::menu`!
fn paint_split_ribbon_card(
    ui: &mut Ui,
    salt: &str,
    spec: RibbonCardSpec<'_>,
    rp: &RibbonPalette,
) -> (bool, Response) {
    let font_id = FontId::proportional(10.8);
    let text_galley = ui
        .painter()
        .layout_no_wrap(spec.title.to_string(), font_id, rp.text_primary);
    let width = (text_galley.size().x + 26.0).max(58.0);
    let height = 47.0;

    let (rect, _) = ui.allocate_exact_size(vec2(width, height), Sense::hover());
    let split_y = rect.min.y + 30.0;
    let top_rect = Rect::from_min_max(rect.min, pos2(rect.max.x, split_y));
    let bot_rect = Rect::from_min_max(pos2(rect.min.x, split_y), rect.max);

    let top_resp = ui.interact(top_rect, Id::unique((salt, "primary")), Sense::click());
    let bot_resp = ui.interact(bot_rect, Id::unique((salt, "dropdown")), Sense::click());

    // Combined hover response for painting the outer 7px card + split divider hairline
    let any_hovered = top_resp.hovered() || bot_resp.hovered();
    draw_ribbon_card_visuals(ui, rect, &bot_resp, &spec, rp, Some((split_y, any_hovered)));

    let primary_clicked = top_resp.on_hover_text(spec.tooltip).clicked();
    let menu_resp = bot_resp.on_hover_text("Open options menu");
    (primary_clicked, menu_resp)
}

fn draw_ribbon_card_visuals(
    ui: &mut Ui,
    rect: Rect,
    resp: &Response,
    spec: &RibbonCardSpec<'_>,
    rp: &RibbonPalette,
    split_line: Option<(f32, bool)>,
) {
    let hovered = !spec.disabled && (resp.hovered() || split_line.is_some_and(|(_, h)| h));
    let alpha_mul = if spec.disabled { 0.42 } else { 1.0 };

    let (bg_fill, border_stroke, icon_col, label_col) = match spec.state {
        CardVisualState::Prominent => {
            let fill = rp
                .brand_accent
                .gamma_multiply(if hovered { 0.24 } else { 0.16 });
            let border = Stroke::new(1.0, rp.brand_accent.gamma_multiply(0.50));
            (fill, border, rp.brand_accent, rp.brand_accent)
        }
        CardVisualState::Active(tint) => {
            let fill = tint.gamma_multiply(if hovered { 0.24 } else { 0.16 });
            let border = Stroke::new(1.0, tint.gamma_multiply(0.52));
            (fill, border, tint, rp.text_primary)
        }
        CardVisualState::Normal => {
            if hovered {
                (
                    rp.hover_bg,
                    Stroke::new(1.0, rp.hover_border),
                    rp.text_primary,
                    rp.text_primary,
                )
            } else {
                (
                    Color32::TRANSPARENT,
                    Stroke::NONE,
                    rp.text_primary,
                    rp.text_primary,
                )
            }
        }
    };

    let painter = ui.painter();
    let cr = CornerRadius::same(7);
    if bg_fill != Color32::TRANSPARENT {
        painter.rect_filled(rect, cr, bg_fill);
    }
    if border_stroke != Stroke::NONE {
        painter.rect_stroke(rect, cr, border_stroke, StrokeKind::Inside);
    }
    if let Some((sy, true)) = split_line {
        painter.line_segment(
            [pos2(rect.min.x + 5.0, sy), pos2(rect.max.x - 5.0, sy)],
            Stroke::new(1.0, rp.hover_border.gamma_multiply(0.75)),
        );
    }

    // Top 20x19 Vector Icon
    let icon_rect = Rect::from_center_size(
        pos2(rect.center().x, rect.min.y + 15.5),
        vec2(19.0, 19.0),
    );
    paint_icon(
        painter,
        icon_rect,
        spec.icon,
        icon_col.gamma_multiply(alpha_mul),
    );

    // Optional Floating Top-Right Capsule Badge
    if let Some((badge_txt, badge_col)) = spec.badge {
        let bf = FontId::monospace(8.5);
        let bgal = painter.layout_no_wrap(badge_txt.to_string(), bf.clone(), Color32::WHITE);
        let bw = (bgal.size().x + 7.0).max(13.0);
        let bh = 12.5;
        let brect = Rect::from_center_size(
            pos2(
                (icon_rect.max.x + 4.0).min(rect.max.x - bw * 0.5 - 2.0),
                rect.min.y + 8.5,
            ),
            vec2(bw, bh),
        );
        painter.rect_filled(brect, CornerRadius::same(6), badge_col);
        painter.text(
            brect.center(),
            Align2::CENTER_CENTER,
            badge_txt,
            bf,
            Color32::WHITE,
        );
    }

    // Bottom Centered Label + Vector Dropdown Chevron
    let font_id = FontId::proportional(10.8);
    let fg_text = label_col.gamma_multiply(alpha_mul);
    if spec.has_dropdown {
        let gal = painter.layout_no_wrap(spec.title.to_string(), font_id.clone(), fg_text);
        let total_w = gal.size().x + 9.0;
        let start_x = rect.center().x - total_w * 0.5;
        let text_y = rect.max.y - 9.5;
        painter.text(
            pos2(start_x, text_y),
            Align2::LEFT_CENTER,
            spec.title,
            font_id,
            fg_text,
        );
        paint_chevron_down(
            painter,
            pos2(start_x + gal.size().x + 5.5, text_y + 0.5),
            2.6,
            rp.text_muted.gamma_multiply(alpha_mul),
            false,
        );
    } else {
        painter.text(
            pos2(rect.center().x, rect.max.y - 9.5),
            Align2::CENTER_CENTER,
            spec.title,
            font_id,
            fg_text,
        );
    }
}

fn paint_capsule_pill(
    ui: &mut Ui,
    text: &str,
    dot_color: Color32,
    bg_color: Color32,
    border_color: Color32,
    text_color: Color32,
) -> Response {
    let font_id = FontId::proportional(11.0);
    let galley = ui
        .painter()
        .layout_no_wrap(text.to_string(), font_id.clone(), text_color);
    let w = 8.0 + 7.0 + 5.0 + galley.size().x + 9.0;
    let h = 21.0;
    let (rect, resp) = ui.allocate_exact_size(vec2(w, h), Sense::click());
    let cr = CornerRadius::same(10);
    ui.painter().rect_filled(rect, cr, bg_color);
    ui.painter()
        .rect_stroke(rect, cr, Stroke::new(1.0, border_color), StrokeKind::Inside);
    ui.painter().circle_filled(
        pos2(rect.min.x + 11.0, rect.center().y),
        3.2,
        dot_color,
    );
    ui.painter().text(
        pos2(rect.min.x + 18.5, rect.center().y),
        Align2::LEFT_CENTER,
        text,
        font_id,
        text_color,
    );
    resp
}

fn paint_horizontal_hairline(ui: &mut Ui, color: Color32) {
    let avail_w = ui.available_width();
    let (rect, _) = ui.allocate_exact_size(vec2(avail_w, 1.0), Sense::hover());
    ui.painter().line_segment(
        [pos2(rect.min.x, rect.center().y), pos2(rect.max.x, rect.center().y)],
        Stroke::new(1.0, color),
    );
}
