//! All Studio Modals & Dialogs:
//! - Academic Paper Setup Wizard (`Shift+Cmd+N`)
//! - Smart Citations & CrossRef / DOI / arXiv / ISBN Search (`Shift+Cmd+K`)
//! - Structured BibTeX Entry Editor
//! - Visual Math, Matrix, Booktabs Table & PGFPlots Chart Studio
//! - Relative Figure Assistant (`figures/` + `subcaption`)
//! - Custom Font Manager (`Shift+Cmd+F`) with live specimen preview
//! - GitHub Multi-Project Repository Connect & Create (`Shift+Cmd+G`)
//! - On-Device AI Commit Suggestion Dialog (`Cmd+S` / `Opt+Cmd+S`)
//! - Project Commit History, Diff/Snapshot Viewer & Forward Restore (`Opt+Cmd+H`)
//! - Submission Bundle (`.zip`) Exporter (`Opt+Shift+Cmd+E`)
//! - Rubric Word/Page Budgets & Release Auto-Updater

use crate::state::{
    to_color32, ActiveBuffer, AsyncJobMessage, FontCatalogSelection, FontManagerScope, StudioApp,
    VisualToolTab,
};
use latexap_core::{
    academic::{
        export_submission_zip, generate_booktabs_table, generate_citation_key,
        generate_figure_snippet, generate_matrix_latex, generate_pgfplots_chart,
        parse_csv_to_grid, smart_citation_lookup, CitationCommandKind, PgfPlotKind,
    },
    templates::{
        generate_wizard_document, insert_in_preamble, BibliographyStylePreset, CTAN_FONT_PRESETS,
        STARTER_TEMPLATES,
    },
    themes::EditorColorPalette,
};
use latexap_workspace::{
    ai_commit::{generate_commit_suggestion, GgufModelPreset, LocalLlmBackend},
    fonts::{
        apply_fontspec_declaration, delete_managed_font, import_font_file,
        is_font_referenced_in_source, load_managed_fonts, rename_managed_font, LaTeXFontRole,
    },
    git_repo::{
        connect_repo, create_new_github_repository, create_project, load_commit_snapshot,
        restore_project_commit, stage_figure_file, GitAuthMethod,
    },
};
use rustc_hash::FxHashSet;

impl StudioApp {
    pub fn render_modals(&mut self, ctx: &egui::Context) {
        if self.show_paper_wizard {
            self.modal_paper_wizard(ctx);
        }
        if self.show_citation_modal {
            self.modal_smart_citations(ctx);
        }
        if self.show_bib_editor_modal {
            self.modal_bib_entry_editor(ctx);
        }
        if self.show_visual_tools_modal {
            self.modal_visual_tools(ctx);
        }
        if self.show_figure_modal {
            self.modal_figure_assistant(ctx);
        }
        if self.show_font_manager_modal {
            self.modal_font_manager(ctx);
        }
        if self.show_github_modal {
            self.modal_github_workspace(ctx);
        }
        if self.show_commit_modal {
            self.modal_ai_commit(ctx);
        }
        if self.show_history_modal {
            self.modal_project_history(ctx);
        }
        if self.show_export_zip_modal {
            self.modal_export_zip(ctx);
        }
        if self.show_rubric_modal {
            self.modal_rubric_targets(ctx);
        }
        if self.show_update_modal {
            self.modal_release_updater(ctx);
        }
    }

    fn modal_paper_wizard(&mut self, ctx: &egui::Context) {
        let mut open = self.show_paper_wizard;
        let mut generate = false;
        egui::Window::new("✨ Academic Paper Setup Wizard")
            .open(&mut open)
            .resizable(false)
            .default_width(480.0)
            .show(ctx, |ui| {
                egui::Grid::new("paper_wizard_grid")
                    .num_columns(2)
                    .spacing([12.0, 8.0])
                    .show(ui, |ui| {
                        ui.label("Base Template:");
                        egui::ComboBox::from_id_salt("wiz_tmpl")
                            .selected_text(
                                STARTER_TEMPLATES
                                    .iter()
                                    .find(|t| t.id == self.wizard_cfg.template_id)
                                    .map(|t| t.name)
                                    .unwrap_or("Select template"),
                            )
                            .show_ui(ui, |ui| {
                                for t in STARTER_TEMPLATES {
                                    ui.selectable_value(
                                        &mut self.wizard_cfg.template_id,
                                        t.id.to_string(),
                                        t.name,
                                    );
                                }
                            });
                        ui.end_row();

                        ui.label("Paper Title:");
                        ui.text_edit_singleline(&mut self.wizard_cfg.title);
                        ui.end_row();

                        ui.label("Author(s):");
                        ui.text_edit_singleline(&mut self.wizard_cfg.author);
                        ui.end_row();

                        ui.label("Institution:");
                        ui.text_edit_singleline(&mut self.wizard_cfg.institution);
                        ui.end_row();

                        ui.label("Course / Venue:");
                        ui.text_edit_singleline(&mut self.wizard_cfg.course_or_venue);
                        ui.end_row();

                        ui.label("Paper Size & Font:");
                        ui.horizontal(|ui| {
                            ui.selectable_value(
                                &mut self.wizard_cfg.paper_size,
                                "letterpaper".to_string(),
                                "US Letter",
                            );
                            ui.selectable_value(
                                &mut self.wizard_cfg.paper_size,
                                "a4paper".to_string(),
                                "A4",
                            );
                            ui.separator();
                            for pt in [10u8, 11, 12] {
                                ui.selectable_value(
                                    &mut self.wizard_cfg.base_font_size_pt,
                                    pt,
                                    format!("{pt}pt"),
                                );
                            }
                        });
                        ui.end_row();

                        ui.label("Bibliography Style:");
                        egui::ComboBox::from_id_salt("wiz_bib_style")
                            .selected_text(self.wizard_cfg.bibliography_style.display_name())
                            .show_ui(ui, |ui| {
                                for s in BibliographyStylePreset::ALL {
                                    ui.selectable_value(
                                        &mut self.wizard_cfg.bibliography_style,
                                        s,
                                        s.display_name(),
                                    );
                                }
                            });
                        ui.end_row();
                    });

                ui.add_space(6.0);
                ui.checkbox(&mut self.wizard_cfg.two_column, "Two-Column Layout");
                ui.checkbox(
                    &mut self.wizard_cfg.double_spacing,
                    "Double-Spaced Manuscript (setspace)",
                );
                ui.checkbox(
                    &mut self.wizard_cfg.anonymized_blind_review,
                    "Anonymized Double-Blind Review (lineno + hidden author)",
                );
                ui.checkbox(
                    &mut self.wizard_cfg.alias_emph_to_textit,
                    "Alias \\emph to \\textit",
                );

                ui.separator();
                ui.horizontal(|ui| {
                    if ui.button("Generate & Typeset Manuscript").clicked() {
                        generate = true;
                    }
                });
            });

        self.show_paper_wizard = open && !generate;
        if generate {
            let doc = generate_wizard_document(&self.wizard_cfg);
            self.set_tex_with_undo(doc);
            self.active_buffer = ActiveBuffer::MainTex;
            self.trigger_compile(true);
            self.show_toast("Generated configured academic paper.");
        }
    }

    fn modal_smart_citations(&mut self, ctx: &egui::Context) {
        let mut open = self.show_citation_modal;
        let mut inserted_citation: Option<String> = None;

        egui::Window::new("❝ Smart Citations — CrossRef, DOI, arXiv & ISBN")
            .open(&mut open)
            .default_width(560.0)
            .show(ctx, |ui| {
                ui.horizontal(|ui| {
                    ui.label("Command:");
                    for k in CitationCommandKind::ALL {
                        ui.selectable_value(&mut self.citation_cmd_kind, k, k.command());
                    }
                    ui.separator();
                    ui.label("Page:");
                    ui.add(
                        egui::TextEdit::singleline(&mut self.citation_page_locator)
                            .desired_width(70.0)
                            .hint_text("p. 42"),
                    );
                });

                ui.separator();
                ui.label(egui::RichText::new("Search CrossRef or Fetch by DOI / arXiv / ISBN").strong());
                ui.horizontal(|ui| {
                    let resp = ui.add(
                        egui::TextEdit::singleline(&mut self.citation_search_query)
                            .desired_width(380.0)
                            .hint_text("e.g. 10.1093/comjnl/27.2.97, 1706.03762, ISBN, or 'Attention Is All You Need'"),
                    );
                    let enter = resp.lost_focus() && ui.input(|i| i.key_pressed(egui::Key::Enter));
                    if (ui.button("🔍 Search / Fetch").clicked() || enter)
                        && !self.citation_lookup_loading
                    {
                        let q = self.citation_search_query.clone();
                        let existing: FxHashSet<String> =
                            self.bib_entries.iter().map(|e| e.key.clone()).collect();
                        let tx = self.async_tx.clone();
                        self.citation_lookup_loading = true;
                        std::thread::spawn(move || {
                            let res = smart_citation_lookup(&q, &existing);
                            let _ = tx.send(AsyncJobMessage::CitationLookupResult(res));
                        });
                    }
                    if self.citation_lookup_loading {
                        ui.spinner();
                    }
                });

                if !self.citation_lookup_results.is_empty() {
                    ui.add_space(4.0);
                    ui.small("Network Lookup Results:");
                    egui::ScrollArea::vertical()
                        .id_salt("cite_lookup_scroll")
                        .max_height(170.0)
                        .show(ui, |ui| {
                            let results = self.citation_lookup_results.clone();
                            for item in results {
                                egui::Frame::group(ui.style()).show(ui, |ui| {
                                    ui.horizontal(|ui| {
                                        ui.strong(&item.key);
                                        ui.small(format!("({}) {}", item.year, item.venue));
                                        ui.with_layout(
                                            egui::Layout::right_to_left(egui::Align::Center),
                                            |ui| {
                                                if ui.small_button("+ Add & Cite").clicked() {
                                                    let mut entries = self.bib_entries.clone();
                                                    if !entries.iter().any(|e| e.key == item.key) {
                                                        entries.push(item.clone());
                                                        self.update_bib_entries_into_buffer(entries);
                                                    }
                                                    inserted_citation = Some(
                                                        self.citation_cmd_kind.format_citation(
                                                            &item.key,
                                                            &self.citation_page_locator,
                                                        ),
                                                    );
                                                }
                                            },
                                        );
                                    });
                                    ui.label(&item.title);
                                    ui.small(&item.author);
                                });
                            }
                        });
                }

                ui.separator();
                ui.horizontal(|ui| {
                    ui.strong(format!(
                        "Project Bibliography — references.bib ({})",
                        self.bib_entries.len()
                    ));
                    if ui.small_button("+ Manual BibTeX Entry").clicked() {
                        self.editing_bib_entry = Default::default();
                        self.editing_bib_original_key = None;
                        self.show_bib_editor_modal = true;
                    }
                });

                egui::ScrollArea::vertical()
                    .id_salt("cite_existing_scroll")
                    .max_height(190.0)
                    .show(ui, |ui| {
                        for entry in self.bib_entries.clone() {
                            ui.horizontal(|ui| {
                                if ui.button("Insert").clicked() {
                                    inserted_citation = Some(
                                        self.citation_cmd_kind.format_citation(
                                            &entry.key,
                                            &self.citation_page_locator,
                                        ),
                                    );
                                }
                                ui.strong(&entry.key);
                                ui.label(format!("— {} ({})", entry.title, entry.year));
                            });
                        }
                    });
            });

        self.show_citation_modal = open && inserted_citation.is_none();
        if let Some(cmd) = inserted_citation {
            self.active_buffer = ActiveBuffer::MainTex;
            self.insert_at_cursor(&cmd);
        }
    }

    fn modal_bib_entry_editor(&mut self, ctx: &egui::Context) {
        let mut open = self.show_bib_editor_modal;
        let mut save_clicked = false;
        let mut delete_clicked = false;

        egui::Window::new("📚 Structured BibTeX Entry Editor")
            .open(&mut open)
            .resizable(false)
            .default_width(440.0)
            .show(ctx, |ui| {
                egui::Grid::new("bib_editor_grid")
                    .num_columns(2)
                    .spacing([10.0, 8.0])
                    .show(ui, |ui| {
                        ui.label("Entry Type:");
                        egui::ComboBox::from_id_salt("bib_type_combo")
                            .selected_text(&self.editing_bib_entry.entry_type)
                            .show_ui(ui, |ui| {
                                for t in [
                                    "article",
                                    "inproceedings",
                                    "book",
                                    "incollection",
                                    "phdthesis",
                                    "misc",
                                ] {
                                    ui.selectable_value(
                                        &mut self.editing_bib_entry.entry_type,
                                        t.to_string(),
                                        t,
                                    );
                                }
                            });
                        ui.end_row();

                        ui.label("Author(s):");
                        ui.text_edit_singleline(&mut self.editing_bib_entry.author);
                        ui.end_row();

                        ui.label("Title:");
                        ui.text_edit_singleline(&mut self.editing_bib_entry.title);
                        ui.end_row();

                        ui.label("Journal / Venue:");
                        ui.text_edit_singleline(&mut self.editing_bib_entry.venue);
                        ui.end_row();

                        ui.label("Year:");
                        ui.text_edit_singleline(&mut self.editing_bib_entry.year);
                        ui.end_row();

                        ui.label("DOI:");
                        ui.text_edit_singleline(&mut self.editing_bib_entry.doi);
                        ui.end_row();

                        ui.label("Citation Key:");
                        ui.horizontal(|ui| {
                            ui.text_edit_singleline(&mut self.editing_bib_entry.key);
                            if ui.small_button("Auto-Key").clicked() {
                                let existing: FxHashSet<String> = self
                                    .bib_entries
                                    .iter()
                                    .map(|e| e.key.clone())
                                    .collect();
                                self.editing_bib_entry.key = generate_citation_key(
                                    &self.editing_bib_entry.author,
                                    &self.editing_bib_entry.year,
                                    &self.editing_bib_entry.title,
                                    &existing,
                                );
                            }
                        });
                        ui.end_row();
                    });

                ui.separator();
                ui.horizontal(|ui| {
                    if ui.button("Save to references.bib").clicked() {
                        save_clicked = true;
                    }
                    if self.editing_bib_original_key.is_some() && ui.button("Delete Entry").clicked()
                    {
                        delete_clicked = true;
                    }
                });
            });

        if save_clicked {
            if self.editing_bib_entry.key.trim().is_empty() {
                let existing: FxHashSet<String> =
                    self.bib_entries.iter().map(|e| e.key.clone()).collect();
                self.editing_bib_entry.key = generate_citation_key(
                    &self.editing_bib_entry.author,
                    &self.editing_bib_entry.year,
                    &self.editing_bib_entry.title,
                    &existing,
                );
            }
            let mut entries = self.bib_entries.clone();
            if let Some(ref orig_key) = self.editing_bib_original_key {
                if let Some(slot) = entries.iter_mut().find(|e| &e.key == orig_key) {
                    *slot = self.editing_bib_entry.clone();
                } else {
                    entries.push(self.editing_bib_entry.clone());
                }
            } else {
                entries.push(self.editing_bib_entry.clone());
            }
            self.update_bib_entries_into_buffer(entries);
            open = false;
        } else if delete_clicked {
            if let Some(ref orig_key) = self.editing_bib_original_key {
                let mut entries = self.bib_entries.clone();
                entries.retain(|e| &e.key != orig_key);
                self.update_bib_entries_into_buffer(entries);
            }
            open = false;
        }

        self.show_bib_editor_modal = open;
    }

    fn modal_visual_tools(&mut self, ctx: &egui::Context) {
        let mut open = self.show_visual_tools_modal;
        let mut snippet_to_insert: Option<(String, Option<&'static str>)> = None;

        egui::Window::new("∑ Visual Math, Matrix, Booktabs Table & PGFPlots Chart Studio")
            .open(&mut open)
            .default_width(580.0)
            .show(ctx, |ui| {
                ui.horizontal(|ui| {
                    ui.selectable_value(
                        &mut self.visual_tool_tab,
                        VisualToolTab::MathPalette,
                        "∑ Math Palette",
                    );
                    ui.selectable_value(
                        &mut self.visual_tool_tab,
                        VisualToolTab::Matrix,
                        "⊞ Matrix",
                    );
                    ui.selectable_value(
                        &mut self.visual_tool_tab,
                        VisualToolTab::TableGrid,
                        "▦ Booktabs Table",
                    );
                    ui.selectable_value(
                        &mut self.visual_tool_tab,
                        VisualToolTab::ChartBuilder,
                        "📈 PGFPlots Chart",
                    );
                });
                ui.separator();

                match self.visual_tool_tab {
                    VisualToolTab::MathPalette => {
                        ui.label("Click any symbol or operator structure to insert at cursor:");
                        ui.horizontal_wrapped(|ui| {
                            for (disp, code) in [
                                ("a/b", r"\frac{a}{b}"),
                                ("√x", r"\sqrt{x}"),
                                ("∑", r"\sum_{i=1}^{n} "),
                                ("∫", r"\int_{a}^{b} f(x)\,\mathrm{d}x"),
                                ("∏", r"\prod_{i=1}^{n} "),
                                ("∂f/∂x", r"\frac{\partial f}{\partial x}"),
                                ("∇", r"\nabla "),
                                ("‖x‖", r"\lVert x \rVert"),
                                ("⟨x,y⟩", r"\langle x, y \rangle"),
                                ("ℝ", r"\mathbb{R}"),
                                ("𝔼", r"\mathbb{E}"),
                                ("𝒪", r"\mathcal{O}"),
                                ("α", r"\alpha"),
                                ("β", r"\beta"),
                                ("γ", r"\gamma"),
                                ("θ", r"\theta"),
                                ("λ", r"\lambda"),
                                ("σ", r"\sigma"),
                                ("Ω", r"\Omega"),
                                ("≤", r"\le "),
                                ("≥", r"\ge "),
                                ("≠", r"\ne "),
                                ("≈", r"\approx "),
                                ("∈", r"\in "),
                                ("→", r"\to "),
                                ("⇒", r"\Rightarrow "),
                            ] {
                                if ui.button(disp).on_hover_text(code).clicked() {
                                    snippet_to_insert = Some((code.to_string(), None));
                                }
                            }
                        });
                    }
                    VisualToolTab::Matrix => {
                        ui.horizontal(|ui| {
                            ui.label("Bracket Style:");
                            for env in ["pmatrix", "bmatrix", "vmatrix", "Bmatrix"] {
                                ui.selectable_value(&mut self.matrix_env, env.to_string(), env);
                            }
                        });
                        ui.horizontal(|ui| {
                            ui.add(egui::Slider::new(&mut self.matrix_rows, 1..=8).text("Rows"));
                            ui.add(egui::Slider::new(&mut self.matrix_cols, 1..=8).text("Cols"));
                            ui.checkbox(&mut self.matrix_identity, "Identity Matrix");
                        });
                        let preview = generate_matrix_latex(
                            &self.matrix_env,
                            self.matrix_rows,
                            self.matrix_cols,
                            self.matrix_identity,
                        );
                        ui.code(&preview);
                        if ui.button("Insert Matrix").clicked() {
                            snippet_to_insert = Some((preview, Some("\\usepackage{amsmath}")));
                        }
                    }
                    VisualToolTab::TableGrid => {
                        ui.horizontal(|ui| {
                            ui.checkbox(&mut self.table_use_csv, "CSV / TSV Mode");
                            ui.separator();
                            ui.label("Alignment:");
                            for (lbl, ch) in [("Left", 'l'), ("Center", 'c'), ("Right", 'r')] {
                                ui.selectable_value(&mut self.table_align, ch, lbl);
                            }
                        });
                        ui.horizontal(|ui| {
                            ui.label("Caption:");
                            ui.text_edit_singleline(&mut self.table_caption);
                            ui.label("Label:");
                            ui.text_edit_singleline(&mut self.table_label);
                        });

                        if self.table_use_csv {
                            ui.add(
                                egui::TextEdit::multiline(&mut self.table_csv_input)
                                    .desired_rows(5)
                                    .font(egui::TextStyle::Monospace)
                                    .desired_width(f32::INFINITY),
                            );
                        } else {
                            ui.horizontal(|ui| {
                                if ui.small_button("+ Row").clicked() && self.table_grid.len() < 20 {
                                    let cols = self.table_grid.first().map(|r| r.len()).unwrap_or(3);
                                    self.table_grid.push(vec![String::new(); cols]);
                                }
                                if ui.small_button("− Row").clicked() && self.table_grid.len() > 1 {
                                    self.table_grid.pop();
                                }
                                if ui.small_button("+ Col").clicked() {
                                    for r in &mut self.table_grid {
                                        if r.len() < 10 {
                                            r.push(String::new());
                                        }
                                    }
                                }
                                if ui.small_button("− Col").clicked() {
                                    for r in &mut self.table_grid {
                                        if r.len() > 1 {
                                            r.pop();
                                        }
                                    }
                                }
                            });

                            egui::Grid::new("visual_2d_table_grid").show(ui, |ui| {
                                for row in &mut self.table_grid {
                                    for cell in row {
                                        ui.add(
                                            egui::TextEdit::singleline(cell).desired_width(110.0),
                                        );
                                    }
                                    ui.end_row();
                                }
                            });
                        }

                        if ui.button("Insert Booktabs Table").clicked() {
                            let grid = if self.table_use_csv {
                                parse_csv_to_grid(&self.table_csv_input)
                            } else {
                                self.table_grid.clone()
                            };
                            let latex = generate_booktabs_table(
                                &grid,
                                self.table_align,
                                &self.table_caption,
                                &self.table_label,
                            );
                            snippet_to_insert = Some((latex, Some("\\usepackage{booktabs}")));
                        }
                    }
                    VisualToolTab::ChartBuilder => {
                        ui.horizontal(|ui| {
                            for k in PgfPlotKind::ALL {
                                ui.selectable_value(&mut self.chart_kind, k, k.label());
                            }
                        });
                        ui.horizontal(|ui| {
                            ui.label("X Label:");
                            ui.text_edit_singleline(&mut self.chart_xlabel);
                            ui.label("Y Label:");
                            ui.text_edit_singleline(&mut self.chart_ylabel);
                        });
                        ui.horizontal(|ui| {
                            ui.label("Caption:");
                            ui.text_edit_singleline(&mut self.chart_caption);
                            ui.label("Label:");
                            ui.text_edit_singleline(&mut self.chart_label);
                        });
                        ui.small("CSV Data (X,Y):");
                        ui.add(
                            egui::TextEdit::multiline(&mut self.chart_csv)
                                .desired_rows(5)
                                .font(egui::TextStyle::Monospace)
                                .desired_width(f32::INFINITY),
                        );
                        if ui.button("Insert PGFPlots Figure").clicked() {
                            let code = generate_pgfplots_chart(
                                &self.chart_csv,
                                self.chart_kind,
                                &self.chart_xlabel,
                                &self.chart_ylabel,
                                &self.chart_caption,
                                &self.chart_label,
                            );
                            snippet_to_insert = Some((
                                code,
                                Some("\\usepackage{pgfplots}\n\\pgfplotsset{compat=1.18}"),
                            ));
                        }
                    }
                }
            });

        if let Some((snippet, maybe_pkg)) = snippet_to_insert {
            if let Some(pkg_lines) = maybe_pkg {
                let first_pkg = pkg_lines.lines().next().unwrap_or(pkg_lines);
                if !self.tex_source.contains(first_pkg) {
                    let with_pkg = insert_in_preamble(&self.tex_source, pkg_lines);
                    self.set_tex_with_undo(with_pkg);
                }
            }
            self.active_buffer = ActiveBuffer::MainTex;
            self.insert_at_cursor(&snippet);
            open = false;
        }
        self.show_visual_tools_modal = open;
    }

    fn modal_figure_assistant(&mut self, ctx: &egui::Context) {
        let mut open = self.show_figure_modal;
        let mut insert_fig = false;

        egui::Window::new("🖼 Relative Figure Assistant (figures/)")
            .open(&mut open)
            .resizable(false)
            .default_width(460.0)
            .show(ctx, |ui| {
                ui.checkbox(
                    &mut self.fig_side_by_side,
                    "Side-by-Side Two-Panel Subfigure Layout (subcaption)",
                );
                ui.horizontal(|ui| {
                    ui.label("Image 1:");
                    ui.text_edit_singleline(&mut self.fig_path_1);
                    if ui.button("Browse...").clicked() {
                        if let Some(src) = rfd::FileDialog::new()
                            .add_filter("Images & Vector PDF", &["png", "jpg", "jpeg", "pdf"])
                            .pick_file()
                        {
                            let stage_dir = self.document_dir.clone().unwrap_or_else(|| {
                                std::env::temp_dir().join("LaTeXaP-TempFigures")
                            });
                            match stage_figure_file(&src, &stage_dir) {
                                Ok(rel) => self.fig_path_1 = rel,
                                Err(e) => self.show_toast(e),
                            }
                        }
                    }
                });

                if self.fig_side_by_side {
                    ui.horizontal(|ui| {
                        ui.label("Image 2:");
                        ui.text_edit_singleline(&mut self.fig_path_2);
                        if ui.button("Browse...").clicked() {
                            if let Some(src) = rfd::FileDialog::new()
                                .add_filter("Images & Vector PDF", &["png", "jpg", "jpeg", "pdf"])
                                .pick_file()
                            {
                                let stage_dir = self.document_dir.clone().unwrap_or_else(|| {
                                    std::env::temp_dir().join("LaTeXaP-TempFigures")
                                });
                                match stage_figure_file(&src, &stage_dir) {
                                    Ok(rel) => self.fig_path_2 = rel,
                                    Err(e) => self.show_toast(e),
                                }
                            }
                        }
                    });
                }

                ui.add(
                    egui::Slider::new(&mut self.fig_width, 0.25..=1.0).text("Width (×\\textwidth)"),
                );
                ui.horizontal(|ui| {
                    ui.label("Caption:");
                    ui.text_edit_singleline(&mut self.fig_caption);
                });
                ui.horizontal(|ui| {
                    ui.label("Label:");
                    ui.text_edit_singleline(&mut self.fig_label);
                });

                ui.separator();
                if ui.button("Insert Figure Environment").clicked() {
                    insert_fig = true;
                }
            });

        if insert_fig {
            if !self.tex_source.contains("{graphicx}") {
                let updated = insert_in_preamble(&self.tex_source, "\\usepackage{graphicx}");
                self.set_tex_with_undo(updated);
            }
            if self.fig_side_by_side && !self.tex_source.contains("{subcaption}") {
                let updated = insert_in_preamble(&self.tex_source, "\\usepackage{subcaption}");
                self.set_tex_with_undo(updated);
            }
            let snippet = generate_figure_snippet(
                &self.fig_path_1,
                self.fig_side_by_side.then_some(self.fig_path_2.as_str()),
                self.fig_width,
                &self.fig_caption,
                &self.fig_label,
            );
            self.active_buffer = ActiveBuffer::MainTex;
            self.insert_at_cursor(&snippet);
            open = false;
        }
        self.show_figure_modal = open;
    }

    fn modal_font_manager(&mut self, ctx: &egui::Context) {
        let mut open = self.show_font_manager_modal;
        let egui_ctx = ctx.clone();

        egui::Window::new("Aa Font Manager — Custom, CTAN & System Fonts")
            .open(&mut open)
            .default_width(740.0)
            .default_height(480.0)
            .show(ctx, |ui| {
                // Top Scope & Import Bar (matching FontManagerView.swift)
                ui.horizontal(|ui| {
                    ui.selectable_value(
                        &mut self.font_mgr_scope,
                        FontManagerScope::DocumentFontspec,
                        "Document Fonts (XeTeX fontspec & CTAN)",
                    );
                    ui.selectable_value(
                        &mut self.font_mgr_scope,
                        FontManagerScope::EditorFont,
                        "Code Editor Font",
                    );

                    if self.font_mgr_scope == FontManagerScope::EditorFont {
                        ui.separator();
                        ui.checkbox(
                            &mut self.font_mgr_show_proportional_in_editor,
                            "Show proportional fonts",
                        );
                    }

                    ui.with_layout(egui::Layout::right_to_left(egui::Align::Center), |ui| {
                        if ui.button("+ Import .ttf / .otf / .ttc...").clicked() {
                            if let Some(p) = rfd::FileDialog::new()
                                .add_filter("Font Files", &["ttf", "otf", "ttc"])
                                .pick_file()
                            {
                                match import_font_file(&p) {
                                    Ok(rec) => {
                                        let new_id = rec.id.clone();
                                        self.managed_fonts =
                                            load_managed_fonts().unwrap_or_default();
                                        self.install_custom_egui_fonts(&egui_ctx);
                                        self.font_mgr_selection =
                                            Some(FontCatalogSelection::Custom(new_id));
                                        self.show_toast(format!("Imported {}", rec.display_name));
                                    }
                                    Err(e) => self.show_toast(e),
                                }
                            }
                        }
                    });
                });

                ui.add_space(4.0);
                ui.horizontal(|ui| {
                    ui.label("Search:");
                    ui.add(
                        egui::TextEdit::singleline(&mut self.font_mgr_search)
                            .desired_width(340.0)
                            .hint_text(format!(
                                "Filter {} macOS system fonts, 6 CTAN packages & {} custom fonts...",
                                self.macos_system_fonts.len(),
                                self.managed_fonts.len()
                            )),
                    );
                    if !self.font_mgr_search.is_empty() && ui.small_button("Clear").clicked() {
                        self.font_mgr_search.clear();
                    }
                });

                ui.separator();

                let q = self.font_mgr_search.trim().to_ascii_lowercase();
                let only_mono = self.font_mgr_scope == FontManagerScope::EditorFont
                    && !self.font_mgr_show_proportional_in_editor;

                let filtered_custom: Vec<_> = self
                    .managed_fonts
                    .iter()
                    .filter(|f| !only_mono || f.is_monospace)
                    .filter(|f| {
                        q.is_empty()
                            || f.display_name.to_ascii_lowercase().contains(&q)
                            || f.file_name.to_ascii_lowercase().contains(&q)
                    })
                    .cloned()
                    .collect();

                let filtered_ctan: Vec<_> = if self.font_mgr_scope == FontManagerScope::DocumentFontspec {
                    CTAN_FONT_PRESETS
                        .iter()
                        .filter(|p| {
                            q.is_empty()
                                || p.name.to_ascii_lowercase().contains(&q)
                                || p.description.to_ascii_lowercase().contains(&q)
                        })
                        .collect()
                } else {
                    Vec::new()
                };

                let filtered_system: Vec<_> = self
                    .macos_system_fonts
                    .iter()
                    .filter(|s| !only_mono || s.is_monospace)
                    .filter(|s| q.is_empty() || s.family_name.to_ascii_lowercase().contains(&q))
                    .cloned()
                    .collect();

                // Ensure a valid selection is always highlighted
                if self.font_mgr_selection.is_none() {
                    self.font_mgr_selection = filtered_custom
                        .first()
                        .map(|f| FontCatalogSelection::Custom(f.id.clone()))
                        .or_else(|| {
                            filtered_ctan
                                .first()
                                .map(|p| FontCatalogSelection::Ctan(p.id.to_string()))
                        })
                        .or_else(|| {
                            filtered_system
                                .first()
                                .map(|s| FontCatalogSelection::System(s.family_name.clone()))
                        });
                }

                ui.columns(2, |cols| {
                    // ========================================================
                    // Left Column: Unified Custom + CTAN + macOS System Catalog
                    // ========================================================
                    egui::ScrollArea::vertical()
                        .id_salt("font_mgr_catalog_scroll")
                        .max_height(360.0)
                        .show(&mut cols[0], |ui| {
                            // 1. Custom Fonts Section
                            ui.label(
                                egui::RichText::new(format!(
                                    "CUSTOM IMPORTED FONTS ({})",
                                    filtered_custom.len()
                                ))
                                .size(10.0)
                                .strong()
                                .weak(),
                            );
                            if filtered_custom.is_empty() {
                                ui.small("None matching filter.");
                            } else {
                                for rec in &filtered_custom {
                                    let sel = FontCatalogSelection::Custom(rec.id.clone());
                                    let is_sel = self.font_mgr_selection.as_ref() == Some(&sel);
                                    let active_in_doc = self.tex_source.contains(&rec.file_name);
                                    let label = if active_in_doc {
                                        format!(
                                            "{}  [{}]  • In Preamble",
                                            rec.display_name,
                                            rec.format.to_uppercase()
                                        )
                                    } else {
                                        format!(
                                            "{}  [{}]",
                                            rec.display_name,
                                            rec.format.to_uppercase()
                                        )
                                    };
                                    if ui.selectable_label(is_sel, label).clicked() {
                                        self.font_mgr_selection = Some(sel);
                                    }
                                }
                            }

                            // 2. CTAN Font Presets Section
                            if !filtered_ctan.is_empty() {
                                ui.add_space(6.0);
                                ui.label(
                                    egui::RichText::new(format!(
                                        "CTAN FONT PACKAGES ({})",
                                        filtered_ctan.len()
                                    ))
                                    .size(10.0)
                                    .strong()
                                    .weak(),
                                );
                                for preset in &filtered_ctan {
                                    let sel = FontCatalogSelection::Ctan(preset.id.to_string());
                                    let is_sel = self.font_mgr_selection.as_ref() == Some(&sel);
                                    if ui
                                        .selectable_label(is_sel, format!("{}  [CTAN]", preset.name))
                                        .clicked()
                                    {
                                        self.font_mgr_selection = Some(sel);
                                    }
                                }
                            }

                            // 3. OS System Fonts Section
                            ui.add_space(6.0);
                            ui.label(
                                egui::RichText::new(format!(
                                    "SYSTEM FONTS ({})",
                                    filtered_system.len()
                                ))
                                .size(10.0)
                                .strong()
                                .weak(),
                            );
                            for sys in &filtered_system {
                                let sel = FontCatalogSelection::System(sys.family_name.clone());
                                let is_sel = self.font_mgr_selection.as_ref() == Some(&sel);
                                let is_ed = self.settings.editor_font_family == sys.family_name;
                                let tag = if is_ed {
                                    " • Editor Active"
                                } else if sys.is_monospace {
                                    " [Mono]"
                                } else {
                                    ""
                                };
                                if ui
                                    .selectable_label(
                                        is_sel,
                                        format!("{}{}", sys.family_name, tag),
                                    )
                                    .clicked()
                                {
                                    self.font_mgr_selection = Some(sel);
                                }
                            }
                        });

                    // ========================================================
                    // Right Column: Live Specimen Card & Role / Editor Actions
                    // ========================================================
                    let rui = &mut cols[1];
                    match self.font_mgr_selection.clone() {
                        Some(FontCatalogSelection::Custom(cid)) => {
                            if let Some(rec) =
                                self.managed_fonts.iter().find(|f| f.id == cid).cloned()
                            {
                                rui.heading(&rec.display_name);
                                rui.small(format!(
                                    "Custom {} Font · {} ({:.1} KB)",
                                    rec.format.to_uppercase(),
                                    rec.file_name,
                                    rec.file_size_bytes as f64 / 1024.0
                                ));
                                rui.add_space(6.0);

                                let fam = egui::FontFamily::Name(
                                    format!("specimen_{}", rec.id).into(),
                                );
                                self.render_font_specimen_card(rui, fam);
                                rui.add_space(8.0);

                                if self.font_mgr_scope == FontManagerScope::DocumentFontspec {
                                    self.render_fontspec_role_controls(rui, &rec.file_name);
                                } else if rui
                                    .button("Set as Active Code Editor Font")
                                    .clicked()
                                {
                                    self.settings.editor_font_family = rec.display_name.clone();
                                    self.install_custom_egui_fonts(&egui_ctx);
                                    self.show_toast(format!(
                                        "Editor font set to {}",
                                        rec.display_name
                                    ));
                                }

                                rui.separator();
                                rui.horizontal(|ui| {
                                    if ui.small_button("Rename...").clicked() {
                                        self.font_rename_target =
                                            Some((rec.id.clone(), rec.display_name.clone()));
                                    }
                                    let in_use = is_font_referenced_in_source(
                                        &self.tex_source,
                                        &rec.file_name,
                                    );
                                    let del_lbl = if in_use {
                                        "Delete (Referenced in Preamble!)"
                                    } else {
                                        "Delete Custom Font"
                                    };
                                    if ui.small_button(del_lbl).clicked() {
                                        if let Ok(updated) = delete_managed_font(&rec.id) {
                                            self.managed_fonts = updated;
                                            self.font_mgr_selection = None;
                                            self.install_custom_egui_fonts(&egui_ctx);
                                        }
                                    }
                                });
                            }
                        }
                        Some(FontCatalogSelection::Ctan(pid)) => {
                            if let Some(preset) = CTAN_FONT_PRESETS.iter().find(|p| p.id == pid) {
                                rui.heading(preset.name);
                                rui.small(preset.description);
                                rui.add_space(6.0);
                                rui.code(preset.preamble_lines);
                                rui.add_space(6.0);
                                self.render_font_specimen_card(rui, egui::FontFamily::Proportional);
                                rui.add_space(8.0);
                                if rui.button("Insert CTAN Font Package into Preamble").clicked() {
                                    let updated = insert_in_preamble(
                                        &self.tex_source,
                                        preset.preamble_lines,
                                    );
                                    self.set_tex_with_undo(updated);
                                    self.trigger_compile(true);
                                    self.show_toast(format!("Applied {}", preset.name));
                                }
                            }
                        }
                        Some(FontCatalogSelection::System(family)) => {
                            if let Some(sys) = self
                                .macos_system_fonts
                                .iter()
                                .find(|s| s.family_name == family)
                                .cloned()
                            {
                                rui.heading(&sys.family_name);
                                rui.small(format!(
                                    "macOS System Font [{}] · {} · {}",
                                    sys.format.to_uppercase(),
                                    if sys.is_monospace {
                                        "Monospace"
                                    } else {
                                        "Proportional"
                                    },
                                    sys.file_path.display()
                                ));
                                rui.add_space(6.0);

                                let preview_key = format!("sys_preview_{}", sys.family_name);
                                let fam = if self.ensure_preview_font_loaded(
                                    &egui_ctx,
                                    &preview_key,
                                    &sys.file_path,
                                ) {
                                    egui::FontFamily::Name(preview_key.into())
                                } else {
                                    egui::FontFamily::Proportional
                                };

                                self.render_font_specimen_card(rui, fam);
                                rui.add_space(8.0);

                                if self.font_mgr_scope == FontManagerScope::DocumentFontspec {
                                    self.render_fontspec_role_controls(rui, &sys.family_name);
                                } else if rui
                                    .button(format!(
                                        "Use '{}' in Code Editor",
                                        sys.family_name
                                    ))
                                    .clicked()
                                {
                                    self.settings.editor_font_family = sys.family_name.clone();
                                    self.install_custom_egui_fonts(&egui_ctx);
                                    self.show_toast(format!(
                                        "Editor font set to {}",
                                        sys.family_name
                                    ));
                                }
                            }
                        }
                        None => {
                            rui.label("Select any custom, CTAN, or macOS system font on the left to preview and apply.");
                        }
                    }

                    if let Some((ref id, ref new_name)) = self.font_rename_target.clone() {
                        rui.separator();
                        let mut buf = new_name.clone();
                        rui.horizontal(|ui| {
                            ui.label("Rename:");
                            if ui.text_edit_singleline(&mut buf).changed() {
                                self.font_rename_target = Some((id.clone(), buf.clone()));
                            }
                            if ui.button("Save").clicked() {
                                if let Ok(list) = rename_managed_font(id, &buf) {
                                    self.managed_fonts = list;
                                }
                                self.font_rename_target = None;
                            }
                        });
                    }
                });
            });

        self.show_font_manager_modal = open;
    }

    fn render_font_specimen_card(&mut self, ui: &mut egui::Ui, family: egui::FontFamily) {
        ui.horizontal(|ui| {
            ui.add(egui::Slider::new(&mut self.font_specimen_size, 10.0..=36.0).text("pt"));
            ui.selectable_value(&mut self.font_mgr_light_surface, true, "Light Card");
            ui.selectable_value(&mut self.font_mgr_light_surface, false, "Dark Card");
        });
        ui.text_edit_singleline(&mut self.font_specimen_text);
        let bg = if self.font_mgr_light_surface {
            egui::Color32::from_rgb(0xFF, 0xFF, 0xFF)
        } else {
            egui::Color32::from_rgb(0x11, 0x16, 0x22)
        };
        let fg = if self.font_mgr_light_surface {
            egui::Color32::from_rgb(0x0F, 0x17, 0x2A)
        } else {
            egui::Color32::from_rgb(0xF1, 0xF5, 0xF9)
        };
        egui::Frame::NONE
            .fill(bg)
            .corner_radius(egui::CornerRadius::same(7))
            .inner_margin(egui::Margin::symmetric(12, 12))
            .stroke(egui::Stroke::new(
                1.0,
                egui::Color32::from_rgb(0x64, 0x74, 0x8B).gamma_multiply(0.35),
            ))
            .show(ui, |ui| {
                ui.set_min_width(ui.available_width());
                ui.label(
                    egui::RichText::new(&self.font_specimen_text)
                        .font(egui::FontId::new(self.font_specimen_size, family))
                        .color(fg),
                );
            });
    }

    fn render_fontspec_role_controls(&mut self, ui: &mut egui::Ui, font_target: &str) {
        ui.label(egui::RichText::new("XeTeX fontspec Document Role:").strong());
        ui.horizontal_wrapped(|ui| {
            for r in LaTeXFontRole::ALL {
                ui.selectable_value(&mut self.font_role_selection, r, r.display_name());
            }
        });
        if self.font_role_selection == LaTeXFontRole::CustomFamily {
            ui.horizontal(|ui| {
                ui.label("Macro Name (e.g. headingfont):");
                ui.text_edit_singleline(&mut self.font_custom_macro);
            });
        }
        if ui
            .button(format!(
                "Apply '{}' to Document Preamble & Typeset",
                font_target
            ))
            .clicked()
        {
            let updated = apply_fontspec_declaration(
                &self.tex_source,
                self.font_role_selection,
                font_target,
                &self.font_custom_macro,
            );
            self.set_tex_with_undo(updated);
            self.trigger_compile(true);
            self.show_toast(format!("Applied fontspec role for {font_target}"));
        }
    }

    fn modal_github_workspace(&mut self, ctx: &egui::Context) {
        let mut open = self.show_github_modal;

        egui::Window::new("⎇ GitHub Multi-Project Repository Storage")
            .open(&mut open)
            .default_width(520.0)
            .show(ctx, |ui| {
                ui.label("Authentication Method:");
                ui.horizontal(|ui| {
                    for m in GitAuthMethod::ALL {
                        ui.selectable_value(&mut self.gh_auth_method, m.clone(), m.label());
                    }
                });

                if self.gh_auth_method == GitAuthMethod::PersonalAccessToken {
                    ui.horizontal(|ui| {
                        ui.label("GitHub PAT:");
                        ui.add(
                            egui::TextEdit::singleline(&mut self.gh_pat_input)
                                .password(true)
                                .hint_text("ghp_... (stored in macOS Keychain)"),
                        );
                    });
                }

                ui.separator();
                ui.strong("Connect Existing Repository");
                ui.horizontal(|ui| {
                    ui.label("Repo URL / owner/repo:");
                    ui.text_edit_singleline(&mut self.gh_url_input);
                });
                ui.horizontal(|ui| {
                    ui.label("Branch:");
                    ui.add(egui::TextEdit::singleline(&mut self.gh_branch_input).desired_width(90.0));
                    ui.checkbox(&mut self.gh_auto_push, "Auto-push on Save");
                    ui.checkbox(&mut self.gh_include_pdfs, "Include compiled PDFs");
                });

                if ui.button("Connect & Sync Repository").clicked() {
                    let url = self.gh_url_input.clone();
                    let branch = self.gh_branch_input.clone();
                    let auth = self.gh_auth_method.clone();
                    let pat = (!self.gh_pat_input.trim().is_empty())
                        .then(|| self.gh_pat_input.clone());
                    let auto_p = self.gh_auto_push;
                    let inc_pdf = self.gh_include_pdfs;
                    let tx = self.async_tx.clone();
                    self.busy_banner = Some("Connecting GitHub repository...".to_string());
                    std::thread::spawn(move || {
                        let res =
                            connect_repo(&url, &branch, auth, pat.as_deref(), auto_p, inc_pdf);
                        let _ = tx.send(AsyncJobMessage::GitConnectResult(res));
                    });
                }

                ui.separator();
                ui.strong("Or Create a Brand-New GitHub Repository");
                ui.horizontal(|ui| {
                    ui.add(
                        egui::TextEdit::singleline(&mut self.gh_new_repo_name)
                            .desired_width(200.0)
                            .hint_text("my-latex-papers"),
                    );
                    ui.checkbox(&mut self.gh_new_repo_private, "Private");
                    if ui.button("+ Create on GitHub").clicked()
                        && !self.gh_new_repo_name.trim().is_empty()
                    {
                        let name = self.gh_new_repo_name.clone();
                        let priv_flag = self.gh_new_repo_private;
                        let auth = self.gh_auth_method.clone();
                        let pat = (!self.gh_pat_input.trim().is_empty())
                            .then(|| self.gh_pat_input.clone());
                        let tx = self.async_tx.clone();
                        self.busy_banner = Some("Creating GitHub repository...".to_string());
                        std::thread::spawn(move || {
                            let res = create_new_github_repository(
                                &name,
                                priv_flag,
                                &auth,
                                pat.as_deref(),
                            );
                            let _ = tx.send(AsyncJobMessage::GitCreateRepoResult(res));
                        });
                    }
                });

                if let Some(conn) = self.repo_connection.clone() {
                    ui.separator();
                    ui.strong(format!(
                        "Create Isolated Project in {}/{} (projects/<slug>/)",
                        conn.owner, conn.repo_name
                    ));
                    ui.horizontal(|ui| {
                        ui.add(
                            egui::TextEdit::singleline(&mut self.gh_new_project_name)
                                .desired_width(240.0)
                                .hint_text("NeurIPS 2027 Paper"),
                        );
                        if ui.button("+ Create Project").clicked()
                            && !self.gh_new_project_name.trim().is_empty()
                        {
                            match create_project(
                                &conn,
                                &self.gh_new_project_name,
                                &self.tex_source,
                                &self.bib_source,
                            ) {
                                Ok((proj, manifest, status)) => {
                                    if let Ok(repo_dir) = conn.repo_dir() {
                                        let pdir = repo_dir.join("projects").join(&proj.slug);
                                        self.document_dir = Some(pdir.clone());
                                        self.current_file_path = Some(pdir.join("main.tex"));
                                    }
                                    self.active_project = Some(proj);
                                    self.repo_manifest = Some(manifest);
                                    self.git_sync_status = status;
                                    self.gh_new_project_name.clear();
                                    self.show_toast("Created isolated project in repository.");
                                }
                                Err(e) => self.show_toast(e),
                            }
                        }
                    });
                }
            });

        self.show_github_modal = open;
    }

    fn modal_ai_commit(&mut self, ctx: &egui::Context) {
        let mut open = self.show_commit_modal;
        let mut commit_now = false;

        egui::Window::new("🤖 On-Device AI Commit Suggestion")
            .open(&mut open)
            .resizable(false)
            .default_width(510.0)
            .show(ctx, |ui| {
                if let Some(ref summary) = self.commit_diff_summary {
                    if !summary.badges.is_empty() {
                        ui.horizontal_wrapped(|ui| {
                            for b in &summary.badges {
                                ui.colored_label(
                                    to_color32(EditorColorPalette::SUCCESS_TEAL),
                                    format!("[{b}]"),
                                );
                            }
                        });
                    }
                }

                ui.horizontal(|ui| {
                    ui.small(format!("Generated via: {}", self.commit_ai_source_label));
                    if ui.small_button("↻ Regenerate").clicked() {
                        if let Some(summary) = self.commit_diff_summary.clone() {
                            let backend = self.settings.llm_backend;
                            let preset = self.settings.llm_preset;
                            let tx = self.async_tx.clone();
                            std::thread::spawn(move || {
                                let (message, backend_used) =
                                    generate_commit_suggestion(&summary, backend, preset);
                                let _ = tx.send(AsyncJobMessage::AiCommitGenerated {
                                    message,
                                    backend_used,
                                });
                            });
                        }
                    }
                });

                ui.add(
                    egui::TextEdit::singleline(&mut self.commit_message_input)
                        .desired_width(f32::INFINITY),
                );

                ui.add_space(4.0);
                ui.collapsing("Apple Silicon Metal GGUF & Local Ollama Settings", |ui| {
                    ui.horizontal(|ui| {
                        ui.label("Backend:");
                        egui::ComboBox::from_id_salt("ai_backend_combo")
                            .selected_text(self.settings.llm_backend.label())
                            .show_ui(ui, |ui| {
                                for b in LocalLlmBackend::ALL {
                                    ui.selectable_value(&mut self.settings.llm_backend, b, b.label());
                                }
                            });
                    });
                    ui.horizontal(|ui| {
                        ui.label("GGUF Preset:");
                        egui::ComboBox::from_id_salt("gguf_preset_combo")
                            .selected_text(self.settings.llm_preset.display_name())
                            .show_ui(ui, |ui| {
                                for p in GgufModelPreset::ALL {
                                    ui.selectable_value(
                                        &mut self.settings.llm_preset,
                                        p,
                                        p.display_name(),
                                    );
                                }
                            });
                        if self.settings.llm_preset.is_installed() {
                            ui.colored_label(
                                to_color32(EditorColorPalette::SUCCESS_TEAL),
                                "✓ Installed",
                            );
                        } else if self.commit_downloading_gguf {
                            ui.spinner();
                        } else if ui.small_button("⬇ Download GGUF").clicked() {
                            self.start_gguf_download();
                        }
                    });
                });

                ui.checkbox(
                    &mut self.settings.suggest_commit_on_save,
                    "Suggest commit message dialog on Save (Cmd+S)",
                );

                ui.separator();
                if ui.button("Commit & Push Snapshot").clicked() {
                    commit_now = true;
                }
            });

        if commit_now {
            if let (Some(conn), Some(proj)) =
                (self.repo_connection.clone(), self.active_project.clone())
            {
                let msg = self.commit_message_input.clone();
                self.execute_git_commit_async(conn, proj, Some(msg));
            }
            open = false;
        }
        self.show_commit_modal = open;
    }

    fn modal_project_history(&mut self, ctx: &egui::Context) {
        let mut open = self.show_history_modal;
        let mut restore_sha: Option<String> = None;

        egui::Window::new("⏱ Per-Project Commit History & Safe Version Restore")
            .open(&mut open)
            .default_width(680.0)
            .show(ctx, |ui| {
                ui.columns(2, |cols| {
                    cols[0].strong("Project Commits");
                    egui::ScrollArea::vertical()
                        .id_salt("hist_list_scroll")
                        .max_height(340.0)
                        .show(&mut cols[0], |ui| {
                            for rec in self.history_records.clone() {
                                let selected = self
                                    .selected_commit_preview
                                    .as_ref()
                                    .is_some_and(|s| s.commit_sha == rec.id);
                                if ui
                                    .selectable_label(
                                        selected,
                                        format!(
                                            "{} · {} ({})\n{}",
                                            rec.short_hash, rec.date, rec.author_name, rec.message
                                        ),
                                    )
                                    .clicked()
                                {
                                    if let (Some(conn), Some(proj)) =
                                        (self.repo_connection.clone(), self.active_project.clone())
                                    {
                                        let sha = rec.id.clone();
                                        let tx = self.async_tx.clone();
                                        std::thread::spawn(move || {
                                            let res = load_commit_snapshot(&conn, &proj, &sha);
                                            let _ =
                                                tx.send(AsyncJobMessage::GitSnapshotLoaded(res));
                                        });
                                    }
                                }
                            }
                        });

                    cols[1].strong("Snapshot & Unified Diff Preview");
                    if let Some(ref snap) = self.selected_commit_preview {
                        cols[1].horizontal(|ui| {
                            if ui.button("⏪ Restore This Version (Forward Commit)").clicked() {
                                restore_sha = Some(snap.commit_sha.clone());
                            }
                            if snap.pdf_bytes.is_some() {
                                ui.colored_label(
                                    to_color32(EditorColorPalette::SUCCESS_TEAL),
                                    "PDF Snapshot Included",
                                );
                            }
                        });
                        egui::ScrollArea::vertical()
                            .id_salt("hist_diff_scroll")
                            .max_height(300.0)
                            .show(&mut cols[1], |ui| {
                                let mut diff_copy = if snap.diff_patch.trim().is_empty() {
                                    snap.main_tex.clone()
                                } else {
                                    snap.diff_patch.clone()
                                };
                                ui.add(
                                    egui::TextEdit::multiline(&mut diff_copy)
                                        .font(egui::TextStyle::Monospace)
                                        .desired_width(f32::INFINITY),
                                );
                            });
                    } else {
                        cols[1].label("Select a commit on the left to inspect its diff and snapshot.");
                    }
                });
            });

        if let Some(sha) = restore_sha {
            if let (Some(ref conn), Some(ref proj)) =
                (self.repo_connection.clone(), self.active_project.clone())
            {
                match restore_project_commit(conn, proj, &sha) {
                    Ok((status, files)) => {
                        self.git_sync_status = status;
                        self.tex_source = files.main_tex.clone();
                        self.bib_source = files.bib_content.clone();
                        self.saved_tex_snapshot = files.main_tex;
                        self.saved_bib_snapshot = files.bib_content;
                        self.refresh_static_analysis(true);
                        self.trigger_compile(true);
                        self.show_toast("Restored commit snapshot via forward commit.");
                        open = false;
                    }
                    Err(e) => self.show_toast(e),
                }
            }
        }
        self.show_history_modal = open;
    }

    fn modal_export_zip(&mut self, ctx: &egui::Context) {
        let mut open = self.show_export_zip_modal;
        let mut do_export = false;

        egui::Window::new("📦 Export Submission Bundle (.zip)")
            .open(&mut open)
            .resizable(false)
            .show(ctx, |ui| {
                ui.label("Bundles main.tex, references.bib, and all referenced relative figures/ into a clean journal/arXiv submission archive.");
                ui.checkbox(
                    &mut self.export_strip_comments,
                    "Strip % comments from exported .tex source",
                );
                ui.checkbox(
                    &mut self.export_anonymize,
                    "Anonymize author & enable line numbers for double-blind review",
                );
                ui.separator();
                if ui.button("Choose Destination & Export .zip...").clicked() {
                    do_export = true;
                }
            });

        if do_export {
            if let Some(dest) = rfd::FileDialog::new()
                .set_file_name("submission-bundle.zip")
                .add_filter("ZIP Archive", &["zip"])
                .save_file()
            {
                match export_submission_zip(
                    &self.tex_source,
                    &self.bib_source,
                    "main.tex",
                    &dest,
                    self.document_dir.as_deref(),
                    self.export_strip_comments,
                    self.export_anonymize,
                ) {
                    Ok(res) => {
                        self.show_toast(format!(
                            "Exported {} file(s) to {}",
                            res.included_files.len(),
                            res.zip_path.display()
                        ));
                    }
                    Err(e) => self.show_toast(e),
                }
            }
            open = false;
        }
        self.show_export_zip_modal = open;
    }

    fn modal_rubric_targets(&mut self, ctx: &egui::Context) {
        let mut open = self.show_rubric_modal;
        egui::Window::new("🎯 Rubric Word & Page Budgets")
            .open(&mut open)
            .resizable(false)
            .show(ctx, |ui| {
                ui.add(
                    egui::Slider::new(&mut self.settings.rubric.target_prose_words, 0..=25_000)
                        .text("Target Prose Words"),
                );
                ui.add(
                    egui::Slider::new(&mut self.settings.rubric.max_abstract_words, 0..=1_000)
                        .text("Max Abstract Words"),
                );
                ui.add(
                    egui::Slider::new(&mut self.settings.rubric.max_page_count, 0..=200)
                        .text("Max PDF Pages"),
                );
                ui.checkbox(
                    &mut self.settings.rubric.student_mode_hide_expl3,
                    "Student Mode (hide expl3 symbol metrics)",
                );
                if ui.button("Apply Budgets").clicked() {
                    self.rebuild_diagnostics_and_preflight();
                }
            });
        self.show_rubric_modal = open;
    }

    fn modal_release_updater(&mut self, ctx: &egui::Context) {
        let mut open = self.show_update_modal;
        egui::Window::new("🚀 LaTeXaP Release Auto-Updater")
            .open(&mut open)
            .default_width(420.0)
            .show(ctx, |ui| {
                if let Some(ref info) = self.latest_update_info {
                    ui.label(format!("Current Version: v{}", info.current_version));
                    ui.label(format!("Latest GitHub Release: v{}", info.latest_version));
                    if info.update_available {
                        ui.colored_label(
                            to_color32(EditorColorPalette::SUCCESS_TEAL),
                            "A newer release is available!",
                        );
                        ui.horizontal(|ui| {
                            if let Some(ref asset_url) = info.macos_zip_url {
                                if ui.button("Download Package for This OS").clicked() {
                                    let _ = open::that(asset_url);
                                }
                            }
                            if ui.button("Open Release Page in Browser").clicked() {
                                let _ = open::that(&info.release_url);
                            }
                        });
                    } else {
                        ui.colored_label(
                            to_color32(EditorColorPalette::SUCCESS_TEAL),
                            "✓ You are running the latest version.",
                        );
                    }
                    if !info.release_notes.trim().is_empty() {
                        ui.separator();
                        egui::ScrollArea::vertical()
                            .max_height(180.0)
                            .show(ui, |ui| {
                                ui.label(&info.release_notes);
                            });
                    }
                }
            });
        self.show_update_modal = open;
    }
}
