> **LaTeXaP Documentation**  
> [🏠 Main README](../README.md) · [📚 Docs Home](README.md) · [⚡ Quick Start](quick-start-guide.md) · [📖 How to Use](how-to-use.md) · [**🧩 Functions Reference**](features-and-functions-reference.md) · [⌨️ Shortcuts & LaTeX Guide](keyboard-shortcuts-and-latex-guide.md) · [📝 Changelog](../CHANGELOG.md)  
> **Specs:** [Academic Arch](academic-suite-architecture.md) · [Academic UX](academic-suite-ux.md) · [Fonts Arch](custom-fonts-architecture.md) · [Fonts UX](custom-fonts-ux.md) · [GitHub Arch](github-repo-storage-architecture.md) · [GitHub UX](github-repo-storage-ux.md)

---

# LaTeXaP Functions, Ribbon Controls & Services Reference

This reference documents **every function in LaTeXaP** in two parts:
1. **Part I — Workspace UI & Ribbon Controls Reference**: Every Ribbon tab, group, button, sidebar tab, popover, modal sheet, and status-bar control.
2. **Part II — Codebase Services & ViewModel API Reference**: Every core module and public function across `Sources/LaTeXaP/` (Swift 6 macOS app) and `desktop/` (Tauri v2 Rust + TypeScript app).

---

## Part I — Workspace UI & Ribbon Controls Reference

### 1.1 Microsoft Office–Style Ribbon Bar (`RibbonToolbarView.swift` / `App.tsx`)

#### Tab 1: `Home`
| Group | Control | Shortcut | Underlying Function & Behavior |
| :--- | :--- | :--- | :--- |
| **File** | **New** *(split button)* | `⌘N` / `⇧⌘N` | Primary click calls `createNewBlankDocument()`. Dropdown opens **Academic Paper Setup Wizard** (`showPaperWizardSheet`) or loads any template from `LaTeXCatalog.templates` via `loadTemplate(_:)`. |
| **File** | **Open** | `⌘O` | Calls `openTexFile()` via `NSOpenPanel`, loading the `.tex` source and sibling `references.bib` if present. |
| **File** | **Save / Save & Sync** | `⌘S` | Calls `saveDocument()`. Saves locally when standalone, or runs `saveAndCommitCurrentProject()` to stage, commit, and optionally push the active GitHub project. Shows an orange dot when `hasUnsavedBufferEdits` is true. |
| **File** | **Export** *(split button)* | `⇧⌘E` / `⌥⇧⌘E` | Primary click calls `exportPDF()`. Dropdown also triggers `exportSubmissionBundle(...)` for clean `.zip` archival. |
| **Typeset** | **Compile** | `⌘B` | Calls `compileNow(forceFull: true)` to run a full multi-pass Tectonic (`XeTeX` + `bibtex` + `SyncTeX`) build immediately. |
| **Typeset** | **Auto: ON / OFF** | — | Toggles `autoCompileEnabled` (persisted in `UserDefaults`), enabling or pausing 550 ms debounced live compilation on edits. |
| **Typeset** | **Fast Draft** | — | Toggles `fastDraftModeEnabled`, injecting `[draft]` into `\documentclass` on the same line so figures render as fast placeholder boxes during rapid typing. |
| **Typeset** | **Sync PDF** | `⇧⌘J` | Calls `triggerForwardSync()`, resolving the active `cursorLine` via `SyncTeXParser` and scrolling/highlighting the matching box in `PDFPreviewContainer`. |
| **Typeset** | **Follow Cursor** | `⌥⌘J` | Toggles `autoSyncPDFToCursorEnabled` (persisted in `UserDefaults`; also toggleable from the PDF header pill), automatically jumping and highlighting the rendered PDF preview at your editor cursor point as you move across `.tex` lines. |
| **Quick Insert** | **Cite** | `⇧⌘K` | Opens `CitationPickerPopoverView` for CrossRef/DOI/arXiv/ISBN lookup and `.bib` citation insertion. |
| **Quick Insert** | **Figure** | — | Opens `FigureAssistantSheetView` to copy an image into `figures/` and insert single or `subcaption` LaTeX markup. |
| **Quick Insert** | **Math & Tables** | — | Opens `VisualToolsSheetView` (Math Palette, Matrix Builder, Table Grid, and `pgfplots` Chart Builder). |
| **Editing** | **Find** | `⌘F` | Opens the docked `EditorFindSpellBarView` in `.find` mode (`Match Case`, LaTeX-aware `Whole Word`, and `Regular Expression` with live buffer highlights). |
| **Editing** | **Replace** | `⌥⌘F` | Opens `EditorFindSpellBarView` in `.findAndReplace` mode for single-step undoable **Replace** and **Replace All** across `.tex` or `.bib`. |
| **Editing** | **Spelling (UK)** | `⇧⌘;` | Opens `EditorFindSpellBarView` in `.spellCheck` mode for interactive **English (UK)** (`en_GB`) issue stepping, US→UK suggestion chips, and custom dictionary management. |

#### Tab 2: `Insert`
| Group | Control | Shortcut | Underlying Function & Behavior |
| :--- | :--- | :--- | :--- |
| **Mathematics & Data** | **Math Palette** | — | Sets `visualToolTab = 0` and opens `VisualToolsSheetView` (Greek letters, operators, arrows, fractions, integrals, `cases`, `siunitx`). |
| **Mathematics & Data** | **Matrix** | — | Sets `visualToolTab = 1` and opens the interactive `1×1`–`6×6` Matrix Builder (`pmatrix`, `bmatrix`, `Bmatrix`, `vmatrix`, `Vmatrix`). |
| **Mathematics & Data** | **Table Grid** | — | Sets `visualToolTab = 2` and opens the 2D Spreadsheet & CSV `booktabs` Table Editor (`AcademicToolsGenerator.generateBooktabsTable`). |
| **Mathematics & Data** | **Chart** | — | Sets `visualToolTab = 3` and opens the `pgfplots` Line / Bar / Scatter Chart Builder (`AcademicToolsGenerator.generatePGFPlotsChart`). |
| **Media & Citations** | **Figure** | — | Opens `FigureAssistantSheetView` (`insertFigureWithConfig(...)`). |
| **Media & Citations** | **Citation** | `⇧⌘K` | Opens `CitationPickerPopoverView` (`insertFormattedCitation(...)`). |
| **Media & Citations** | **New .bib** | — | Calls `openNewBibEntrySheet()` to create a structured BibTeX entry in `BibEntryEditorSheetView`. |
| **Media & Citations** | **Import .bib** | — | Calls `importBibFileViaPanel()` to merge an external `.bib` library into `references.bib` without duplicate keys. |
| **Structure & LaTeX3** | **Paper Wizard** | `⇧⌘N` | Opens `PaperWizardSheetView` (`applyPaperSetupWizard(_:)`). |
| **Structure & LaTeX3** | **Blocks ▾** | — | Quick-inserts `\section`, `\subsection`, `\begin{equation}`, multi-line `\begin{align}`, or `\ExplSyntaxOn ... \ExplSyntaxOff` at the caret via `insertTextAtCaret(_:backtrackOffset:)`. |
| **Structure & LaTeX3** | **Packages** | — | Focuses the left sidebar on `SidebarTab.packages` (`LaTeXCatalog.commonPackages`). |
| **Structure & LaTeX3** | **Snippets** | — | Focuses the left sidebar on `SidebarTab.snippets` (`LaTeXCatalog.snippets`). |

#### Tab 3: `Design`
| Group | Control | Shortcut | Underlying Function & Behavior |
| :--- | :--- | :--- | :--- |
| **Document Typography** | **Font Manager** | `⇧⌘F` | Opens `FontManagerView` to preview, rename, delete, or apply custom and macOS system fonts via XeTeX `fontspec`. |
| **Document Typography** | **Import Font** | — | Calls `openImportFontPanel()` to validate and copy `.ttf`, `.otf`, or `.ttc` files into `~/Library/Application Support/LaTeXaP/Fonts/`. |
| **Document Typography** | **CTAN Fonts ▾** | — | Calls `applyCTANFontPreset(_:)` for `libertinus`, `ebgaramond`, `fira`, `plex`, `lmodern`, or `tgpagella`. |
| **Document Typography** | **Bib Style ▾** | — | Calls `applyBibliographyStyle(_:)` to switch between `APA`, `IEEE`, `ACM`, `MLA`, `Chicago`, and `Nature`. |
| **Document Typography** | **`\emph→\textit`** | — | Calls `toggleEmphToTextitAlias(_:)` to insert or remove `\let\emph\textit` in the preamble. |
| **Editor Appearance** | **Font Popover** | — | Opens `EditorFontPopoverView` to pick the code editor font family, size (`10–24 pt`), and visual theme preview. |
| **Editor Appearance** | **Theme ▾** | — | Updates `editorTheme` (`Studio Light`, `Solarized Light`, `Sepia Paper`, `Studio Dark`, `Dracula`, `Monokai Pro`, `Nord`, `Solarized Dark`). |
| **Editor Appearance** | **Size − / Size +** | `⌘-` / `⌘+` | Decrements or increments `editorFontSize` (`10–24 pt`, persisted in `UserDefaults`). |

#### Tab 4: `Review & GitHub`
| Group | Control | Shortcut | Underlying Function & Behavior |
| :--- | :--- | :--- | :--- |
| **Proofing & Quality** | **Spellcheck (UK)** | `⌥⌘;` | Toggles `proseSpellCheckEnabled` (enabled by default in **English (UK)** `en_GB`), running `LaTeXSpellCheckService.scan` on LaTeX-masked prose and displaying an issue count badge. |
| **Proofing & Quality** | **Spelling Bar** | `⇧⌘;` | Opens the interactive **English (UK)** Spell Checker bar in the editor pane (`applySpellingSuggestion`, `replaceAllSpellingOccurrences`, `ignoreSpellingWord`, `learnSpellingWord`). |
| **Proofing & Quality** | **Pre-Flight** | — | Opens the **Pre-Flight Checklist** tab (`selectedDiagnosticTab = 1`) in `DiagnosticsDrawerView` (`AcademicPreflightService.analyze`). |
| **Proofing & Quality** | **Diagnostics** | `⇧⌘L` | Toggles `showConsoleDrawer` and badges total errors/warnings. |
| **Proofing & Quality** | **Word Budget** | — | Opens `RubricTargetsPopoverView` (`updateRubricTargets(_:)`) for prose word, abstract word, and page limit tracking. |
| **Proofing & Quality** | **Student Mode** | — | Toggles `rubricTargets.studentModeHideExpl3`, hiding `• LaTeX3` and `expl3` symbol counters for standard coursework. |
| **GitHub Version Control** | **Connect Repo / Repo Settings** | `⇧⌘G` | Opens `GitHubWorkspaceSetupSheetView` (`connectGitHubRepository`, `createAndConnectGitHubRepository`, `disconnectRepo`). |
| **GitHub Version Control** | **Commit...** | `⌥⌘S` | Calls `presentCommitSuggestionDialog()` and opens the **On-Device AI Commit Suggestion Dialog** (`CommitSavePopoverView`) with semantic LaTeX diff chips, an editable LLM-suggested commit message (`Regenerate`), and optional push toggle. |
| **GitHub Version Control** | **Sync GitHub** | — | Calls `syncActiveRepository()` (`git fetch`, `--autostash` rebase pull, and push). |
| **GitHub Version Control** | **History** | `⌥⌘H` | Opens `ProjectHistorySheetView` to inspect commits, diffs, `.tex`/`.bib` snapshots, rendered `main.pdf` snapshots, and `restoreProjectToCommit(_:)`. |
| **GitHub Version Control** | **New Project** | — | Opens `NewRepoProjectSheetView` (`createProjectInActiveRepo(...)`). |
| **GitHub Version Control** | **Commit PDF** | — | Calls `updateActiveRepoSettings(...)` to toggle `includePDFsInCommits` (updating `.gitignore` and staging `projects/<slug>/main.pdf`). |

#### Tab 5: `View`
| Group | Control | Shortcut | Underlying Function & Behavior |
| :--- | :--- | :--- | :--- |
| **Workspace Panels** | **Sidebar** | — | Toggles `showSidebar` (`NavigationSplitView` visibility). |
| **Workspace Panels** | **PDF Preview** | `⇧⌘P` | Toggles `showPDFPreview`, collapsing or restoring the right-hand Live PDF Preview pane while expanding the editor to full width. |
| **Workspace Panels** | **Console** | `⇧⌘L` | Toggles `showConsoleDrawer`. |
| **Workspace Panels** | **Files / Outline / BibTeX / Templates** | — | Opens the sidebar directly to `Files`, `Outline`, `BibTeX`, or `Templates`. |
| **Editor Buffer** | **Main .tex / Bib .bib** | — | Switches `activeEditorTarget` between `.tex` (`sourceText`) and `.bib` (`managedBibContent`). |
| **PDF Preview Zoom** | **Zoom Out / Fit / Zoom In** | `⌥⌘-` / `⌥⌘0` / `⌥⌘+` | Calls `zoomOutPDF()`, `resetPDFZoomToFit()`, and `zoomInPDF()` (`25%`–`400%`). |

---

### 1.2 Left Sidebar Tabs (`MainWorkspaceView.swift`)

1. **Project Switcher Strip (Top)**: Displays connected `owner/repo`, branch badge, sync status icon, and a project dropdown (`repoProjects`) to switch projects, create a new project, view commit history, or delete a project.
2. **Outline (`OutlineParser`)**: Hierarchical tree of `\part`, `\chapter`, `\section`, `\subsection`, `\subsubsection`, and `xparse` / `expl3` macro definitions (`\NewDocumentCommand`, `\cs_new:Npn`). Clicking an item jumps the editor to that line and triggers Forward SyncTeX.
3. **Packages (`LaTeXCatalog.commonPackages`)**: Searchable catalog of CTAN packages across *Mathematics*, *Tables & Figures*, *Bibliography*, *Code & Python*, *Chemistry & STEM*, and *LaTeX3*; clicking **Insert** adds `\usepackage{...}` cleanly into the preamble without duplicates.
4. **Fonts**: Quick drag-and-drop font import target, custom font list, one-click CTAN font presets, and launcher for `FontManagerView`.
5. **BibTeX**: Unified CrossRef / DOI / arXiv / ISBN lookup bar, `.bib` file dropzone, bibliography style picker, filterable reference cards, **New / Edit / Duplicate / Delete** entry actions, and 1-click `\cite` / `\parencite` / `\textcite` insertion.
6. **LaTeX3**: Curated library of `expl3`, `xparse`, `l3keys`, TikZ, Python listing, and academic math/table snippets (`LaTeXCatalog.snippets`).
7. **Templates**: One-click starter templates (`LaTeXCatalog.templates`) + launcher for `PaperWizardSheetView`.

---

## Part II — Codebase Services & ViewModel API Reference

### 2.1 `DocumentViewModel` ([DocumentViewModel.swift](../Sources/LaTeXaP/ViewModels/DocumentViewModel.swift))
The `@MainActor` central coordinator binding editor text, live compilation, diagnostics, fonts, citations, and GitHub storage:
- **Compilation & SyncTeX**:
  - `scheduleDebouncedCompilation()`: Cancels any pending timer and schedules `compileNow(forceFull: false)` after 550 ms.
  - `compileNow(forceFull:ignoreDraftMode:)`: Snapshots `.tex` and `.bib` buffers, stages custom fonts and figure search paths, invokes `TectonicService.compile(...)`, loads `PDFDocument` from pre-read `Data`, updates `diagnostics` and `preflightReport`, and syncs `main.pdf` when needed.
  - `triggerForwardSync()` / `handleBackwardSync(page:xPt:yTopPt:)`: Lazily decompresses `SyncTeXParser` data on demand and converts between 1-based `.tex` lines and PDF page point coordinates.
  - `zoomInPDF()`, `zoomOutPDF()`, `resetPDFZoomToFit()`: Manages `pdfZoomScale` (`0.25`–`4.0`) and `pdfAutoScales` in two-way sync with `PDFPreviewContainer`.
- **Document, Template & Insertion Actions**:
  - `createNewBlankDocument()`, `loadTemplate(_:)`, `applyPaperSetupWizard(_:)`: Initializes clean or parameterized manuscripts.
  - `openTexFile()`, `saveDocument()`, `saveTexFile(saveAs:)`, `exportPDF()`, `exportSubmissionBundle(stripComments:anonymize:)`: Handles local file I/O, sibling `.bib` persistence, PDF export, and `.zip` submission packaging.
  - `insertTextAtCaret(_:backtrackOffset:)`, `insertSnippet(_:)`, `insertPackage(_:)`, `insertFigureWithConfig(...)`, `insertSpreadsheetTable()`, `insertPGFPlotChart()`: Performs caret-accurate insertions into `LaTeXCodeEditorView` while automatically injecting required preamble packages (`graphicx`, `subcaption`, `booktabs`, `pgfplots`).
- **Bibliography & Citations**:
  - `fetchAndAppendBibEntry()`: Queries CrossRef, DOI.org content negotiation, arXiv Atom API, or OpenLibrary ISBN via `BibliographyService`.
  - `saveBibEntry(_:originalKey:)`, `duplicateBibEntry(key:)`, `deleteBibEntry(key:)`: Structured CRUD operations on `managedBibContent`.
  - `importBibFileViaPanel()`, `handleDroppedBibFileURL(_:)`, `insertFormattedCitation(_:style:pageLocator:)`, `applyBibliographyStyle(_:)`.
- **Fonts & Editor Appearance**:
  - `openImportFontPanel()`, `importCustomFonts(urls:)`, `deleteCustomFont(_:)`, `renameCustomFont(_:to:)`: Manages custom font files via `FontLibraryService`.
  - `applyCustomFontToDocument(...)`, `applySystemFontToDocument(...)`, `applyCTANFontPreset(_:)`: Injects `fontspec` or CTAN font declarations into the `.tex` preamble.
  - `selectEditorFont(_:)`, `resetEditorFontToDefault()`, `editorTheme`, `editorFontSize`: Persists editor typography and color theme in `UserDefaults`.
- **GitHub Multi-Project Storage**:
  - `connectGitHubRepository(...)`, `createAndConnectGitHubRepository(...)`, `switchActiveRepo(_:)`, `updateActiveRepoSettings(...)`, `disconnectRepo(_:deleteLocalClone:)`.
  - `createProjectInActiveRepo(...)`, `openProjectFromActiveRepo(_:)`, `deleteProjectFromActiveRepo(_:commitMessage:)`, `importExistingTeXFileAsProject(...)`.
  - `saveAndCommitCurrentProject(customMessage:pushImmediately:)`, `presentCommitSuggestionDialog(asModalSheet:skipIfNoChanges:)`, `regenerateCommitMessageSuggestion()`, `installSelectedGGUFModel(_:)`, `syncActiveRepository()`, `checkForRemoteUpdates(force:)`.
  - `loadProjectCommitHistory()`, `previewFileAtCommit(_:relativeFilePath:)`, `previewFileDataAtCommit(_:relativeFilePath:)`, `previewDiffAtCommit(_:)`, `restoreProjectToCommit(_:)`, `resolveConflictFile(_:choice:)`, `resolveConflictKeepBoth()`.

---

### 2.2 Core Services (`Sources/LaTeXaP/Services/`)

| Service File | Key Functions | Responsibility |
| :--- | :--- | :--- |
| **[TectonicService.swift](../Sources/LaTeXaP/Services/TectonicService.swift)** | `locateTectonicBinary()`, `compile(...)`, `cancelRunningCompilation()`, `applyDraftClassOption(to:)`, `parseDiagnostics(...)` | Swift `actor` wrapping the embedded Tectonic engine. Computes preamble, `.bib`, and cross-reference structure fingerprints to run fast 1-pass cached XeTeX rebuilds (`--only-cached --pass tex --reruns 0`) on prose edits with automatic full-pass fallback. Stages custom fonts (`OSFONTDIR`/`OPENTYPEFONTS`/`TTFONTS`) and `-Z search-path` figure directories without symlink traversal risks. |
| **[SyncTeXParser.swift](../Sources/LaTeXaP/Services/SyncTeXParser.swift)** | `parse(synctexGzURL:)`, `forwardSearch(line:)`, `backwardSearch(page:xPt:yTopPt:)` | Decompresses `.synctex.gz` via `zlib` and indexes horizontal/vertical PDF boxes in scaled TeX points (`sp` → `72 bp/in`) for O(log n) bidirectional jumps. |
| **[LaTeXAutoComplete.swift](../Sources/LaTeXaP/Services/LaTeXAutoComplete.swift)** | `completions(forLinePrefix:fullSource:bibEntries:customFonts:)` | Context-aware completion engine providing `expl3` (`\cs_new:Npn`, `\tl_set:Nn`, `\int_eval:n`, `\keys_define:nn`), `xparse`, math, `\begin{...}` environments, `\usepackage{...}`, `\cite{...}` keys, `fontspec` font names, and live user-defined macros. |
| **[Expl3Linter.swift](../Sources/LaTeXaP/Services/Expl3Linter.swift)** | `lint(source:)`, `computeStatistics(source:)`, `computeAcademicStatistics(source:bibEntries:pageCount:)`, `OutlineParser.parse(source:)` | Static analyzer checking balanced `\ExplSyntaxOn`/`\ExplSyntaxOff`, `expl3` variable naming conventions (`\l_`/`\g_`/`\c_`), unclosed environments, prose-only word counts (stripping comments, preambles, math, and tables), abstract word counts, and document outline extraction. |
| **[ContextSuggestionsEngine.swift](../Sources/LaTeXaP/Services/ContextSuggestionsEngine.swift)** | `suggestions(forSource:cursorLine:)`, `demystify(diagnostics:source:)` | Region-aware assistant (detecting Preamble, `\ExplSyntaxOn`, `align`/`equation`, `tabular`, `tikzpicture`, or Body) + **Plain-English Error Demystifier** generating 1-click `AcademicFixOperation` repairs for common TeX errors. |
| **[AcademicPreflightService.swift](../Sources/LaTeXaP/Services/AcademicPreflightService.swift)** | `analyze(...)` | Pre-submission linter checking compilation blockers, unresolved `\cite`/`\ref`/`\eqref` keys, uncited `.bib` entries, missing or absolute `\includegraphics` paths, `Overfull \hbox` warnings, and rubric word/page budget compliance. |
| **[LaTeXSpellCheckService.swift](../Sources/LaTeXaP/Services/LaTeXSpellCheckService.swift)** | `scan(source:ignoredWords:)`, `maskNonProseRegions(in:)` | Character-offset-preserving LaTeX masker that blanks out TeX commands, math blocks, environments (`equation`, `align`, `lstlisting`, `tikzpicture`), citations, and labels with spaces before invoking `NSSpellChecker`. |
| **[AcademicToolsGenerator.swift](../Sources/LaTeXaP/Services/AcademicToolsGenerator.swift)** | `generateBooktabsTable(from:)`, `csvToTableGrid(_:base:)`, `generatePGFPlotsChart(from:)`, `generateFigureBlock(...)` | Pure generators producing sanitized `booktabs` tables, `pgfplots` charts, and single or side-by-side `subcaption` figure blocks. |
| **[BibliographyService.swift](../Sources/LaTeXaP/Services/BibliographyService.swift)** | `lookup(query:)`, `searchCrossRef(query:)`, `parseBibTeX(_:)`, `buildEntry(...)`, `upsertEntry(...)`, `deleteEntry(...)`, `duplicateEntry(...)`, `generateCitationKey(...)` | Async scholarly metadata resolver (DOI, arXiv, ISBN, CrossRef) and lossless BibTeX parser/serializer with collision-safe key generation. |
| **[FontLibraryService.swift](../Sources/LaTeXaP/Services/FontLibraryService.swift)** | `importFont(from:)`, `deleteFont(id:)`, `renameFont(id:newDisplayName:)`, `applyFontRoleToPreamble(...)`, `listSystemFonts()` | Validates font magic bytes and CoreText descriptors, manages `fonts-manifest.json` in Application Support, and injects/updates `\usepackage{fontspec}` role declarations in `.tex` preambles. |
| **[GitRepositoryService.swift](../Sources/LaTeXaP/Services/GitRepositoryService.swift)** | `cloneOrOpenRepository(...)`, `discoverProjects(...)`, `createProject(...)`, `projectDiffContext(...)`, `commitProjectChanges(...)`, `syncRepository(...)`, `fetchRemoteStatus(...)`, `fastForwardIfClean(...)`, `projectCommitHistory(...)`, `fileContentAtCommit(...)`, `fileDataAtCommit(...)`, `restoreProjectToCommit(...)`, `resolveConflicts(...)` | Security-hardened Swift `actor` executing `/usr/bin/git` with `GIT_TERMINAL_PROMPT=0`, ephemeral `0700` `GIT_ASKPASS` helpers, path containment & symlink guards, 50 MB file size checks, project-scoped commits, and rebase/conflict recovery. |
| **[LocalCommitLLMService.swift](../Sources/LaTeXaP/Services/LocalCommitLLMService.swift)** & **[LaTeXCommitDiffSummarizer.swift](../Sources/LaTeXaP/Services/LaTeXCommitDiffSummarizer.swift)** | `summarize(rawDiff:currentSourceText:)`, `generateCommitSuggestion(...)`, `installModelPreset(_:onProgress:)`, `detectLocalOllamaModels()`, `sanitizeCommitSuggestion(...)` | Native Apple Silicon (`arm64`) Metal-accelerated open-source LLM commit assistant (`llama.cpp` GGUF presets `Qwen2.5-1.5B`, `Qwen2.5-0.5B`, `Qwen3-0.6B` with streaming SHA-256 verification, zero-download loopback `127.0.0.1:11434` Ollama auto-detection, and deterministic LaTeX section/BibTeX diff fallback). |
| **[GitHubAPIService.swift](../Sources/LaTeXaP/Services/GitHubAPIService.swift)** & **[GitKeychainService.swift](../Sources/LaTeXaP/Services/GitKeychainService.swift)** | `listUserRepositories(token:)`, `createRepository(...)`, `detectGitHubCLI()`, `saveToken(_:forAccount:)`, `loadToken(forAccount:)` | GitHub REST API v3 client (`gh` CLI & PAT) and macOS Security.framework Keychain credential store. |
| **[SubmissionExportService.swift](../Sources/LaTeXaP/Services/SubmissionExportService.swift)** | `exportBundle(...)`, `stripComments(from:)`, `anonymizeSource(_:)` | Assembles a clean submission `.zip` via `/usr/bin/ditto` containing manuscript `.tex`, `.bib`, referenced relative figures, and referenced custom fonts. |
| **[UpdateCheckerService.swift](../Sources/LaTeXaP/Services/UpdateCheckerService.swift)** | `checkForUpdate(currentVersion:)`, `downloadAndInstallUpdate(_:targetAppURL:relaunch:)`, `isVersion(_:newerThan:)` | Queries GitHub Releases over HTTPS (enforcing strict `github.com/jameslloyd/latexap` allowlisting), verifies extracted `.app` bundles, swaps `/Applications/LaTeXaP.app`, and relaunches. |

---

### 2.3 Cross-Platform Tauri Desktop Backend (`desktop/src-tauri/src/`)

| Rust Module | Tauri Commands & Functions | Responsibility |
| :--- | :--- | :--- |
| **[lib.rs](../desktop/src-tauri/src/lib.rs)** | `compile_latex`, `read_compiled_pdf`, `synctex_forward`, `synctex_backward`, `export_compiled_pdf`, `search_crossref`, `import_font_file`, `export_submission_zip`, `git_*` | Registers Tauri v2 IPC commands, streams raw binary PDF `ArrayBuffer` payloads via `tauri::ipc::Response` (zero Base64 overhead), and coordinates shared `TectonicCompiler` state. |
| **[tectonic.rs](../desktop/src-tauri/src/tectonic.rs)** | `TectonicCompiler::compile`, `latest_pdf_bytes`, `forward_sync`, `backward_sync` | Incremental 1-pass Tectonic process manager on Windows/Linux/macOS with `-Z search-path` zero-copy figure resolution, `[draft]` injection, superseded build cancellation, and cached Rust-side SyncTeX index. |
| **[synctex.rs](../desktop/src-tauri/src/synctex.rs)** | `SyncTeXIndex::parse_gz`, `forward_search`, `backward_search` | Native Rust `flate2` gzip SyncTeX coordinate parser matching macOS `SyncTeXParser` behavior. |
| **[git_repo.rs](../desktop/src-tauri/src/git_repo.rs)** | `connect_repo`, `create_project`, `open_project_files`, `save_and_commit_project`, `sync_repo`, `fetch_remote_status`, `project_history`, `restore_commit` | Multi-project Git workspace engine using OS Credential Manager (`keyring` crate), `gh` CLI, or SSH, fully compatible with `.latexap-workspace.json` repositories created on macOS. |
| **[fonts.rs](../desktop/src-tauri/src/fonts.rs)** & **[export_zip.rs](../desktop/src-tauri/src/export_zip.rs)** | `list_managed_fonts`, `import_font`, `remove_font`, `create_submission_zip` | Custom font library manager and portable `.zip` submission bundler (`zip` crate) with comment stripping and blind-review anonymization. |
