//! Left Collapsible Sidebar (Outline, CTAN Packages, Snippets, BibTeX, Fonts, GitHub Projects),
//! Bottom Collapsible Console Drawer (Diagnostics + 1-Click Auto-Fix, Expl3 Linter, Pre-Flight,
//! Context Suggestions, TeX Transcript, and Live Performance Telemetry HUD),
//! and Classic Office Bottom Status Bar.

use crate::state::{
    to_color32, ActiveBuffer, ConsoleTab, FontCatalogSelection, SidebarTab, StudioApp,
};
use crate::vector_icons::paint_icon;
use latexap_core::{
    academic::{BibEntry, PreflightSeverity},
    linter::OutlineItemKind,
    templates::{
        insert_in_preamble, CODE_SNIPPETS, CTAN_FONT_PRESETS, CTAN_PACKAGES, STARTER_TEMPLATES,
    },
    themes::EditorColorPalette,
};
use latexap_workspace::fonts::{apply_fontspec_declaration, LaTeXFontRole};

impl StudioApp {
    pub fn render_left_sidebar(&mut self, ui: &mut egui::Ui) {
        let is_light = self.settings.theme.is_light();

        // 1. Native macOS Segmented 7-Icon Tab Bar (matching original LaTeXaP Sidebar)
        paint_segmented_sidebar_tabs(ui, &mut self.sidebar_tab, is_light);

        ui.add_space(6.0);
        ui.label(
            egui::RichText::new(self.sidebar_tab.section_heading())
                .size(10.0)
                .strong()
                .color(if is_light {
                    egui::Color32::from_rgb(0x64, 0x74, 0x8B)
                } else {
                    egui::Color32::from_rgb(0x94, 0xA3, 0xB8)
                }),
        );
        ui.add_space(4.0);

        egui::ScrollArea::vertical()
            .id_salt("left_sidebar_scroll")
            .auto_shrink([false, false])
            .show(ui, |ui| match self.sidebar_tab {
                SidebarTab::Outline => {
                    let mut jump_to = None;
                    for item in &self.outline_items {
                        if paint_outline_badge_row(
                            ui,
                            item.kind,
                            &item.title,
                            item.line,
                            self.cursor_line == item.line,
                            is_light,
                        )
                        .clicked()
                        {
                            jump_to = Some(item.line);
                        }
                    }
                    if let Some(line) = jump_to {
                        self.jump_editor_to_line(line);
                        if self.settings.follow_cursor {
                            self.trigger_forward_synctex();
                        }
                    }
                }
                SidebarTab::Packages => {
                    ui.label(egui::RichText::new("CTAN Package Browser").strong());
                    ui.add(
                        egui::TextEdit::singleline(&mut self.package_filter)
                            .hint_text("Filter packages (siunitx, tikz...)"),
                    );
                    ui.add_space(4.0);
                    let q = self.package_filter.to_ascii_lowercase();
                    let mut to_insert = None;
                    for pkg in CTAN_PACKAGES {
                        if !q.is_empty()
                            && !pkg.name.to_ascii_lowercase().contains(&q)
                            && !pkg.summary.to_ascii_lowercase().contains(&q)
                        {
                            continue;
                        }
                        let loaded = self.tex_source.contains(&format!("{{{}}}", pkg.name));
                        egui::Frame::group(ui.style()).show(ui, |ui| {
                            ui.horizontal(|ui| {
                                ui.strong(pkg.name);
                                ui.small(format!("[{}]", pkg.category));
                                ui.with_layout(
                                    egui::Layout::right_to_left(egui::Align::Center),
                                    |ui| {
                                        if loaded {
                                            ui.colored_label(
                                                to_color32(EditorColorPalette::SUCCESS_TEAL),
                                                "✓ Loaded",
                                            );
                                        } else if ui.small_button("+ Add").clicked() {
                                            to_insert = Some(pkg.usepackage_line);
                                        }
                                    },
                                );
                            });
                            ui.small(pkg.summary);
                        });
                    }
                    if let Some(line) = to_insert {
                        let updated = insert_in_preamble(&self.tex_source, line);
                        self.set_tex_with_undo(updated);
                        self.trigger_compile(true);
                    }
                }
                SidebarTab::Snippets => {
                    ui.label(egui::RichText::new("LaTeX3 & Academic Snippets").strong());
                    ui.add(
                        egui::TextEdit::singleline(&mut self.snippet_filter)
                            .hint_text("Filter snippets..."),
                    );
                    ui.add_space(4.0);
                    let q = self.snippet_filter.to_ascii_lowercase();
                    let mut chosen_code = None;
                    for snip in CODE_SNIPPETS {
                        if !q.is_empty() && !snip.title.to_ascii_lowercase().contains(&q) {
                            continue;
                        }
                        egui::Frame::group(ui.style()).show(ui, |ui| {
                            ui.horizontal(|ui| {
                                ui.strong(snip.title);
                                ui.with_layout(
                                    egui::Layout::right_to_left(egui::Align::Center),
                                    |ui| {
                                        if ui.small_button("Insert").clicked() {
                                            chosen_code = Some(snip.code);
                                        }
                                    },
                                );
                            });
                            ui.small(snip.category);
                        });
                    }
                    if let Some(code) = chosen_code {
                        self.active_buffer = ActiveBuffer::MainTex;
                        self.insert_at_cursor(code);
                    }
                }
                SidebarTab::BibTeX => {
                    ui.horizontal(|ui| {
                        ui.strong(format!("References ({})", self.bib_entries.len()));
                        if ui.small_button("+ New").clicked() {
                            self.editing_bib_entry = BibEntry::default();
                            self.editing_bib_original_key = None;
                            self.show_bib_editor_modal = true;
                        }
                        if ui.small_button("🔍 Lookup").clicked() {
                            self.show_citation_modal = true;
                        }
                    });
                    ui.add_space(4.0);

                    let entries = self.bib_entries.clone();
                    for entry in entries {
                        egui::Frame::group(ui.style()).show(ui, |ui| {
                            ui.horizontal(|ui| {
                                ui.strong(&entry.key);
                                ui.small(format!("({})", entry.year));
                            });
                            ui.small(&entry.title);
                            ui.horizontal(|ui| {
                                if ui.small_button("Cite").clicked() {
                                    let cmd = self
                                        .citation_cmd_kind
                                        .format_citation(&entry.key, "");
                                    self.active_buffer = ActiveBuffer::MainTex;
                                    self.insert_at_cursor(&cmd);
                                }
                                if ui.small_button("Edit").clicked() {
                                    self.editing_bib_original_key = Some(entry.key.clone());
                                    self.editing_bib_entry = entry.clone();
                                    self.show_bib_editor_modal = true;
                                }
                            });
                        });
                    }
                }
                SidebarTab::Fonts => {
                    ui.horizontal(|ui| {
                        if ui.button("Aa Open Font Manager...").clicked() {
                            self.show_font_manager_modal = true;
                        }
                    });
                    ui.add_space(4.0);
                    ui.add(
                        egui::TextEdit::singleline(&mut self.sidebar_font_filter)
                            .hint_text("Filter custom, CTAN & macOS fonts..."),
                    );
                    ui.add_space(4.0);
                    let fq = self.sidebar_font_filter.trim().to_ascii_lowercase();

                    if !self.managed_fonts.is_empty() {
                        ui.small(egui::RichText::new(format!(
                            "Custom Imported ({})",
                            self.managed_fonts.len()
                        )).strong());
                        for rec in self.managed_fonts.clone() {
                            if !fq.is_empty() && !rec.display_name.to_ascii_lowercase().contains(&fq) {
                                continue;
                            }
                            egui::Frame::group(ui.style()).show(ui, |ui| {
                                ui.strong(&rec.display_name);
                                ui.small(&rec.file_name);
                                ui.horizontal(|ui| {
                                    for (lbl, role) in [
                                        ("Main", LaTeXFontRole::Main),
                                        ("Sans", LaTeXFontRole::Sans),
                                        ("Mono", LaTeXFontRole::Mono),
                                    ] {
                                        if ui.small_button(lbl).clicked() {
                                            let updated = apply_fontspec_declaration(
                                                &self.tex_source,
                                                role,
                                                &rec.file_name,
                                                "",
                                            );
                                            self.set_tex_with_undo(updated);
                                            self.trigger_compile(true);
                                        }
                                    }
                                });
                            });
                        }
                        ui.separator();
                    }

                    ui.small(egui::RichText::new("CTAN Font Packages").strong());
                    for preset in CTAN_FONT_PRESETS {
                        if !fq.is_empty() && !preset.name.to_ascii_lowercase().contains(&fq) {
                            continue;
                        }
                        if ui.button(preset.name).on_hover_text(preset.description).clicked() {
                            let updated = insert_in_preamble(&self.tex_source, preset.preamble_lines);
                            self.set_tex_with_undo(updated);
                            self.trigger_compile(true);
                        }
                    }

                    ui.separator();
                    ui.small(egui::RichText::new(format!(
                        "System Fonts ({})",
                        self.macos_system_fonts.len()
                    )).strong());
                    for sys in self.macos_system_fonts.clone().into_iter().filter(|s| {
                        fq.is_empty() || s.family_name.to_ascii_lowercase().contains(&fq)
                    }).take(40) {
                        ui.horizontal(|ui| {
                            if ui
                                .selectable_label(false, &sys.family_name)
                                .on_hover_text("Click to preview in Font Manager")
                                .clicked()
                            {
                                self.font_mgr_selection =
                                    Some(FontCatalogSelection::System(sys.family_name.clone()));
                                self.show_font_manager_modal = true;
                            }
                            ui.with_layout(egui::Layout::right_to_left(egui::Align::Center), |ui| {
                                if ui.small_button("Use").on_hover_text("Apply as \\setmainfont").clicked() {
                                    let updated = apply_fontspec_declaration(
                                        &self.tex_source,
                                        if sys.is_monospace {
                                            LaTeXFontRole::Mono
                                        } else {
                                            LaTeXFontRole::Main
                                        },
                                        &sys.family_name,
                                        "",
                                    );
                                    self.set_tex_with_undo(updated);
                                    self.trigger_compile(true);
                                }
                            });
                        });
                    }
                }
                SidebarTab::Templates => {
                    if ui.button("✨ Academic Paper Setup Wizard...").clicked() {
                        self.show_paper_wizard = true;
                    }
                    ui.separator();
                    for tmpl in STARTER_TEMPLATES {
                        egui::Frame::group(ui.style()).show(ui, |ui| {
                            ui.horizontal(|ui| {
                                ui.strong(tmpl.name);
                                ui.with_layout(
                                    egui::Layout::right_to_left(egui::Align::Center),
                                    |ui| {
                                        if ui.small_button("Load").clicked() {
                                            self.action_load_template(tmpl.id);
                                        }
                                    },
                                );
                            });
                            ui.small(tmpl.subtitle);
                        });
                    }
                }
                SidebarTab::Projects => {
                    if let Some(conn) = self.repo_connection.clone() {
                        ui.strong(format!("⎇ {}/{}", conn.owner, conn.repo_name));
                        ui.small(format!("Branch: {}", conn.branch));
                        ui.horizontal(|ui| {
                            if ui.small_button("↻ Sync").clicked() {
                                self.trigger_manual_git_sync();
                            }
                            if ui.small_button("Settings / + Project").clicked() {
                                self.show_github_modal = true;
                            }
                        });
                        ui.separator();
                        if let Some(manifest) = self.repo_manifest.clone() {
                            for proj in manifest.projects {
                                let is_cur = self
                                    .active_project
                                    .as_ref()
                                    .is_some_and(|a| a.slug == proj.slug);
                                if ui
                                    .selectable_label(
                                        is_cur,
                                        format!("📁 {}", proj.display_name),
                                    )
                                    .clicked()
                                {
                                    if let Ok(files) =
                                        latexap_workspace::git_repo::open_project_files(
                                            &conn, &proj,
                                        )
                                    {
                                        self.tex_source = files.main_tex.clone();
                                        self.bib_source = files.bib_content.clone();
                                        self.saved_tex_snapshot = files.main_tex;
                                        self.saved_bib_snapshot = files.bib_content;
                                        self.document_dir = Some(files.project_dir);
                                        self.current_file_path = Some(files.main_tex_path);
                                        self.active_project = Some(proj);
                                        self.is_dirty = false;
                                        self.refresh_static_analysis(true);
                                        self.trigger_compile(true);
                                    }
                                }
                            }
                        }
                    } else {
                        ui.label("Connect a GitHub repository to manage multiple papers inside `projects/<slug>/`.");
                        if ui.button("⎇ Connect GitHub Repository...").clicked() {
                            self.show_github_modal = true;
                        }
                    }
                }
            });
    }

    pub fn render_console_drawer(&mut self, ui: &mut egui::Ui) {
        ui.horizontal(|ui| {
            for tab in ConsoleTab::ALL {
                let badge = match tab {
                    ConsoleTab::Diagnostics if !self.demystified_cards.is_empty() => {
                        format!("{} ({})", tab.label(), self.demystified_cards.len())
                    }
                    ConsoleTab::Expl3Linter if !self.expl3_warnings.is_empty() => {
                        format!("{} ({})", tab.label(), self.expl3_warnings.len())
                    }
                    _ => tab.label().to_string(),
                };
                if ui
                    .selectable_label(self.console_tab == tab, badge)
                    .clicked()
                {
                    self.console_tab = tab;
                }
            }
            ui.with_layout(egui::Layout::right_to_left(egui::Align::Center), |ui| {
                if ui.small_button("✕").clicked() {
                    self.show_console = false;
                }
            });
        });
        ui.separator();

        egui::ScrollArea::vertical()
            .id_salt("console_drawer_scroll")
            .auto_shrink([false, false])
            .show(ui, |ui| match self.console_tab {
                ConsoleTab::Diagnostics => {
                    if self.demystified_cards.is_empty() {
                        ui.colored_label(
                            to_color32(EditorColorPalette::SUCCESS_TEAL),
                            "✓ Clean build — zero TeX errors or warnings.",
                        );
                    } else {
                        let cards = self.demystified_cards.clone();
                        for card in cards {
                            egui::Frame::group(ui.style()).show(ui, |ui| {
                                ui.horizontal(|ui| {
                                    if let Some(l) = card.line {
                                        if ui.small_button(format!("Line {l}")).clicked() {
                                            self.jump_editor_to_line(l);
                                        }
                                    }
                                    ui.strong(card.title);
                                    if let Some(ref fix) = card.fix {
                                        if ui.button(fix.button_label()).clicked() {
                                            let fixed = fix.apply(&self.tex_source);
                                            self.set_tex_with_undo(fixed);
                                            self.trigger_compile(false);
                                        }
                                    }
                                });
                                ui.label(&card.explanation);
                                ui.small(egui::RichText::new(&card.raw_message).monospace().weak());
                            });
                        }
                    }
                }
                ConsoleTab::Expl3Linter => {
                    if self.expl3_warnings.is_empty() {
                        ui.colored_label(
                            to_color32(EditorColorPalette::SUCCESS_TEAL),
                            "✓ All \\ExplSyntaxOn variable scopes and signature arities look valid.",
                        );
                    } else {
                        let warnings = self.expl3_warnings.clone();
                        for w in warnings {
                            ui.horizontal(|ui| {
                                if ui.small_button(format!("Line {}", w.line)).clicked() {
                                    self.jump_editor_to_line(w.line);
                                }
                                ui.colored_label(
                                    to_color32(EditorColorPalette::WARNING_AMBER),
                                    w.code,
                                );
                                ui.label(&w.message);
                            });
                        }
                    }
                }
                ConsoleTab::Preflight => {
                    let ready = self.preflight_report.is_submission_ready;
                    ui.colored_label(
                        if ready {
                            to_color32(EditorColorPalette::SUCCESS_TEAL)
                        } else {
                            to_color32(EditorColorPalette::ERROR_RED)
                        },
                        if ready {
                            "✓ Submission Ready — No Pre-Flight Blockers"
                        } else {
                            "⚠ Resolve Blocker Items Before Final Submission"
                        },
                    );
                    ui.add_space(4.0);
                    let items = self.preflight_report.items.clone();
                    for item in items {
                        ui.horizontal(|ui| {
                            let (icon, col) = match item.severity {
                                PreflightSeverity::Blocker => {
                                    ("✖", to_color32(EditorColorPalette::ERROR_RED))
                                }
                                PreflightSeverity::Warning => {
                                    ("⚠", to_color32(EditorColorPalette::WARNING_AMBER))
                                }
                                PreflightSeverity::Pass => {
                                    ("✓", to_color32(EditorColorPalette::SUCCESS_TEAL))
                                }
                            };
                            ui.colored_label(col, format!("{icon} [{}]", item.category));
                            if let Some(l) = item.line {
                                if ui.small_button(format!("L{l}")).clicked() {
                                    self.jump_editor_to_line(l);
                                }
                            }
                            ui.label(&item.message);
                            if let Some(ref fix) = item.fix {
                                if ui.small_button(fix.button_label()).clicked() {
                                    let fixed = fix.apply(&self.tex_source);
                                    self.set_tex_with_undo(fixed);
                                    self.trigger_compile(false);
                                }
                            }
                        });
                    }
                }
                ConsoleTab::Suggestions => {
                    let suggs = self.context_suggestions.clone();
                    for s in suggs {
                        egui::Frame::group(ui.style()).show(ui, |ui| {
                            ui.horizontal(|ui| {
                                ui.small(format!("[{}]", s.region_label));
                                ui.strong(s.title);
                                if ui.small_button("+ Insert").clicked() {
                                    if s.insert_in_preamble {
                                        let updated =
                                            insert_in_preamble(&self.tex_source, s.insert_snippet);
                                        self.set_tex_with_undo(updated);
                                    } else {
                                        self.active_buffer = ActiveBuffer::MainTex;
                                        self.insert_at_cursor(s.insert_snippet);
                                    }
                                }
                            });
                            ui.small(s.summary);
                        });
                    }
                }
                ConsoleTab::Transcript => {
                    let log = self
                        .latest_compile
                        .as_ref()
                        .map(|c| c.log_output.as_str())
                        .unwrap_or("No TeX transcript yet.");
                    ui.add(
                        egui::TextEdit::multiline(&mut log.to_owned())
                            .font(egui::TextStyle::Monospace)
                            .desired_width(f32::INFINITY),
                    );
                }
                ConsoleTab::Performance => {
                    ui.horizontal_wrapped(|ui| {
                        perf_metric_card(
                            ui,
                            "Single-Pass Lexer",
                            &format!("{} µs", self.telemetry.last_lex_micros),
                            "xxh3_64 line-cached DFA",
                        );
                        perf_metric_card(
                            ui,
                            "Static Analysis",
                            &format!("{} µs", self.telemetry.last_analysis_micros),
                            "Outline + Linter + Preflight + Spell",
                        );
                        perf_metric_card(
                            ui,
                            "Tectonic Engine",
                            &format!("{} ms", self.telemetry.last_compile_ms),
                            if self.telemetry.last_fast_pass {
                                "In-Process Single-Pass (reruns=0)"
                            } else if self.telemetry.last_in_process {
                                "In-Process Library (Zero Spawn)"
                            } else {
                                "Subprocess CLI"
                            },
                        );
                        perf_metric_card(
                            ui,
                            "SyncTeX Spatial Index",
                            &format!("{} µs", self.telemetry.last_synctex_micros),
                            "Zero-alloc byte scanner",
                        );
                        perf_metric_card(
                            ui,
                            "CoreGraphics Retina PDF",
                            &format!("{} µs", self.telemetry.last_pdf_raster_micros),
                            &format!("{} Metal GPU textures cached", self.telemetry.cached_gpu_pages),
                        );
                        perf_metric_card(
                            ui,
                            "UI Frame CPU Time",
                            &format!("{:.2} ms", self.telemetry.last_frame_ms),
                            "Native Apple Silicon wgpu/Metal",
                        );
                    });
                }
            });
    }

    pub fn render_status_bar(&mut self, ui: &mut egui::Ui) {
        ui.horizontal(|ui| {
            // Engine Status
            if self.engine_worker.is_compiling() {
                ui.spinner();
                ui.small("Typesetting...");
            } else if let Some(ref res) = self.latest_compile {
                let col = if res.success {
                    to_color32(EditorColorPalette::SUCCESS_TEAL)
                } else {
                    to_color32(EditorColorPalette::ERROR_RED)
                };
                ui.colored_label(
                    col,
                    egui::RichText::new(format!(
                        "● {} ({} ms{})",
                        res.engine_description,
                        res.duration_ms,
                        if res.fast_pass { " · Fast Pass" } else { "" }
                    ))
                    .small(),
                );
            }

            ui.separator();

            // Rubric Word / Abstract / Page Budgets
            let stats = self.academic_stats;
            let rub = self.settings.rubric;
            let word_badge = if rub.target_prose_words > 0 {
                format!(
                    "Words: {}/{} (~{} min)",
                    stats.prose_word_count, rub.target_prose_words, stats.estimated_reading_minutes
                )
            } else {
                format!("Words: {}", stats.prose_word_count)
            };
            if ui.small_button(word_badge).on_hover_text("Click to configure Rubric Word/Page Budgets").clicked() {
                self.show_rubric_modal = true;
            }

            if stats.abstract_word_count > 0 {
                ui.small(format!(
                    "Abstract: {}/{}",
                    stats.abstract_word_count, rub.max_abstract_words
                ));
            }

            if !rub.student_mode_hide_expl3 && stats.expl3_symbol_count > 0 {
                ui.small(format!("expl3: {} syms", stats.expl3_symbol_count));
            }

            // Right-side classic Office Zoom Stepper & Slider
            ui.with_layout(egui::Layout::right_to_left(egui::Align::Center), |ui| {
                if ui.small_button("+").clicked() {
                    self.pdf_fit_to_width = false;
                    self.pdf_zoom = (self.pdf_zoom + 0.10).min(4.0);
                }
                let mut zoom_pct = (self.pdf_zoom * 100.0).round();
                if ui
                    .add(
                        egui::Slider::new(&mut zoom_pct, 25.0..=400.0)
                            .show_value(false)
                            .trailing_fill(true),
                    )
                    .changed()
                {
                    self.pdf_fit_to_width = false;
                    self.pdf_zoom = (zoom_pct / 100.0).clamp(0.25, 4.0);
                }
                if ui.small_button("−").clicked() {
                    self.pdf_fit_to_width = false;
                    self.pdf_zoom = (self.pdf_zoom - 0.10).max(0.25);
                }
                if ui
                    .small_button(format!("{:.0}%", self.pdf_zoom * 100.0))
                    .on_hover_text("Snap Fit-to-Width")
                    .clicked()
                {
                    self.pdf_fit_to_width = true;
                }
            });
        });
    }
}

fn perf_metric_card(ui: &mut egui::Ui, label: &str, value: &str, sub: &str) {
    egui::Frame::group(ui.style()).show(ui, |ui| {
        ui.set_min_width(145.0);
        ui.small(label);
        ui.label(egui::RichText::new(value).strong().size(15.0));
        ui.label(egui::RichText::new(sub).size(10.0).weak());
    });
}

fn paint_segmented_sidebar_tabs(ui: &mut egui::Ui, active: &mut SidebarTab, is_light: bool) {
    let track_bg = if is_light {
        egui::Color32::from_rgb(0xE8, 0xEE, 0xF5)
    } else {
        egui::Color32::from_rgb(0x18, 0x1E, 0x2C)
    };
    let track_border = if is_light {
        egui::Color32::from_rgb(0xCB, 0xD5, 0xE1)
    } else {
        egui::Color32::from_rgb(0x28, 0x31, 0x46)
    };
    let active_pill_bg = if is_light {
        egui::Color32::WHITE
    } else {
        egui::Color32::from_rgb(0x2C, 0x36, 0x4F)
    };
    let active_icon_col = if is_light {
        egui::Color32::from_rgb(0x39, 0x49, 0xAB)
    } else {
        egui::Color32::from_rgb(0xE2, 0xE8, 0xF0)
    };
    let muted_icon_col = if is_light {
        egui::Color32::from_rgb(0x64, 0x74, 0x8B)
    } else {
        egui::Color32::from_rgb(0x94, 0xA3, 0xB8)
    };

    let total_w = ui.available_width().max(168.0);
    let track_h = 30.0;
    let (track_rect, _) = ui.allocate_exact_size(egui::vec2(total_w, track_h), egui::Sense::hover());
    ui.painter()
        .rect_filled(track_rect, egui::CornerRadius::same(7), track_bg);
    ui.painter().rect_stroke(
        track_rect,
        egui::CornerRadius::same(7),
        egui::Stroke::new(1.0, track_border),
        egui::StrokeKind::Inside,
    );

    let inner = track_rect.shrink(2.5);
    let seg_w = inner.width() / (SidebarTab::ALL.len() as f32);

    for (idx, tab) in SidebarTab::ALL.into_iter().enumerate() {
        let seg_rect = egui::Rect::from_min_size(
            egui::pos2(inner.min.x + (idx as f32) * seg_w, inner.min.y),
            egui::vec2(seg_w, inner.height()),
        );
        let resp = ui.interact(
            seg_rect,
            egui::Id::unique(("sidebar_seg_tab", idx)),
            egui::Sense::click(),
        );
        let is_sel = *active == tab;
        if is_sel {
            ui.painter()
                .rect_filled(seg_rect, egui::CornerRadius::same(5), active_pill_bg);
        } else if resp.hovered() {
            ui.painter().rect_filled(
                seg_rect,
                egui::CornerRadius::same(5),
                active_pill_bg.gamma_multiply(0.45),
            );
        }

        let icon_rect = egui::Rect::from_center_size(seg_rect.center(), egui::vec2(15.0, 15.0));
        paint_icon(
            ui.painter(),
            icon_rect,
            tab.icon(),
            if is_sel || resp.hovered() {
                active_icon_col
            } else {
                muted_icon_col
            },
        );

        if resp.on_hover_text(tab.label()).clicked() {
            *active = tab;
        }
    }
}

fn paint_outline_badge_row(
    ui: &mut egui::Ui,
    kind: OutlineItemKind,
    title: &str,
    line: usize,
    is_active: bool,
    is_light: bool,
) -> egui::Response {
    let (badge_txt, badge_rgb) = match kind {
        OutlineItemKind::Part => ("part", (59u8, 130u8, 246u8)),
        OutlineItemKind::Chapter => ("chapter", (59, 130, 246)),
        OutlineItemKind::Section => ("section", (37, 99, 235)),
        OutlineItemKind::Subsection => ("subsection", (56, 116, 203)),
        OutlineItemKind::Subsubsection => ("subsec", (71, 85, 105)),
        OutlineItemKind::BeamerFrame => ("frame", (99, 102, 241)),
        OutlineItemKind::Expl3Block => ("expl3", (147, 51, 234)),
        OutlineItemKind::MacroDef => ("xparse", (13, 148, 136)),
        OutlineItemKind::Label => ("label", (217, 119, 6)),
    };

    let indent_px = (kind.indent() as f32) * 10.0;
    let avail_w = ui.available_width();
    let row_h = 23.0;
    let (rect, resp) = ui.allocate_exact_size(egui::vec2(avail_w, row_h), egui::Sense::click());

    if is_active || resp.hovered() {
        let fill = if is_active {
            egui::Color32::from_rgba_unmultiplied(badge_rgb.0, badge_rgb.1, badge_rgb.2, 34)
        } else if is_light {
            egui::Color32::from_rgba_unmultiplied(15, 23, 42, 12)
        } else {
            egui::Color32::from_rgba_unmultiplied(148, 163, 184, 18)
        };
        ui.painter()
            .rect_filled(rect, egui::CornerRadius::same(5), fill);
    }

    let painter = ui.painter();
    let badge_font = egui::FontId::proportional(9.5);
    let badge_col = egui::Color32::from_rgb(badge_rgb.0, badge_rgb.1, badge_rgb.2);
    let badge_bg = egui::Color32::from_rgba_unmultiplied(badge_rgb.0, badge_rgb.1, badge_rgb.2, 38);
    let bgal = painter.layout_no_wrap(badge_txt.to_string(), badge_font.clone(), badge_col);
    let bw = bgal.size().x + 10.0;
    let brect = egui::Rect::from_min_size(
        egui::pos2(rect.min.x + 4.0 + indent_px, rect.center().y - 8.0),
        egui::vec2(bw, 16.0),
    );
    painter.rect_filled(brect, egui::CornerRadius::same(4), badge_bg);
    painter.text(
        brect.center(),
        egui::Align2::CENTER_CENTER,
        badge_txt,
        badge_font,
        if is_light {
            badge_col
        } else {
            egui::Color32::from_rgb(
                badge_rgb.0.saturating_add(75),
                badge_rgb.1.saturating_add(75),
                badge_rgb.2.saturating_add(75),
            )
        },
    );

    let line_str = format!("L{line}");
    let line_col = if is_light {
        egui::Color32::from_rgb(0x64, 0x74, 0x8B)
    } else {
        egui::Color32::from_rgb(0x64, 0x74, 0x8B)
    };
    painter.text(
        egui::pos2(rect.max.x - 4.0, rect.center().y),
        egui::Align2::RIGHT_CENTER,
        &line_str,
        egui::FontId::monospace(10.0),
        line_col,
    );

    let title_x = brect.max.x + 6.0;
    let max_title_w = (rect.max.x - 36.0 - title_x).max(24.0);
    let text_col = if is_light {
        egui::Color32::from_rgb(0x0F, 0x17, 0x2A)
    } else {
        egui::Color32::from_rgb(0xE2, 0xE8, 0xF0)
    };
    let mut clipped_title = title.to_string();
    let tfont = egui::FontId::proportional(11.5);
    while clipped_title.chars().count() > 4 {
        let g = painter.layout_no_wrap(clipped_title.clone(), tfont.clone(), text_col);
        if g.size().x <= max_title_w {
            break;
        }
        clipped_title.pop();
        if clipped_title.len() > 2 {
            clipped_title.pop();
            clipped_title.push('…');
        }
    }
    painter.text(
        egui::pos2(title_x, rect.center().y),
        egui::Align2::LEFT_CENTER,
        clipped_title,
        tfont,
        text_col,
    );

    resp
}
