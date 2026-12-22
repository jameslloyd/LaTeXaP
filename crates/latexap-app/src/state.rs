//! Central application state, undo/redo history, persistent settings, background async jobs,
//! and real-time microsecond performance telemetry.

use crossbeam_channel::{unbounded, Receiver, Sender};
use egui::TextureHandle;
use latexap_core::{
    academic::{
        compute_academic_statistics, format_bib_entries, parse_bibtex, run_academic_preflight,
        AcademicStatistics, BibEntry, CitationCommandKind, PgfPlotKind, PreflightReport,
        RubricTargets,
    },
    autocomplete::CompletionCandidate,
    find_spell::{FindOptions, SpellChecker, SpellIssue, SpellLanguage},
    lexer::{LineHighlightCache, SyntaxMode},
    linter::{
        compute_context_suggestions, demystify_diagnostic, extract_outline, lint_expl3,
        ContextSuggestion, DemystifiedErrorCard, Expl3LintWarning, OutlineItem,
    },
    templates::{
        default_template, PaperSetupConfig, DEFAULT_REFERENCES_BIB,
    },
    themes::{EditorTheme, Rgba},
};
use latexap_engine::{
    BackgroundEngineWorker, CompileRequest, CompileResult, CoreGraphicsPdf, DiagnosticSeverity,
    EngineBackendMode, LaTeXDiagnostic, SyncTeXBox, SyncTeXIndex,
};
use latexap_workspace::{
    ai_commit::{
        download_gguf_preset_blocking, generate_commit_suggestion, summarize_latex_changes,
        GgufModelPreset, LaTeXDiffSummary, LocalLlmBackend,
    },
    fonts::{
        discover_macos_monospace_fonts, discover_macos_system_fonts, fonts_root_dir,
        load_managed_fonts, CustomFontRecord, LaTeXFontRole, SystemFontEntry,
    },
    git_repo::{
        AcademicProjectDescriptor, CommitSnapshotPreview, CommitSyncResponse, GitAuthMethod,
        GitCommitRecord, GitHubWorkspaceManifest, GitRepoConnection, GitSyncStatus,
        ProjectFilesPayload, SyncStateKind,
    },
    updater::ReleaseUpdateInfo,
};
use lru::LruCache;
use rustc_hash::{FxHashMap, FxHashSet};
use serde::{Deserialize, Serialize};
use std::fs;
use std::num::NonZeroUsize;
use std::ops::Range;
use std::path::PathBuf;
use std::sync::Arc;
use std::time::Instant;
use xxhash_rust::xxh3::xxh3_64;

#[inline]
pub fn to_color32(c: Rgba) -> egui::Color32 {
    egui::Color32::from_rgba_unmultiplied(c.r, c.g, c.b, c.a)
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize, Default)]
pub enum RibbonTab {
    #[default]
    Home,
    Insert,
    Design,
    ReviewAndGitHub,
    View,
}

impl RibbonTab {
    pub const ALL: [RibbonTab; 5] = [
        Self::Home,
        Self::Insert,
        Self::Design,
        Self::ReviewAndGitHub,
        Self::View,
    ];

    pub const fn title(self) -> &'static str {
        match self {
            Self::Home => "Home",
            Self::Insert => "Insert",
            Self::Design => "Design",
            Self::ReviewAndGitHub => "Review & GitHub",
            Self::View => "View",
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Default)]
pub enum ActiveBuffer {
    #[default]
    MainTex,
    ReferencesBib,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Default)]
pub enum SidebarTab {
    Projects,
    #[default]
    Outline,
    Packages,
    Fonts,
    BibTeX,
    Snippets,
    Templates,
}

impl SidebarTab {
    pub const ALL: [SidebarTab; 7] = [
        Self::Projects,
        Self::Outline,
        Self::Packages,
        Self::Fonts,
        Self::BibTeX,
        Self::Snippets,
        Self::Templates,
    ];

    pub const fn label(self) -> &'static str {
        match self {
            Self::Projects => "Projects & Files",
            Self::Outline => "Document Outline",
            Self::Packages => "CTAN Packages",
            Self::Fonts => "Fonts",
            Self::BibTeX => "BibTeX References",
            Self::Snippets => "LaTeX3 Snippets",
            Self::Templates => "Starter Templates",
        }
    }

    pub const fn section_heading(self) -> &'static str {
        match self {
            Self::Projects => "PROJECTS & WORKSPACE",
            Self::Outline => "DOCUMENT & EXPL3 STRUCTURE",
            Self::Packages => "CTAN PACKAGE BROWSER",
            Self::Fonts => "DOCUMENT & SYSTEM FONTS",
            Self::BibTeX => "BIBTEX BIBLIOGRAPHY",
            Self::Snippets => "LATEX3 & ACADEMIC SNIPPETS",
            Self::Templates => "STARTER TEMPLATES",
        }
    }

    pub const fn icon(self) -> crate::vector_icons::RibbonIcon {
        use crate::vector_icons::RibbonIcon;
        match self {
            Self::Projects => RibbonIcon::Folder,
            Self::Outline => RibbonIcon::OutlineList,
            Self::Packages => RibbonIcon::PackageCube,
            Self::Fonts => RibbonIcon::TypographyAa,
            Self::BibTeX => RibbonIcon::BooksVertical,
            Self::Snippets => RibbonIcon::SnippetsSquare,
            Self::Templates => RibbonIcon::DocOnDoc,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Default)]
pub enum FontManagerScope {
    #[default]
    DocumentFontspec,
    EditorFont,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum FontCatalogSelection {
    Custom(String),
    Ctan(String),
    System(String),
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Default)]
pub enum ConsoleTab {
    #[default]
    Diagnostics,
    Expl3Linter,
    Preflight,
    Suggestions,
    Transcript,
    Performance,
}

impl ConsoleTab {
    pub const ALL: [ConsoleTab; 6] = [
        Self::Diagnostics,
        Self::Expl3Linter,
        Self::Preflight,
        Self::Suggestions,
        Self::Transcript,
        Self::Performance,
    ];

    pub const fn label(self) -> &'static str {
        match self {
            Self::Diagnostics => "Diagnostics & Auto-Fix",
            Self::Expl3Linter => "Expl3 Linter",
            Self::Preflight => "Pre-Flight",
            Self::Suggestions => "Suggestions",
            Self::Transcript => "TeX Transcript",
            Self::Performance => "Performance HUD",
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Default)]
pub enum InlineBarMode {
    #[default]
    Hidden,
    Find,
    FindReplace,
    SpellCheck,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Default)]
pub enum VisualToolTab {
    #[default]
    MathPalette,
    Matrix,
    TableGrid,
    ChartBuilder,
}

fn default_true() -> bool {
    true
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct PersistedSettings {
    pub theme: EditorTheme,
    pub editor_font_size: f32,
    pub editor_font_family: String,
    #[serde(default = "default_true")]
    pub word_wrap: bool,
    pub auto_compile: bool,
    pub draft_mode: bool,
    pub follow_cursor: bool,
    pub spellcheck_enabled: bool,
    pub spell_language: SpellLanguage,
    pub rubric: RubricTargets,
    pub engine_mode: EngineBackendMode,
    pub llm_backend: LocalLlmBackend,
    pub llm_preset: GgufModelPreset,
    pub suggest_commit_on_save: bool,
    pub saved_repo_connection: Option<GitRepoConnection>,
}

impl Default for PersistedSettings {
    fn default() -> Self {
        Self {
            theme: EditorTheme::StudioDark,
            editor_font_size: 13.5,
            editor_font_family: "Monospace".to_string(),
            word_wrap: true,
            auto_compile: true,
            draft_mode: false,
            follow_cursor: false,
            spellcheck_enabled: true,
            spell_language: SpellLanguage::EnGb,
            rubric: RubricTargets::default(),
            engine_mode: EngineBackendMode::Auto,
            llm_backend: LocalLlmBackend::Automatic,
            llm_preset: GgufModelPreset::Qwen25_0_5B,
            suggest_commit_on_save: true,
            saved_repo_connection: None,
        }
    }
}

#[derive(Debug, Clone, Default)]
pub struct PerformanceTelemetry {
    pub last_lex_micros: u64,
    pub last_analysis_micros: u64,
    pub last_compile_ms: u64,
    pub last_fast_pass: bool,
    pub last_in_process: bool,
    pub last_synctex_micros: u64,
    pub last_pdf_raster_micros: u64,
    pub last_frame_ms: f32,
    pub cached_gpu_pages: usize,
}

pub enum AsyncJobMessage {
    CitationLookupResult(Result<Vec<BibEntry>, String>),
    GitConnectResult(Result<(GitRepoConnection, GitHubWorkspaceManifest, GitSyncStatus), String>),
    GitCreateRepoResult(Result<String, String>),
    GitCommitResult(Result<CommitSyncResponse, String>),
    GitSyncResult(
        Result<
            (
                GitSyncStatus,
                GitHubWorkspaceManifest,
                Option<ProjectFilesPayload>,
            ),
            String,
        >,
    ),
    GitBackgroundFetchResult(Result<(GitSyncStatus, bool), String>),
    GitHistoryLoaded(Result<Vec<GitCommitRecord>, String>),
    GitSnapshotLoaded(Result<CommitSnapshotPreview, String>),
    AiCommitGenerated {
        message: String,
        backend_used: &'static str,
    },
    GgufDownloadFinished(Result<PathBuf, String>),
    UpdateCheckFinished(Result<ReleaseUpdateInfo, String>),
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
pub struct PdfTextureCacheKey {
    pub revision: u64,
    pub page_number: u32,
    /// Quantized scale (`(pixels_per_pdf_point * 20.0).round() as u32`) to avoid thrashing during sub-pixel animations.
    pub quantized_scale: u32,
}

pub struct ActiveSyncHighlight {
    pub target: SyncTeXBox,
    pub triggered_at: Instant,
    pub request_scroll: bool,
}

#[derive(Debug, Clone)]
pub struct HoveredSpellPopup {
    pub issue: SpellIssue,
    pub word_rect: egui::Rect,
    pub popup_rect: Option<egui::Rect>,
    pub last_active: Instant,
}

pub struct StudioApp {
    pub settings: PersistedSettings,

    // Ribbon & panel visibility
    pub active_ribbon_tab: RibbonTab,
    pub ribbon_expanded: bool,
    pub show_sidebar: bool,
    pub sidebar_tab: SidebarTab,
    pub show_pdf_preview: bool,
    pub show_console: bool,
    pub console_tab: ConsoleTab,

    // Document buffers & file paths
    pub active_buffer: ActiveBuffer,
    pub tex_source: String,
    pub bib_source: String,
    pub saved_tex_snapshot: String,
    pub saved_bib_snapshot: String,
    pub current_file_path: Option<PathBuf>,
    pub document_dir: Option<PathBuf>,
    pub is_dirty: bool,

    // Undo / Redo stacks
    pub tex_undo_stack: Vec<String>,
    pub tex_redo_stack: Vec<String>,
    pub bib_undo_stack: Vec<String>,
    pub bib_redo_stack: Vec<String>,

    // Cursor, jump & autocomplete state
    pub cursor_byte: usize,
    pub cursor_line: usize,
    pub cursor_col: usize,
    pub selection_byte_range: Option<(usize, usize)>,
    pub last_followed_line: usize,
    pub pending_editor_jump_line: Option<usize>,
    pub pending_cursor_char_index: Option<usize>,
    pub completions: Vec<CompletionCandidate>,
    pub selected_completion: usize,
    pub suppress_autocomplete_at_byte: Option<usize>,
    pub hovered_spell_popup: Option<HoveredSpellPopup>,

    // Cached static analysis (recomputed only when `xxh3_64(tex_source)` or `xxh3_64(bib_source)` changes!)
    pub highlight_cache: LineHighlightCache,
    pub analyzed_tex_hash: u64,
    pub analyzed_bib_hash: u64,
    pub bib_entries: Vec<BibEntry>,
    pub outline_items: Vec<OutlineItem>,
    pub expl3_warnings: Vec<Expl3LintWarning>,
    pub demystified_cards: Vec<DemystifiedErrorCard>,
    pub context_suggestions: Vec<ContextSuggestion>,
    pub academic_stats: AcademicStatistics,
    pub preflight_report: PreflightReport,
    pub spell_checker: SpellChecker,
    pub spell_issues: Vec<SpellIssue>,
    pub active_spell_idx: usize,
    pub line_diagnostics: FxHashMap<usize, (DiagnosticSeverity, String)>,

    // Inline Find & Replace / Spell bar
    pub inline_bar: InlineBarMode,
    pub find_query: String,
    pub replace_text: String,
    pub find_opts: FindOptions,
    pub find_matches: Vec<Range<usize>>,
    pub active_find_idx: usize,
    pub focus_find_input: bool,

    // Sidebar filter inputs
    pub package_filter: String,
    pub snippet_filter: String,

    // Background Tectonic + CoreGraphics + SyncTeX engine
    pub engine_worker: BackgroundEngineWorker,
    pub last_edit_instant: Option<Instant>,
    pub pending_auto_compile: bool,
    pub latest_compile: Option<CompileResult>,
    pub current_pdf: Option<CoreGraphicsPdf>,
    pub current_synctex: Arc<SyncTeXIndex>,
    pub pdf_zoom: f32, // 1.0 == 100%; `fit_to_width` overrides when true
    pub pdf_fit_to_width: bool,
    pub pdf_textures: LruCache<PdfTextureCacheKey, TextureHandle>,
    pub sync_highlight: Option<ActiveSyncHighlight>,

    // Custom & macOS system fonts
    pub managed_fonts: Vec<CustomFontRecord>,
    pub macos_system_fonts: Vec<SystemFontEntry>,
    pub macos_mono_fonts: Vec<(String, PathBuf)>,
    pub fonts_dir: Option<PathBuf>,
    pub loaded_preview_fonts: FxHashSet<String>,
    pub sidebar_font_filter: String,

    // GitHub Multi-Project Workspace
    pub repo_connection: Option<GitRepoConnection>,
    pub repo_manifest: Option<GitHubWorkspaceManifest>,
    pub active_project: Option<AcademicProjectDescriptor>,
    pub git_sync_status: GitSyncStatus,
    pub last_background_fetch: Instant,

    // Async background channel & top menu bar command channel
    pub async_tx: Sender<AsyncJobMessage>,
    pub async_rx: Receiver<AsyncJobMessage>,
    #[allow(dead_code)]
    pub menu_tx: Sender<crate::menu_commands::MenuCommand>,
    pub menu_rx: Receiver<crate::menu_commands::MenuCommand>,
    pub pending_menu_commands: Vec<crate::menu_commands::MenuCommand>,
    pub status_toast: Option<(String, Instant)>,
    pub busy_banner: Option<String>,

    // Studio Modals
    pub show_paper_wizard: bool,
    pub wizard_cfg: PaperSetupConfig,

    pub show_citation_modal: bool,
    pub citation_search_query: String,
    pub citation_lookup_results: Vec<BibEntry>,
    pub citation_lookup_loading: bool,
    pub citation_cmd_kind: CitationCommandKind,
    pub citation_page_locator: String,

    pub show_bib_editor_modal: bool,
    pub editing_bib_entry: BibEntry,
    pub editing_bib_original_key: Option<String>,

    pub show_visual_tools_modal: bool,
    pub visual_tool_tab: VisualToolTab,
    pub matrix_env: String,
    pub matrix_rows: usize,
    pub matrix_cols: usize,
    pub matrix_identity: bool,
    pub table_grid: Vec<Vec<String>>,
    pub table_csv_input: String,
    pub table_use_csv: bool,
    pub table_align: char,
    pub table_caption: String,
    pub table_label: String,
    pub chart_kind: PgfPlotKind,
    pub chart_csv: String,
    pub chart_xlabel: String,
    pub chart_ylabel: String,
    pub chart_caption: String,
    pub chart_label: String,

    pub show_figure_modal: bool,
    pub fig_path_1: String,
    pub fig_path_2: String,
    pub fig_side_by_side: bool,
    pub fig_width: f32,
    pub fig_caption: String,
    pub fig_label: String,

    pub show_font_manager_modal: bool,
    pub font_mgr_scope: FontManagerScope,
    pub font_mgr_search: String,
    pub font_mgr_selection: Option<FontCatalogSelection>,
    pub font_mgr_light_surface: bool,
    pub font_mgr_show_proportional_in_editor: bool,
    pub font_specimen_text: String,
    pub font_specimen_size: f32,
    pub font_role_selection: LaTeXFontRole,
    pub font_custom_macro: String,
    pub font_rename_target: Option<(String, String)>,

    pub show_github_modal: bool,
    pub gh_url_input: String,
    pub gh_branch_input: String,
    pub gh_auth_method: GitAuthMethod,
    pub gh_pat_input: String,
    pub gh_auto_push: bool,
    pub gh_include_pdfs: bool,
    pub gh_new_repo_name: String,
    pub gh_new_repo_private: bool,
    pub gh_new_project_name: String,

    pub show_commit_modal: bool,
    pub commit_diff_summary: Option<LaTeXDiffSummary>,
    pub commit_message_input: String,
    pub commit_ai_source_label: String,
    pub commit_downloading_gguf: bool,

    pub show_history_modal: bool,
    pub history_records: Vec<GitCommitRecord>,
    pub selected_commit_preview: Option<CommitSnapshotPreview>,

    pub show_export_zip_modal: bool,
    pub export_strip_comments: bool,
    pub export_anonymize: bool,

    pub show_rubric_modal: bool,
    pub show_update_modal: bool,
    pub latest_update_info: Option<ReleaseUpdateInfo>,

    pub telemetry: PerformanceTelemetry,
    pub frame_started_at: Instant,
}

impl StudioApp {
    pub fn new(cc: &eframe::CreationContext<'_>) -> Self {
        let settings: PersistedSettings = cc
            .storage
            .and_then(|s| eframe::get_value(s, "latexap_rust_settings"))
            .unwrap_or_default();

        let egui_ctx = cc.egui_ctx.clone();
        let repaint_cb: Arc<dyn Fn() + Send + Sync> = Arc::new(move || {
            egui_ctx.request_repaint();
        });
        let engine_worker = BackgroundEngineWorker::spawn(Some(repaint_cb));
        engine_worker.set_mode(settings.engine_mode);

        let fonts_dir = fonts_root_dir().ok();
        let managed_fonts = load_managed_fonts().unwrap_or_default();
        let macos_system_fonts = discover_macos_system_fonts();
        let macos_mono_fonts = discover_macos_monospace_fonts();
        let default_font_sel = managed_fonts
            .first()
            .map(|f| FontCatalogSelection::Custom(f.id.clone()))
            .or_else(|| {
                macos_system_fonts
                    .first()
                    .map(|s| FontCatalogSelection::System(s.family_name.clone()))
            });

        let starter = default_template();
        let tex_source = starter.source.to_string();
        let bib_source = DEFAULT_REFERENCES_BIB.to_string();

        let mut spell_checker = SpellChecker::new();
        spell_checker.language = settings.spell_language;

        let (async_tx, async_rx) = unbounded();
        let (menu_tx, menu_rx) = unbounded();
        #[cfg(target_os = "macos")]
        crate::macos_menu::install_native_menubar(cc.egui_ctx.clone(), menu_tx.clone());

        let mut app = Self {
            active_ribbon_tab: RibbonTab::Home,
            ribbon_expanded: true,
            show_sidebar: true,
            sidebar_tab: SidebarTab::Outline,
            show_pdf_preview: true,
            show_console: true,
            console_tab: ConsoleTab::Performance,

            active_buffer: ActiveBuffer::MainTex,
            saved_tex_snapshot: tex_source.clone(),
            saved_bib_snapshot: bib_source.clone(),
            tex_source,
            bib_source,
            current_file_path: None,
            document_dir: None,
            is_dirty: false,

            tex_undo_stack: Vec::new(),
            tex_redo_stack: Vec::new(),
            bib_undo_stack: Vec::new(),
            bib_redo_stack: Vec::new(),

            cursor_byte: 0,
            cursor_line: 1,
            cursor_col: 1,
            selection_byte_range: None,
            last_followed_line: 1,
            pending_editor_jump_line: None,
            pending_cursor_char_index: None,
            completions: Vec::new(),
            selected_completion: 0,
            suppress_autocomplete_at_byte: None,
            hovered_spell_popup: None,

            highlight_cache: LineHighlightCache::new(),
            analyzed_tex_hash: 0,
            analyzed_bib_hash: 0,
            bib_entries: Vec::new(),
            outline_items: Vec::new(),
            expl3_warnings: Vec::new(),
            demystified_cards: Vec::new(),
            context_suggestions: Vec::new(),
            academic_stats: AcademicStatistics::default(),
            preflight_report: PreflightReport {
                is_submission_ready: true,
                items: Vec::new(),
            },
            spell_checker,
            spell_issues: Vec::new(),
            active_spell_idx: 0,
            line_diagnostics: FxHashMap::default(),

            inline_bar: InlineBarMode::Hidden,
            find_query: String::new(),
            replace_text: String::new(),
            find_opts: FindOptions::default(),
            find_matches: Vec::new(),
            active_find_idx: 0,
            focus_find_input: false,

            package_filter: String::new(),
            snippet_filter: String::new(),

            engine_worker,
            last_edit_instant: None,
            pending_auto_compile: false,
            latest_compile: None,
            current_pdf: None,
            current_synctex: Arc::new(SyncTeXIndex::default()),
            pdf_zoom: 1.15,
            pdf_fit_to_width: true,
            pdf_textures: LruCache::new(NonZeroUsize::new(48).unwrap()),
            sync_highlight: None,

            managed_fonts,
            macos_system_fonts,
            macos_mono_fonts,
            fonts_dir,
            loaded_preview_fonts: FxHashSet::default(),
            sidebar_font_filter: String::new(),

            repo_connection: settings.saved_repo_connection.clone(),
            repo_manifest: None,
            active_project: None,
            git_sync_status: GitSyncStatus::default(),
            last_background_fetch: Instant::now(),

            async_tx,
            async_rx,
            menu_tx,
            menu_rx,
            pending_menu_commands: Vec::new(),
            status_toast: None,
            busy_banner: None,

            show_paper_wizard: false,
            wizard_cfg: PaperSetupConfig::default(),

            show_citation_modal: false,
            citation_search_query: String::new(),
            citation_lookup_results: Vec::new(),
            citation_lookup_loading: false,
            citation_cmd_kind: CitationCommandKind::Parencite,
            citation_page_locator: String::new(),

            show_bib_editor_modal: false,
            editing_bib_entry: BibEntry::default(),
            editing_bib_original_key: None,

            show_visual_tools_modal: false,
            visual_tool_tab: VisualToolTab::MathPalette,
            matrix_env: "pmatrix".to_string(),
            matrix_rows: 3,
            matrix_cols: 3,
            matrix_identity: false,
            table_grid: vec![
                vec!["Method".into(), "Accuracy (%)".into(), "Latency (ms)".into()],
                vec!["Baseline".into(), "88.4".into(), "14.2".into()],
                vec!["Proposed".into(), "94.7".into(), "3.8".into()],
            ],
            table_csv_input: "Method,Accuracy (%),Latency (ms)\nBaseline,88.4,14.2\nProposed,94.7,3.8"
                .to_string(),
            table_use_csv: false,
            table_align: 'c',
            table_caption: "Experimental results comparison.".to_string(),
            table_label: "tab:results".to_string(),
            chart_kind: PgfPlotKind::Line,
            chart_csv: "Step,Loss\n1,2.40\n2,1.55\n3,0.92\n4,0.48\n5,0.21".to_string(),
            chart_xlabel: "Iteration $k$".to_string(),
            chart_ylabel: "Objective $\\mathcal{L}(x_k)$".to_string(),
            chart_caption: "Convergence trajectory.".to_string(),
            chart_label: "fig:convergence".to_string(),

            show_figure_modal: false,
            fig_path_1: "figures/diagram.png".to_string(),
            fig_path_2: String::new(),
            fig_side_by_side: false,
            fig_width: 0.78,
            fig_caption: "System architecture overview.".to_string(),
            fig_label: "fig:architecture".to_string(),

            show_font_manager_modal: false,
            font_mgr_scope: FontManagerScope::DocumentFontspec,
            font_mgr_search: String::new(),
            font_mgr_selection: default_font_sel,
            font_mgr_light_surface: true,
            font_mgr_show_proportional_in_editor: false,
            font_specimen_text:
                "The quick brown fox — \\LaTeX3  α + β = γ  0123456789"
                    .to_string(),
            font_specimen_size: 20.0,
            font_role_selection: LaTeXFontRole::Main,
            font_custom_macro: "customfont".to_string(),
            font_rename_target: None,

            show_github_modal: false,
            gh_url_input: String::new(),
            gh_branch_input: "main".to_string(),
            gh_auth_method: GitAuthMethod::GhCli,
            gh_pat_input: String::new(),
            gh_auto_push: true,
            gh_include_pdfs: false,
            gh_new_repo_name: String::new(),
            gh_new_repo_private: true,
            gh_new_project_name: String::new(),

            show_commit_modal: false,
            commit_diff_summary: None,
            commit_message_input: String::new(),
            commit_ai_source_label: "LaTeX Diff Analyzer".to_string(),
            commit_downloading_gguf: false,

            show_history_modal: false,
            history_records: Vec::new(),
            selected_commit_preview: None,

            show_export_zip_modal: false,
            export_strip_comments: false,
            export_anonymize: false,

            show_rubric_modal: false,
            show_update_modal: false,
            latest_update_info: None,

            settings,
            telemetry: PerformanceTelemetry::default(),
            frame_started_at: Instant::now(),
        };

        // Restore local GitHub workspace manifest if previously connected
        if let Some(ref conn) = app.repo_connection.clone() {
            if let Ok(repo_dir) = conn.repo_dir() {
                if repo_dir.join(".git").is_dir() {
                    if let Ok(manifest) =
                        latexap_workspace::git_repo::discover_projects(&repo_dir, &conn.full_name(), &conn.branch)
                    {
                        app.repo_manifest = Some(manifest);
                    }
                }
            }
        }

        app.install_custom_egui_fonts(&cc.egui_ctx);
        app.apply_theme_visuals(&cc.egui_ctx);
        app.refresh_static_analysis(true);
        app.trigger_compile(false);
        app
    }

    pub fn install_custom_egui_fonts(&self, ctx: &egui::Context) {
        let mut fonts = egui::FontDefinitions::default();

        // 1. Load native OS UI font (SF Pro on macOS, Segoe UI on Windows, Inter/Ubuntu/Noto/DejaVu on Linux)
        let ui_candidates: &[&str] = &[
            "/System/Library/Fonts/SFNS.ttf",
            "/System/Library/Fonts/HelveticaNeue.ttc",
            "C:\\Windows\\Fonts\\segoeui.ttf",
            "/usr/share/fonts/truetype/inter/Inter-Regular.ttf",
            "/usr/share/fonts/truetype/ubuntu/Ubuntu-R.ttf",
            "/usr/share/fonts/truetype/noto/NotoSans-Regular.ttf",
            "/usr/share/fonts/TTF/NotoSans-Regular.ttf",
            "/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf",
        ];
        for ui_font_path in ui_candidates {
            if let Ok(bytes) = fs::read(ui_font_path) {
                fonts.font_data.insert(
                    "os_native_ui".to_owned(),
                    Arc::new(egui::FontData::from_owned(bytes)),
                );
                if let Some(list) = fonts.families.get_mut(&egui::FontFamily::Proportional) {
                    list.insert(0, "os_native_ui".to_owned());
                }
                break;
            }
        }

        // 2. Load native OS Monospace font (SF Mono on macOS, Cascadia Mono / Consolas on Windows, JetBrains / DejaVu on Linux)
        let mono_candidates: &[&str] = &[
            "/System/Library/Fonts/SFNSMono.ttf",
            "C:\\Windows\\Fonts\\CascadiaMono.ttf",
            "C:\\Windows\\Fonts\\consola.ttf",
            "/usr/share/fonts/truetype/jetbrains-mono/JetBrainsMono-Regular.ttf",
            "/usr/share/fonts/TTF/JetBrainsMono-Regular.ttf",
            "/usr/share/fonts/truetype/dejavu/DejaVuSansMono.ttf",
            "/usr/share/fonts/truetype/liberation/LiberationMono-Regular.ttf",
        ];
        for mono_path in mono_candidates {
            if let Ok(bytes) = fs::read(mono_path) {
                fonts.font_data.insert(
                    "os_native_mono".to_owned(),
                    Arc::new(egui::FontData::from_owned(bytes)),
                );
                if let Some(list) = fonts.families.get_mut(&egui::FontFamily::Monospace) {
                    list.insert(0, "os_native_mono".to_owned());
                }
                break;
            }
        }

        // 3. Override Monospace if user picked a specific macOS or managed custom editor font
        if self.settings.editor_font_family != "Monospace" {
            if let Some(sys) = self
                .macos_system_fonts
                .iter()
                .find(|s| s.family_name == self.settings.editor_font_family)
            {
                if let Ok(bytes) = fs::read(&sys.file_path) {
                    fonts.font_data.insert(
                        "custom_editor_mono".to_owned(),
                        Arc::new(egui::FontData::from_owned(bytes)),
                    );
                    if let Some(list) = fonts.families.get_mut(&egui::FontFamily::Monospace) {
                        list.insert(0, "custom_editor_mono".to_owned());
                    }
                }
            } else if let Some(ref fdir) = self.fonts_dir {
                if let Some(rec) = self
                    .managed_fonts
                    .iter()
                    .find(|f| f.display_name == self.settings.editor_font_family)
                {
                    if let Ok(bytes) = fs::read(rec.full_path(fdir)) {
                        fonts.font_data.insert(
                            "custom_editor_mono".to_owned(),
                            Arc::new(egui::FontData::from_owned(bytes)),
                        );
                        if let Some(list) = fonts.families.get_mut(&egui::FontFamily::Monospace) {
                            list.insert(0, "custom_editor_mono".to_owned());
                        }
                    }
                }
            }
        }

        // 4. Register managed `.ttf` / `.otf` fonts under their id for live Font Manager specimens
        if let Some(ref fdir) = self.fonts_dir {
            for rec in &self.managed_fonts {
                if let Ok(bytes) = fs::read(rec.full_path(fdir)) {
                    let key = format!("specimen_{}", rec.id);
                    fonts
                        .font_data
                        .insert(key.clone(), Arc::new(egui::FontData::from_owned(bytes)));
                    fonts
                        .families
                        .insert(egui::FontFamily::Name(key.clone().into()), vec![key]);
                }
            }
        }

        ctx.set_fonts(fonts);
    }

    /// Lazily registers a single macOS system font file into `egui` on demand for instant live specimen rendering.
    pub fn ensure_preview_font_loaded(
        &mut self,
        ctx: &egui::Context,
        family_key: &str,
        path: &std::path::Path,
    ) -> bool {
        if self.loaded_preview_fonts.contains(family_key) {
            return true;
        }
        let Ok(bytes) = fs::read(path) else {
            return false;
        };
        ctx.add_font(egui::epaint::text::FontInsert::new(
            family_key,
            egui::FontData::from_owned(bytes),
            vec![egui::epaint::text::InsertFontFamily {
                family: egui::FontFamily::Name(family_key.to_owned().into()),
                priority: egui::epaint::text::FontPriority::Highest,
            }],
        ));
        self.loaded_preview_fonts.insert(family_key.to_owned());
        true
    }

    pub fn apply_theme_visuals(&self, ctx: &egui::Context) {
        let pal = self.settings.theme.palette();
        let mut visuals = if pal.is_light {
            egui::Visuals::light()
        } else {
            egui::Visuals::dark()
        };
        let border_col = if pal.is_light {
            egui::Color32::from_rgb(0xE2, 0xE8, 0xF0)
        } else {
            egui::Color32::from_rgb(0x28, 0x31, 0x46)
        };
        visuals.panel_fill = if pal.is_light {
            egui::Color32::from_rgb(0xF8, 0xFA, 0xFC)
        } else {
            egui::Color32::from_rgb(0x11, 0x16, 0x22)
        };
        visuals.window_fill = if pal.is_light {
            egui::Color32::WHITE
        } else {
            egui::Color32::from_rgb(0x16, 0x1B, 0x28)
        };
        visuals.window_stroke = egui::Stroke::new(1.0, border_col);
        visuals.widgets.noninteractive.bg_stroke = egui::Stroke::new(1.0, border_col);
        visuals.widgets.inactive.corner_radius = egui::CornerRadius::same(6);
        visuals.widgets.hovered.corner_radius = egui::CornerRadius::same(6);
        visuals.widgets.active.corner_radius = egui::CornerRadius::same(6);
        visuals.window_corner_radius = egui::CornerRadius::same(10);
        visuals.menu_corner_radius = egui::CornerRadius::same(8);
        visuals.extreme_bg_color = to_color32(pal.editor_bg);
        visuals.selection.bg_fill = to_color32(pal.selection_bg);
        ctx.set_visuals(visuals);
    }

    pub fn active_buffer_text(&self) -> &str {
        match self.active_buffer {
            ActiveBuffer::MainTex => &self.tex_source,
            ActiveBuffer::ReferencesBib => &self.bib_source,
        }
    }

    pub fn active_syntax_mode(&self) -> SyntaxMode {
        match self.active_buffer {
            ActiveBuffer::MainTex => SyntaxMode::LaTeX3,
            ActiveBuffer::ReferencesBib => SyntaxMode::BibTeX,
        }
    }

    pub fn record_undo_snapshot(&mut self) {
        match self.active_buffer {
            ActiveBuffer::MainTex => {
                if self.tex_undo_stack.last().map(String::as_str) != Some(&self.tex_source) {
                    if self.tex_undo_stack.len() >= 120 {
                        self.tex_undo_stack.remove(0);
                    }
                    self.tex_undo_stack.push(self.tex_source.clone());
                    self.tex_redo_stack.clear();
                }
            }
            ActiveBuffer::ReferencesBib => {
                if self.bib_undo_stack.last().map(String::as_str) != Some(&self.bib_source) {
                    if self.bib_undo_stack.len() >= 120 {
                        self.bib_undo_stack.remove(0);
                    }
                    self.bib_undo_stack.push(self.bib_source.clone());
                    self.bib_redo_stack.clear();
                }
            }
        }
    }

    pub fn undo(&mut self) {
        match self.active_buffer {
            ActiveBuffer::MainTex => {
                if let Some(prev) = self.tex_undo_stack.pop() {
                    self.tex_redo_stack.push(self.tex_source.clone());
                    self.tex_source = prev;
                    self.on_buffer_mutated();
                }
            }
            ActiveBuffer::ReferencesBib => {
                if let Some(prev) = self.bib_undo_stack.pop() {
                    self.bib_redo_stack.push(self.bib_source.clone());
                    self.bib_source = prev;
                    self.on_buffer_mutated();
                }
            }
        }
    }

    pub fn redo(&mut self) {
        match self.active_buffer {
            ActiveBuffer::MainTex => {
                if let Some(next) = self.tex_redo_stack.pop() {
                    self.tex_undo_stack.push(self.tex_source.clone());
                    self.tex_source = next;
                    self.on_buffer_mutated();
                }
            }
            ActiveBuffer::ReferencesBib => {
                if let Some(next) = self.bib_redo_stack.pop() {
                    self.bib_undo_stack.push(self.bib_source.clone());
                    self.bib_source = next;
                    self.on_buffer_mutated();
                }
            }
        }
    }

    pub fn set_tex_with_undo(&mut self, new_tex: String) {
        if new_tex == self.tex_source {
            return;
        }
        if self.tex_undo_stack.last().map(String::as_str) != Some(&self.tex_source) {
            self.tex_undo_stack.push(self.tex_source.clone());
            self.tex_redo_stack.clear();
        }
        self.tex_source = new_tex;
        self.on_buffer_mutated();
    }

    pub fn set_bib_with_undo(&mut self, new_bib: String) {
        if new_bib == self.bib_source {
            return;
        }
        if self.bib_undo_stack.last().map(String::as_str) != Some(&self.bib_source) {
            self.bib_undo_stack.push(self.bib_source.clone());
            self.bib_redo_stack.clear();
        }
        self.bib_source = new_bib;
        self.on_buffer_mutated();
    }

    pub fn insert_at_cursor(&mut self, snippet: &str) {
        self.record_undo_snapshot();
        let buf = match self.active_buffer {
            ActiveBuffer::MainTex => &mut self.tex_source,
            ActiveBuffer::ReferencesBib => &mut self.bib_source,
        };
        let pos = self.cursor_byte.min(buf.len());
        let safe_pos = clamp_char_boundary(buf, pos);
        buf.insert_str(safe_pos, snippet);
        let new_byte = safe_pos + snippet.len();
        self.cursor_byte = new_byte;
        self.pending_cursor_char_index = Some(buf[..new_byte].chars().count());
        self.on_buffer_mutated();
    }

    pub fn on_buffer_mutated(&mut self) {
        self.is_dirty = self.tex_source != self.saved_tex_snapshot
            || self.bib_source != self.saved_bib_snapshot;
        self.last_edit_instant = Some(Instant::now());
        if self.settings.auto_compile {
            self.pending_auto_compile = true;
        }
        self.refresh_static_analysis(false);
        self.refresh_find_matches();
    }

    pub fn refresh_static_analysis(&mut self, force: bool) {
        let started = Instant::now();
        let tex_h = xxh3_64(self.tex_source.as_bytes());
        let bib_h = xxh3_64(self.bib_source.as_bytes());

        if !force && tex_h == self.analyzed_tex_hash && bib_h == self.analyzed_bib_hash {
            return;
        }

        if force || bib_h != self.analyzed_bib_hash {
            self.bib_entries = parse_bibtex(&self.bib_source);
            self.analyzed_bib_hash = bib_h;
        }

        self.outline_items = extract_outline(&self.tex_source);
        self.expl3_warnings = lint_expl3(&self.tex_source);
        self.context_suggestions = compute_context_suggestions(&self.tex_source, self.cursor_line);
        self.academic_stats =
            compute_academic_statistics(&self.tex_source, self.bib_entries.len());

        if self.settings.spellcheck_enabled {
            self.spell_checker.language = self.settings.spell_language;
            self.spell_issues = self.spell_checker.check_latex(&self.tex_source);
            if self.active_spell_idx >= self.spell_issues.len() {
                self.active_spell_idx = 0;
            }
        } else {
            self.spell_issues.clear();
        }

        self.rebuild_diagnostics_and_preflight();
        self.analyzed_tex_hash = tex_h;
        self.telemetry.last_analysis_micros = started.elapsed().as_micros() as u64;
    }

    pub fn rebuild_diagnostics_and_preflight(&mut self) {
        self.line_diagnostics.clear();
        self.demystified_cards.clear();

        let diags: &[LaTeXDiagnostic] = self
            .latest_compile
            .as_ref()
            .map(|c| c.diagnostics.as_slice())
            .unwrap_or(&[]);

        let mut err_count = 0usize;
        let mut overfull_lines = Vec::new();

        for d in diags {
            if d.severity == DiagnosticSeverity::Error {
                err_count += 1;
            }
            if d.message.contains("Overfull \\hbox") {
                if let Some(l) = d.line {
                    overfull_lines.push(l);
                }
            }
            if let Some(l) = d.line {
                self.line_diagnostics
                    .entry(l)
                    .and_modify(|existing| {
                        if d.severity == DiagnosticSeverity::Error {
                            *existing = (d.severity, d.message.clone());
                        }
                    })
                    .or_insert_with(|| (d.severity, d.message.clone()));
            }
            self.demystified_cards
                .push(demystify_diagnostic(d.line, &d.message, &self.tex_source));
        }

        for w in &self.expl3_warnings {
            self.line_diagnostics
                .entry(w.line)
                .or_insert_with(|| (DiagnosticSeverity::Warning, w.message.clone()));
        }

        let page_count = self.current_pdf.as_ref().map(|p| p.page_count()).unwrap_or(0);
        self.preflight_report = run_academic_preflight(
            &self.tex_source,
            &self.bib_entries,
            err_count,
            &overfull_lines,
            page_count,
            &self.academic_stats,
            &self.settings.rubric,
            self.document_dir.as_deref(),
        );
    }

    pub fn refresh_find_matches(&mut self) {
        if matches!(self.inline_bar, InlineBarMode::Find | InlineBarMode::FindReplace) {
            let text = self.active_buffer_text();
            self.find_matches =
                latexap_core::find_spell::find_all_matches(text, &self.find_query, self.find_opts)
                    .unwrap_or_default();
            if self.active_find_idx >= self.find_matches.len() {
                self.active_find_idx = 0;
            }
        } else {
            self.find_matches.clear();
        }
    }

    pub fn trigger_compile(&mut self, force_full: bool) {
        if self.git_sync_status.state == SyncStateKind::Conflict {
            self.show_toast("Paused compilation until GitHub merge conflict is resolved.");
            return;
        }
        self.pending_auto_compile = false;
        self.engine_worker.submit(CompileRequest {
            source: self.tex_source.clone(),
            bib_content: Some(self.bib_source.clone()),
            document_dir: self.document_dir.clone(),
            resource_dir: None,
            fonts_dir: self.fonts_dir.clone(),
            force_full,
            draft_mode: self.settings.draft_mode,
        });
    }

    pub fn trigger_forward_synctex(&mut self) {
        if self.active_buffer != ActiveBuffer::MainTex {
            return;
        }
        if let Some(target) = self.current_synctex.forward_lookup(self.cursor_line as u32) {
            self.sync_highlight = Some(ActiveSyncHighlight {
                target,
                triggered_at: Instant::now(),
                request_scroll: true,
            });
        }
    }

    pub fn jump_editor_to_line(&mut self, line_1_based: usize) {
        self.active_buffer = ActiveBuffer::MainTex;
        self.pending_editor_jump_line = Some(line_1_based.max(1));
        let mut byte_off = 0usize;
        for (idx, line) in self.tex_source.split('\n').enumerate() {
            if idx + 1 >= line_1_based {
                break;
            }
            byte_off += line.len() + 1;
        }
        let clamped = byte_off.min(self.tex_source.len());
        self.cursor_byte = clamped;
        self.cursor_line = line_1_based.max(1);
        self.pending_cursor_char_index = Some(self.tex_source[..clamped].chars().count());
    }

    pub fn show_toast(&mut self, msg: impl Into<String>) {
        self.status_toast = Some((msg.into(), Instant::now()));
    }

    // ========================================================================
    // File & GitHub Save / Open / Export Actions
    // ========================================================================

    pub fn action_new_blank(&mut self) {
        let tmpl = latexap_core::templates::blank_template();
        self.set_tex_with_undo(tmpl.source.to_string());
        self.current_file_path = None;
        self.active_project = None;
        self.trigger_compile(true);
    }

    pub fn action_load_template(&mut self, id: &str) {
        if let Some(tmpl) = latexap_core::templates::find_template(id) {
            self.set_tex_with_undo(tmpl.source.to_string());
            if self.bib_source.trim().is_empty() {
                self.bib_source = tmpl.default_bib.to_string();
            }
            self.active_buffer = ActiveBuffer::MainTex;
            self.refresh_static_analysis(true);
            self.trigger_compile(true);
            self.show_toast(format!("Loaded starter template: {}", tmpl.name));
        }
    }

    pub fn action_open_file(&mut self) {
        if let Some(path) = rfd::FileDialog::new()
            .add_filter("LaTeX Manuscript", &["tex", "ltx"])
            .pick_file()
        {
            if let Ok(content) = fs::read_to_string(&path) {
                self.tex_source = content.clone();
                self.saved_tex_snapshot = content;
                self.document_dir = path.parent().map(PathBuf::from);
                if let Some(ref dir) = self.document_dir {
                    let sib_bib = dir.join("references.bib");
                    if sib_bib.is_file() {
                        if let Ok(bib_str) = fs::read_to_string(&sib_bib) {
                            self.bib_source = bib_str.clone();
                            self.saved_bib_snapshot = bib_str;
                        }
                    }
                }
                self.current_file_path = Some(path.clone());
                self.active_project = None;
                self.is_dirty = false;
                self.tex_undo_stack.clear();
                self.tex_redo_stack.clear();
                self.refresh_static_analysis(true);
                self.trigger_compile(true);
                self.show_toast(format!("Opened {}", path.display()));
            }
        }
    }

    pub fn action_save(&mut self, force_commit_dialog: bool) {
        // Connected GitHub Multi-Project save path
        if let (Some(conn), Some(proj)) = (self.repo_connection.clone(), self.active_project.clone())
        {
            if force_commit_dialog || self.settings.suggest_commit_on_save {
                let summary = summarize_latex_changes(
                    &self.saved_tex_snapshot,
                    &self.tex_source,
                    &self.saved_bib_snapshot,
                    &self.bib_source,
                );
                self.commit_message_input = summary.heuristic_subject.clone();
                self.commit_ai_source_label = "LaTeX Diff Analyzer".to_string();
                let backend = self.settings.llm_backend;
                let preset = self.settings.llm_preset;
                if backend != LocalLlmBackend::HeuristicOnly {
                    let tx = self.async_tx.clone();
                    let sum_clone = summary.clone();
                    std::thread::spawn(move || {
                        let (message, backend_used) =
                            generate_commit_suggestion(&sum_clone, backend, preset);
                        let _ = tx.send(AsyncJobMessage::AiCommitGenerated {
                            message,
                            backend_used,
                        });
                    });
                }
                self.commit_diff_summary = Some(summary);
                self.show_commit_modal = true;
                return;
            } else {
                self.execute_git_commit_async(conn, proj, None);
                return;
            }
        }

        // Local filesystem save path
        let target_path = match self.current_file_path.clone() {
            Some(p) => Some(p),
            None => rfd::FileDialog::new()
                .set_file_name("main.tex")
                .add_filter("LaTeX Manuscript", &["tex"])
                .save_file(),
        };

        if let Some(path) = target_path {
            if let Err(e) = fs::write(&path, &self.tex_source) {
                self.show_toast(format!("Save failed: {e}"));
                return;
            }
            if let Some(dir) = path.parent() {
                self.document_dir = Some(dir.to_path_buf());
                if !self.bib_source.trim().is_empty() {
                    let _ = fs::write(dir.join("references.bib"), &self.bib_source);
                }
            }
            self.saved_tex_snapshot = self.tex_source.clone();
            self.saved_bib_snapshot = self.bib_source.clone();
            self.current_file_path = Some(path.clone());
            self.is_dirty = false;
            self.show_toast(format!("Saved {}", path.display()));
        }
    }

    pub fn action_save_as(&mut self) {
        let default_name = self
            .current_file_path
            .as_ref()
            .and_then(|p| p.file_name())
            .and_then(|s| s.to_str())
            .unwrap_or("main.tex");
        let Some(path) = rfd::FileDialog::new()
            .set_file_name(default_name)
            .add_filter("LaTeX Manuscript", &["tex"])
            .save_file()
        else {
            return;
        };
        if let Err(e) = fs::write(&path, &self.tex_source) {
            self.show_toast(format!("Save As failed: {e}"));
            return;
        }
        if let Some(dir) = path.parent() {
            self.document_dir = Some(dir.to_path_buf());
            if !self.bib_source.trim().is_empty() {
                let _ = fs::write(dir.join("references.bib"), &self.bib_source);
            }
        }
        self.saved_tex_snapshot = self.tex_source.clone();
        self.saved_bib_snapshot = self.bib_source.clone();
        self.current_file_path = Some(path.clone());
        self.is_dirty = false;
        self.show_toast(format!("Saved As {}", path.display()));
    }

    pub fn wrap_selection_or_insert(&mut self, prefix: &str, suffix: &str) {
        if let Some((s_raw, e_raw)) = self.selection_byte_range {
            let (s, e) = {
                let txt = self.active_buffer_text();
                let s = clamp_char_boundary(txt, s_raw);
                let e = clamp_char_boundary(txt, e_raw).max(s);
                (s, e)
            };
            if e > s {
                self.record_undo_snapshot();
                let buf = match self.active_buffer {
                    ActiveBuffer::MainTex => &mut self.tex_source,
                    ActiveBuffer::ReferencesBib => &mut self.bib_source,
                };
                let inner = buf[s..e].to_string();
                let wrapped = format!("{prefix}{inner}{suffix}");
                buf.replace_range(s..e, &wrapped);
                let nb = s + wrapped.len();
                self.cursor_byte = nb;
                self.pending_cursor_char_index = Some(buf[..nb].chars().count());
                self.selection_byte_range = None;
                self.on_buffer_mutated();
                return;
            }
        }

        // No selection: insert `prefix + suffix` and place cursor right between them
        self.record_undo_snapshot();
        let buf = match self.active_buffer {
            ActiveBuffer::MainTex => &mut self.tex_source,
            ActiveBuffer::ReferencesBib => &mut self.bib_source,
        };
        let pos = clamp_char_boundary(buf, self.cursor_byte);
        let combined = format!("{prefix}{suffix}");
        buf.insert_str(pos, &combined);
        let mid = pos + prefix.len();
        self.cursor_byte = mid;
        self.pending_cursor_char_index = Some(buf[..mid].chars().count());
        self.on_buffer_mutated();
    }

    pub fn action_import_custom_font(&mut self) {
        let Some(path) = rfd::FileDialog::new()
            .add_filter("Font Files (.ttf, .otf, .ttc)", &["ttf", "otf", "ttc"])
            .pick_file()
        else {
            return;
        };
        match latexap_workspace::fonts::import_font_file(&path) {
            Ok(rec) => {
                self.managed_fonts = load_managed_fonts().unwrap_or_default();
                self.font_mgr_selection = Some(FontCatalogSelection::Custom(rec.id));
                self.show_toast(format!("Imported font '{}'", rec.display_name));
            }
            Err(e) => self.show_toast(e),
        }
    }

    pub fn process_pending_menu_commands(&mut self, ctx: &egui::Context) {
        use crate::menu_commands::MenuCommand;
        let cmds: Vec<MenuCommand> = self.pending_menu_commands.drain(..).collect();
        for cmd in cmds {
            match cmd {
                MenuCommand::CheckForUpdates => {
                    let tx = self.async_tx.clone();
                    self.show_toast("Checking GitHub releases for updates...");
                    std::thread::spawn(move || {
                        let res = latexap_workspace::updater::check_github_release_blocking(
                            env!("CARGO_PKG_VERSION"),
                        );
                        let _ = tx.send(AsyncJobMessage::UpdateCheckFinished(res));
                    });
                }
                MenuCommand::OpenRepositoryWebsite => {
                    let _ = open::that("https://github.com/jameslloyd/LaTeXaP");
                }
                MenuCommand::OpenPerformanceHud => {
                    self.show_console = true;
                    self.console_tab = ConsoleTab::Performance;
                }
                MenuCommand::NewBlank => self.action_new_blank(),
                MenuCommand::NewPaperWizard => self.show_paper_wizard = true,
                MenuCommand::LoadTemplate(id) => self.action_load_template(id),
                MenuCommand::OpenFile => self.action_open_file(),
                MenuCommand::Save => self.action_save(false),
                MenuCommand::SaveWithCommitMessage => self.action_save(true),
                MenuCommand::SaveAs => self.action_save_as(),
                MenuCommand::ExportPdf => self.action_export_pdf(),
                MenuCommand::ExportSubmissionZip => self.show_export_zip_modal = true,

                MenuCommand::Undo => self.undo(),
                MenuCommand::Redo => self.redo(),
                MenuCommand::Cut
                | MenuCommand::Copy
                | MenuCommand::Paste
                | MenuCommand::SelectAll => {}
                MenuCommand::Find => {
                    self.inline_bar = InlineBarMode::Find;
                    self.focus_find_input = true;
                    self.refresh_find_matches();
                }
                MenuCommand::FindReplace => {
                    self.inline_bar = InlineBarMode::FindReplace;
                    self.focus_find_input = true;
                    self.refresh_find_matches();
                }
                MenuCommand::FindNext => {
                    if self.inline_bar == InlineBarMode::Hidden {
                        self.inline_bar = InlineBarMode::Find;
                        self.refresh_find_matches();
                    }
                    if !self.find_matches.is_empty() {
                        self.active_find_idx = (self.active_find_idx + 1) % self.find_matches.len();
                        self.jump_to_active_find_match();
                    }
                }
                MenuCommand::FindPrevious => {
                    if self.inline_bar == InlineBarMode::Hidden {
                        self.inline_bar = InlineBarMode::Find;
                        self.refresh_find_matches();
                    }
                    if !self.find_matches.is_empty() {
                        self.active_find_idx = if self.active_find_idx == 0 {
                            self.find_matches.len() - 1
                        } else {
                            self.active_find_idx - 1
                        };
                        self.jump_to_active_find_match();
                    }
                }
                MenuCommand::ToggleComment => self.toggle_line_comment(),
                MenuCommand::ToggleWordWrap => {
                    self.settings.word_wrap = !self.settings.word_wrap;
                }
                MenuCommand::WrapBold => self.wrap_selection_or_insert("\\textbf{", "}"),
                MenuCommand::WrapItalic => self.wrap_selection_or_insert("\\emph{", "}"),
                MenuCommand::WrapMono => self.wrap_selection_or_insert("\\texttt{", "}"),
                MenuCommand::WrapInlineMath => self.wrap_selection_or_insert("$", "$"),
                MenuCommand::InsertDisplayEquation => {
                    self.wrap_selection_or_insert("\\[\n  ", "\n\\]")
                }
                MenuCommand::OpenSpellBar => {
                    self.settings.spellcheck_enabled = true;
                    self.refresh_static_analysis(true);
                    self.inline_bar = InlineBarMode::SpellCheck;
                }

                MenuCommand::CompileNow => self.trigger_compile(true),
                MenuCommand::ToggleAutoCompile => {
                    self.settings.auto_compile = !self.settings.auto_compile;
                    if self.settings.auto_compile {
                        self.trigger_compile(false);
                    }
                }
                MenuCommand::CitationPicker => self.show_citation_modal = true,
                MenuCommand::VisualToolsStudio => self.show_visual_tools_modal = true,
                MenuCommand::InsertFigureModal => self.show_figure_modal = true,
                MenuCommand::ForwardSyncTeX => self.trigger_forward_synctex(),
                MenuCommand::ToggleFollowCursor => {
                    self.settings.follow_cursor = !self.settings.follow_cursor;
                    if self.settings.follow_cursor {
                        self.trigger_forward_synctex();
                    }
                }
                MenuCommand::ToggleConsole => self.show_console = !self.show_console,
                MenuCommand::InsertSnippet(idx) => {
                    if let Some(snip) = latexap_core::templates::CODE_SNIPPETS.get(idx) {
                        self.active_buffer = ActiveBuffer::MainTex;
                        self.insert_at_cursor(snip.code);
                    }
                }

                MenuCommand::ToggleSidebar => self.show_sidebar = !self.show_sidebar,
                MenuCommand::TogglePdfPreview => self.show_pdf_preview = !self.show_pdf_preview,
                MenuCommand::ToggleRibbon => self.ribbon_expanded = !self.ribbon_expanded,
                MenuCommand::SetTheme(t) => {
                    self.settings.theme = t;
                    self.apply_theme_visuals(ctx);
                }
                MenuCommand::ToggleSpellcheck => {
                    self.settings.spellcheck_enabled = !self.settings.spellcheck_enabled;
                    self.hovered_spell_popup = None;
                    self.refresh_static_analysis(true);
                }
                MenuCommand::SetSpellLanguage(lang) => {
                    self.settings.spell_language = lang;
                    self.spell_checker.language = lang;
                    self.hovered_spell_popup = None;
                    self.refresh_static_analysis(true);
                }
                MenuCommand::OpenRubricModal => self.show_rubric_modal = true,
                MenuCommand::ManageFonts => self.show_font_manager_modal = true,
                MenuCommand::ImportCustomFont => self.action_import_custom_font(),
                MenuCommand::IncreaseFontSize => {
                    self.settings.editor_font_size =
                        (self.settings.editor_font_size + 1.0).min(24.0);
                }
                MenuCommand::DecreaseFontSize => {
                    self.settings.editor_font_size =
                        (self.settings.editor_font_size - 1.0).max(10.0);
                }
                MenuCommand::ZoomInPdf => {
                    self.pdf_fit_to_width = false;
                    self.pdf_zoom = (self.pdf_zoom + 0.15).min(4.0);
                }
                MenuCommand::ZoomOutPdf => {
                    self.pdf_fit_to_width = false;
                    self.pdf_zoom = (self.pdf_zoom - 0.15).max(0.25);
                }
                MenuCommand::ZoomFitPdf => {
                    self.pdf_fit_to_width = true;
                }

                MenuCommand::ConnectGitHub => self.show_github_modal = true,
                MenuCommand::SyncGitHub => self.trigger_manual_git_sync(),
                MenuCommand::CommitHistory => self.open_history_modal(),
            }
        }
    }

    pub fn execute_git_commit_async(
        &mut self,
        conn: GitRepoConnection,
        proj: AcademicProjectDescriptor,
        custom_msg: Option<String>,
    ) {
        let tex = self.tex_source.clone();
        let bib = self.bib_source.clone();
        let pdf_bytes = self.current_pdf.as_ref().map(|p| (**p.raw_bytes()).clone());
        let push_now = conn.auto_push_on_save;
        let tx = self.async_tx.clone();
        self.busy_banner = Some("Committing & syncing with GitHub...".to_string());
        self.saved_tex_snapshot = self.tex_source.clone();
        self.saved_bib_snapshot = self.bib_source.clone();
        self.is_dirty = false;

        std::thread::spawn(move || {
            let res = latexap_workspace::git_repo::save_and_commit_project(
                &conn,
                &proj,
                &tex,
                &bib,
                pdf_bytes.as_deref(),
                custom_msg.as_deref(),
                push_now,
            );
            let _ = tx.send(AsyncJobMessage::GitCommitResult(res));
        });
    }

    pub fn action_export_pdf(&mut self) {
        let Some(ref pdf) = self.current_pdf else {
            self.show_toast("Compile the document first before exporting PDF.");
            return;
        };
        if let Some(dest) = rfd::FileDialog::new()
            .set_file_name("manuscript.pdf")
            .add_filter("PDF Document", &["pdf"])
            .save_file()
        {
            match fs::write(&dest, pdf.raw_bytes().as_slice()) {
                Ok(()) => self.show_toast(format!("Exported PDF to {}", dest.display())),
                Err(e) => self.show_toast(format!("PDF export failed: {e}")),
            }
        }
    }

    pub fn update_bib_entries_into_buffer(&mut self, entries: Vec<BibEntry>) {
        let formatted = format_bib_entries(&entries);
        self.set_bib_with_undo(formatted);
        self.refresh_static_analysis(true);
    }

    pub fn start_gguf_download(&mut self) {
        if self.commit_downloading_gguf {
            return;
        }
        self.commit_downloading_gguf = true;
        let preset = self.settings.llm_preset;
        let tx = self.async_tx.clone();
        self.show_toast(format!("Downloading {}...", preset.display_name()));
        std::thread::spawn(move || {
            let res = download_gguf_preset_blocking(preset);
            let _ = tx.send(AsyncJobMessage::GgufDownloadFinished(res));
        });
    }

    pub fn poll_async_messages(&mut self, ctx: &egui::Context) {
        // 1. Poll background Tectonic compiler
        if let Some(completed) = self.engine_worker.poll_latest() {
            self.telemetry.last_compile_ms = completed.result.duration_ms;
            self.telemetry.last_fast_pass = completed.result.fast_pass;
            self.telemetry.last_in_process = completed.result.used_in_process;
            self.telemetry.last_synctex_micros = completed.synctex.parse_micros;

            if completed.result.success {
                if let Some(pdf) = completed.pdf {
                    self.current_pdf = Some(pdf);
                }
                self.current_synctex = completed.synctex;
            }
            self.latest_compile = Some(completed.result);
            self.rebuild_diagnostics_and_preflight();
        }

        // 2. Debounced live auto-compile (420ms idle after last keystroke)
        if self.pending_auto_compile {
            if let Some(last_edit) = self.last_edit_instant {
                if last_edit.elapsed().as_millis() >= 420 {
                    self.trigger_compile(false);
                } else {
                    ctx.request_repaint_after(std::time::Duration::from_millis(80));
                }
            }
        }

        // 3. Background 90-second GitHub remote fetch
        if self.last_background_fetch.elapsed().as_secs() >= 90 {
            self.last_background_fetch = Instant::now();
            if let Some(conn) = self.repo_connection.clone() {
                let allow_ff = !self.is_dirty;
                let tx = self.async_tx.clone();
                std::thread::spawn(move || {
                    let res =
                        latexap_workspace::git_repo::fetch_remote_status(&conn, allow_ff);
                    let _ = tx.send(AsyncJobMessage::GitBackgroundFetchResult(res));
                });
            }
        }

        // 4. Poll async network / Git / LLM messages
        while let Ok(msg) = self.async_rx.try_recv() {
            match msg {
                AsyncJobMessage::CitationLookupResult(res) => {
                    self.citation_lookup_loading = false;
                    match res {
                        Ok(items) => {
                            if items.is_empty() {
                                self.show_toast("No matching papers found.");
                            }
                            self.citation_lookup_results = items;
                        }
                        Err(e) => self.show_toast(e),
                    }
                }
                AsyncJobMessage::GitCreateRepoResult(res) => {
                    self.busy_banner = None;
                    match res {
                        Ok(url) => {
                            self.gh_url_input = url;
                            self.show_toast("Created GitHub repository — connecting...");
                        }
                        Err(e) => self.show_toast(e),
                    }
                }
                AsyncJobMessage::GitConnectResult(res) => {
                    self.busy_banner = None;
                    match res {
                        Ok((conn, manifest, status)) => {
                            self.settings.saved_repo_connection = Some(conn.clone());
                            if let Some(first_proj) = manifest.projects.first().cloned() {
                                if let Ok(files) =
                                    latexap_workspace::git_repo::open_project_files(&conn, &first_proj)
                                {
                                    self.tex_source = files.main_tex.clone();
                                    self.bib_source = files.bib_content.clone();
                                    self.saved_tex_snapshot = files.main_tex;
                                    self.saved_bib_snapshot = files.bib_content;
                                    self.document_dir = Some(files.project_dir);
                                    self.current_file_path = Some(files.main_tex_path);
                                    self.active_project = Some(first_proj);
                                    self.is_dirty = false;
                                    self.refresh_static_analysis(true);
                                    self.trigger_compile(true);
                                }
                            }
                            self.repo_connection = Some(conn);
                            self.repo_manifest = Some(manifest);
                            self.git_sync_status = status;
                            self.show_github_modal = false;
                            self.sidebar_tab = SidebarTab::Projects;
                            self.show_toast("Connected GitHub multi-project workspace.");
                        }
                        Err(e) => self.show_toast(e),
                    }
                }
                AsyncJobMessage::GitCommitResult(res) => {
                    self.busy_banner = None;
                    match res {
                        Ok(resp) => {
                            self.git_sync_status = resp.sync_status;
                            self.repo_manifest = Some(resp.manifest);
                            if let Some(reloaded_tex) = resp.reloaded_main_tex {
                                self.tex_source = reloaded_tex.clone();
                                self.saved_tex_snapshot = reloaded_tex;
                            }
                            if let Some(reloaded_bib) = resp.reloaded_bib_content {
                                self.bib_source = reloaded_bib.clone();
                                self.saved_bib_snapshot = reloaded_bib;
                            }
                            if resp.rebased_remote_updates {
                                self.refresh_static_analysis(true);
                                self.trigger_compile(true);
                            }
                            if let Some(m) = self.git_sync_status.message.clone() {
                                self.show_toast(m);
                            }
                        }
                        Err(e) => self.show_toast(e),
                    }
                }
                AsyncJobMessage::GitSyncResult(res) => {
                    self.busy_banner = None;
                    match res {
                        Ok((status, manifest, files_opt)) => {
                            self.git_sync_status = status;
                            self.repo_manifest = Some(manifest);
                            if let Some(files) = files_opt {
                                self.tex_source = files.main_tex.clone();
                                self.bib_source = files.bib_content.clone();
                                self.saved_tex_snapshot = files.main_tex;
                                self.saved_bib_snapshot = files.bib_content;
                                self.is_dirty = false;
                                self.refresh_static_analysis(true);
                                self.trigger_compile(true);
                            }
                            if let Some(m) = self.git_sync_status.message.clone() {
                                self.show_toast(m);
                            }
                        }
                        Err(e) => self.show_toast(e),
                    }
                }
                AsyncJobMessage::GitBackgroundFetchResult(Ok((status, fast_forwarded))) => {
                    self.git_sync_status = status;
                    if fast_forwarded {
                        if let (Some(ref conn), Some(ref proj)) =
                            (&self.repo_connection, &self.active_project)
                        {
                            if let Ok(files) =
                                latexap_workspace::git_repo::open_project_files(conn, proj)
                            {
                                self.tex_source = files.main_tex.clone();
                                self.bib_source = files.bib_content.clone();
                                self.saved_tex_snapshot = files.main_tex;
                                self.saved_bib_snapshot = files.bib_content;
                                self.refresh_static_analysis(true);
                                self.trigger_compile(false);
                            }
                        }
                    }
                }
                AsyncJobMessage::GitBackgroundFetchResult(Err(_)) => {}
                AsyncJobMessage::GitHistoryLoaded(res) => match res {
                    Ok(list) => self.history_records = list,
                    Err(e) => self.show_toast(e),
                },
                AsyncJobMessage::GitSnapshotLoaded(res) => match res {
                    Ok(snap) => self.selected_commit_preview = Some(snap),
                    Err(e) => self.show_toast(e),
                },
                AsyncJobMessage::AiCommitGenerated {
                    message,
                    backend_used,
                } => {
                    if self.show_commit_modal {
                        self.commit_message_input = message;
                        self.commit_ai_source_label = backend_used.to_string();
                    }
                }
                AsyncJobMessage::GgufDownloadFinished(res) => {
                    self.commit_downloading_gguf = false;
                    match res {
                        Ok(p) => self.show_toast(format!("Installed Metal GGUF model: {}", p.display())),
                        Err(e) => self.show_toast(e),
                    }
                }
                AsyncJobMessage::UpdateCheckFinished(res) => match res {
                    Ok(info) => {
                        self.latest_update_info = Some(info);
                        self.show_update_modal = true;
                    }
                    Err(e) => self.show_toast(e),
                },
            }
        }
    }
}

pub fn clamp_char_boundary(s: &str, mut byte_idx: usize) -> usize {
    byte_idx = byte_idx.min(s.len());
    while byte_idx > 0 && !s.is_char_boundary(byte_idx) {
        byte_idx -= 1;
    }
    byte_idx
}
