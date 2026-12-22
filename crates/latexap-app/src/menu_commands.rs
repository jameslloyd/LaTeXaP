//! Platform-agnostic `MenuCommand` actions, OS keyboard shortcut label helper (`⌘`/`⌥` vs `Ctrl`/`Alt`),
//! and the sleek in-window top menu bar rendered on Windows and Linux.

#[cfg(any(not(target_os = "macos"), test))]
use crossbeam_channel::Sender;
use latexap_core::{find_spell::SpellLanguage, themes::EditorTheme};
#[cfg(any(not(target_os = "macos"), test))]
use latexap_core::templates::{CODE_SNIPPETS, STARTER_TEMPLATES};

/// Returns the macOS shortcut label on macOS (`⌘S`, `⌥Z`) and the Windows/Linux label (`Ctrl+S`, `Alt+Z`) elsewhere.
#[inline]
pub const fn sc(macos_label: &'static str, win_linux_label: &'static str) -> &'static str {
    if cfg!(target_os = "macos") {
        macos_label
    } else {
        win_linux_label
    }
}

#[derive(Debug, Clone)]
pub enum MenuCommand {
    // App & Help
    CheckForUpdates,
    OpenRepositoryWebsite,
    OpenPerformanceHud,

    // File
    NewBlank,
    NewPaperWizard,
    LoadTemplate(&'static str),
    OpenFile,
    Save,
    SaveWithCommitMessage,
    SaveAs,
    ExportPdf,
    ExportSubmissionZip,

    // Edit
    Undo,
    Redo,
    Cut,
    Copy,
    Paste,
    SelectAll,
    Find,
    FindReplace,
    FindNext,
    FindPrevious,
    ToggleComment,
    ToggleWordWrap,
    WrapBold,
    WrapItalic,
    WrapMono,
    WrapInlineMath,
    InsertDisplayEquation,
    OpenSpellBar,

    // Typeset & LaTeX3
    CompileNow,
    ToggleAutoCompile,
    CitationPicker,
    VisualToolsStudio,
    InsertFigureModal,
    ForwardSyncTeX,
    ToggleFollowCursor,
    ToggleConsole,
    InsertSnippet(usize),

    // View
    ToggleSidebar,
    TogglePdfPreview,
    ToggleRibbon,
    SetTheme(EditorTheme),
    ToggleSpellcheck,
    SetSpellLanguage(SpellLanguage),
    OpenRubricModal,
    ManageFonts,
    ImportCustomFont,
    IncreaseFontSize,
    DecreaseFontSize,
    ZoomInPdf,
    ZoomOutPdf,
    ZoomFitPdf,

    // GitHub
    ConnectGitHub,
    SyncGitHub,
    CommitHistory,
}

#[cfg(any(not(target_os = "macos"), test))]
#[allow(dead_code)]
pub fn render_cross_platform_menubar(ui: &mut egui::Ui, tx: &Sender<MenuCommand>) {
    let dispatch = |ui: &mut egui::Ui, cmd: MenuCommand| {
        let _ = tx.send(cmd);
        ui.close();
    };

    let item = |ui: &mut egui::Ui, label: &str, shortcut: &str, cmd: MenuCommand| {
        let btn = if shortcut.is_empty() {
            egui::Button::new(label)
        } else {
            egui::Button::new(label).shortcut_text(shortcut)
        };
        if ui.add(btn).clicked() {
            dispatch(ui, cmd);
        }
    };

    egui::MenuBar::new().ui(ui, |ui| {
        ui.menu_button("File", |ui| {
            ui.set_min_width(240.0);
            item(ui, "New Blank Document", "Ctrl+N", MenuCommand::NewBlank);
            item(
                ui,
                "New Academic Paper Wizard...",
                "Ctrl+Shift+N",
                MenuCommand::NewPaperWizard,
            );
            ui.menu_button("New from Starter Template", |ui| {
                ui.set_min_width(250.0);
                for tpl in STARTER_TEMPLATES {
                    if ui.button(tpl.name).clicked() {
                        dispatch(ui, MenuCommand::LoadTemplate(tpl.id));
                    }
                }
            });
            item(ui, "Open LaTeX File...", "Ctrl+O", MenuCommand::OpenFile);
            ui.separator();
            item(ui, "Save", "Ctrl+S", MenuCommand::Save);
            item(
                ui,
                "Save & Commit with Message...",
                "Ctrl+Alt+S",
                MenuCommand::SaveWithCommitMessage,
            );
            item(ui, "Save As...", "Ctrl+Shift+S", MenuCommand::SaveAs);
            ui.separator();
            item(ui, "Export PDF...", "Ctrl+Shift+E", MenuCommand::ExportPdf);
            item(
                ui,
                "Export Submission Bundle (.zip)...",
                "Ctrl+Alt+Shift+E",
                MenuCommand::ExportSubmissionZip,
            );
            ui.separator();
            if ui
                .add(egui::Button::new("Exit LaTeXaP").shortcut_text("Alt+F4"))
                .clicked()
            {
                ui.ctx().send_viewport_cmd(egui::ViewportCommand::Close);
                ui.close();
            }
        });

        ui.menu_button("Edit", |ui| {
            ui.set_min_width(235.0);
            item(ui, "Undo", "Ctrl+Z", MenuCommand::Undo);
            item(ui, "Redo", "Ctrl+Shift+Z", MenuCommand::Redo);
            ui.separator();
            item(ui, "Cut", "Ctrl+X", MenuCommand::Cut);
            item(ui, "Copy", "Ctrl+C", MenuCommand::Copy);
            item(ui, "Paste", "Ctrl+V", MenuCommand::Paste);
            item(ui, "Select All", "Ctrl+A", MenuCommand::SelectAll);
            ui.separator();
            item(ui, "Find...", "Ctrl+F", MenuCommand::Find);
            item(
                ui,
                "Find and Replace...",
                "Ctrl+Alt+F",
                MenuCommand::FindReplace,
            );
            item(ui, "Find Next", "Ctrl+G", MenuCommand::FindNext);
            item(ui, "Find Previous", "Ctrl+Shift+G", MenuCommand::FindPrevious);
            ui.separator();
            item(
                ui,
                "Toggle % Line Comment",
                "Ctrl+/",
                MenuCommand::ToggleComment,
            );
            item(ui, "Toggle Word Wrap", "Alt+Z", MenuCommand::ToggleWordWrap);
            ui.menu_button("LaTeX Formatting", |ui| {
                ui.set_min_width(220.0);
                item(ui, "Bold (\\textbf{...})", "", MenuCommand::WrapBold);
                item(
                    ui,
                    "Italic / Emphasis (\\emph{...})",
                    "Ctrl+I",
                    MenuCommand::WrapItalic,
                );
                item(
                    ui,
                    "Monospace (\\texttt{...})",
                    "Ctrl+Shift+M",
                    MenuCommand::WrapMono,
                );
                item(ui, "Inline Math ($...$)", "", MenuCommand::WrapInlineMath);
                item(
                    ui,
                    "Display Equation (\\[...\\])",
                    "",
                    MenuCommand::InsertDisplayEquation,
                );
            });
            ui.separator();
            item(
                ui,
                "Check Document Spelling...",
                "Ctrl+Shift+;",
                MenuCommand::OpenSpellBar,
            );
        });

        ui.menu_button("Typeset & LaTeX3", |ui| {
            ui.set_min_width(260.0);
            item(
                ui,
                "Compile Now (Tectonic)",
                "Ctrl+B",
                MenuCommand::CompileNow,
            );
            item(
                ui,
                "Toggle Live Auto-Compile",
                "",
                MenuCommand::ToggleAutoCompile,
            );
            ui.separator();
            item(
                ui,
                "Quick Citation Picker...",
                "Ctrl+Shift+K",
                MenuCommand::CitationPicker,
            );
            item(
                ui,
                "Visual Math, Matrix, Table & Chart Studio...",
                "",
                MenuCommand::VisualToolsStudio,
            );
            item(
                ui,
                "Insert Figure / Subfigures...",
                "",
                MenuCommand::InsertFigureModal,
            );
            item(
                ui,
                "Forward SyncTeX (Editor → PDF)",
                "Ctrl+Shift+J",
                MenuCommand::ForwardSyncTeX,
            );
            item(
                ui,
                "Toggle Follow Cursor in PDF Preview",
                "Ctrl+Alt+J",
                MenuCommand::ToggleFollowCursor,
            );
            item(
                ui,
                "Toggle Diagnostics Console",
                "Ctrl+Shift+L",
                MenuCommand::ToggleConsole,
            );
            ui.separator();
            ui.menu_button("Insert LaTeX3 (expl3 / xparse) Snippet", |ui| {
                ui.set_min_width(250.0);
                for (idx, snip) in CODE_SNIPPETS.iter().enumerate() {
                    if ui.button(snip.title).clicked() {
                        dispatch(ui, MenuCommand::InsertSnippet(idx));
                    }
                }
            });
        });

        ui.menu_button("View", |ui| {
            ui.set_min_width(235.0);
            item(ui, "Toggle Left Sidebar", "", MenuCommand::ToggleSidebar);
            item(
                ui,
                "Toggle PDF Preview",
                "Ctrl+Shift+P",
                MenuCommand::TogglePdfPreview,
            );
            item(
                ui,
                "Toggle Diagnostics Console",
                "",
                MenuCommand::ToggleConsole,
            );
            item(ui, "Toggle Ribbon Deck", "", MenuCommand::ToggleRibbon);
            ui.separator();
            ui.menu_button("Editor Theme", |ui| {
                for theme in EditorTheme::ALL {
                    if ui.button(theme.display_name()).clicked() {
                        dispatch(ui, MenuCommand::SetTheme(theme));
                    }
                }
            });
            item(
                ui,
                "Toggle Prose Spellcheck",
                "Ctrl+Alt+;",
                MenuCommand::ToggleSpellcheck,
            );
            ui.menu_button("Spellcheck Dictionary", |ui| {
                for lang in SpellLanguage::ALL {
                    if ui.button(lang.label()).clicked() {
                        dispatch(ui, MenuCommand::SetSpellLanguage(lang));
                    }
                }
            });
            item(
                ui,
                "Academic Targets & Rubric...",
                "",
                MenuCommand::OpenRubricModal,
            );
            ui.separator();
            item(ui, "Add Custom Font...", "", MenuCommand::ImportCustomFont);
            item(
                ui,
                "Manage Fonts...",
                "Ctrl+Shift+F",
                MenuCommand::ManageFonts,
            );
            ui.separator();
            item(
                ui,
                "Increase Editor Font Size",
                "Ctrl+=",
                MenuCommand::IncreaseFontSize,
            );
            item(
                ui,
                "Decrease Editor Font Size",
                "Ctrl+-",
                MenuCommand::DecreaseFontSize,
            );
            ui.separator();
            item(
                ui,
                "Zoom In PDF Preview",
                "Ctrl+Alt+=",
                MenuCommand::ZoomInPdf,
            );
            item(
                ui,
                "Zoom Out PDF Preview",
                "Ctrl+Alt+-",
                MenuCommand::ZoomOutPdf,
            );
            item(
                ui,
                "Zoom PDF Preview to Fit",
                "Ctrl+Alt+0",
                MenuCommand::ZoomFitPdf,
            );
        });

        ui.menu_button("GitHub", |ui| {
            ui.set_min_width(235.0);
            item(
                ui,
                "Connect GitHub Repository...",
                "Ctrl+Shift+G",
                MenuCommand::ConnectGitHub,
            );
            item(ui, "Sync with GitHub", "", MenuCommand::SyncGitHub);
            item(
                ui,
                "Project Commit History...",
                "Ctrl+Alt+H",
                MenuCommand::CommitHistory,
            );
        });

        ui.menu_button("Help", |ui| {
            ui.set_min_width(260.0);
            ui.label(
                egui::RichText::new(format!(
                    "LaTeXaP v{} (Native Rust Studio)",
                    env!("CARGO_PKG_VERSION")
                ))
                .small()
                .weak(),
            );
            ui.separator();
            item(
                ui,
                "Performance & Architecture HUD",
                "",
                MenuCommand::OpenPerformanceHud,
            );
            item(ui, "Check for Updates...", "", MenuCommand::CheckForUpdates);
            ui.separator();
            item(
                ui,
                "LaTeXaP on GitHub (jameslloyd/LaTeXaP)...",
                "",
                MenuCommand::OpenRepositoryWebsite,
            );
        });
    });
}
