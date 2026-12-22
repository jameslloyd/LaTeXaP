//! High-performance syntax-highlighted LaTeX3 (`expl3` + `xparse`) & BibTeX editor pane
//! with single-pass GPU `LayoutJob` highlighting (syntax + find matches + UK spell underlines + matching brackets),
//! synchronized line-number & diagnostic gutter, inline Find/Replace/Spell bar, and floating auto-completion popup.

use crate::state::{
    clamp_char_boundary, to_color32, ActiveBuffer, InlineBarMode, StudioApp,
};
use egui::text::{CCursor, CCursorRange, LayoutJob, TextFormat};
use latexap_core::{
    autocomplete::{compute_completions, CompletionCandidate},
    find_spell::{replace_all_matches, replace_single_match},
    lexer::{find_matching_bracket, LineHighlightCache, SyntaxMode},
    themes::{EditorColorPalette, Rgba},
};
use latexap_engine::DiagnosticSeverity;
use std::ops::Range;
use std::time::Instant;

impl StudioApp {
    pub fn render_editor_pane(&mut self, ui: &mut egui::Ui) {
        let pal = self.settings.theme.palette();

        // 1. Editor Header Strip (matching original LaTeXaP Studio pane header)
        ui.horizontal(|ui| {
            let (icon_rect, _) = ui.allocate_exact_size(egui::vec2(15.0, 15.0), egui::Sense::hover());
            crate::vector_icons::paint_icon(
                ui.painter(),
                icon_rect,
                crate::vector_icons::RibbonIcon::CodeSlash,
                to_color32(pal.accent),
            );
            let doc_name = self
                .current_file_path
                .as_ref()
                .and_then(|p| p.file_name())
                .and_then(|s| s.to_str())
                .unwrap_or("main.tex");

            if ui
                .selectable_label(self.active_buffer == ActiveBuffer::MainTex, doc_name)
                .clicked()
            {
                self.active_buffer = ActiveBuffer::MainTex;
                self.refresh_find_matches();
            }
            ui.label(egui::RichText::new("· LaTeX3 / expl3").small().weak());
            ui.separator();
            if ui
                .selectable_label(
                    self.active_buffer == ActiveBuffer::ReferencesBib,
                    format!("references.bib ({})", self.bib_entries.len()),
                )
                .clicked()
            {
                self.active_buffer = ActiveBuffer::ReferencesBib;
                self.refresh_find_matches();
            }

            ui.with_layout(egui::Layout::right_to_left(egui::Align::Center), |ui| {
                ui.label(
                    egui::RichText::new(format!("Line {}", self.cursor_line))
                        .small()
                        .weak(),
                );
                ui.separator();
                if ui
                    .selectable_label(
                        self.settings.word_wrap,
                        egui::RichText::new(if self.settings.word_wrap {
                            "Wrap: ON"
                        } else {
                            "Wrap: OFF"
                        })
                        .small(),
                    )
                    .on_hover_text(crate::menu_commands::sc(
                        "Toggle Word Wrap (Opt+Z)",
                        "Toggle Word Wrap (Alt+Z)",
                    ))
                    .clicked()
                {
                    self.settings.word_wrap = !self.settings.word_wrap;
                }
                ui.separator();
                ui.label(
                    egui::RichText::new(format!(
                        "{} · {:.0}pt",
                        self.settings.theme.short_name(),
                        self.settings.editor_font_size
                    ))
                    .small()
                    .weak(),
                );
            });
        });

        ui.separator();

        // 2. Optional Inline Find & Replace / UK Spell Checker Bar
        if self.inline_bar != InlineBarMode::Hidden {
            self.render_inline_find_or_spell_bar(ui);
            ui.separator();
        }

        // 3. Synchronized Gutter + Single-Pass GPU Syntax-Highlighted Code Editor
        let editor_id = egui::Id::unique(match self.active_buffer {
            ActiveBuffer::MainTex => "latexap_main_tex_editor",
            ActiveBuffer::ReferencesBib => "latexap_bib_editor",
        });

        // Intercept Up/Down/Tab/Escape when completion popup is open
        let mut accept_completion_idx: Option<usize> = None;
        if !self.completions.is_empty() {
            ui.input_mut(|i| {
                if i.consume_key(egui::Modifiers::NONE, egui::Key::ArrowDown) {
                    self.selected_completion =
                        (self.selected_completion + 1) % self.completions.len();
                } else if i.consume_key(egui::Modifiers::NONE, egui::Key::ArrowUp) {
                    self.selected_completion = if self.selected_completion == 0 {
                        self.completions.len() - 1
                    } else {
                        self.selected_completion - 1
                    };
                } else if i.consume_key(egui::Modifiers::NONE, egui::Key::Tab) {
                    accept_completion_idx = Some(self.selected_completion);
                } else if i.consume_key(egui::Modifiers::NONE, egui::Key::Escape) {
                    self.suppress_autocomplete_at_byte = Some(self.cursor_byte);
                    self.completions.clear();
                }
            });
        }

        if let Some(idx) = accept_completion_idx {
            if let Some(cand) = self.completions.get(idx).cloned() {
                self.apply_completion(&cand);
            }
        }

        let font_size = self.settings.editor_font_size;
        let syntax_mode = self.active_syntax_mode();
        let active_find_range = self.find_matches.get(self.active_find_idx).cloned();
        let passive_find_ranges = self.find_matches.clone();
        let spell_ranges: Vec<Range<usize>> = if self.active_buffer == ActiveBuffer::MainTex
            && self.settings.spellcheck_enabled
        {
            self.spell_issues
                .iter()
                .map(|s| s.byte_range.clone())
                .collect()
        } else {
            Vec::new()
        };
        let bracket_pair = find_matching_bracket(self.active_buffer_text(), self.cursor_byte);

        let line_count = self.active_buffer_text().split('\n').count().max(1);
        let gutter_digits = line_count.to_string().len().max(3);
        let gutter_width = (gutter_digits as f32 * font_size * 0.62) + 24.0;

        let mut popup_anchor_pos: Option<egui::Pos2> = None;
        let mut clicked_gutter_line: Option<usize> = None;
        let mut lex_micros_acc = 0u64;

        let word_wrap = self.settings.word_wrap;

        egui::Frame::NONE
            .fill(to_color32(pal.editor_bg))
            .show(ui, |ui| {
                let outer_pane_width = ui.available_width();
                let mut scroll = if word_wrap {
                    egui::ScrollArea::vertical()
                } else {
                    egui::ScrollArea::both()
                }
                .id_salt("editor_main_scroll")
                .auto_shrink([false, false]);

                // Approximate scroll offset when jumping via Outline / Diagnostics / Backward SyncTeX
                if let Some(jump_line) = self.pending_editor_jump_line.take() {
                    let approx_row_h = font_size * 1.38;
                    let target_y = (jump_line.saturating_sub(4) as f32) * approx_row_h;
                    scroll = scroll.vertical_scroll_offset(target_y.max(0.0));
                }

                scroll.show(ui, |ui| {
                    let text_area_width = if word_wrap {
                        (outer_pane_width - gutter_width - 14.0).max(120.0)
                    } else {
                        f32::INFINITY
                    };
                    let max_wrap_width = word_wrap.then_some((text_area_width - 20.0).max(100.0));

                    ui.horizontal_top(|ui| {
                        ui.spacing_mut().item_spacing.x = 0.0;

                        // Reserve left gutter space; we paint exact row Y coordinates from `output.galley` right after laying out TextEdit!
                        let (gutter_rect, _) = ui.allocate_exact_size(
                            egui::vec2(
                                gutter_width,
                                (line_count as f32 * font_size * 1.45).max(ui.available_height()),
                            ),
                            egui::Sense::hover(),
                        );

                        // Apply pending programmatic cursor placement before TextEdit renders
                        if let Some(char_idx) = self.pending_cursor_char_index.take() {
                            if let Some(mut state) = egui::TextEdit::load_state(ui.ctx(), editor_id)
                            {
                                state
                                    .cursor
                                    .set_char_range(Some(CCursorRange::one(CCursor::new(char_idx))));
                                egui::TextEdit::store_state(ui.ctx(), editor_id, state);
                            }
                            ui.ctx().memory_mut(|m| m.request_focus(editor_id));
                        }

                        let highlight_cache = &mut self.highlight_cache;
                        let mut layouter =
                            |ui: &egui::Ui, string: &dyn egui::TextBuffer, _wrap_width: f32| {
                                let started = Instant::now();
                                let job = build_highlighted_layout_job(
                                    string.as_str(),
                                    font_size,
                                    syntax_mode,
                                    &pal,
                                    highlight_cache,
                                    &passive_find_ranges,
                                    active_find_range.as_ref(),
                                    &spell_ranges,
                                    bracket_pair,
                                    max_wrap_width,
                                );
                                lex_micros_acc = started.elapsed().as_micros() as u64;
                                ui.fonts_mut(|f| f.layout_job(job))
                            };

                        let buf_ref = match self.active_buffer {
                            ActiveBuffer::MainTex => &mut self.tex_source,
                            ActiveBuffer::ReferencesBib => &mut self.bib_source,
                        };
                        let prev_len = buf_ref.len();

                        let output = egui::TextEdit::multiline(buf_ref)
                            .id(editor_id)
                            .code_editor()
                            .frame(egui::Frame::NONE)
                            .desired_width(text_area_width)
                            .desired_rows(32)
                            .margin(egui::Margin::symmetric(10, 6))
                            .layouter(&mut layouter)
                            .show(ui);

                        if output.response.changed() || buf_ref.len() != prev_len {
                            self.suppress_autocomplete_at_byte = None;
                            self.hovered_spell_popup = None;
                            self.on_buffer_mutated();
                        }

                        let active_str_snapshot = match self.active_buffer {
                            ActiveBuffer::MainTex => self.tex_source.clone(),
                            ActiveBuffer::ReferencesBib => self.bib_source.clone(),
                        };

                        // Hit-test pointer position against `output.galley` for red-underlined spelling words
                        let mut pointer_spell_issue: Option<(
                            latexap_core::find_spell::SpellIssue,
                            egui::Rect,
                        )> = None;
                        if self.active_buffer == ActiveBuffer::MainTex
                            && self.settings.spellcheck_enabled
                            && !self.spell_issues.is_empty()
                        {
                            if let Some(ptr) = ui.input(|i| i.pointer.hover_pos().or_else(|| i.pointer.interact_pos())) {
                                if output.response.rect.contains(ptr) {
                                    let rel = ptr - output.galley_pos;
                                    let on_rendered_row = output.galley.rows.iter().any(|r| {
                                        rel.x >= r.pos.x - 2.0
                                            && rel.x <= r.pos.x + r.size.x + 3.0
                                            && rel.y >= r.pos.y - 2.0
                                            && rel.y <= r.pos.y + r.size.y + 3.0
                                    });
                                    if on_rendered_row {
                                        let ccursor = output.galley.cursor_from_pos(rel);
                                        let c0: usize = ccursor.index.into();
                                        let c1 = c0.saturating_sub(1);
                                        for cand_char in [c0, c1] {
                                            let b_idx =
                                                char_idx_to_byte_idx(&active_str_snapshot, cand_char);
                                            let p_idx = self
                                                .spell_issues
                                                .partition_point(|iss| iss.byte_range.end <= b_idx);
                                            if let Some(iss) = self.spell_issues.get(p_idx) {
                                                if iss.byte_range.contains(&b_idx)
                                                    && iss.byte_range.end <= active_str_snapshot.len()
                                                {
                                                    let s_char = active_str_snapshot
                                                        [..iss.byte_range.start]
                                                        .chars()
                                                        .count();
                                                    let e_char = s_char
                                                        + active_str_snapshot
                                                            [iss.byte_range.clone()]
                                                            .chars()
                                                            .count();
                                                    let rs = output
                                                        .galley
                                                        .pos_from_cursor(CCursor::new(s_char));
                                                    let re = output
                                                        .galley
                                                        .pos_from_cursor(CCursor::new(e_char));
                                                    // Handle single-row vs wrapped-row word bounds cleanly
                                                    let max_x = if (re.min.y - rs.min.y).abs() < 4.0
                                                    {
                                                        re.max.x.max(rs.min.x + 8.0)
                                                    } else {
                                                        rs.min.x + (iss.word.len() as f32 * font_size * 0.62)
                                                    };
                                                    let word_rect = egui::Rect::from_min_max(
                                                        output.galley_pos + rs.min.to_vec2(),
                                                        output.galley_pos
                                                            + egui::vec2(max_x, rs.max.y),
                                                    );
                                                    if word_rect
                                                        .expand2(egui::vec2(3.0, 4.0))
                                                        .contains(ptr)
                                                    {
                                                        pointer_spell_issue =
                                                            Some((iss.clone(), word_rect));
                                                        break;
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        // Update sticky hover state so user can move mouse from red-underlined word into suggestion popup
                        if let Some((ref iss, word_rect)) = pointer_spell_issue {
                            let same_target = self.hovered_spell_popup.as_ref().is_some_and(|h| {
                                h.issue.byte_range == iss.byte_range && h.issue.word == iss.word
                            });
                            if same_target {
                                if let Some(ref mut existing) = self.hovered_spell_popup {
                                    existing.word_rect = word_rect;
                                    existing.last_active = Instant::now();
                                }
                            } else {
                                self.hovered_spell_popup = Some(crate::state::HoveredSpellPopup {
                                    issue: iss.clone(),
                                    word_rect,
                                    popup_rect: None,
                                    last_active: Instant::now(),
                                });
                            }
                        } else if let Some(ref mut existing) = self.hovered_spell_popup {
                            let still_matches_buf = existing.issue.byte_range.end
                                <= self.tex_source.len()
                                && self.tex_source.get(existing.issue.byte_range.clone())
                                    == Some(existing.issue.word.as_str());
                            let ptr_opt = ui.input(|i| i.pointer.hover_pos());
                            let in_popup_or_bridge = ptr_opt.is_some_and(|ptr| {
                                existing.word_rect.expand(6.0).contains(ptr)
                                    || existing.popup_rect.is_some_and(|pr| {
                                        let bridge = egui::Rect::from_min_max(
                                            egui::pos2(
                                                pr.min.x.min(existing.word_rect.min.x) - 8.0,
                                                existing.word_rect.min.y - 4.0,
                                            ),
                                            egui::pos2(
                                                pr.max.x.max(existing.word_rect.max.x) + 8.0,
                                                pr.max.y + 8.0,
                                            ),
                                        );
                                        bridge.contains(ptr)
                                    })
                            });
                            if !still_matches_buf || self.active_buffer != ActiveBuffer::MainTex {
                                self.hovered_spell_popup = None;
                            } else if in_popup_or_bridge {
                                existing.last_active = Instant::now();
                            } else if existing.last_active.elapsed()
                                > std::time::Duration::from_millis(240)
                            {
                                self.hovered_spell_popup = None;
                            } else {
                                ui.ctx().request_repaint_after(std::time::Duration::from_millis(
                                    250,
                                ));
                            }
                        }

                        // Native Right-Click Context Menu (Spelling Corrections + Cut / Copy / Paste / Select All / Comment / Sync PDF)
                        let mut ctx_action: Option<&'static str> = None;
                        let mut ctx_spell_replace: Option<(Range<usize>, String)> = None;
                        let mut ctx_spell_learn: Option<String> = None;
                        let mut ctx_spell_ignore: Option<String> = None;
                        let ctx_spell_target = pointer_spell_issue
                            .as_ref()
                            .map(|(i, _)| i.clone())
                            .or_else(|| self.hovered_spell_popup.as_ref().map(|h| h.issue.clone()));

                        egui::Popup::context_menu(&output.response).show(|ui| {
                            ui.set_min_width(195.0);
                            if let Some(ref iss) = ctx_spell_target {
                                ui.label(
                                    egui::RichText::new(if iss.is_us_uk_variant {
                                        format!("UK Spelling: \"{}\"", iss.word)
                                    } else {
                                        format!("Spelling: \"{}\"", iss.word)
                                    })
                                    .small()
                                    .weak(),
                                );
                                if iss.suggestions.is_empty() {
                                    ui.label(
                                        egui::RichText::new("No Spelling Guesses Found")
                                            .italics()
                                            .weak(),
                                    );
                                } else {
                                    for sugg in &iss.suggestions {
                                        if ui
                                            .button(egui::RichText::new(sugg).strong())
                                            .clicked()
                                        {
                                            ctx_spell_replace =
                                                Some((iss.byte_range.clone(), sugg.clone()));
                                        }
                                    }
                                }
                                ui.horizontal(|ui| {
                                    if ui.small_button("Learn Spelling").clicked() {
                                        ctx_spell_learn = Some(iss.word.clone());
                                    }
                                    if ui.small_button("Ignore Spelling").clicked() {
                                        ctx_spell_ignore = Some(iss.word.clone());
                                    }
                                });
                                ui.separator();
                            }
                            if ui
                                .button(crate::menu_commands::sc("Cut  (⌘X)", "Cut  (Ctrl+X)"))
                                .clicked()
                            {
                                ctx_action = Some("cut");
                            }
                            if ui
                                .button(crate::menu_commands::sc("Copy  (⌘C)", "Copy  (Ctrl+C)"))
                                .clicked()
                            {
                                ctx_action = Some("copy");
                            }
                            if ui
                                .button(crate::menu_commands::sc("Paste  (⌘V)", "Paste  (Ctrl+V)"))
                                .clicked()
                            {
                                ctx_action = Some("paste");
                            }
                            ui.separator();
                            if ui
                                .button(crate::menu_commands::sc(
                                    "Select All  (⌘A)",
                                    "Select All  (Ctrl+A)",
                                ))
                                .clicked()
                            {
                                ctx_action = Some("select_all");
                            }
                            if ui
                                .button(crate::menu_commands::sc(
                                    "Toggle Comment %  (⌘/)",
                                    "Toggle Comment %  (Ctrl+/)",
                                ))
                                .clicked()
                            {
                                ctx_action = Some("comment");
                            }
                            if ui
                                .button(if self.settings.word_wrap {
                                    crate::menu_commands::sc(
                                        "✓ Word Wrap  (⌥Z)",
                                        "✓ Word Wrap  (Alt+Z)",
                                    )
                                } else {
                                    crate::menu_commands::sc(
                                        "Word Wrap  (⌥Z)",
                                        "Word Wrap  (Alt+Z)",
                                    )
                                })
                                .clicked()
                            {
                                ctx_action = Some("toggle_wrap");
                            }
                            if self.active_buffer == ActiveBuffer::MainTex
                                && ui
                                    .button(crate::menu_commands::sc(
                                        "Sync PDF Here  (⇧⌘J)",
                                        "Sync PDF Here  (Ctrl+Shift+J)",
                                    ))
                                    .clicked()
                            {
                                ctx_action = Some("sync_pdf");
                            }
                        });

                        if let Some((range, replacement)) = ctx_spell_replace {
                            let mut updated = self.tex_source.clone();
                            if range.end <= updated.len() {
                                updated.replace_range(range, &replacement);
                                self.hovered_spell_popup = None;
                                self.set_tex_with_undo(updated);
                            }
                        }
                        if let Some(w) = ctx_spell_learn {
                            self.spell_checker.learn_word(&w);
                            self.hovered_spell_popup = None;
                            self.refresh_static_analysis(true);
                        }
                        if let Some(w) = ctx_spell_ignore {
                            self.spell_checker.ignore_word(&w);
                            self.hovered_spell_popup = None;
                            self.refresh_static_analysis(true);
                        }

                        // Extract active cursor position & row Y geometry straight from Galley
                        let active_str = match self.active_buffer {
                            ActiveBuffer::MainTex => self.tex_source.as_str(),
                            ActiveBuffer::ReferencesBib => self.bib_source.as_str(),
                        };

                        let mut selection_byte_range: Option<(usize, usize)> = None;
                        if let Some(cursor_range) = output.cursor_range {
                            let ccursor = cursor_range.primary;
                            let byte_off = char_idx_to_byte_idx(active_str, ccursor.index.into());
                            let sec_byte_off =
                                char_idx_to_byte_idx(active_str, cursor_range.secondary.index.into());
                            if byte_off != sec_byte_off {
                                selection_byte_range =
                                    Some((byte_off.min(sec_byte_off), byte_off.max(sec_byte_off)));
                            }
                            self.cursor_byte = byte_off;
                            let (ln, col) = byte_idx_to_line_col(active_str, byte_off);
                            self.cursor_line = ln;
                            self.cursor_col = col;

                            let caret_rect = output.galley.pos_from_cursor(ccursor);
                            let screen_caret = egui::pos2(
                                output.galley_pos.x + caret_rect.min.x,
                                output.galley_pos.y + caret_rect.max.y + 4.0,
                            );
                            popup_anchor_pos = Some(screen_caret);
                        }
                        self.selection_byte_range = selection_byte_range;

                        if let Some(act) = ctx_action {
                            match act {
                                "copy" => {
                                    if let Some((s, e)) = selection_byte_range {
                                        let slice = self.active_buffer_text()[s..e].to_string();
                                        if let Ok(mut cb) = arboard::Clipboard::new() {
                                            let _ = cb.set_text(slice);
                                        }
                                    }
                                }
                                "cut" => {
                                    if let Some((s, e)) = selection_byte_range {
                                        let slice = self.active_buffer_text()[s..e].to_string();
                                        if let Ok(mut cb) = arboard::Clipboard::new() {
                                            let _ = cb.set_text(slice);
                                        }
                                        self.record_undo_snapshot();
                                        let buf = match self.active_buffer {
                                            ActiveBuffer::MainTex => &mut self.tex_source,
                                            ActiveBuffer::ReferencesBib => &mut self.bib_source,
                                        };
                                        buf.replace_range(s..e, "");
                                        self.cursor_byte = s;
                                        self.pending_cursor_char_index =
                                            Some(buf[..s].chars().count());
                                        self.on_buffer_mutated();
                                    }
                                }
                                "paste" => {
                                    if let Ok(mut cb) = arboard::Clipboard::new() {
                                        if let Ok(raw_clip) = cb.get_text() {
                                            let clip = raw_clip.replace("\r\n", "\n");
                                            if !clip.is_empty() {
                                                if let Some((s, e)) = selection_byte_range {
                                                    self.record_undo_snapshot();
                                                    let buf = match self.active_buffer {
                                                        ActiveBuffer::MainTex => {
                                                            &mut self.tex_source
                                                        }
                                                        ActiveBuffer::ReferencesBib => {
                                                            &mut self.bib_source
                                                        }
                                                    };
                                                    buf.replace_range(s..e, &clip);
                                                    let nb = s + clip.len();
                                                    self.cursor_byte = nb;
                                                    self.pending_cursor_char_index =
                                                        Some(buf[..nb].chars().count());
                                                    self.on_buffer_mutated();
                                                } else {
                                                    self.insert_at_cursor(&clip);
                                                }
                                            }
                                        }
                                    }
                                }
                                "select_all" => {
                                    let total_chars = self.active_buffer_text().chars().count();
                                    if let Some(mut st) =
                                        egui::TextEdit::load_state(ui.ctx(), editor_id)
                                    {
                                        st.cursor.set_char_range(Some(CCursorRange::two(
                                            CCursor::new(0),
                                            CCursor::new(total_chars),
                                        )));
                                        egui::TextEdit::store_state(ui.ctx(), editor_id, st);
                                    }
                                    ui.ctx().memory_mut(|m| m.request_focus(editor_id));
                                }
                                "comment" => self.toggle_line_comment(),
                                "toggle_wrap" => self.settings.word_wrap = !self.settings.word_wrap,
                                "sync_pdf" => self.trigger_forward_synctex(),
                                _ => {}
                            }
                        }

                        // Paint Line-Number & Diagnostic Gutter aligned 1:1 with `output.galley.rows` (including wrapped lines)!
                        let full_gutter = egui::Rect::from_min_size(
                            gutter_rect.min,
                            egui::vec2(
                                gutter_width,
                                output
                                    .response
                                    .rect
                                    .height()
                                    .max(gutter_rect.height()),
                            ),
                        );
                        let gutter_resp = ui.interact(
                            full_gutter,
                            egui::Id::unique("latexap_editor_gutter_hit"),
                            egui::Sense::click(),
                        );
                        let painter = ui.painter();
                        painter.rect_filled(full_gutter, 0.0, to_color32(pal.gutter_bg));
                        painter.line_segment(
                            [full_gutter.right_top(), full_gutter.right_bottom()],
                            egui::Stroke::new(1.0, to_color32(pal.gutter_border)),
                        );

                        let font_id = egui::FontId::monospace(font_size * 0.88);
                        let mut logical_line = 1usize;
                        let mut is_first_row_of_line = true;

                        for placed_row in &output.galley.rows {
                            let row_min_y = output.galley_pos.y + placed_row.pos.y;
                            let row_h = placed_row.size.y.max(font_size);
                            let row_rect = egui::Rect::from_min_size(
                                egui::pos2(full_gutter.min.x, row_min_y),
                                egui::vec2(gutter_width - 1.0, row_h),
                            );

                            let is_active_line = logical_line == self.cursor_line;
                            if is_active_line {
                                painter.rect_filled(
                                    row_rect,
                                    0.0,
                                    to_color32(pal.gutter_active_bg),
                                );
                            }

                            if is_first_row_of_line {
                                // Diagnostic error/warning marker dot
                                let mut num_color = if is_active_line {
                                    to_color32(pal.gutter_active_label)
                                } else {
                                    to_color32(pal.gutter_label)
                                };

                                if self.active_buffer == ActiveBuffer::MainTex {
                                    if let Some((sev, _)) = self.line_diagnostics.get(&logical_line)
                                    {
                                        let dot_col = match sev {
                                            DiagnosticSeverity::Error => {
                                                to_color32(EditorColorPalette::ERROR_RED)
                                            }
                                            DiagnosticSeverity::Warning => {
                                                to_color32(EditorColorPalette::WARNING_AMBER)
                                            }
                                        };
                                        num_color = dot_col;
                                        painter.circle_filled(
                                            egui::pos2(row_rect.min.x + 8.0, row_rect.center().y),
                                            3.5,
                                            dot_col,
                                        );
                                    }
                                }

                                painter.text(
                                    egui::pos2(row_rect.max.x - 8.0, row_rect.center().y),
                                    egui::Align2::RIGHT_CENTER,
                                    logical_line.to_string(),
                                    font_id.clone(),
                                    num_color,
                                );
                            }

                            if gutter_resp.clicked() {
                                if let Some(ptr) = gutter_resp.interact_pointer_pos() {
                                    if ptr.y >= row_rect.min.y && ptr.y <= row_rect.max.y {
                                        clicked_gutter_line = Some(logical_line);
                                    }
                                }
                            }

                            if placed_row.ends_with_newline {
                                logical_line += 1;
                                is_first_row_of_line = true;
                            } else {
                                is_first_row_of_line = false;
                            }
                        }

                        // Refresh autocomplete candidates when editing `.tex`
                        if self.active_buffer == ActiveBuffer::MainTex
                            && output.response.has_focus()
                            && self.suppress_autocomplete_at_byte != Some(self.cursor_byte)
                        {
                            let custom_font_files: Vec<String> = self
                                .managed_fonts
                                .iter()
                                .map(|f| f.file_name.clone())
                                .collect();
                            self.completions = compute_completions(
                                &self.tex_source,
                                self.cursor_byte,
                                &self.bib_entries,
                                &custom_font_files,
                                10,
                            );
                            if self.selected_completion >= self.completions.len() {
                                self.selected_completion = 0;
                            }
                        } else if !output.response.has_focus() {
                            self.completions.clear();
                        }
                    });
                });
            });

        if lex_micros_acc > 0 {
            self.telemetry.last_lex_micros = lex_micros_acc;
        }

        if let Some(line) = clicked_gutter_line {
            if self.line_diagnostics.contains_key(&line) {
                self.show_console = true;
            }
            self.jump_editor_to_line(line);
        }

        // Follow Cursor live SyncTeX update
        if self.settings.follow_cursor
            && self.active_buffer == ActiveBuffer::MainTex
            && self.cursor_line != self.last_followed_line
        {
            self.last_followed_line = self.cursor_line;
            self.trigger_forward_synctex();
        }

        // 4. Floating Auto-Completion Popup
        if !self.completions.is_empty() {
            if let Some(anchor) = popup_anchor_pos {
                let mut chosen: Option<CompletionCandidate> = None;
                egui::Area::new(egui::Id::unique("latexap_autocomplete_popup"))
                    .order(egui::Order::Foreground)
                    .fixed_pos(anchor)
                    .show(ui.ctx(), |ui| {
                        egui::Frame::popup(ui.style()).show(ui, |ui| {
                            ui.set_max_width(420.0);
                            ui.label(
                                egui::RichText::new("LaTeX3 Auto-Complete (Tab to accept · Esc to close)")
                                    .size(10.0)
                                    .weak(),
                            );
                            for (idx, item) in self.completions.iter().enumerate() {
                                let is_sel = idx == self.selected_completion;
                                let row = ui.selectable_label(
                                    is_sel,
                                    format!("{}  —  {}", item.label, item.detail),
                                );
                                if row.clicked() {
                                    chosen = Some(item.clone());
                                }
                            }
                        });
                    });
                if let Some(cand) = chosen {
                    self.apply_completion(&cand);
                }
            }
        }

        // 5. Floating Spelling Correction Hover Popover (for red-underlined words)
        if let Some(hover_state) = self.hovered_spell_popup.clone() {
            let screen_rect = ui.ctx().content_rect();
            let place_above = hover_state.word_rect.bottom() + 170.0 > screen_rect.bottom();
            let anchor = if place_above {
                egui::pos2(
                    hover_state.word_rect.left().clamp(
                        screen_rect.left() + 8.0,
                        (screen_rect.right() - 250.0).max(8.0),
                    ),
                    (hover_state.word_rect.top() - 138.0).max(screen_rect.top() + 8.0),
                )
            } else {
                egui::pos2(
                    hover_state.word_rect.left().clamp(
                        screen_rect.left() + 8.0,
                        (screen_rect.right() - 250.0).max(8.0),
                    ),
                    hover_state.word_rect.bottom() + 3.0,
                )
            };

            let is_light = self.settings.theme.is_light();
            let card_bg = if is_light {
                egui::Color32::from_rgb(0xFF, 0xFF, 0xFF)
            } else {
                egui::Color32::from_rgb(0x1E, 0x25, 0x36)
            };
            let card_border = if is_light {
                egui::Color32::from_rgb(0xCB, 0xD5, 0xE1)
            } else {
                egui::Color32::from_rgb(0x3B, 0x47, 0x62)
            };

            let mut replace_with: Option<String> = None;
            let mut learn_word = false;
            let mut ignore_word = false;

            let area_resp = egui::Area::new(egui::Id::unique("latexap_spell_hover_popup"))
                .order(egui::Order::Tooltip)
                .interactable(true)
                .fixed_pos(anchor)
                .show(ui.ctx(), |ui| {
                    egui::Frame::popup(ui.style())
                        .fill(card_bg)
                        .stroke(egui::Stroke::new(1.0, card_border))
                        .corner_radius(egui::CornerRadius::same(8))
                        .inner_margin(egui::Margin::symmetric(10, 8))
                        .show(ui, |ui| {
                            ui.set_min_width(210.0);
                            ui.set_max_width(310.0);

                            ui.horizontal(|ui| {
                                let badge_col = if hover_state.issue.is_us_uk_variant {
                                    to_color32(EditorColorPalette::WARNING_AMBER)
                                } else {
                                    to_color32(EditorColorPalette::ERROR_RED)
                                };
                                let (dot_r, _) =
                                    ui.allocate_exact_size(egui::vec2(8.0, 8.0), egui::Sense::hover());
                                ui.painter().circle_filled(dot_r.center(), 3.5, badge_col);
                                ui.label(
                                    egui::RichText::new(if hover_state.issue.is_us_uk_variant {
                                        format!("UK Spelling · \"{}\"", hover_state.issue.word)
                                    } else {
                                        format!("Spelling · \"{}\"", hover_state.issue.word)
                                    })
                                    .size(11.0)
                                    .strong()
                                    .color(badge_col),
                                );
                            });

                            ui.add_space(4.0);

                            if hover_state.issue.suggestions.is_empty() {
                                ui.label(
                                    egui::RichText::new("No dictionary suggestions found")
                                        .size(11.5)
                                        .italics()
                                        .weak(),
                                );
                            } else {
                                ui.horizontal_wrapped(|ui| {
                                    ui.spacing_mut().item_spacing = egui::vec2(5.0, 5.0);
                                    for sugg in &hover_state.issue.suggestions {
                                        if ui
                                            .button(
                                                egui::RichText::new(sugg)
                                                    .size(12.5)
                                                    .strong(),
                                            )
                                            .on_hover_text(format!(
                                                "Replace \"{}\" with \"{}\"",
                                                hover_state.issue.word, sugg
                                            ))
                                            .clicked()
                                        {
                                            replace_with = Some(sugg.clone());
                                        }
                                    }
                                });
                            }

                            ui.add_space(4.0);
                            ui.separator();
                            ui.horizontal(|ui| {
                                if ui
                                    .small_button("+ Add to Dictionary")
                                    .on_hover_text("Save word to personal LaTeXaP dictionary")
                                    .clicked()
                                {
                                    learn_word = true;
                                }
                                if ui
                                    .small_button("Ignore")
                                    .on_hover_text("Ignore for this session")
                                    .clicked()
                                {
                                    ignore_word = true;
                                }
                            });
                        });
                });

            if let Some(ref mut cur) = self.hovered_spell_popup {
                cur.popup_rect = Some(area_resp.response.rect);
                if area_resp.response.hovered() {
                    cur.last_active = Instant::now();
                }
            }

            if let Some(sugg) = replace_with {
                let mut updated = self.tex_source.clone();
                if hover_state.issue.byte_range.end <= updated.len()
                    && updated.get(hover_state.issue.byte_range.clone())
                        == Some(hover_state.issue.word.as_str())
                {
                    updated.replace_range(hover_state.issue.byte_range.clone(), &sugg);
                    self.hovered_spell_popup = None;
                    self.set_tex_with_undo(updated);
                }
            } else if learn_word {
                self.spell_checker.learn_word(&hover_state.issue.word);
                self.hovered_spell_popup = None;
                self.refresh_static_analysis(true);
            } else if ignore_word {
                self.spell_checker.ignore_word(&hover_state.issue.word);
                self.hovered_spell_popup = None;
                self.refresh_static_analysis(true);
            }
        }
    }

    fn apply_completion(&mut self, cand: &CompletionCandidate) {
        if self.active_buffer != ActiveBuffer::MainTex {
            return;
        }
        self.record_undo_snapshot();
        let start = clamp_char_boundary(&self.tex_source, cand.replace_start);
        let end = clamp_char_boundary(&self.tex_source, cand.replace_end).max(start);
        self.tex_source.replace_range(start..end, &cand.insert_text);
        let new_byte = start
            + cand
                .cursor_offset_in_insert
                .unwrap_or(cand.insert_text.len());
        let safe_byte = clamp_char_boundary(&self.tex_source, new_byte);
        self.cursor_byte = safe_byte;
        self.pending_cursor_char_index = Some(self.tex_source[..safe_byte].chars().count());
        self.completions.clear();
        self.on_buffer_mutated();
    }

    fn render_inline_find_or_spell_bar(&mut self, ui: &mut egui::Ui) {
        match self.inline_bar {
            InlineBarMode::Hidden => {}
            InlineBarMode::Find | InlineBarMode::FindReplace => {
                ui.horizontal_wrapped(|ui| {
                    ui.label(egui::RichText::new("Find:").strong());
                    let find_resp = ui.add(
                        egui::TextEdit::singleline(&mut self.find_query)
                            .desired_width(180.0)
                            .hint_text("Search text or regex..."),
                    );
                    if self.focus_find_input {
                        find_resp.request_focus();
                        self.focus_find_input = false;
                    }
                    if find_resp.changed() {
                        self.refresh_find_matches();
                    }

                    if ui
                        .selectable_label(self.find_opts.match_case, "Aa")
                        .on_hover_text("Match Case")
                        .clicked()
                    {
                        self.find_opts.match_case = !self.find_opts.match_case;
                        self.refresh_find_matches();
                    }
                    if ui
                        .selectable_label(self.find_opts.whole_word, "Word")
                        .on_hover_text("LaTeX-aware Whole Word")
                        .clicked()
                    {
                        self.find_opts.whole_word = !self.find_opts.whole_word;
                        self.refresh_find_matches();
                    }
                    if ui
                        .selectable_label(self.find_opts.use_regex, ".*")
                        .on_hover_text("Regular Expression ($1 capture groups)")
                        .clicked()
                    {
                        self.find_opts.use_regex = !self.find_opts.use_regex;
                        self.refresh_find_matches();
                    }

                    let count_str = if self.find_matches.is_empty() {
                        "0/0".to_string()
                    } else {
                        format!("{}/{}", self.active_find_idx + 1, self.find_matches.len())
                    };
                    ui.small(count_str);

                    if ui.small_button("◀").clicked() && !self.find_matches.is_empty() {
                        self.active_find_idx = if self.active_find_idx == 0 {
                            self.find_matches.len() - 1
                        } else {
                            self.active_find_idx - 1
                        };
                        self.jump_to_active_find_match();
                    }
                    if ui.small_button("▶").clicked() && !self.find_matches.is_empty() {
                        self.active_find_idx = (self.active_find_idx + 1) % self.find_matches.len();
                        self.jump_to_active_find_match();
                    }

                    if self.inline_bar == InlineBarMode::FindReplace {
                        ui.separator();
                        ui.label("Replace:");
                        ui.add(
                            egui::TextEdit::singleline(&mut self.replace_text)
                                .desired_width(150.0)
                                .hint_text("Replacement ($1)..."),
                        );
                        if ui.small_button("Replace").clicked() {
                            if let Some(range) = self.find_matches.get(self.active_find_idx).cloned()
                            {
                                let current = self.active_buffer_text().to_string();
                                if let Ok((updated, _)) = replace_single_match(
                                    &current,
                                    range,
                                    &self.find_query,
                                    &self.replace_text,
                                    self.find_opts,
                                ) {
                                    match self.active_buffer {
                                        ActiveBuffer::MainTex => self.set_tex_with_undo(updated),
                                        ActiveBuffer::ReferencesBib => self.set_bib_with_undo(updated),
                                    }
                                }
                            }
                        }
                        if ui.small_button("Replace All").clicked() {
                            let current = self.active_buffer_text().to_string();
                            if let Ok((updated, n)) = replace_all_matches(
                                &current,
                                &self.find_query,
                                &self.replace_text,
                                self.find_opts,
                            ) {
                                if n > 0 {
                                    match self.active_buffer {
                                        ActiveBuffer::MainTex => self.set_tex_with_undo(updated),
                                        ActiveBuffer::ReferencesBib => self.set_bib_with_undo(updated),
                                    }
                                    self.show_toast(format!("Replaced {n} occurrence(s)."));
                                }
                            }
                        }
                    }

                    if ui.small_button("✕").clicked() {
                        self.inline_bar = InlineBarMode::Hidden;
                        self.find_matches.clear();
                    }
                });
            }
            InlineBarMode::SpellCheck => {
                ui.horizontal_wrapped(|ui| {
                    ui.label(
                        egui::RichText::new(format!(
                            "Prose Spell Check ({})",
                            self.settings.spell_language.label()
                        ))
                        .strong(),
                    );
                    if self.spell_issues.is_empty() {
                        ui.colored_label(
                            to_color32(EditorColorPalette::SUCCESS_TEAL),
                            "✓ No prose spelling or UK orthography issues found!",
                        );
                    } else {
                        let idx = self.active_spell_idx.min(self.spell_issues.len() - 1);
                        let issue = self.spell_issues[idx].clone();
                        ui.small(format!("{}/{}", idx + 1, self.spell_issues.len()));
                        if ui.small_button("◀").clicked() {
                            self.active_spell_idx = if idx == 0 {
                                self.spell_issues.len() - 1
                            } else {
                                idx - 1
                            };
                            if let Some(iss) = self.spell_issues.get(self.active_spell_idx) {
                                self.jump_editor_to_line(iss.line);
                            }
                        }
                        if ui.small_button("▶").clicked() {
                            self.active_spell_idx = (idx + 1) % self.spell_issues.len();
                            if let Some(iss) = self.spell_issues.get(self.active_spell_idx) {
                                self.jump_editor_to_line(iss.line);
                            }
                        }

                        let badge = if issue.is_us_uk_variant {
                            format!("US→UK Line {}: `{}`", issue.line, issue.word)
                        } else {
                            format!("Line {}: `{}`", issue.line, issue.word)
                        };
                        ui.colored_label(to_color32(EditorColorPalette::WARNING_AMBER), badge);

                        for sugg in &issue.suggestions {
                            if ui.button(format!("→ {sugg}")).clicked() {
                                let mut updated = self.tex_source.clone();
                                if issue.byte_range.end <= updated.len() {
                                    updated.replace_range(issue.byte_range.clone(), sugg);
                                    self.set_tex_with_undo(updated);
                                }
                            }
                        }

                        if ui.small_button("+ Learn Word").clicked() {
                            self.spell_checker.learn_word(&issue.word);
                            self.refresh_static_analysis(true);
                        }
                        if ui.small_button("Ignore").clicked() {
                            self.spell_checker.ignore_word(&issue.word);
                            self.refresh_static_analysis(true);
                        }
                    }

                    if ui.small_button("✕").clicked() {
                        self.inline_bar = InlineBarMode::Hidden;
                    }
                });
            }
        }
    }

    pub fn jump_to_active_find_match(&mut self) {
        if let Some(range) = self.find_matches.get(self.active_find_idx).cloned() {
            let (ln, char_idx) = {
                let text = self.active_buffer_text();
                let (ln, _) = byte_idx_to_line_col(text, range.start);
                (ln, text[..range.start].chars().count())
            };
            self.pending_editor_jump_line = Some(ln);
            self.pending_cursor_char_index = Some(char_idx);
        }
    }
}

#[allow(clippy::too_many_arguments)]
fn build_highlighted_layout_job(
    text: &str,
    font_size: f32,
    mode: SyntaxMode,
    pal: &EditorColorPalette,
    cache: &mut LineHighlightCache,
    passive_find: &[Range<usize>],
    active_find: Option<&Range<usize>>,
    spell_ranges: &[Range<usize>],
    bracket_pair: Option<(usize, usize)>,
    max_wrap_width: Option<f32>,
) -> LayoutJob {
    let mut job = LayoutJob::default();
    job.wrap.max_width = max_wrap_width.unwrap_or(f32::INFINITY);

    let font_id = egui::FontId::monospace(font_size);
    if text.is_empty() {
        return job;
    }

    let has_overlays = !passive_find.is_empty()
        || !spell_ranges.is_empty()
        || bracket_pair.is_some();

    let mut line_byte_offset = 0usize;
    let total_bytes = text.len();

    for (line_idx, line) in text.split('\n').enumerate() {
        if line_idx > 0 {
            job.append(
                "\n",
                0.0,
                TextFormat {
                    font_id: font_id.clone(),
                    color: to_color32(pal.base_text),
                    ..Default::default()
                },
            );
        }

        if !line.is_empty() {
            let spans = cache.lex_line(line, mode);
            for span in spans {
                let global_start = line_byte_offset + span.range.start;
                let global_end = line_byte_offset + span.range.end;
                let fg = to_color32(span.kind.color(pal));
                let italics = span.kind.is_italic();

                if !has_overlays {
                    job.append(
                        &line[span.range.clone()],
                        0.0,
                        TextFormat {
                            font_id: font_id.clone(),
                            color: fg,
                            italics,
                            ..Default::default()
                        },
                    );
                } else {
                    append_span_with_overlays(
                        &mut job,
                        text,
                        global_start..global_end,
                        &font_id,
                        fg,
                        italics,
                        pal,
                        passive_find,
                        active_find,
                        spell_ranges,
                        bracket_pair,
                    );
                }
            }
        }

        line_byte_offset = (line_byte_offset + line.len() + 1).min(total_bytes);
    }

    job
}

#[allow(clippy::too_many_arguments)]
fn append_span_with_overlays(
    job: &mut LayoutJob,
    full_text: &str,
    span_range: Range<usize>,
    font_id: &egui::FontId,
    fg: egui::Color32,
    italics: bool,
    pal: &EditorColorPalette,
    passive_find: &[Range<usize>],
    active_find: Option<&Range<usize>>,
    spell_ranges: &[Range<usize>],
    bracket_pair: Option<(usize, usize)>,
) {
    // Fast check whether ANY overlay intersects `span_range`
    let find_hit = binary_intersects(passive_find, &span_range);
    let spell_hit = binary_intersects(spell_ranges, &span_range);
    let bracket_hit = bracket_pair
        .is_some_and(|(o, c)| span_range.contains(&o) || span_range.contains(&c));

    if !find_hit && !spell_hit && !bracket_hit {
        job.append(
            &full_text[span_range],
            0.0,
            TextFormat {
                font_id: font_id.clone(),
                color: fg,
                italics,
                ..Default::default()
            },
        );
        return;
    }

    // Sub-slice on character boundaries where overlay states change
    let mut cursor = span_range.start;
    while cursor < span_range.end {
        let ch_len = full_text[cursor..]
            .chars()
            .next()
            .map(char::len_utf8)
            .unwrap_or(1);
        let next = (cursor + ch_len).min(span_range.end);

        let is_active_find = active_find.is_some_and(|r| cursor >= r.start && cursor < r.end);
        let is_passive_find =
            !is_active_find && find_hit && range_contains_pos(passive_find, cursor);
        let is_spell = spell_hit && range_contains_pos(spell_ranges, cursor);
        let is_bracket = bracket_pair.is_some_and(|(o, c)| cursor == o || cursor == c);

        let mut bg = egui::Color32::TRANSPARENT;
        if is_active_find {
            bg = to_color32(Rgba::rgba(249, 115, 22, 135));
        } else if is_passive_find {
            bg = to_color32(Rgba::rgba(250, 204, 21, 78));
        } else if is_bracket {
            bg = to_color32(pal.accent.with_alpha(72));
        }

        let underline = if is_spell {
            egui::Stroke::new(1.5, to_color32(EditorColorPalette::ERROR_RED))
        } else {
            egui::Stroke::NONE
        };

        job.append(
            &full_text[cursor..next],
            0.0,
            TextFormat {
                font_id: font_id.clone(),
                color: fg,
                background: bg,
                italics,
                underline,
                ..Default::default()
            },
        );
        cursor = next;
    }
}

fn binary_intersects(sorted_ranges: &[Range<usize>], target: &Range<usize>) -> bool {
    if sorted_ranges.is_empty() {
        return false;
    }
    let idx = sorted_ranges.partition_point(|r| r.end <= target.start);
    sorted_ranges
        .get(idx)
        .is_some_and(|r| r.start < target.end && r.end > target.start)
}

fn range_contains_pos(sorted_ranges: &[Range<usize>], pos: usize) -> bool {
    let idx = sorted_ranges.partition_point(|r| r.end <= pos);
    sorted_ranges
        .get(idx)
        .is_some_and(|r| pos >= r.start && pos < r.end)
}

fn char_idx_to_byte_idx(s: &str, char_idx: usize) -> usize {
    s.char_indices()
        .nth(char_idx)
        .map(|(b, _)| b)
        .unwrap_or(s.len())
}

fn byte_idx_to_line_col(s: &str, byte_idx: usize) -> (usize, usize) {
    let clamped = byte_idx.min(s.len());
    let prefix = &s[..clamped];
    let line = prefix.bytes().filter(|&b| b == b'\n').count() + 1;
    let last_nl = prefix.rfind('\n').map(|p| p + 1).unwrap_or(0);
    let col = prefix[last_nl..].chars().count() + 1;
    (line, col)
}
