> **LaTeXaP Documentation**  
> [🏠 Main README](README.md) · [📚 Docs Home](docs/README.md) · [⚡ Quick Start](docs/quick-start-guide.md) · [📖 How to Use](docs/how-to-use.md) · [🧩 Functions Reference](docs/features-and-functions-reference.md) · [⌨️ Shortcuts & LaTeX Guide](docs/keyboard-shortcuts-and-latex-guide.md) · [**📝 Changelog**](CHANGELOG.md)  
> **Specs:** [Academic Arch](docs/academic-suite-architecture.md) · [Academic UX](docs/academic-suite-ux.md) · [Fonts Arch](docs/custom-fonts-architecture.md) · [Fonts UX](docs/custom-fonts-ux.md) · [GitHub Arch](docs/github-repo-storage-architecture.md) · [GitHub UX](docs/github-repo-storage-ux.md)

---

# Changelog

All notable changes to **LaTeXaP** are documented in this file.

## [0.7.0] — 2026-12-22

### Added & Improved — 100% Native Rust Multi-Platform Architecture (`macOS`, `Windows`, `Linux`)
- **Complete Native Rust + GPU Rewrite (`eframe 0.38` + `egui` + `wgpu` on Metal, DirectX 12 & Vulkan)**:
  - Replaced both the Swift/SwiftUI macOS tree and the Node/TypeScript/Tauri WebView tree with a single unified, high-performance 4-crate Rust workspace (`latexap-core`, `latexap-engine`, `latexap-workspace`, `latexap-app`) delivering `9 µs` incremental line lexing, `86 µs` zero-allocation SyncTeX parsing, and single-pass GPU glyph rendering.
- **First-Class Windows 10/11 (`x64`) & Linux (`x64` Wayland/X11) Releases Alongside macOS (`arm64`)**:
  - **Vector PDF Preview**: Keeps direct `CoreGraphics.framework` (`CGPDFDocument`) FFI on macOS while introducing `#![forbid(unsafe_code)]` pure-Rust SIMD **`hayro 0.10`** (`vello_cpu` AVX2/NEON) PDF rasterization on Windows & Linux with zero external `.dll` / `.so` dependencies.
  - **Tectonic 0.17.0 Engine**: Links `tectonic 0.17.0` directly in-process on macOS & Linux (`PassSetting::Tex` single-pass prose rebuilds) and bundles standalone `tectonic.exe` with `CREATE_NO_WINDOW` subprocess isolation on Windows.
  - **Native OS Integration**: Native AppKit `NSMenu` bar on macOS (`⌘`/`⌥`), compact in-window top menu bar on Windows & Linux (`Ctrl`/`Alt`), OS Keychain / Windows Credential Manager / Linux Secret Service `keyring` integration, and multi-OS system font discovery (`/System/Library/Fonts`, `C:\Windows\Fonts`, `/usr/share/fonts`).
- **Editor & Proofing Enhancements**:
  - Added Word Wrap (`ON` by default, `⌥Z` / `Alt+Z`) with synchronized wrapped line-number & diagnostic gutter rows, segmented 7-tab vector sidebar iconography, colored outline pills, a 3-tier Font Studio (`Custom`, `CTAN`, `System Fonts`), an interactive hover spelling correction popover over red-underlined words, and an embedded 49,601-root SCOWL `en_GB` Hunspell + STEM scientific dictionary.
- **Unified 3-OS Release Pipeline (`release.yml`) & Local Mac Cross-Builders**:
  - Publishes backwards-compatible `LaTeXaP-macOS.zip` (seamless in-app upgrade from `v0.6.2`), `LaTeXaP-Windows-x64-Setup.exe` (NSIS) + `LaTeXaP-Windows-x64.zip`, and `LaTeXaP-Linux-x64.deb` + `LaTeXaP-Linux-x64.tar.gz`.

---

## [0.6.2] — 2026-12-20

### Added & Improved
- **Automated Update Editing-Lock & Save-Protection Dialog (macOS)**:
  - Detecting a new release while **Automatically Update to Latest Release** is enabled (or starting an in-app update) now immediately flushes pending `NSTextView` keystrokes, sets `isEditorLockedForUpdate` (locking typing, pasting, drag-drop, Ribbon/Sidebar actions, and mutating menu commands across `LaTeXCodeEditorView` and `LaTeXaPApp`), and presents a non-dismissible **Updating LaTeXaP** dialog (`AutoUpdateLockDialogView`) so no work can be lost while the update downloads and relaunches.
  - Automatically saves open manuscripts, `.bib` files, and multi-file project subfiles to disk before downloading, snapshots unsaved `Untitled.tex` drafts to `AutoUpdateDraftRecovery.json` (`0600`) with automatic relaunch restoration, and includes **Postpone Update** / **Retry Update** controls if offline.
- Bumped application version to `0.6.2` (Build `22`) across `AppMetadata` (`LaTeXaPApp.swift`), `scripts/package_app.sh`, Tauri desktop manifests, and documentation, and published updated macOS `.app` release archives (`LaTeXaP-v0.6.2-macOS.zip` and `LaTeXaP-macOS.zip`).

---

## [0.6.1] — 2026-12-20

### Added & Improved
- **Show / Hide Live PDF Preview Option in View Ribbon (`⇧⌘P`, macOS & Windows/Tauri)**:
  - Added a **PDF Preview** toggle button to **View → Workspace Panels** (`RibbonToolbarView.swift` and `desktop/src/App.tsx`), alongside **View → Show PDF Preview (`⇧⌘P`)** in the macOS menu bar, a quick-hide button in the PDF preview header, and a one-click **Show PDF** pill in the bottom-right status bar when hidden.
  - Collapses `pdfPreviewPane` inside `HSplitView` (`MainWorkspaceView.swift`) and `.panes-row-single` (`desktop/src/styles.css`) so the LaTeX code editor expands cleanly to full width for distraction-free writing while preserving caret selection, focus, Undo/Redo history, and `UserDefaults`/`localStorage` persistence.
- Bumped application version to `0.6.1` (Build `21`) across `AppMetadata` (`LaTeXaPApp.swift`), `scripts/package_app.sh`, Tauri desktop manifests, and documentation, and published updated macOS `.app` release archives (`LaTeXaP-v0.6.1-macOS.zip` and `LaTeXaP-macOS.zip`).

---

## [0.6.0] — 2026-12-20

### Added & Improved
- **Multi-File LaTeX Projects, Files Explorer, Open Buffer Tab Strip & File-Aware SyncTeX (`\input` / `\include` / `.sty` / `.cls`)**:
  - Added a **Files** sidebar explorer (`SidebarTab.files` / **View → Files**) and a dynamic horizontal **Open Buffer Tab Strip** supporting `main.tex`, `references.bib`, nested `.tex` subfiles (`sections/intro.tex`), custom `.sty` packages, and `.cls` document classes with per-tab dirty indicators (`•`), `×` close buttons, and inline **New File** creation (with automatic `\input{...}` / `\usepackage{...}` wiring into `main.tex`).
  - Upgraded `SyncTeXData` (`SyncTeXParser.swift`) with per-`inputID` O(1) / O(log L) line indexing and `TectonicService` with containment-checked subdirectory staging so **Follow Cursor (`⌥⌘J`)** and **Forward Sync (`⇧⌘J`)** resolve lines within the active `.tex` subfile, while **`⌘-Click` PDF Backward Sync** automatically opens and switches to the corresponding subfile tab at the exact line.
  - Extended `OutlineParser.parseProject` and label/word-count extraction to follow `\input{...}`, `\include{...}`, and `\subfile{...}` directives in document order with subfile badges and tab-switching jumps.
- **Code Editor Power Shortcuts, Smart Delimiter Auto-Pairing, Brace Matching, Go to Line (`⌘L`) & `Open Recent`**:
  - Added single-step undoable editor commands in `LaTeXEditorTextTransforms` (`LaTeXCodeEditorView.swift`) and menu shortcuts (`LaTeXaPApp.swift`): **Toggle `%` Line Comment (`⌘/`)**, **Indent / Outdent Lines (`⌘]` / `⌘[`)**, and toggleable **LaTeX Formatting Wrappers** (**Bold `\textbf{...}` `⌃⌘B`**, **Italic `\emph{...}` `⌘I`**, **Monospace `\texttt{...}` `⇧⌘M`**, **Inline Math `$...$` `⌃⌘M`**, and **Wrap in `\begin{...}...\end{...}` `⌃⌘E`**).
  - Added smart `{}` / `[]` / `()` / `$$` delimiter auto-pairing (wrapping selections, respecting `\{` / `\$` escapes, stepping over closing delimiters, and deleting empty `{|}` pairs on Backspace), bounded O(1) matching brace/bracket highlighting, a **Go to Line (`⌘L`)** popover on the clickable `Ln X` pill, and **`File → Open Recent`**.
- **Multi-Language Prose Spell Checker & `% !TEX spellcheck` Magic Directives**:
  - Expanded `SpellCheckLanguage` and `LaTeXSpellCheckService` (keeping **English (UK)** `en_GB` as default) to support **English (UK)** (`en_GB`), **English (US)** (`en_US`), **English (Australia)** (`en_AU`), **English (Canada)** (`en_CA`), **German** (`de_DE`), **French** (`fr_FR`), and **Spanish** (`es_ES`), with symmetrical US↔UK dialect orthography detection (`color`/`analyze` vs. `colour`/`analyse`) and leading `% !TEX spellcheck = <lang|off>` per-file magic directive overrides.
- Bumped application version to `0.6.0` (Build `20`) across `AppMetadata` (`LaTeXaPApp.swift`), `scripts/package_app.sh`, Tauri desktop manifests, and documentation, and published updated macOS `.app` release archives (`LaTeXaP-v0.6.0-macOS.zip` and `LaTeXaP-macOS.zip`).

---

## [0.5.2] — 2026-12-20

### Improved
- **Full Performance Optimization Suite (macOS & Windows/Tauri)**:
  - **SwiftUI Keystroke Isolation & Virtualized TeX Log (`LaTeXCodeEditorView.swift`, `MainWorkspaceView.swift`, `DocumentViewModel.swift`)**: Coalesced `NSTextView` keystroke updates into `DocumentViewModel.sourceText` over a 65 ms window with deterministic synchronous flushes (`flushPendingEditorBuffer()`) before compile, save, find/replace, spellcheck, tab switch, and commit actions, and replaced the monolithic `ScrollView { Text(viewModel.consoleLog) }` transcript with `VirtualTeXTranscriptView` (`NSTextView` + `allowsNonContiguousLayout = true`).
  - **O(1) / O(log L) Indexed SyncTeX & Zero-Allocation Byte Parser (`SyncTeXParser.swift`, `desktop/src-tauri/src/synctex.rs`)**: Indexed `SyncTeXData` (`firstPositiveWidthBoxByLine`, `widestBoxByLine`, `sortedLines`, `boxesByPage`) and Rust `SyncTeXIndex` (`BTreeMap` / `HashMap`) for sub-millisecond Follow Cursor (`⌥⌘J`) and backward SyncTeX queries (`<0.1 ms`/query across 50,000 boxes), paired with a single-pass UTF-8 `UnsafeBufferPointer<UInt8>` byte parser and 64 KB `gunzip` chunking.
  - **Off-`@MainActor` PDF Decoding, Preflight Offload & Incremental Tectonic Staging (`DocumentViewModel.swift`, `TectonicService.swift`)**: Offloaded `PDFDocument(data:)` decoding, error demystification, academic statistics, and preflight analysis into `Task.detached`, drained `stdout`/`stderr` Tectonic pipes concurrently via `DispatchGroup`, and skipped redundant disk rewrites of unchanged `.bib`/auxiliary files.
  - **Precompiled Static Regexes & Single-Pass Scalar Analyzers (`LaTeXModels.swift`, `Expl3Linter.swift`, `BibliographyService.swift`, `AcademicPreflightService.swift`)**: Precompiled ~35 `NSRegularExpression` instances into `static let` constants, added O(1) substring fast-exits, reused `precomputedLabels`, and replaced `components(separatedBy:)` allocations with a zero-allocation `unicodeScalars` word counter (`21 ms` across all 7 analyzers on a 160-section manuscript).
  - **Warm Keep-Alive Metal `llama-server` Runner (`LocalCommitLLMService.swift`)**: Added an on-demand loopback-only (`127.0.0.1:<ephemeral-port>`) Metal `llama-server` daemon authenticated via a per-session 256-bit `LLAMA_API_KEY` bearer token with an automatic 3-minute idle expiry timer (`180s`) and seamless fallback to one-shot `llama-completion`.
  - **Tauri Desktop Optimizations (`spellcheck.ts`, `App.tsx`, `vite.config.ts`)**: Added bounded `nspell` word/suggestion Map caches, 220 ms debounced editor memos, and Vite Rollup `manualChunks` splitting (`vendor-pdfjs`, `vendor-codemirror`, `vendor-ui`), cutting the main JS entry bundle by 87% (`1,159.9 kB` → `151.2 kB`).
- Bumped application version to `0.5.2` (Build `19`) across `AppMetadata` (`LaTeXaPApp.swift`), `scripts/package_app.sh`, Tauri desktop manifests, and documentation, and published updated macOS `.app` release archives (`LaTeXaP-v0.5.2-macOS.zip` and `LaTeXaP-macOS.zip`).

---

## [0.5.1] — 2026-12-20

### Fixed & Improved
- **Large-Document Editor Typing Performance & 120 Hz Keystroke Responsiveness (macOS)**:
  - Upgraded `LaTeXSyntaxHighlighter.highlight` (`LaTeXCodeEditorView.swift`) to perform **paragraph-scoped incremental syntax highlighting** directly over `NSTextStorage.mutableString` (eliminating full-buffer Swift `String` bridging copies and full-document `NSLayoutManager` glyph invalidation on every keystroke), added `NSFont` pair caching, and enabled `NSLayoutManager.allowsNonContiguousLayout = true`.
  - Replaced O(N) newline/substring counting and full-editor redraws with an incremental delta-maintained UTF-16 `lineStartOffsets` table + O(log N) binary search, surgical active-line dirty rectangles (`invalidateActiveLineHighlight()`), and differential caching on `updateEditorTemporaryOverlays` and `updateDiagnostics`.
  - Precompiled all 19 regular expressions in `LaTeXSpellCheckService`, added a thread-safe in-memory `AppleSpell` guess cache (`cachedGuessesByLangWord`) to eliminate repeated synchronous XPC IPC round-trips, and moved live spellcheck scans (`LaTeXSpellCheckService.scan`), outline/bibliography/label parsing, and `DiagnosticsDrawerView` context analysis off `@MainActor` into a single 250 ms `Task.detached` background pass with equality-guarded `@Published` updates.
  - Added an O(1) 180-char tail `\` fast-exit and precompiled static regexes in `LaTeXAutoCompleteEngine.extractQuery` so typing prose in long 1,300+ character paragraphs skips regex evaluation entirely.
- Bumped application version to `0.5.1` (Build `18`) across `AppMetadata` (`LaTeXaPApp.swift`), `scripts/package_app.sh`, Tauri desktop manifests, and documentation, and published updated macOS `.app` release archives (`LaTeXaP-v0.5.1-macOS.zip` and `LaTeXaP-macOS.zip`).

---

## [0.5.0] — 2026-12-20

### Added & Improved
- **Native Apple Silicon (`arm64`) On-Device Open-Source LLM Commit Suggestion Dialog (`⌘S` / `⌥⌘S`)**:
  - Added `LocalCommitLLMService` and `LaTeXCommitDiffSummarizer` (`Sources/LaTeXaP/Services/`) to analyze staged LaTeX `\section`/`\subsection` headings, new BibTeX entries (`@article{key,...}`), `\cite*` keys, `\includegraphics` figures, tables, and math blocks—excluding binary `main.pdf` and `.latexap-workspace.json` metadata noise—and pop up the **Commit Suggestion Dialog** pre-populated with a descriptive academic Git commit message so commits are easy to identify later in **History (`⌥⌘H`)**.
  - Supports three 100% local, offline-capable backends on Apple Silicon Macs: one-click downloadable Metal-accelerated `llama.cpp` (`b13539` `macos-arm64`) GGUF models (**Qwen 2.5 1.5B Instruct `Q4_K_M`**, **Qwen 2.5 0.5B Instruct `Q4_K_M`**, and **Qwen 3 0.6B `Q4_K_M`** stored in `~/Library/Application Support/LaTeXaP/LocalLLM/` with streaming `CryptoKit.SHA256` verification and ad-hoc code signing), zero-download loopback **Ollama** (`127.0.0.1:11434`) auto-detection, and an instant deterministic **LaTeX Diff Analyzer** fallback.
  - Upgraded `CommitSavePopoverView` and `GitHubWorkspaceSetupSheetView` (**Repo Settings `⇧⌘G`**) with semantic change chips (`§ Methodology`, `+1 BibTeX`, `+1 Figure`, `Math`), live AI engine badges, **`✨ Regenerate`**, manual-edit protection during in-flight generation, model download/delete management, and a persisted `"Suggest commit message dialog on Save (⌘S)"` preference.
- **Follow Cursor in PDF Preview — Live Auto-SyncTeX (`⌥⌘J` / `Ctrl+Alt+J`, macOS & Windows/Tauri)**:
  - Added a persistent **Follow Cursor** option (`autoSyncPDFToCursorEnabled` on macOS, `autoSyncPdfToCursor` on Tauri desktop) available in the PDF preview header bar, **Home → Typeset** in the Ribbon Bar, and **Typeset & LaTeX3 → Follow Cursor in PDF Preview** (`⌥⌘J` / `Ctrl+Alt+J`).
  - Moving the editor cursor across `.tex` lines automatically scrolls the rendered PDF preview to that exact point on the page with comfort-zone viewport padding, 120 ms debouncing, `.bib` buffer guards, and backward-SyncTeX (`⌘-Click` / `Ctrl+Click`) bounce suppression.
- Bumped application version to `0.5.0` (Build `17`) across `AppMetadata` (`LaTeXaPApp.swift`), `scripts/package_app.sh`, Tauri desktop manifests, and documentation, and published updated macOS `.app` release archives (`LaTeXaP-v0.5.0-macOS.zip` and `LaTeXaP-macOS.zip`).

---

## [0.4.1] — 2026-12-19

### Added & Improved
- **Editor Pane Find & Replace (macOS & Windows/Tauri)**:
  - Added a docked inline **Find & Replace Bar** (`EditorFindSpellBarView.swift` / `EditorFindReplaceService.swift` on macOS and `EditorFindSpellBar.tsx` / `findReplace.ts` on Tauri desktop) supporting both `.tex` manuscript and `references.bib` buffers.
  - Supports **Match Case (`Aa`)**, LaTeX-aware **Whole Word (`Word`)** boundaries (so `\section` matches `\section{...}` without matching `\subsection` or `\section*`), and **Regular Expressions (`.*`)** with `$1`/`$2` capture-group templates that preserve literal LaTeX backslashes (`\emph{$1}`) and `$` math tokens in literal mode.
  - Highlights all matches live in the editor with active-match focus, auto-seeds from the active selection, groups **Replace** and **Replace All** into a single undoable step (`⌘Z` / `Ctrl+Z`), and integrates with **`⌘F` / `Ctrl+F`**, **`⌥⌘F` / `Ctrl+H`**, **`⌘G` / `⌥⌘G`** (`F3` / `Shift+F3`), **`⌘E`**, the editor header **`Find`** pill, and **Home → Editing** in the Ribbon Bar.
- **English (UK) (`en_GB`) Prose Spell Checker & LaTeX Command/Control Masking (macOS & Windows/Tauri)**:
  - Added an extensible `SpellCheckLanguage` architecture with **English (UK)** (`en_GB`) implemented first and enabled by default (`NSSpellChecker` pinned to `"en_GB"` on macOS and Hunspell `nspell` + `dictionary-en-gb` on Tauri desktop), paired with a deterministic **US → UK orthography detector and priority suggestion ranker** (`color` → `colour`, `behavior` → `behaviour`, `analyze` → `analyse`, `center` → `centre`, `traveling` → `travelling`, `modeling` → `modelling`, `gray` → `grey`, `artifact` → `artefact`, `aluminum` → `aluminium`, preserving original capitalization).
  - Upgraded the offset-preserving LaTeX masker with a brace- and bracket-balanced command/argument scanner that ignores valid LaTeX commands, `expl3`/`xparse` identifiers, `\makeatletter` blocks, table column specs (`\begin{tabular}{@{}lcr@{}}`, `\multicolumn`, `\cmidrule(lr)`), `xcolor` color specifiers (`\textcolor{gray}{...}`, `\definecolor`), `siunitx` units (`\qty`, `\SI`, `\unit`), `mhchem` formulas (`\ce{...}`), `\texttt`/`\path`/`\url` literals, emails, TeX accents (`Schr\"{o}dinger`), and CTAN package/engine keywords—while spellchecking free-text prose inside curly braces and optional headings even in the preamble (`\title{...}`, `\title[...]{...}`, `\subtitle{...}`, `\thanks{...}`, `\keywords{...}`, `\newtheorem` headings, preamble `\begin{abstract}`, `\section[...]{...}`, `\caption[...]{...}`, `\footnote{...}`, and `title={...}` / `caption={...}` options).
  - Added an interactive **Spelling Bar** (**`EN-GB` pill** in the editor header, **`⇧⌘;` / `Ctrl+Shift+;`**, and **Home / Review & GitHub** Ribbon controls) plus right-click editor actions for one-click replacement, **Replace All**, **Ignore**, **Add to English (UK) Dictionary**, and a **Custom Words** manager popover.
- Bumped application version to `0.4.1` (Build `16`) across `AppMetadata` (`LaTeXaPApp.swift`), `scripts/package_app.sh`, Tauri desktop manifests, and documentation, and published updated macOS `.app` release archives (`LaTeXaP-v0.4.1-macOS.zip` and `LaTeXaP-macOS.zip`).

---

## [0.4.0] — 2026-12-15

### Added & Improved
- **Microsoft Office–Style Collapsible Ribbon Bar & De-Duplicated Workspace UI (macOS & Windows/Tauri)**:
  - Replaced crowded multi-level toolbar buttons with a clean, collapsible 5-tab **Microsoft Office–style Ribbon Bar** (`RibbonToolbarView.swift` on macOS and `.ribbon-shell` in `desktop/src/App.tsx` on Tauri desktop):
    - **Home**: *File* (`New` split menu, `Open`, `Save / Save & Sync`, `Export`), *Typeset* (`Compile`, `Auto: ON/OFF`, `Fast Draft`, `Sync PDF`), and *Quick Insert* (`Cite`, `Figure`, `Math & Tables`).
    - **Insert**: *Mathematics & Data* (direct launchers for `Math Palette`, `Matrix`, `Table Grid`, and `Chart`), *Media & Citations* (`Figure`, `Citation`, `New .bib`, `Import .bib`), and *Structure & LaTeX3* (`Paper Wizard`, `Blocks`, `Packages`, `Snippets`).
    - **Design**: *Document Typography* (`Font Manager`, `Import Font`, `CTAN Fonts`, `Bib Style`, `\emph→\textit`) and *Editor Appearance* (`Editor Font` popover, `Theme` menu, `Size −` / `Size +`).
    - **Review & GitHub**: *Proofing & Quality* (`Spellcheck`, `Pre-Flight`, `Diagnostics`, `Word Budget`, `Student Mode`) and *GitHub Version Control* (`Repo Settings`, `Commit...`, `Sync GitHub`, `History`, `New Project`, `Commit PDF`).
    - **View**: *Workspace Panels* (`Sidebar`, `Console`, `Outline`, `BibTeX`, `Templates`), *Editor Buffer* (`Main .tex`, `Bib .bib`), and *PDF Preview Zoom* (`Zoom Out`, `Fit Width`, `Zoom In`).
  - Removed duplicate controls across the window titlebar, editor sub-header, PDF preview sub-header, sidebar GitHub card, and bottom status bar, and placed a Microsoft Office–style PDF zoom stepper (`− 100% +`) in the bottom-right corner of the status bar.
- **No-Op PDF Timestamp Commit Guard**:
  - Guarded `syncCompiledPDFToActiveProjectIfNeeded` and `saveAndCommitCurrentProject` (`DocumentViewModel.swift`) so passive recompiles (such as opening a project or clicking `Compile` without editing `.tex`, `.bib`, or `figures/`) do not overwrite an existing `main.pdf` with PDF `/CreationDate`-only byte changes or create empty commits on `Save & Sync (⌘S)`.
- Bumped application version to `0.4.0` (Build `15`) across `AppMetadata` (`LaTeXaPApp.swift`), `scripts/package_app.sh`, Tauri desktop manifests, and documentation, and published updated macOS `.app` release archives (`LaTeXaP-v0.4.0-macOS.zip` and `LaTeXaP-macOS.zip`).

---

## [0.3.8.1] — 2026-12-15

### Fixed & Improved
- **Include Compiled PDFs (`main.pdf`) in GitHub Commits & Binary Commit History Preview**:
  - Added a direct **"Include compiled PDF (`main.pdf`) in commits"** checkbox inside the connected GitHub repository sidebar card on both macOS (`MainWorkspaceView.swift`) and Tauri desktop (`desktop/src/App.tsx`), and collapsed the secondary *"Connect or Create Another Repository"* form in `GitHubWorkspaceSetupSheetView.swift` when a repository is already connected so its setup toggles cannot be confused with active repository preferences.
  - Hardened `ensureProjectPDFStagedIfNeeded` / `copyBuiltPDFAlongsideTexFile` (`DocumentViewModel.swift`) and `handleSaveAndCommitProject` (`desktop/src/App.tsx`) to always compile a fresh, non-draft (`ignoreDraftMode: true`) PDF on Save & Commit (`⌘S` / `Ctrl+S`) even when Auto-Compile is paused, Fast Draft Mode is active, or temporary build artifacts were cleaned up, and automatically commit the initial PDF when importing an existing `.tex` file into a project.
  - Fixed a bug in **Project Commit History (`⌥⌘H`)** (`ProjectHistorySheetView.swift` & `GitRepositoryService.fileDataAtCommit`) where selecting `main.pdf` under **File Snapshot** attempted UTF-8 string decoding on binary PDF bytes and falsely displayed *"File Not Present in Commit"*; `main.pdf` snapshots now render directly in an embedded `PDFKit` preview with page count and file size metadata.
- Bumped application version to `0.3.8.1` (Build `14`) across `AppMetadata` (`LaTeXaPApp.swift`), `scripts/package_app.sh`, desktop UI, and documentation, and published updated macOS `.app` release archives (`LaTeXaP-v0.3.8.1-macOS.zip` and `LaTeXaP-macOS.zip`).

---

## [0.3.8] — 2026-12-15

### Fixed & Improved
- **Live PDF Preview Zoom & Auto-Fit Synchronization (macOS)**:
  - Fixed a bug in `PDFPreviewContainer` (`PDFPreviewView.swift`) where `PDFView.autoScales` remained permanently locked to `true`, preventing the top-right Zoom Out (`-`) and Zoom In (`+`) buttons from applying `PDFView.scaleFactor`.
  - Added two-way scale and auto-fit synchronization via `.PDFViewScaleChanged` so initial Fit-to-Width scaling and native macOS trackpad pinch-to-zoom stay synced with `DocumentViewModel.pdfZoomScale`, and manual zoom levels (`25%`–`400%`) persist across live Tectonic rebuilds.
  - Added a clickable live zoom percentage badge between the `-` and `+` buttons in the PDF preview header (click to reset back to Auto-Fit Width) along with **View → Zoom In PDF Preview (`⌥⌘+`)**, **Zoom Out PDF Preview (`⌥⌘-`)**, and **Zoom PDF Preview to Fit (`⌥⌘0`)** menu shortcuts.
  - Added AppKit `PDFView` hosting unit tests (`pdfPreviewZoomControlsDisableAutoScalesAndApplyScaleFactor`) verifying `autoScales` toggling, `scaleFactor` updates, reset-to-fit, and zoom bounds clamping.
- Bumped application version to `0.3.8` (Build `13`) across `AppMetadata` (`LaTeXaPApp.swift`), `scripts/package_app.sh`, Tauri desktop manifests, and documentation, and published updated macOS `.app` release archives (`LaTeXaP-v0.3.8-macOS.zip` and `LaTeXaP-macOS.zip`).

---

## [0.3.7] — 2026-12-14

### Added & Improved
- **Incremental Single-Pass Tectonic Compilation & Fast Draft Mode (macOS & Windows/Tauri)**:
  - Preserved intermediate `.aux`, `.bbl`, and `.toc` files across live edits (`--keep-intermediates`) and added preamble + cross-reference/citation structure fingerprinting to run single-pass `--only-cached --pass tex --reruns 0` builds on prose edits (2×–4× faster live rebuilds), with automatic full-pass fallback on cache misses or structural edits.
  - Added line-preserving **Fast Draft Mode** (**Draft** pill in the Live PDF Preview header) that injects `[draft]` into `\documentclass` on the same line to skip heavy figure rendering during rapid editing without shifting diagnostic or SyncTeX line numbers.
  - Eliminated per-compile figure byte-copying in Tauri via `-Z search-path` and added immediate child-process cancellation for superseded builds.
- **Zero-Base64 Binary PDF IPC, Lazy SyncTeX & Virtualized Double-Buffered Viewer**:
  - Replaced JSON Base64 PDF payloads and `atob()` decoding in Tauri with raw binary `ArrayBuffer` responses (`tauri::ipc::Response`) and lazy on-demand Rust-cached SyncTeX parsing.
  - Upgraded `PdfPreview.tsx` with `IntersectionObserver` viewport virtualization, flicker-free offscreen double-buffered canvas swapping, CSS layout/paint containment, and instant CSS zoom decoupled from `PDFDocumentProxy` reloading.
  - Optimized macOS native preview & typing responsiveness by loading `PDFDocument` once from background-read `Data`, deferring `SyncTeXParser` decompression until invoked, debouncing heavy `Expl3Linter` / preflight / spellcheck passes off `@MainActor`, and fingerprinting font/figure symlink staging.
- Bumped application version to `0.3.7` (Build `12`) across `AppMetadata` (`LaTeXaPApp.swift`), `scripts/package_app.sh`, Tauri desktop manifests, and documentation, and published updated macOS `.app` release archives (`LaTeXaP-v0.3.7-macOS.zip` and `LaTeXaP-macOS.zip`).

---

## [0.3.6] — 2026-12-08

### Added & Improved
- **Direct `.bib` Editor Tab Switcher & Structured Bibliography Management (macOS & Windows/Tauri)**:
  - Added an editor header tab switcher (`EditorBufferTarget` — `.tex` / `.bib`) allowing instant toggling between the main `.tex` manuscript and `references.bib` inside the main syntax-highlighted code editor.
  - Added a structured BibTeX Entry Editor (`BibEntryEditorSheetView` on macOS and structured form in `CitationPickerModal` on Tauri desktop) supporting entry types (`@article`, `@inproceedings`, `@book`, `@incollection`, `@techreport`, `@phdthesis`, `@mastersthesis`, `@misc`), one-click collision-safe **Auto Key** generation, and a live formatted BibTeX preview.
  - Added `BibliographyService.buildEntry`, `upsertEntry`, `deleteEntry`, and `duplicateEntry` (and matching desktop utilities in `desktop/src/utils/academic.ts`) with **New Entry**, **Edit**, **Duplicate**, and **Delete** controls in the BibTeX sidebar tab and Citation Picker popover.
- **Cursor-Anchored Clipboard Image Paste Figure Assistant**:
  - Added cursor-anchored clipboard image paste detection (`⌘V` / `Ctrl+V`) in the code editor to stage pasted PNG/JPEG images into `figures/` with customizable filenames and captions.
- Bumped application version to `0.3.6` (Build `11`) across `AppMetadata` (`LaTeXaPApp.swift`), `scripts/package_app.sh`, Tauri desktop manifests, and documentation, and published updated macOS `.app` release archives (`LaTeXaP-v0.3.6-macOS.zip` and `LaTeXaP-macOS.zip`).

---

## [0.3.5] — 2026-11-30

### Added & Improved
- **Curated Multi-Theme Code Editor Suite (macOS & Windows/Tauri)**:
  - Added 8 curated code editor themes (`EditorTheme` and `EditorColorPalette`) with tailored LaTeX3 (`expl3` / `xparse`), inline math, environment, parameter token, comment, gutter, active line, and ghost completion color palettes:
    - **Light Themes**: **Studio Light**, **Solarized Light**, and **Sepia Paper**.
    - **Dark Themes**: **Studio Dark**, **Dracula**, **Monokai Pro**, **Nord**, and **Solarized Dark**.
  - Updated the macOS editor header bar with a grouped **Light Themes / Dark Themes** dropdown picker and swatch indicator, added a 2-column visual theme selector grid with live preview in `EditorFontPopoverView`, and updated the **View → Editing Pane Theme** menu.
  - Added matching 8-theme support and `localStorage` persistence (`latexap.desktop.editorTheme`) to the CodeMirror 6 editor in the cross-platform Tauri desktop app (`desktop/`).
  - Persisted `editorTheme` (`LaTeXaP.editorTheme`) in `UserDefaults` with automatic two-way compatibility sync with `useLightEditorBackground`.
- Bumped application version to `0.3.5` (Build `10`) across `AppMetadata` (`LaTeXaPApp.swift`), `scripts/package_app.sh`, Tauri desktop manifests, and documentation, and published updated macOS `.app` release archives (`LaTeXaP-v0.3.5-macOS.zip` and `LaTeXaP-macOS.zip`).

---

## [0.3.4] — 2026-11-29

### Added & Fixed
- **Background GitHub Sync, Remote Updates Banner & Data-Safety Guards**:
  - Added lightweight, read-only background `git fetch` (`GitRepositoryService.fetchRemoteStatus`) triggered on app launch, every 90 seconds, and on app focus (`NSApplication.didBecomeActiveNotification`, debounced).
  - Added automatic fast-forward (`GitRepositoryService.fastForwardIfClean`) when the remote is ahead and the local workspace has no unsaved edits or unpushed commits, seamlessly reloading the active project.
  - Added a non-intrusive **Remote Updates** banner in `MainWorkspaceView` whenever the remote is ahead while local edits or commits exist, with a one-click **Pull & Sync** action.
  - Hardened **Save & Commit (`⌘S` / `⌥⌘S`)** to automatically reload `sourceText` and `managedBibContent` from disk (and recompile) when `pushWithRebaseRecovery` cleanly merges remote changes during a push.
  - Hardened **Sync Now (`⇧⌘G`)** to flush unsaved in-memory edits to disk before pulling so `git pull --rebase --autostash` preserves uncommitted work instead of overwriting it.
- **Material Design 3 App Icon**:
  - Replaced the previous glassmorphic icon with a clean, front-facing **Material Design 3** macOS app icon (`Resources/AppIcon-1024.png` and `Resources/AppIcon.icns`) featuring a layered Material paper sheet, Material Teal dog-ear fold, Material Indigo tonal background, and crisp classic serif `TeX` mark.
- **Include Compiled PDFs in GitHub Repository Commits**:
  - Fixed an issue where enabling **"Include compiled PDFs in commits"** updated `.gitignore` but did not copy the rendered PDF from Tectonic's build workspace into the repository project directory (`projects/<slug>/main.pdf`).
  - Added automatic PDF synchronization alongside the project's main `.tex` file on compilation, repository settings changes, custom commit popover preparation, and project commits (automatically compiling first if the `.tex` or `.bib` buffer changed since the last build).
  - Isolated `TectonicService` temporary workspaces and cleaned stale auxiliary files (`.aux`, `.bbl`, `.bcf`, `.blg`) between runs.
- **In-App Release Auto-Updater & One-Click Install**:
  - Extended `UpdateCheckerService` and `DocumentViewModel` to download, verify, extract, and install `.zip` release bundles from GitHub Releases (`downloadAndInstallUpdate`), with an optional **"Automatically Update to Latest Release"** toggle in the app/help menus, update alert suppression button, and toolbar update menu.
- Bumped application version to `0.3.4` (Build `9`) across `AppMetadata` (`LaTeXaPApp.swift`), `scripts/package_app.sh`, and documentation, and published updated macOS `.app` release archives (`LaTeXaP-v0.3.4-macOS.zip` and `LaTeXaP-macOS.zip`).

---

## [0.3.3] — 2026-11-28

### Added & Improved
- **Overleaf-Style Minimal Blank Document (`⌘N`)**:
  - Added `LaTeXCatalog.blankTemplate` (`minimal-blank`) featuring a clean default `article` document with `graphicx`, `\title{Untitled Document}`, `\author{Author}`, `\date{\today}`, `\maketitle`, and `\section{Introduction}`.
  - Added **File → New Blank Document (`⌘N`)**, a top navigation toolbar **New** split button/menu, a **New Blank Document** action in the **Templates** sidebar tab, optional title-free creation in the **Academic Paper Setup Wizard (`⇧⌘N`)** (without injecting `biblatex`), and made **Minimal Blank Document** the default starter template when creating a new project in a connected GitHub repository.
- **Alias `\emph` to `\textit` (`\let\emph\textit`)**:
  - Added `isEmphAliasToTextitEnabled` and `toggleEmphToTextitAlias(_:)` in `DocumentViewModel` to cleanly insert or remove `\let\emph\textit` in the document preamble before `\begin{document}`.
  - Added a **Command Aliases** section in the **Fonts & Typography** sidebar tab (`Add Alias` / `Remove`), an **Alias `\emph` to `\textit` (`\let\emph\textit`)** toggle in the **Typeset & LaTeX3** menu, an `alias-emph-textit` snippet in `LaTeXCatalog.snippets`, and `\textit`, `\let\emph\textit`, and dynamic `\let` alias parsing (`\emph → \textit`) in `LaTeXAutoCompleteEngine`.
- Bumped application version to `0.3.3` (Build `8`) across `AppMetadata` (`LaTeXaPApp.swift`), `scripts/package_app.sh`, and documentation, and published updated macOS `.app` release archives (`LaTeXaP-v0.3.3-macOS.zip` and `LaTeXaP-macOS.zip`).

---

## [0.3.2] — 2026-11-17

### Added & Improved
- **Clear Active State for Auto-Compile ("Automatically compile PDF as you type")**:
  - Replaced the toolbar toggle with a high-contrast `Auto-Compile: ON / OFF` capsule button (`autoCompileToolbarButton`) featuring a live green status dot, green `bolt.fill` icon, and green-bordered capsule when active.
  - Added a matching interactive **Auto-Compile Active / Paused** status badge in the **Live PDF Preview** header bar and persisted `autoCompileEnabled` in `UserDefaults`, automatically triggering compilation when re-enabled.
- **Editing Pane Light & Dark Theme Switcher**:
  - Added a non-wrapping **☀️ Light | 🌙 Dark** segmented pill control (`editorThemeSegmentedControl`) directly in the LaTeX editing pane header bar, a dedicated **Light Theme / Dark Theme** selector and live-themed preview inside the **Editor Typography** popover (`EditorFontPopoverView`), and **View → Editing Pane Theme** menu controls, persisted via `UserDefaults`.
- Bumped application version to `0.3.2` (Build `7`) across `AppMetadata` (`LaTeXaPApp.swift`), `scripts/package_app.sh`, and documentation, and published updated macOS `.app` release archives (`LaTeXaP-v0.3.2-macOS.zip` and `LaTeXaP-macOS.zip`).

---

## [0.3.1] — 2026-11-17

### Changed
- Bumped application version to `0.3.1` (Build `6`) across `AppMetadata` (`LaTeXaPApp.swift`), `scripts/package_app.sh`, and documentation, and published updated macOS `.app` release archives (`LaTeXaP-v0.3.1-macOS.zip` and `LaTeXaP-macOS.zip`).

---

## [0.3.0] — 2026-11-17

### Added — GitHub Repository Multi-Project Storage
- **GitHub Repository Connection & Onboarding (`⇧⌘G`)**:
  - Added `GitHubWorkspaceSetupSheetView`, `GitHubAPIService`, and `GitKeychainService` (`GitCredentialStore`) supporting **GitHub CLI (`gh`)**, **Personal Access Tokens** stored in **macOS Keychain** (`com.latexap.studio.github`), and **SSH (`~/.ssh`)**.
  - Added existing repository browsing, one-click new private/public repository creation on GitHub, repository switching, disconnect with optional local clone deletion, and discovery/import of loose `.tex` files in existing repositories.
- **Multi-Project Repository Layout (`projects/<slug>/`)**:
  - Added `GitHubWorkspaceModels` (`GitHubRepoConnection`, `GitHubWorkspaceManifest`, `AcademicProjectDescriptor`, `GitSyncState`, `GitHubWorkspaceValidator`) and the `GitRepositoryService` actor managing local clones in `~/Library/Application Support/LaTeXaP/Repositories/`.
  - Isolated each project under `projects/<slug>/` with `project.json`, `main.tex`, `references.bib`, and `figures/`, coordinated by `.latexap-workspace.json` and an automatic LaTeX `.gitignore` (excluding build intermediates and, by default, `*.pdf`, toggleable via `includePDFsInCommits`).
  - Added `NewRepoProjectSheetView` and a sidebar repository/project header strip (`MainWorkspaceView`) + `GitHub` menu (`LaTeXaPApp`) for creating, switching (with dirty-state save/discard prompt), and deleting projects.
- **Quick Save & Commit (`⌘S`) and Custom Commit Popover (`⌥⌘S`)**:
  - Updated `⌘S` (`DocumentViewModel.saveDocument`) when inside a repository project to save `main.tex`, `references.bib`, and `figures/` and create a scoped Git commit with default message `Update <Project Name> — YYYY-MM-DD HH:mm`, pushing asynchronously when `autoPushOnSave` is enabled or queuing locally as `.offlinePendingPush` when offline.
  - Added **Save & Commit with Message... (`⌥⌘S`)** (`CommitSavePopoverView`) showing scoped changed files (`git status --porcelain=v1 -uall`), quick commit prefixes (`Draft:`, `Revisions:`, `Citations:`, `Figures:`, `Final:`), editable commit message with default timestamped fallback, and an immediate push toggle.
- **Per-Project Commit History & Version Restore (`⌥⌘H`)**:
  - Added `ProjectHistorySheetView` displaying commits filtered to `projects/<slug>/` (`Pushed` / `Local` status), file snapshot and commit diff previews (`fileContentAtCommit`, `commitDiff`), and non-destructive version restore (`restoreProjectToCommit`) creating a new forward commit.
- **Conflict Recovery & Sync**:
  - Added automatic `fetch` + `pull --rebase --autostash` recovery on non-fast-forward pushes, paused Tectonic auto-compilation during unresolved conflicts, and guided conflict resolution (`resolveConflict`) with **Keep Both Copies** (writing binary-safe `<stem>-remote.<ext>` backups), **Keep My Local Version**, or **Use GitHub Version**, plus automatic `.latexap-workspace.json` project-list merging.

### Security & Hardening
- Stored Personal Access Tokens exclusively in macOS Keychain (`kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`) and injected HTTPS credentials via ephemeral `0700` `GIT_ASKPASS` helper scripts (`GIT_TERMINAL_PROMPT=0`) removed in `defer`, with token redaction across `stderr`, `stdout`, and HTTP error messages (`redactSensitiveToken`).
- Restricted remote URLs to GitHub HTTPS (port `443` only) and `git@github.com:<owner>/<repo>.git` SSH remotes while disabling dangerous Git transports (`-c protocol.file.allow=never`, blocking `file://`, `ext::`, `fd::`, `http://`), and enforced `GitHubAPIService` 2 MB response caps and `https://api.github.com` / `github.com` redirect allowlisting.
- Enforced strict branch, commit SHA, project slug, and `validatedProjectRelativeFile` checks, `50 MB` per-file pre-commit limits, and symlink-free path containment across `projects/`, `project.json`, `mainTexFile`, `bibFile`, `createProject(copyFiguresFrom:)`, and conflict backup writes.

### Fixed
- Checked `git status --porcelain=v1 -uall` prior to bumping `updatedAt` timestamps in `project.json` and `.latexap-workspace.json` so repeated `⌘S` saves without file edits no longer produce metadata-only commits.
- Drained `stdout` and `stderr` pipes concurrently in `GitRepositoryService.runGitRaw` to avoid pipe-buffer deadlocks on large diffs and file snapshots.
- Cleared stale `activeProject`, `currentFileURL`, and dirty state consistently across `applyPaperSetupWizard`, empty-repository connections, project deletion, and repository disconnection.
- Updated `AppMetadata` in `LaTeXaPApp` to `0.3.0` (Build `5`).

---

## [0.2.0] — 2026-11-16

### Added — Academic Paper Authoring Suite
- **Smart Citations & `.bib` Management (`⇧⌘K`)**:
  - Added CrossRef title/author/keyword search, ISBN/URL lookup, and `.bib` file import (file picker & drag-and-drop) via `BibliographyService`, with `references.bib` staging inside `TectonicService`.
  - Added **Quick Citation Picker (`⇧⌘K`)** (`CitationPickerPopoverView`) and upgraded BibTeX sidebar with `Uncited` badges, citation mode selection (`\cite`, `\parencite`, `\textcite`, `\autocite`, `\footcite`) + optional page locators, and a 1-click Bibliography Style switcher (`APA`, `IEEE`, `ACM`, `MLA`, `Chicago`, `Nature`).
- **Plain-English Error Demystifier & Academic Pre-Flight Linter**:
  - Added `ContextSuggestionsEngine.demystify(...)` mapping common TeX/LaTeX errors to plain-English explanations and **1-Click Auto-Fix** actions (`AcademicFixOperation`).
  - Added `AcademicPreflightService` & `PreflightChecklistView` checking unresolved `\cite`/`\ref` keys, uncited `.bib` entries, missing or absolute figure paths, typography hygiene, and budget targets.
- **Academic Starter Templates & Paper Setup Wizard (`⇧⌘N`)**:
  - Added 7 academic templates in `LaTeXCatalog.templates`: APA 7th Ed. Student Paper, IEEE Conference Paper, ACM Computing Article, MLA Humanities Essay, STEM Lab Report (`siunitx` + `booktabs`), University Thesis, and Beamer Presentation Slides.
  - Added **Paper Setup Wizard (`⇧⌘N`)** (`PaperWizardSheetView`) for metadata, paper size, font size, double-spacing (`setspace`), and Anonymized Blind Review (`lineno`).
- **Interactive Spreadsheet Table Grid, `pgfplots` Chart Builder & Relative Figure Assistant**:
  - Upgraded `VisualToolsSheetView` with a 2D editable **Spreadsheet Grid** (`L`/`C`/`R` column alignments, bold headers -> `booktabs`), a **CSV → `pgfplots`** chart builder (`Line`, `Bar`, `Scatter`), equation templates, and undo-preserving exact-caret insertion (`EditorInsertionRequest`).
  - Added `FigureAssistantSheetView` & `AcademicToolsGenerator` copying dropped/selected images into relative `figures/` folders (with `TempFigures` staging for unsaved documents) and generating single or side-by-side (`subcaption`) figure blocks.
- **Rubric Word/Page Budgets, LaTeX-Aware Prose Spellcheck (`⌥⌘;`) & Submission `.zip` Export (`⌥⇧⌘E`)**:
  - Added `AcademicDocumentStats` (prose-only, abstract, reference, figure, table, and page counts) and `RubricTargetsPopoverView` with configurable word/abstract/page budgets and **Student Mode** (hiding `expl3` metrics).
  - Added `LaTeXSpellCheckService` (prose-masked `NSSpellChecker` ignoring preamble, commands, math, comments, and `expl3`) with editor underlines and context-menu replacement suggestions.
  - Added `SubmissionExportService` (`⌥⇧⌘E`) packaging `.tex`, `\input` files, `.bib`, relative `figures/`, and custom fonts into a clean `.zip` archive with pre-flight verification and Finder reveal.

### Security & Hardening
- Enforced finite coordinate/data validation in `PGFPlots` chart generation, TeX metacharacter sanitization across CrossRef/BibTeX/`\bibitem`/Wizard/Table/Figure inputs, 2 MB network response caps + HTTPS URL validation, and isolated Tectonic verification workspaces with symlink/path-traversal guards for `figures/` and `.zip` bundling.

---

## [0.1.2] — 2026-11-16

### Added
- **Custom Fonts & Font Manager (`⇧⌘F`)**:
  - Added a dedicated **Font Manager** sheet (toolbar **Fonts** button, `⇧⌘F`, and **View → Manage Fonts...**) plus a quick-access **Fonts** tab in the left sidebar.
  - Added support for importing `.ttf`, `.otf`, and `.ttc` font files via file picker (**View → Add Custom Font...**) or drag-and-drop, validated with CoreText and stored non-invasively in `~/Library/Application Support/LaTeXaP/Fonts/` with an atomic `fonts.json` manifest.
  - Added live interactive specimen preview (editable sample text, `10–36 pt` size slider, Light/Dark preview surface), font renaming, and reference-aware deletion confirmation.
- **XeTeX (`fontspec`) & CTAN Font Presets**:
  - Added one-click document preamble insertion for `\setmainfont`, `\setsansfont`, `\setmonofont`, and `\newfontfamily\<cmd>` for both imported custom fonts and macOS system fonts.
  - Added `fontspec` and curated CTAN font presets (`libertinus`, `ebgaramond`, `fira`, `plex`, `lmodern`, `tgpagella`) to `LaTeXCatalog`, plus `fontspec` brace-argument autocomplete in `LaTeXAutoCompleteEngine`.
  - Updated `TectonicService` to stage managed font files and inject `OPENTYPEFONTS`, `TTFONTS`, and `OSFONTDIR` into the compilation environment.
- **Code Editor Typography Picker**:
  - Added an **Editor Font** popover in the editor header bar (and **Editor Font** scope in Font Manager + **View → Reset Editor Font to Default**) to customize the code editor font family and size (`10–24 pt`), persisted via `UserDefaults`.

### Security & Hardening
- Enforced regular-file checks (no symlinks), a `64 MB` import size cap, SHA-256 duplicate detection, and path-containment validation on `fonts.json` and managed font files.
- Added strict TeX argument and command-name sanitization (`sanitizeTeXArgument`, `sanitizeCustomCommandName`) to prevent LaTeX/macro injection when inserting `fontspec` declarations or autocomplete items.
- Hardened `TectonicService` font environment injection and symlink staging to ignore invalid/control-character paths and non-regular font files.

### Fixed
- Updated `LaTeXCodeEditorView` inline ghost-text completion rendering and `acceptCompletion` re-highlighting to respect the active editor font family and `editorFontSize`.

---

## [0.1.1] — 2026-11-16

### Added
- Non-intrusive background GitHub release update check with toolbar pill.
- Application version and build metadata in the Help menu and About panel.
- Self-contained release packaging script (`scripts/package_app.sh`) embedding the standalone Tectonic binary and ad-hoc deep code signing.
