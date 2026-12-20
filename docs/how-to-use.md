> **LaTeXaP Documentation**  
> [🏠 Main README](../README.md) · [📚 Docs Home](README.md) · [⚡ Quick Start](quick-start-guide.md) · [**📖 How to Use**](how-to-use.md) · [🧩 Functions Reference](features-and-functions-reference.md) · [⌨️ Shortcuts & LaTeX Guide](keyboard-shortcuts-and-latex-guide.md) · [📝 Changelog](../CHANGELOG.md)  
> **Specs:** [Academic Arch](academic-suite-architecture.md) · [Academic UX](academic-suite-ux.md) · [Fonts Arch](custom-fonts-architecture.md) · [Fonts UX](custom-fonts-ux.md) · [GitHub Arch](github-repo-storage-architecture.md) · [GitHub UX](github-repo-storage-ux.md)

---

# How to Use LaTeXaP — Complete User Manual

This manual explains step-by-step **how to use every feature and workflow** in **LaTeXaP** across macOS and Windows.

---

## Table of Contents

1. [Using the Microsoft Office–Style Ribbon Bar](#1-using-the-microsoft-officestyle-ribbon-bar)
2. [Working with Documents, Templates & the Paper Setup Wizard](#2-working-with-documents-templates--the-paper-setup-wizard)
3. [Editing `.tex` and `.bib` Files in the Code Editor](#3-editing-tex-and-bib-files-in-the-code-editor)
4. [Live Compilation, Fast Draft Mode & Bidirectional SyncTeX](#4-live-compilation-fast-draft-mode--bidirectional-synctex)
5. [Writing Mathematics, Multi-Line Equations & Matrices](#5-writing-mathematics-multi-line-equations--matrices)
6. [Building Visual `booktabs` Tables & `pgfplots` Charts](#6-building-visual-booktabs-tables--pgfplots-charts)
7. [Inserting Figures, Subfigures & Clipboard Screenshots](#7-inserting-figures-subfigures--clipboard-screenshots)
8. [Managing Citations, CrossRef Search & Bibliographies](#8-managing-citations-crossref-search--bibliographies)
9. [Customizing Document Fonts (`fontspec` & CTAN) and Editor Themes](#9-customizing-document-fonts-fontspec--ctan-and-editor-themes)
10. [GitHub Multi-Project Storage, Syncing & Version History](#10-github-multi-project-storage-syncing--version-history)
11. [Proofing, Error Demystifier, Rubric Budgets & Student Mode](#11-proofing-error-demystifier-rubric-budgets--student-mode)
12. [Exporting PDFs, Submission `.zip` Bundles & Updating LaTeXaP](#12-exporting-pdfs-submission-zip-bundles--updating-latexap)

---

## 1. Using the Microsoft Office–Style Ribbon Bar

LaTeXaP replaces scattered multi-level toolbars with a single, collapsible **5-tab Ribbon Bar** at the top of the workspace:

- **Switching Tabs**: Click **Home**, **Insert**, **Design**, **Review & GitHub**, or **View** to switch between grouped command decks:
  - **Home**: Everyday file operations (`New`, `Open`, `Save / Save & Sync`, `Export`), typesetting (`Compile`, `Auto: ON/OFF`, `Fast Draft`, `Sync PDF`), and quick insertion (`Cite`, `Figure`, `Math & Tables`).
  - **Insert**: Visual builders (`Math Palette`, `Matrix`, `Table Grid`, `Chart`), media & citations (`Figure`, `Citation`, `New .bib`, `Import .bib`), and document structure (`Paper Wizard`, `Blocks`, `Packages`, `Snippets`).
  - **Design**: Document typography (`Font Manager`, `Import Font`, `CTAN Fonts`, `Bib Style`, `\emph→\textit`) and code editor appearance (`Editor Font`, `Theme`, `Size −` / `Size +`).
  - **Review & GitHub**: Quality tools (`Spellcheck`, `Pre-Flight`, `Diagnostics`, `Word Budget`, `Student Mode`) and GitHub version control (`Connect Repo / Repo Settings`, `Commit...`, `Sync GitHub`, `History`, `New Project`, `Commit PDF`).
  - **View**: Panel toggles (`Sidebar`, `Console`, `Outline`, `BibTeX`, `Templates`), editor buffer switcher (`Main .tex` / `Bib .bib`), and PDF zoom controls (`Zoom Out`, `Fit Width`, `Zoom In`).
- **Collapsing & Expanding the Ribbon**:
  - Click the currently active tab a second time—or click the **`^` / `v` chevron** on the far right of the tab strip—to collapse the ribbon deck into a slim tab header while writing.
  - Click any tab name to expand it again.
- **Quick-Access Titlebar**: On macOS, **Quick Save (`⌘S`)** and **Quick Compile (`⌘B`)** remain pinned in the window titlebar alongside the live compilation status badge (`PDF Ready (4p • 135 ms)`), so you can save or compile even when the ribbon is collapsed.

---

## 2. Working with Documents, Templates & the Paper Setup Wizard

### Starting a Guided Academic Paper (`⇧⌘N` / `Ctrl+Shift+N`)
1. Click **Home → New ▾ → Academic Paper Setup Wizard...** (or **Insert → Paper Wizard**).
2. Choose an academic venue/format on the left:
   - **APA 7th Edition** (Psychology & social sciences)
   - **IEEE Conference (`IEEEtran`)** (Two-column engineering & CS)
   - **ACM Article (`acmart`)** (Computing research)
   - **MLA Essay** (Humanities)
   - **STEM Lab Report** (`siunitx` physical quantities, error tables, equations)
   - **University Thesis / Dissertation** (Multi-section chapter layout)
   - **Beamer Presentation** (16:9 conference & defense slides)
3. Enter your **Title**, **Author**, **Institution**, **Course / Venue**, **Paper Size** (`US Letter` or `A4`), and **Bibliography Style** (`APA`, `IEEE`, `ACM`, `MLA`, `Chicago`, `Nature`).
4. Optional toggles:
   - **Double-Spaced Manuscript**: Adds `setspace` + `\doublespacing`.
   - **Anonymized Blind Review**: Masks author/institution fields and enables `lineno` line numbers for peer review.
   - **Target Word & Page Limits**: Pre-populates your rubric budget tracker in the status bar.
5. Click **Create Paper**.

### Opening & Saving Standalone Local Files
- **New Blank Document (`⌘N`)**: Creates a minimal, clean `article` document without boilerplate.
- **Open (`⌘O`)**: Opens any `.tex` file from disk. If a `references.bib` file exists in the same folder, LaTeXaP loads it into the `.bib` buffer automatically!
- **Save (`⌘S`) / Save As (`⇧⌘S`)**: When working on a local file (outside a connected GitHub repository), `⌘S` saves both your `.tex` file and any managed `references.bib` / staged `figures/` alongside it.

---

## 3. Editing `.tex` and `.bib` Files in the Code Editor

### Switching Between `.tex` and `references.bib`
Directly above the code editor is the **Document Tab Strip**:
- Click **`main.tex`** (or your current `.tex` filename) to edit your LaTeX manuscript.
- Click **`references.bib`** (which shows a live badge with your entry count) to edit your BibTeX bibliography directly in the main syntax-highlighted editor. Changes to either buffer automatically trigger live recompilation.

### Autocomplete, Ghost Text & Package Discovery
- **Command & `expl3` Completion**: Start typing any backslash command (`\sec`, `\begin`, `\frac`, `\NewDocumentCommand`, `\cs_new:Npn`, `\int_eval:n`). Use `↑`/`↓` to navigate the floating popup and press **`Tab`** or **`Return`** to accept, or press **`Esc`** to dismiss.
- **Inline Ghost Completion**: When a top completion match is available, faint inline ghost text previews the rest of the command right after your cursor—press **`Tab`** to accept it.
- **Environment Auto-Closing**: Selecting `\begin{align}`, `\begin{figure}`, `\begin{table}`, or `\begin{itemize}` expands the full `\begin{...} ... \end{...}` block and places your cursor inside, preserving current line indentation.
- **User-Defined Macro Indexing**: Any custom command you define with `\NewDocumentCommand`, `\newcommand`, or `\cs_new:Npn` in your document is automatically indexed and offered in autocomplete.
- **CTAN Package Browser**: Open the **Packages** tab in the left sidebar (or **Insert → Packages**) to search curated packages (`amsmath`, `mathtools`, `siunitx`, `booktabs`, `tikz`, `pgfplots`, `cleveref`, `pythonhighlight`, `mhchem`, etc.) and insert `\usepackage{...}` into your preamble in one click.

---

## 4. Live Compilation, Fast Draft Mode & Bidirectional SyncTeX

### Incremental Single-Pass Tectonic Compilation
- While **Home → Auto: ON** is active, LaTeXaP debounces your keystrokes (~550 ms) and compiles in the background.
- **Fast 1-Pass Rebuilds**: When you edit prose without changing your preamble, `\label`s, or `\cite` keys, LaTeXaP reuses `.aux`/`.bbl`/`.toc` intermediates and runs a single-pass cached XeTeX build (`--only-cached --pass tex --reruns 0`), cutting rebuild times by 2×–4×. Whenever you add a package, citation, or section label, it automatically runs a full multi-pass build so cross-references and bibliographies resolve cleanly.
- **Fast Draft Mode**: Click **Home → Fast Draft** when writing figure-heavy papers. LaTeXaP injects `[draft]` onto the `\documentclass` line (preserving exact line numbers for diagnostics and SyncTeX!) so XeTeX draws lightweight bounding boxes instead of decoding high-resolution PDFs/PNGs on every keystroke.

### Jumping Between Source & PDF (SyncTeX)
- **PDF → Editor (Backward Sync)**: Hold **`⌘` and click** (`Ctrl+Click` on Windows) or **double-click** any line, equation, or caption in the PDF preview. The code editor scrolls immediately to that exact `.tex` line.
- **Editor → PDF (Forward Sync)**: Place the caret on any line in `.tex` and click **Home → Sync PDF** (`⇧⌘J` / `Ctrl+Shift+J`), or click any section/macro in the **Outline** sidebar tab. The PDF scrolls to the target page and highlights the corresponding output region in yellow.
- **Follow Cursor in PDF (Live Auto-SyncTeX)**: Toggle **Follow Cursor** in the **Live PDF Preview** header bar, under **Home → Follow Cursor**, or via **`⌥⌘J`** (`Ctrl+Alt+J` on Windows). While active, moving the cursor across lines in the `.tex` editor automatically scrolls and highlights the rendered PDF at that point on the page.

### Zooming the Live PDF Preview
- Use the **`−  100%  +`** zoom controls anchored at the bottom-right corner of the **Status Bar** (just like Microsoft Word), the buttons under **View → PDF Preview Zoom**, keyboard shortcuts (**`⌥⌘+`** / **`⌥⌘-`**), or two-finger **pinch-to-zoom** on a Mac trackpad (`25%`–`400%`).
- Click the **zoom percentage readout** (or press **`⌥⌘0`**) anytime to re-enable **Auto-Fit Width**, which scales pages automatically as you resize the split pane. Manual zoom levels are preserved across live Tectonic rebuilds.

---

## 5. Writing Mathematics, Multi-Line Equations & Matrices

### Single-Line vs. Multi-Line Equations in LaTeX
Understanding how LaTeX handles line breaks in math mode prevents the most common equation errors:

1. **Single-Line Numbered Equation (`\begin{equation}`)**:
   By the LaTeX specification, `equation` is strictly single-line (`\\` does not break lines inside it).
   ```latex
   \begin{equation}
     \hat{f}(\omega) = \int_{-\infty}^{\infty} f(t)\,e^{-i\omega t}\,\mathrm{d}t
     \label{eq:fourier}
   \end{equation}
   ```
   *Tip — Multiple lines sharing **one** equation number:* Nest `split` (from `amsmath`) inside `equation`:
   ```latex
   \begin{equation}
     \begin{split}
       (a + b)^2 &= (a + b)(a + b) \\
                 &= a^2 + 2ab + b^2
     \end{split}
   \end{equation}
   ```

2. **Multi-Line Aligned Equations (`\begin{align}` / `\begin{align*}`)**:
   Requires `\usepackage{amsmath}`. Gives each line its own number (or no numbers with `align*`). Follow three rules:
   - Mark the alignment column on each row with **`&`** (typically right before `=`, e.g., `&=`).
   - End every row (except the last) with **`\\`**—pressing `Return` alone is treated as a space in math mode!
   - **Never leave blank/empty lines** inside `equation` or `align` (TeX treats blank lines as `\par`, which causes a compile error inside display math).
   ```latex
   \begin{align}
     \nabla \cdot \mathbf{E} &= \frac{\rho}{\varepsilon_0} \\
     \nabla \times \mathbf{B} &= \mu_0 \mathbf{J} + \mu_0 \varepsilon_0 \frac{\partial \mathbf{E}}{\partial t}
   \end{align}
   ```

### Using the Visual Math Palette & Matrix Builder
1. Click **Insert → Math Palette** to click-insert Greek letters (`\alpha`–`\Omega`), calculus operators (`\sum`, `\int`, `\partial`, `\nabla`), relations/arrows (`\implies`, `\coloneqq`, `\subseteq`), and structured templates (`\frac{a}{b}`, `cases`, integrals, `siunitx` `\qty{9.81}{m/s^2}`).
2. Click **Insert → Matrix** to pick matrix dimensions (`1×1` up to `6×6`) and bracket style (`pmatrix` `( )`, `bmatrix` `[ ]`, `Bmatrix` `{ }`, `vmatrix` `| |`, `Vmatrix` `‖ ‖`), type cell expressions directly into the grid, and click **Insert Matrix at Cursor**.

---

## 6. Building Visual `booktabs` Tables & `pgfplots` Charts

![Academic Paper and Packages](screenshots/02-academic-paper-and-packages.png)

### 2D Spreadsheet Table Editor
1. Click **Insert → Table Grid**.
2. In **Visual Grid** mode:
   - Edit column headers and data cells directly like a spreadsheet.
   - Choose per-column alignment (`Left`, `Center`, `Right`) and click **`+ Row`**, **`− Row`**, **`+ Column`**, or **`− Column`**.
   - Or switch to **CSV Mode** to paste comma-separated data from Excel, Numbers, R, or Python!
3. Set your **Caption** and **`\label{tab:...}`** (validated automatically for safe label characters) and click **Insert Booktabs Table**. LaTeXaP ensures `\usepackage{booktabs}` is loaded and inserts a clean publication table (`\toprule`, `\midrule`, `\bottomrule`—no ugly vertical rules).

### `pgfplots` Scientific Chart Builder
1. Click **Insert → Chart**.
2. Choose **Line Plot**, **Bar Chart**, or **Scatter Plot**.
3. Configure Chart Title, X-Axis Label, Y-Axis Label, Legend Name, and `\label{fig:...}`, and paste `x,y` rows into the CSV series box.
4. Click **Insert `pgfplots` Figure**—LaTeXaP adds `\usepackage{pgfplots}` (`\pgfplotsset{compat=1.18}`) to your preamble and inserts crisp vector TikZ/pgfplots code at your caret.

---

## 7. Inserting Figures, Subfigures & Clipboard Screenshots

LaTeXaP keeps figures portable by staging images into a relative **`figures/`** folder next to your `.tex` file—never inserting fragile `/Users/you/Desktop/...` absolute paths that break on another computer or Overleaf.

- **Three Ways to Add a Figure**:
  1. **Ribbon**: Click **Home → Figure** (or **Insert → Figure**) and browse for a `.png`, `.jpg`, `.pdf`, or `.tiff` image.
  2. **Drag & Drop**: Drag an image file from Finder / Explorer directly onto the code editor.
  3. **Clipboard Paste (`⌘V` / `Ctrl+V`)**: Take a macOS screenshot (`⌃⇧⌘4`) or copy any image to your clipboard and press **`⌘V`** inside the editor! A cursor-anchored **Figure Assistant** popover appears immediately.
- **Single vs. Side-by-Side (`subcaption`) Layout**:
  - Choose **Single Figure** or **Side-by-Side (2 Subfigures)** (automatically loads `\usepackage{graphicx}` and `\usepackage{subcaption}`).
  - Adjust width (`0.25\textwidth`–`1.0\textwidth`), float placement (`htbp`, `H`, `t`, `b`), caption, and `\label{fig:...}`, then click **Insert Figure**.

---

## 8. Managing Citations, CrossRef Search & Bibliographies

### Searching CrossRef, DOI, arXiv & ISBN (`⇧⌘K` / `Ctrl+Shift+K`)
1. Press **`⇧⌘K`** (or click **Home → Cite** or open the **BibTeX** sidebar tab).
2. Enter a query in the lookup bar:
   - **DOI**: e.g. `10.1145/3290605.3300630`
   - **arXiv ID**: e.g. `arXiv:1706.03762`
   - **ISBN**: e.g. `978-0201134483`
   - **Title / Author Keywords**: e.g. `Attention Is All You Need Vaswani`
3. Press `Return`. Click **`+ Add`** on any matching paper to append a clean, sanitized BibTeX entry to `references.bib`.
4. Pick your citation command (`\parencite`, `\textcite`, `\cite`, `\autocite`, `\footcite`), optionally enter a page locator (e.g. `42–45`), and click **Insert** to place `\parencite[42--45]{vaswani2017attention}` right at your cursor.

### Structured BibTeX Entry CRUD & Styles
- **Create / Edit / Duplicate / Delete**: Click **Insert → New .bib** (or use the **Edit**, **Duplicate**, and **Delete** buttons on any entry in the **BibTeX** sidebar tab) to open the structured **BibTeX Entry Editor** (`@article`, `@inproceedings`, `@book`, `@incollection`, `@techreport`, `@phdthesis`, `@mastersthesis`, `@misc`). Click **Auto Key** to generate a collision-safe `authorYearWord` key and inspect the live BibTeX preview.
- **Import `.bib` Files**: Click **Insert → Import .bib** or drag-and-drop any `.bib` file from Zotero, Mendeley, Paperpile, or JabRef onto the editor or **BibTeX** sidebar. Duplicate keys are skipped safely.
- **Switch Bibliography Style**: Click **Design → Bib Style ▾** (or use the style selector in the **BibTeX** sidebar) to switch your document preamble between **APA 7th**, **IEEE**, **ACM**, **MLA**, **Chicago**, and **Nature**.

---

## 9. Customizing Document Fonts (`fontspec` & CTAN) and Editor Themes

LaTeXaP separates **Document Fonts** (how your compiled PDF looks) from **Editor Appearance** (how your source code looks while typing), both found under the **`Design`** ribbon tab:

### Document Typography (PDF Output)
- **CTAN Font Presets (1-Click)**: Click **Design → CTAN Fonts ▾** to apply publication packages such as **Libertinus**, **EB Garamond**, **Fira Sans**, **IBM Plex**, **Latin Modern**, or **TeX Gyre Pagella**.
- **Custom `.ttf` / `.otf` / `.ttc` & System Fonts (`⇧⌘F`)**:
  1. Click **Design → Font Manager** (or drag-and-drop font files onto the editor or **Fonts** sidebar tab).
  2. Imported fonts are validated and stored safely in `~/Library/Application Support/LaTeXaP/Fonts/` (without polluting your macOS system Font Book) and exposed automatically to Tectonic (`XeTeX`).
  3. Select any custom or system font, preview live specimens (`10–36 pt`), choose a role (**Main Serif `\setmainfont`**, **Sans `\setsansfont`**, **Mono `\setmonofont`**, or a custom **`\newfontfamily`** command), and click **Apply to Document**.
- **Italicize `\emph` Alias**: Toggle **Design → `\emph→\textit`** to add/remove `\let\emph\textit` in your preamble.

### Code Editor Font & 8 Color Themes
- **8 Curated Themes**: Click **Design → Theme ▾** (or **View → Editing Pane Theme**) to switch between:
  - *Light*: **Studio Light**, **Solarized Light**, **Sepia Paper**
  - *Dark*: **Studio Dark**, **Dracula**, **Monokai Pro**, **Nord**, **Solarized Dark**
- **Editor Font & Size**: Click **Design → Font** popover to pick System Monospaced, any installed monospaced coding font (e.g. JetBrains Mono, SF Mono, Fira Code), or a custom imported font (`10–24 pt`), or step size quickly with **`⌘+`** / **`⌘-`**.

---

## 10. GitHub Multi-Project Storage, Syncing & Version History

Store all your LaTeX projects inside a single GitHub repository where each paper lives in its own isolated `projects/<project-slug>/` directory:

```text
your-github-repo/
├── .gitignore
├── .latexap-workspace.json
└── projects/
    ├── cs229-final-paper/
    │   ├── project.json
    │   ├── main.tex
    │   ├── main.pdf            # Optional when "Commit PDF" is enabled
    │   ├── references.bib
    │   └── figures/
    └── thesis-proposal/
        └── ...
```

### Connecting a Repository (`⇧⌘G`)
1. Open **Review & GitHub → Connect Repo**.
2. Choose your authentication method:
   - **GitHub CLI (`gh`)** *(Recommended if you already use `gh auth login`)* — click **Detect `gh` & Load My Repos** to pick any of your repositories from a dropdown without creating tokens.
   - **Personal Access Token (PAT)** — stored encrypted in **macOS Keychain** / **Windows Credential Manager** (never written to disk or `.git/config`). You can also create a brand-new private or public GitHub repository right from the sheet.
   - **SSH Key (`~/.ssh`)** — uses your configured SSH agent in non-interactive batch mode.

### Creating, Switching & Importing Projects
- **Create a Project**: Click **Review & GitHub → New Project** (or use the project dropdown at the top of the left sidebar). You can start from any template or check **"Import current editor document"** to migrate what you're currently writing into the repo.
- **Import Existing Loose `.tex` Files**: If your repo already contains standalone `.tex` files outside `projects/`, open **Repo Settings (`⇧⌘G`)** and click **Import as Project** next to any discovered `.tex` file.
- **Switch Projects**: Use the project dropdown at the top of the left sidebar. If you have unsaved edits, LaTeXaP prompts to **Save & Commit, Then Switch** or **Discard Edits & Switch**.

### Saving, AI-Suggested Commit Messages & Including Compiled PDFs
- **On-Device AI Commit Suggestion Dialog (`⌘S` / `⌥⌘S` on Apple Silicon Macs)**: When saving changes in a connected GitHub project, LaTeXaP analyzes your modified LaTeX `\section` headings, new BibTeX entries, citations, figures, and math equations and pops up the **Commit Suggestion Dialog** pre-filled with a clear, editable commit message (for example, `Revisions: Expand Methodology convergence proof and cite knuth1984`) so every snapshot is easy to recognize months later in **History (`⌥⌘H`)**:
  - **100% Local & Private on Apple Silicon**: Runs entirely on your Mac using either a one-click downloadable open-source Metal GGUF model (**Qwen 2.5 1.5B**, **Qwen 2.5 0.5B**, or **Qwen 3 0.6B**, stored in `~/Library/Application Support/LaTeXaP/LocalLLM/`), an already-running local **Ollama** model (`127.0.0.1:11434`), or the instant **LaTeX Diff Analyzer**.
  - Press **`⌘Return`** to commit immediately, click **`✨ Regenerate`** for a fresh phrasing, use quick prefixes (`Draft:`, `Revisions:`, `Citations:`, `Figures:`, `Final:`), or uncheck *"Suggest commit message dialog on Save (⌘S)"* if you prefer silent timestamped `⌘S` saves (manageable anytime in **Repo Settings `⇧⌘G`**).
- **Include Compiled PDF (`main.pdf`) in Commits**: Toggle **Review & GitHub → Commit PDF** on when you want `projects/<slug>/main.pdf` built (always in full non-draft quality) and committed alongside `main.tex` on every save.

### Automatic Background Sync, History & Conflict Recovery
- **Background Remote Sync**: LaTeXaP checks GitHub for remote commits on launch, every 90 seconds, and when the app regains focus. If your local workspace is clean, it fast-forwards automatically; if you have local edits, a blue **Remote Updates** banner offers one-click **Pull & Sync** (preserving your unsaved work via `--autostash`).
- **Commit History & PDF Snapshots (`⌥⌘H` / `Ctrl+Alt+H`)**: Click **Review & GitHub → History** to browse every commit for the active project, inspect color-coded **Commit Diffs**, view historical `.tex`/`.bib` text or **rendered `main.pdf` snapshots**, and click **Restore This Version** to roll back safely via a non-destructive forward commit.
- **Guided Conflict Recovery**: If two computers edited overlapping lines, compilation pauses safely and the Conflict Banner lets you resolve per-file with **Keep Both Copies** (saves a backup copy so zero writing is ever lost), **Keep My Local Version**, or **Use GitHub Version**.

---

## 11. Proofing, Error Demystifier, Rubric Budgets & Student Mode

- **Find & Replace (`⌘F` / `⌥⌘F` on macOS, `Ctrl+F` / `Ctrl+H` on Windows)**: Opens the inline Find & Replace bar at the top of the editor pane for whichever buffer is active (`.tex` manuscript or `references.bib`). Toggle **`Aa`** (Match Case), **`Word`** (LaTeX-aware whole-word boundaries so `\section` doesn't match `\subsection` or `\section*`), and **`.*`** (Regular Expressions with `$1`, `$2` capture groups while preserving LaTeX backslashes). Use **Replace** or **Replace All** with single-step Undo (`⌘Z` / `Ctrl+Z`).
- **UK English Prose Spell Checker (`⌥⌘;` to toggle, `⇧⌘;` / `EN-GB` pill to inspect)**: Enabled by default using **English (UK)** (`en_GB`). LaTeXaP masks out LaTeX commands, math formulas (`$...$`, `equation`, `align`), `\ExplSyntaxOn` blocks, `\cite`/`\ref` keys, labels, comments, and preambles before checking prose—flagging typos and prioritizing British English orthography (e.g., `color` → `colour`, `behavior` → `behaviour`, `analyze` → `analyse`, `center` → `centre`, `traveling` → `travelling`). Right-click any underlined word or open the **Spelling Bar** (`EN-GB` pill in the editor header) to replace one or all occurrences, **Ignore** a word, or **Add to Dictionary** (with a **Custom Words** popover to manage learned/ignored words).
- **Plain-English Error Demystifier**: When TeX reports cryptic errors (`Misplaced alignment tab character &`, `Missing $ inserted`, `Undefined control sequence \qty`), open the **Diagnostics** drawer (`⇧⌘L`). Each error card translates what went wrong into plain English and provides a **1-Click Auto-Fix** button (such as escaping `&` → `\&`, wrapping math in `$...$`, or adding the missing `\usepackage{siunitx}`).
- **Academic Pre-Flight Checklist**: Click **Review & GitHub → Pre-Flight** before submitting to check for compile errors, unresolved `\cite` or `\ref` keys, uncited `.bib` entries, missing or non-relative figure paths, `Overfull \hbox` margin overflows, and rubric limit overruns.
- **Word & Page Budget Tracker**: Click **Review & GitHub → Word Budget** to inspect prose-only words (excluding LaTeX markup, math, and preambles), abstract words, references, figures, tables, and page counts against your target limits.
- **Student Mode**: Toggle **Review & GitHub → Student Mode** (or inside the **Word Budget** popover) to hide `expl3` macro counters and `• LaTeX3` badges when writing standard academic coursework.

---

## 12. Exporting PDFs, Submission `.zip` Bundles & Updating LaTeXaP

- **Export PDF (`⇧⌘E`)**: Click **Home → Export** to save the rendered PDF anywhere on disk.
- **Export Submission Bundle `.zip` (`⌥⇧⌘E`)**: Click **Home → Export ▾ → Export Submission Bundle (.zip)...** to create a clean, portable `.zip` archive containing your `.tex` manuscript, `references.bib`, referenced `figures/`, and any custom fonts used by your document (excluding `.aux`/`.log`/`.synctex.gz` clutter), with optional checkboxes to **Strip `%` comments** and **Anonymize for double-blind peer review**.
- **In-App Release Updater**: LaTeXaP checks GitHub Releases automatically in the background (or manually via **LaTeXaP → Check for Updates...**). When a new version is published, an **Update** badge appears in the top-right titlebar for one-click download, installation, and relaunch.
