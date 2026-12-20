> **LaTeXaP Documentation**  
> [🏠 Main README](../README.md) · [**📚 Docs Home**](README.md) · [⚡ Quick Start](quick-start-guide.md) · [📖 How to Use](how-to-use.md) · [🧩 Functions Reference](features-and-functions-reference.md) · [⌨️ Shortcuts & LaTeX Guide](keyboard-shortcuts-and-latex-guide.md) · [📝 Changelog](../CHANGELOG.md)  
> **Specs:** [Academic Arch](academic-suite-architecture.md) · [Academic UX](academic-suite-ux.md) · [Fonts Arch](custom-fonts-architecture.md) · [Fonts UX](custom-fonts-ux.md) · [GitHub Arch](github-repo-storage-architecture.md) · [GitHub UX](github-repo-storage-ux.md)

---

# LaTeXaP Documentation Hub

Welcome to the official documentation for **LaTeXaP** (`v0.6.1`), a native **macOS** (`Swift 6` + `SwiftUI` + `AppKit`) and **Windows 10/11** (`Tauri v2` + `Rust` + `React`) LaTeX & LaTeX3 (`expl3` + `xparse`) authoring studio powered by an embedded **Tectonic (`XeTeX`)** typesetting engine.

Zero external TeX Live, MacTeX, or MiKTeX installation is required—Tectonic is bundled inside the application and automatically downloads and caches CTAN packages on demand.

---

## 1. User Guides & Reference Manuals

| Document | Audience | What It Covers |
| :--- | :--- | :--- |
| **[⚡ Quick Start Guide](quick-start-guide.md)** | New users & students | Install LaTeXaP in under a minute, tour the 5-tab Microsoft Office–style Ribbon Bar, generate a paper with the Academic Paper Wizard, compile live with bidirectional SyncTeX, insert math/tables/citations, connect GitHub, and export your first PDF or `.zip` bundle. |
| **[📖 How to Use LaTeXaP](how-to-use.md)** | Everyday writers & researchers | Task-by-task manual explaining how to use every workflow: Ribbon navigation, `.tex`/`.bib` dual-buffer editing, single- vs. multi-line equations, visual `booktabs` tables & `pgfplots` charts, Figure Assistant & clipboard image paste, CrossRef/DOI/arXiv citations, custom `fontspec` fonts, GitHub multi-project sync, error demystification, and rubric budgets. |
| **[🧩 Functions & Features Reference](features-and-functions-reference.md)** | Power users & contributors | Complete reference of **every UI control** (all 5 Ribbon tabs, 6 sidebar tabs, popovers, sheets, and status bar controls) **and every internal service & ViewModel function** across `Sources/LaTeXaP/` (Swift) and `desktop/` (Rust + TypeScript). |
| **[⌨️ Keyboard Shortcuts & LaTeX Guide](keyboard-shortcuts-and-latex-guide.md)** | All users | Side-by-side macOS (`⌘`) and Windows (`Ctrl`) keyboard shortcuts, menu bar reference, common LaTeX math/table/figure patterns (`equation` vs. `align`), and an `expl3` / `xparse` programming cheat sheet. |
| **[📝 Changelog](../CHANGELOG.md)** | All users | Version-by-version release history from `v0.1.0` through `v0.6.1`. |

---

## 2. Engineering & UX Design Specifications

| Specification | Scope |
| :--- | :--- |
| **[Academic Paper Authoring Suite — Architecture](academic-suite-architecture.md)** | System design for CrossRef/DOI/arXiv citation lookup, structured BibTeX management, Plain-English Error Demystifier, Academic Pre-Flight Linter, 2D Spreadsheet Table & `pgfplots` Chart generators, prose-masked spellcheck, and submission `.zip` export. |
| **[Academic Paper Authoring Suite — UX & Accessibility](academic-suite-ux.md)** | User flows, progressive disclosure, Student Mode, keyboard focus management, and VoiceOver accessibility for academic authoring tools. |
| **[Custom Fonts — Architecture](custom-fonts-architecture.md)** | Dual-target font system: managed `.ttf`/`.otf`/`.ttc` library in `~/Library/Application Support/LaTeXaP/Fonts/`, XeTeX `fontspec` preamble injection, Tectonic font environment staging, CTAN font presets, and code editor typography. |
| **[Custom Fonts — UX Specification](custom-fonts-ux.md)** | Font Manager sheet layout, live specimen previews, reference-aware deletion guards, and Editor Font / Multi-Theme picker UX. |
| **[GitHub Multi-Project Storage — Architecture](github-repo-storage-architecture.md)** | Isolated `projects/<slug>/` multi-project repository layout, `.latexap-workspace.json` manifest, `GitRepositoryService` actor, Keychain/`gh`/SSH authentication, background fetch & fast-forward, `--autostash` rebase recovery, and security validation. |
| **[GitHub Multi-Project Storage — UX Plan](github-repo-storage-ux.md)** | Save-to-commit (`⌘S`) vs. custom commit (`⌥⌘S`) mental model, per-project commit history with binary PDF snapshot preview (`⌥⌘H`), remote update banners, and guided merge conflict resolution. |

---

## 3. High-Level System Architecture

```mermaid
flowchart TB
    subgraph UI["Workspace UI Layer (SwiftUI + AppKit / Tauri React)"]
        Ribbon["RibbonToolbarView (5 Tabs: Home, Insert, Design, Review & GitHub, View)"]
        Sidebar["Navigation Sidebar (Project Switcher + Outline, Packages, Fonts, BibTeX, LaTeX3, Templates)"]
        Editor["LaTeXCodeEditorView (NSTextView / CodeMirror 6 • .tex & .bib Buffers • 8 Themes)"]
        Preview["PDFPreviewContainer (PDFKit / Virtualized PDF.js • Bidirectional SyncTeX • Zoom)"]
        Drawer["DiagnosticsDrawerView (Demystified Errors, Pre-Flight Checklist, Context Advice, TeX Log)"]
        Sheets["Focused Sheets & Popovers (Paper Wizard, Visual Tools, Figure Assistant, Citations, Fonts, History)"]
    end

    subgraph VM["Coordination & State Layer"]
        DVM["DocumentViewModel (@MainActor ObservableObject / React App State)"]
    end

    subgraph Services["Core Domain & Infrastructure Services"]
        Tectonic["TectonicService (Actor • Incremental 1-Pass XeTeX + Fast Draft)"]
        SyncTeX["SyncTeXParser (Lazy Forward & Backward Coordinate Index)"]
        Bib["BibliographyService (CrossRef, DOI, arXiv, ISBN & BibTeX CRUD)"]
        Linter["Expl3Linter + ContextSuggestionsEngine + AcademicPreflightService"]
        Spell["LaTeXSpellCheckService (Prose-Masked Spellchecker)"]
        Tools["AcademicToolsGenerator (Booktabs Grid, CSV & pgfplots)"]
        Fonts["FontLibraryService (Custom .ttf/.otf/.ttc & fontspec)"]
        Git["GitRepositoryService + GitHubAPIService + GitKeychainService"]
        Export["SubmissionExportService (.zip Bundle) + UpdateCheckerService"]
    end

    Ribbon --> DVM
    Sidebar --> DVM
    Editor <--> DVM
    Preview <--> DVM
    Drawer --> DVM
    Sheets <--> DVM

    DVM --> Tectonic
    DVM --> SyncTeX
    DVM --> Bib
    DVM --> Linter
    DVM --> Spell
    DVM --> Tools
    DVM --> Fonts
    DVM --> Git
    DVM --> Export
```

---

## 4. Repository Directory Map

```text
LaTeXaP/
├── Package.swift                      # Swift 6 Package Manager manifest (macOS 14.0+)
├── Sources/LaTeXaP/
│   ├── LaTeXaPApp.swift               # App entry point, AppMetadata, macOS menu bar & shortcuts
│   ├── Models/                        # Academic, Font, GitHub Workspace, LaTeX & Template models
│   ├── ViewModels/
│   │   └── DocumentViewModel.swift    # Central state, live compile orchestration & user actions
│   ├── Views/                         # RibbonToolbarView, MainWorkspaceView, Editor, PDF & Sheets
│   └── Services/                      # Tectonic, SyncTeX, BibTeX, Git, Fonts, Linter, Export, Updater
├── Tests/LaTeXaPTests/
│   └── LaTeXaPTests.swift             # 36 end-to-end & unit test suites
├── desktop/                           # Cross-platform Windows 10/11 (x64) Tauri v2 Desktop Studio
│   ├── src/                           # React 19 + CodeMirror 6 + virtualized PDF.js UI
│   └── src-tauri/                     # Rust backend (Tectonic runner, SyncTeX, Git, Keyring, Zip)
├── scripts/
│   └── package_app.sh                 # Builds, bundles embedded Tectonic, signs & zips LaTeXaP.app
└── docs/                              # User guides, function references, UX & architecture specs
```
