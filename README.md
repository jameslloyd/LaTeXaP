> **LaTeXaP Documentation**  
> [**🏠 Main README**](README.md) · [📚 Docs Home](docs/README.md) · [⚡ Quick Start](docs/quick-start-guide.md) · [📖 How to Use](docs/how-to-use.md) · [🧩 Functions Reference](docs/features-and-functions-reference.md) · [⌨️ Shortcuts & LaTeX Guide](docs/keyboard-shortcuts-and-latex-guide.md) · [📝 Changelog](CHANGELOG.md)  
> **Specs:** [Academic Arch](docs/academic-suite-architecture.md) · [Academic UX](docs/academic-suite-ux.md) · [Fonts Arch](docs/custom-fonts-architecture.md) · [Fonts UX](docs/custom-fonts-ux.md) · [GitHub Arch](docs/github-repo-storage-architecture.md) · [GitHub UX](docs/github-repo-storage-ux.md)

---

<p align="center">
  <img src="Resources/AppIcon-1024.png" width="136" alt="LaTeXaP Icon" />
</p>

<h1 align="center">LaTeXaP — Modern macOS LaTeX3 Studio</h1>

<p align="center">
  <strong>Native Swift &amp; SwiftUI Studio for Authoring LaTeX3 (<code>expl3</code> + <code>xparse</code>) Documents with Live Tectonic Rendering &amp; Bidirectional SyncTeX</strong><br/>
  <sub>Latest Release: <strong>v0.6.2</strong> (Build 22) • macOS 14.0+ &amp; Windows 10/11 (x64) • Embedded Tectonic 0.17.0</sub>
</p>

<p align="center">
  <a href="https://github.com/jameslloyd/LaTeXaP/releases/latest">
    <img src="https://img.shields.io/github/v/release/jameslloyd/LaTeXaP?color=3949AB&label=release" alt="Latest Release" />
  </a>
  <a href="https://github.com/jameslloyd/LaTeXaP/releases">
    <img src="https://img.shields.io/github/downloads/jameslloyd/LaTeXaP/total?color=00897B" alt="Total Downloads" />
  </a>
  <a href="https://github.com/jameslloyd/LaTeXaP/actions/workflows/windows-release.yml">
    <img src="https://github.com/jameslloyd/LaTeXaP/actions/workflows/windows-release.yml/badge.svg" alt="Windows Build" />
  </a>
  <img src="https://img.shields.io/badge/macOS-14.0%2B-000000?logo=apple&logoColor=white" alt="macOS 14.0+" />
  <img src="https://img.shields.io/badge/Windows-10%2F11%20x64-0078D6?logo=windows&logoColor=white" alt="Windows 10/11 x64" />
  <img src="https://img.shields.io/badge/Tectonic-0.17.0-00897B?logo=latex&logoColor=white" alt="Embedded Tectonic 0.17.0" />
  <a href="https://github.com/jameslloyd/LaTeXaP/stargazers">
    <img src="https://img.shields.io/github/stars/jameslloyd/LaTeXaP?style=flat" alt="GitHub Stars" />
  </a>
</p>

<p align="center">
  <a href="#quick-install"><strong>⚡ Quick Install (macOS Terminal)</strong></a> •
  <a href="#windows-install"><strong>🪟 Windows Installer</strong></a> •
  <a href="docs/quick-start-guide.md"><strong>Quick Start Guide</strong></a> •
  <a href="docs/how-to-use.md"><strong>How to Use</strong></a> •
  <a href="docs/features-and-functions-reference.md"><strong>Functions Reference</strong></a> •
  <a href="CHANGELOG.md"><strong>Changelog</strong></a>
</p>

---


## Screenshots

### 1. LaTeX3 (`expl3` + `xparse`) Workspace, Structure Outline & Context Suggestions
![LaTeX3 Studio Workspace](docs/screenshots/01-latex3-studio-workspace.png)

### 2. Two-Column Academic Research Article & CTAN Package Browser
![Academic Research Article and CTAN Package Browser](docs/screenshots/02-academic-paper-and-packages.png)

### 3. Python & Scientific Computing in LaTeX3 + Snippet Library
![Python and Scientific Computing in LaTeX3](docs/screenshots/03-python-scientific-and-snippets.png)

---

## Key Features

1. **Real-Time Incremental LaTeX3 (`expl3` & `xparse`) Compilation (`v0.3.7`)**
   - Uses an embedded **Tectonic** engine (`XeTeX` + `LaTeX3` programming layer) with debounced live compilation, persistent `.aux`/`.bbl` reuse, automatic single-pass `--only-cached --pass tex --reruns 0` prose rebuilds, and a line-preserving **Fast Draft** toggle.
   - Zero TeX Live setup required: Tectonic automatically fetches and caches any missing CTAN packages (`siunitx`, `mathtools`, `tikz`, `booktabs`, `cleveref`, `pythonhighlight`, etc.) on demand.

2. **Microsoft Office–Style Collapsible Ribbon Bar, Split-Pane Editor & PDF Preview (`v0.4.0`)**
   - **5-Tab Collapsible Ribbon Bar (`RibbonToolbarView`)**: Organizes workspace actions into **Home** (*File*, *Typeset*, *Quick Insert*, *Editing*), **Insert** (*Mathematics & Data*, *Media & Citations*, *Structure & LaTeX3*), **Design** (*Document Typography*, *Editor Appearance*), **Review & GitHub** (*Proofing & Quality*, *GitHub Version Control*), and **View** (*Workspace Panels*, *Editor Buffer*, *PDF Preview Zoom*)—eliminating duplicate controls across pane headers, sidebar cards, and toolbars, with a classic bottom-right Office status-bar zoom stepper.
   - **Editor Pane Find & Replace (`⌘F` / `⌥⌘F`)**: Inline Find & Replace bar for both `.tex` and `.bib` buffers with Match Case (`Aa`), LaTeX-aware Whole Word (`Word`), Regular Expressions (`.*` with `$1` capture groups while preserving LaTeX backslashes), live match highlighting, and single-step undoable **Replace** / **Replace All**.
   - **Syntax-Highlighted Editor (`NSTextView`)**: Custom highlighting for `expl3` namespaces (`\module_func:Npn`, `\l_tmpa_tl`, `\ExplSyntaxOn`, `\NewDocumentCommand`, `\keys_define:nn`), standard LaTeX commands, environments, inline math, macro tokens (`#1`, `##1`), and comments.
   - **Real-Time Line Auto-Completion**: Floating completion popup + inline ghost text for `expl3`/`xparse` commands, full `\begin{...}...\end{...}` environment expansion, `\usepackage{...}` catalog completion, and dynamic indexing of user-defined macros in the current document.
   - **Line Number & Diagnostic Gutter**: Displays line numbers, active cursor row, and inline red/amber markers for compilation errors and warnings.
   - **Bidirectional SyncTeX (`SyncTeXParser`)**:
     - **Backward Sync (PDF → Editor)**: **⌘-Click** (or double-click) anywhere in the rendered PDF preview to jump directly to the corresponding line in the `.tex` editor.
     - **Forward Sync (Editor → PDF) & Follow Cursor (`v0.5.0`)**: Click **Sync PDF** (`⇧⌘J`) for a one-shot jump, or enable **Follow Cursor** (`⌥⌘J` / `Ctrl+Alt+J`) in the PDF header or **Home → Typeset** ribbon so moving the editor cursor automatically jumps and highlights the exact corresponding point on the rendered PDF page.
   - **Interactive PDF Zoom & Auto-Fit (`v0.3.8`)**: Zoom between `25%` and `400%` via the PDF header controls (`⌥⌘+` / `⌥⌘-`) or native trackpad pinch-to-zoom, view the live zoom percentage badge, and click the percentage badge (or press `⌥⌘0`) to snap back to Fit-to-Width—with manual zoom preserved across live Tectonic rebuilds.

3. **Diagnostics, Full TeX Transcript & Context Suggestions Drawer**
   - **Diagnostics**: Structured parser extracts line-accurate LaTeX/Tectonic errors and warnings; click any diagnostic to jump to the offending line.
   - **Full TeX Transcript**: Inspect the complete `.log` output.
   - **Context Suggestions**: Region-aware guidance that adapts to where your cursor is (`Empty Document — Getting Started`, `Document Preamble`, `LaTeX3 Programming Block (\ExplSyntaxOn)`, or active `\begin{...}` environments) with one-click code & package insertion.

4. **Academic Paper Authoring Suite (`v0.2.0`) & Starter Templates**
   - **Academic Templates & Paper Setup Wizard (`⇧⌘N`)**: Ready-to-compile templates for **APA 7th Ed.**, **IEEE Conference**, **ACM Article**, **MLA Essay**, **STEM Lab Report**, **University Thesis**, and **Beamer Slides** (plus LaTeX3 `expl3`/`xparse`, Python scientific computing, and TikZ starters). Configure Title, Author, Institution, Course/Venue, Paper Size, Double-Spacing, and **Anonymized Blind Review** (`lineno`) via the Paper Setup Wizard.
   - **Smart Citations & `.bib` Editing / Management (`⇧⌘K` & `v0.3.6`)**: Search **CrossRef** by title/author/keyword or fetch by **DOI / arXiv / ISBN**, toggle the main code editor directly between your `.tex` manuscript and `references.bib`, create/edit/duplicate/delete BibTeX entries with a structured form (`BibEntryEditorSheetView`) and automatic collision-safe citation key generation, drag-and-drop `.bib` files, switch bibliography styles (`APA`, `IEEE`, `ACM`, `MLA`, `Chicago`, `Nature`), and insert `\cite`, `\parencite`, `\textcite`, `\autocite`, or `\footcite` with optional page locators.
   - **Plain-English Error Demystifier & Pre-Flight Checklist**: Translates common TeX errors into student-friendly cards with **1-Click Auto-Fix** actions, and checks unresolved `\cite`/`\ref` keys, uncited `.bib` entries, missing/absolute figure paths, and typography hygiene before submission.
   - **Visual Spreadsheet Table, `pgfplots` Chart & Relative Figure Assistant**: Build `booktabs` tables in a 2D editable grid or CSV mode, generate `pgfplots` line/bar/scatter charts from CSV data, and import/drop images into relative `figures/` folders with single or side-by-side (`subcaption`) layouts.
   - **Rubric Word/Page Budgets, UK English Prose Spell Checker (`⇧⌘;` / `⌥⌘;`) & Submission `.zip` Export (`⌥⇧⌘E`)**: Track prose-only, abstract, and page budgets from the status bar (with optional **Student Mode**), check LaTeX-masked prose against **English (UK)** (`en_GB`) orthography with US→UK suggestion prioritization and a custom learned-word dictionary, and bundle `.tex`, `.bib`, `figures/`, and fonts into a clean `.zip` archive.

5. **GitHub Repository Multi-Project Storage (`v0.3.0` – `v0.3.4`)**
   - **Connect & Manage GitHub Repositories (`⇧⌘G`)**: Connect an existing GitHub repository or create a new one directly in LaTeXaP using **GitHub CLI (`gh`)**, a **Personal Access Token** stored securely in **macOS Keychain**, or **SSH (`~/.ssh`)**.
   - **Multi-Project Layout (`projects/<slug>/`)**: Organize multiple independent papers, lab reports, and theses inside one repository—each isolated in `projects/<slug>/` with its own `main.tex`, `references.bib`, `figures/`, and `project.json`, coordinated by `.latexap-workspace.json` and a LaTeX `.gitignore` (with optional **"Include compiled PDFs in commits"** and auto-discovery/import of existing `.tex` files).
   - **On-Device AI Commit Suggestion Dialog (`⌘S` / `⌥⌘S` on Apple Silicon Macs, `v0.5.0`)**: Saving changes in a connected GitHub project analyzes your modified LaTeX `\section` headings, new BibTeX entries, citations, figures, and math equations and pops up the **Commit Suggestion Dialog** pre-filled with a clear, editable commit message generated locally on Apple Silicon Metal GPU (`llama.cpp` GGUF presets **Qwen 2.5 1.5B**, **Qwen 2.5 0.5B**, or **Qwen 3 0.6B**, zero-download local **Ollama** reuse on `127.0.0.1:11434`, or instant **LaTeX Diff Analyzer**)—making every commit snapshot easy to identify later in **History (`⌥⌘H`)**. Uncheck *"Suggest commit message dialog on Save (⌘S)"* anytime if you prefer silent timestamped `⌘S` saves.
   - **Automatic Background Sync & Direct-Repo Safety (`v0.3.4`)**: Periodically fetches remote refs on launch, every 90 seconds, and on app focus—automatically fast-forwarding when your working tree is clean, or showing a non-intrusive **Remote Updates** banner with one-click **Pull & Sync** when you have unsaved edits or local commits. Unsaved edits are preserved via `--autostash` during manual sync, and clean rebases during save-and-push automatically reload merged remote edits into the editor.
   - **Per-Project Commit History & Version Restore (`⌥⌘H`)**: Browse commits scoped to the active project, preview historical `.tex`/`.bib` snapshots, rendered `main.pdf` snapshots (`v0.3.8.1`), or diffs, and restore any prior version via a safe forward commit that keeps full history intact.
   - **Guided Conflict Recovery**: Pauses compilation on merge conflicts and lets you resolve per-file or keep both versions (`Keep Both Copies`, `Keep My Local Version`, or `Use GitHub Version`).

6. **Custom Fonts & Editor Typography (`v0.1.2`)**
   - **Font Manager (`⇧⌘F`) & Fonts Sidebar Tab**: Import local `.ttf`, `.otf`, and `.ttc` font files (via **View → Add Custom Font...**, **Add Font...**, or drag-and-drop), preview live customizable specimens (`10–36 pt`, Light/Dark surface), rename, and safely remove managed fonts with reference-aware confirmation.
   - **XeTeX (`fontspec`) & CTAN Font Presets**: Apply custom fonts or macOS system fonts directly to your document's **Main** (`\setmainfont`), **Sans** (`\setsansfont`), **Mono** (`\setmonofont`), or named **`\newfontfamily`** preamble roles, or insert one-click CTAN font packages (`libertinus`, `ebgaramond`, `fira`, `plex`, `lmodern`, `tgpagella`). Managed fonts are stored non-invasively in `~/Library/Application Support/LaTeXaP/Fonts/` and automatically exposed to Tectonic.
   - **Code Editor Font Picker & Multi-Theme Switcher (`v0.3.5`)**: Choose System Monospaced, any macOS monospaced font, or an imported custom font (`10–24 pt`), and switch the editing pane between 8 curated light and dark themes (**Studio Light**, **Solarized Light**, **Sepia Paper**, **Studio Dark**, **Dracula**, **Monokai Pro**, **Nord**, and **Solarized Dark**) from the editor header bar, font popover, or **View → Editing Pane Theme** menu.

7. **PDF & Submission Export + In-App Auto-Updater (`v0.3.4`)**
   - Export compiled PDF documents (**Export PDF** / `⇧⌘E`) or self-contained submission packages (**Export Submission Bundle (.zip)** / `⌥⇧⌘E`).
   - Built-in **Release Auto-Updater** checks GitHub Releases for new versions and supports one-click download, extraction, and installation (with an optional automatic update toggle).

See the **[Documentation Hub](docs/README.md)**, **[Quick Start Guide](docs/quick-start-guide.md)**, **[How to Use LaTeXaP](docs/how-to-use.md)**, **[Functions & Features Reference](docs/features-and-functions-reference.md)**, **[Keyboard Shortcuts & LaTeX Guide](docs/keyboard-shortcuts-and-latex-guide.md)**, and **[CHANGELOG.md](CHANGELOG.md)**—along with engineering & UX specifications for [GitHub Multi-Project Storage](docs/github-repo-storage-architecture.md) ([UX](docs/github-repo-storage-ux.md)), the [Academic Paper Authoring Suite](docs/academic-suite-architecture.md) ([UX](docs/academic-suite-ux.md)), and [Custom Fonts](docs/custom-fonts-architecture.md) ([UX](docs/custom-fonts-ux.md)).

---

## Installation

<a id="quick-install"></a>
### Option 1: Install Latest Release via Terminal (Recommended — No Gatekeeper Prompt)
Run these commands in Terminal to download the latest release directly from GitHub into `/Applications` and launch **LaTeXaP**:

```bash
curl -fsSL -o /tmp/LaTeXaP.zip https://github.com/jameslloyd/LaTeXaP/releases/latest/download/LaTeXaP-macOS.zip
ditto -x -k /tmp/LaTeXaP.zip /Applications
xattr -cr /Applications/LaTeXaP.app
rm -f /tmp/LaTeXaP.zip
open /Applications/LaTeXaP.app
```

> *Note*: The `.app` bundle includes a standalone, self-contained **Tectonic** typesetting engine — no separate TeX Live, MacTeX, or Homebrew installation is required.

### Option 2: Download from GitHub Releases (Browser)
1. **Download**: Grab the latest `LaTeXaP-macOS.zip` archive from [**GitHub Releases**](https://github.com/jameslloyd/LaTeXaP/releases/latest).
2. **Unzip**: Double-click `LaTeXaP-macOS.zip` in Finder to extract **`LaTeXaP.app`**.
3. **Move to Applications**: Drag **`LaTeXaP.app`** into your **`/Applications`** folder.
4. **Launch**: Open **LaTeXaP** from `/Applications` or Spotlight (`⌘Space`).
   - *macOS Gatekeeper tip*: Because the release binary is ad-hoc signed (not notarized with a paid Apple Developer ID), macOS may show *"Apple could not verify LaTeXaP"* when downloaded through a web browser. Either click **Open Anyway** in **System Settings → Privacy & Security**, or strip the browser quarantine attribute in Terminal:
     ```bash
     xattr -cr /Applications/LaTeXaP.app
     ```

<a id="windows-install"></a>
### Windows (Windows 10/11 x64 — Tauri v2 Desktop Preview)
1. **Download**: Grab the latest **`LaTeXaP-Windows-x64-Setup.exe`** installer from [**GitHub Releases**](https://github.com/jameslloyd/LaTeXaP/releases/latest/download/LaTeXaP-Windows-x64-Setup.exe) (16 MB, includes embedded `tectonic.exe` — no MiKTeX or TeX Live required).
2. **Install**: Run `LaTeXaP-Windows-x64-Setup.exe`.
   - *Windows SmartScreen tip*: Because the installer is not signed with a commercial Authenticode certificate yet, Windows SmartScreen may show *"Windows protected your PC"*. Click **More info → Run anyway** to proceed.
3. **Build from Source (Windows / Cross-Platform)**:
   ```powershell
   git clone https://github.com/jameslloyd/LaTeXaP.git
   cd LaTeXaP/desktop
   npm install
   npx tauri dev
   ```

---

## Building from Source (macOS)

### Run Directly via Swift Package Manager
```bash
git clone https://github.com/jameslloyd/LaTeXaP.git
cd LaTeXaP
swift run
```

### Package Standalone macOS `.app` Bundle (with Embedded Tectonic)
```bash
./scripts/package_app.sh
open build/LaTeXaP.app
```
