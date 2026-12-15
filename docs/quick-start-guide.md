> **LaTeXaP Documentation**  
> [🏠 Main README](../README.md) · [📚 Docs Home](README.md) · [**⚡ Quick Start**](quick-start-guide.md) · [📖 How to Use](how-to-use.md) · [🧩 Functions Reference](features-and-functions-reference.md) · [⌨️ Shortcuts & LaTeX Guide](keyboard-shortcuts-and-latex-guide.md) · [📝 Changelog](../CHANGELOG.md)  
> **Specs:** [Academic Arch](academic-suite-architecture.md) · [Academic UX](academic-suite-ux.md) · [Fonts Arch](custom-fonts-architecture.md) · [Fonts UX](custom-fonts-ux.md) · [GitHub Arch](github-repo-storage-architecture.md) · [GitHub UX](github-repo-storage-ux.md)

---

# Quick Start Guide — First 10 Minutes with LaTeXaP

This guide gets you from downloading **LaTeXaP** to writing, compiling, citing sources, inserting figures and tables, backing up to GitHub, and exporting a publication-ready PDF in under 10 minutes.

> [!NOTE]
> **No TeX Live, MacTeX, or MiKTeX required.** LaTeXaP ships with an embedded **Tectonic (`XeTeX`)** engine. The first time you use a new LaTeX package (such as `biblatex`, `pgfplots`, or `siunitx`), Tectonic downloads and caches it automatically in the background.

---

## Step 1: Install & Launch LaTeXaP

### macOS (macOS 14.0 Sonoma or newer)

**Fastest method (Terminal — avoids browser Gatekeeper prompts):**
```bash
curl -fsSL -o /tmp/LaTeXaP.zip https://github.com/jameslloyd/LaTeXaP/releases/latest/download/LaTeXaP-macOS.zip
ditto -x -k /tmp/LaTeXaP.zip /Applications
xattr -cr /Applications/LaTeXaP.app
rm -f /tmp/LaTeXaP.zip
open /Applications/LaTeXaP.app
```

**Or via Browser:**
1. Download `LaTeXaP-macOS.zip` from [GitHub Releases](https://github.com/jameslloyd/LaTeXaP/releases/latest).
2. Double-click to extract `LaTeXaP.app` and drag it to `/Applications`.
3. If macOS displays *"Apple could not verify LaTeXaP"*, click **Open Anyway** in **System Settings → Privacy & Security** (or run `xattr -cr /Applications/LaTeXaP.app` once).

### Windows (Windows 10 / 11 x64)
1. Download [`LaTeXaP-Windows-x64-Setup.exe`](https://github.com/jameslloyd/LaTeXaP/releases/latest/download/LaTeXaP-Windows-x64-Setup.exe) from GitHub Releases.
2. Run the installer (if Windows SmartScreen appears, click **More info → Run anyway**).

---

## Step 2: Meet the Workspace & Office Ribbon Bar

![LaTeXaP Workspace](screenshots/01-latex3-studio-workspace.png)

When LaTeXaP opens, the workspace is organized into five clean regions:

1. **Microsoft Office–Style Ribbon Bar (Top)**: Five task-oriented tabs—**Home**, **Insert**, **Design**, **Review & GitHub**, and **View**. Click the active tab again (or click the **`^`** chevron on the right) anytime you want to collapse the ribbon for maximum vertical writing space.
2. **Left Sidebar**: Active GitHub Project switcher at the top, plus six reference tabs: **Outline**, **Packages**, **Fonts**, **BibTeX**, **LaTeX3**, and **Templates**.
3. **Code Editor Pane (Center-Left)**: Syntax-highlighted `.tex` and `.bib` editor with real-time autocomplete, inline ghost completions, and diagnostic gutter markers. Switch between `main.tex` and `references.bib` using the file tabs directly above the editor.
4. **Live PDF Preview Pane (Center-Right)**: Renders your compiled PDF automatically as you type.
5. **Diagnostics Drawer & Office Status Bar (Bottom)**: Shows plain-English error explanations, Pre-Flight checks, prose word counts, and the PDF zoom stepper (`− 100% +`) in the bottom-right corner.

---

## Step 3: Create Your First Paper

Choose one of three ways to begin:

- **Guided Academic Paper Setup (`⇧⌘N` / `Ctrl+Shift+N`)**:
  Click **Home → New ▾ → Academic Paper Setup Wizard...** (or **Insert → Paper Wizard**). Pick a format (**APA 7th Ed.**, **IEEE Conference**, **ACM Article**, **MLA Essay**, **STEM Lab Report**, **University Thesis**, or **Beamer Slides**), fill in your Title, Author, Institution, Bibliography Style, Double-Spacing, or Anonymized Blind Review, and click **Create Paper**.
- **Starter Template**:
  Click **Home → New ▾ → New from Starter Template** (or browse the **Templates** tab in the left sidebar).
- **Minimal Blank Document (`⌘N` / `Ctrl+N`)**:
  Click **Home → New** directly to start from a clean `article` skeleton.

---

## Step 4: Write, Auto-Compile & Jump with SyncTeX

1. **Live Auto-Compile**: Start typing in the editor. Pause for half a second and Tectonic compiles automatically (using a fast single-pass incremental build on prose edits).
   - Working on a long paper with heavy figures? Toggle **Home → Fast Draft** to skip image rendering while typing; LaTeXaP automatically switches back to full quality when exporting or committing PDFs.
   - Prefer manual builds? Toggle **Home → Auto: OFF** and press **`⌘B`** (`Ctrl+B`) whenever you want to compile.
2. **Jump Between Code and PDF (Bidirectional SyncTeX)**:
   - **PDF → Editor**: Hold **`⌘` and click** (`Ctrl+Click` on Windows, or double-click) any sentence or equation in the PDF preview to jump the editor cursor straight to that source line.
   - **Editor → PDF**: Place your cursor on any line and click **Home → Sync PDF** (`⇧⌘J` / `Ctrl+Shift+J`)—or click any section in the **Outline** sidebar—to scroll and highlight that passage in yellow on the PDF.
3. **Zoom the PDF**: Use the **`−  100%  +`** controls in the bottom-right status bar (or trackpad pinch-to-zoom, or `⌥⌘+` / `⌥⌘-`). Click the percentage number (or press `⌥⌘0`) to snap back to **Auto-Fit Width**.

---

## Step 5: Insert Equations, Tables, Charts & Figures

Switch to the **`Insert`** tab on the Ribbon:

- **Equations**:
  - Click **Insert → Math Palette** for Greek letters, calculus operators, fractions, integrals, and `cases` templates, or **Insert → Matrix** to build `pmatrix`, `bmatrix`, or `vmatrix` grids.
  - Or click **Insert → Blocks ▾** to insert a single-line `\begin{equation}` or a multi-line `\begin{align}` block (remember to end each line of an `align` environment with `\\` and avoid blank lines inside math blocks!).
- **Tables & Charts**:
  - Click **Insert → Table Grid** to edit rows, columns, headers, and alignments in a 2D spreadsheet (or paste CSV data) and insert a clean `booktabs` LaTeX table.
  - Click **Insert → Chart** to generate a publication vector `pgfplots` line, bar, or scatter chart from CSV data.
- **Figures**:
  - Click **Insert → Figure**, drag-and-drop an image onto the editor, or simply copy any image/screenshot and press **`⌘V`** (`Ctrl+V`) in the editor! LaTeXaP copies the image cleanly into a relative `figures/` folder and inserts `\includegraphics` (single or side-by-side `subcaption`) at your cursor.

---

## Step 6: Cite Sources & Manage `references.bib`

1. Press **`⇧⌘K`** (`Ctrl+Shift+K`) or click **Home → Cite** to open the **Quick Citation Picker**.
2. Paste a **DOI** (`10.1038/...`), **arXiv ID** (`arXiv:2301.00001`), **ISBN**, or type a **paper title / author name** and press `Return` to search CrossRef live.
3. Click **`+ Add`** to import the BibTeX entry into `references.bib`, select your citation style (`\parencite`, `\textcite`, `\cite`, etc.) and optional page locator (`p. 42`), and click **Insert**.
4. Need to hand-edit or create a custom reference? Click the **`references.bib`** tab at the top of the editor pane to edit the `.bib` file directly with syntax highlighting, or click **Insert → New .bib** to use the structured form with automatic collision-safe key generation.

---

## Step 7: Save to a GitHub Multi-Project Repository (Optional)

Keep all your course papers, lab reports, and thesis chapters versioned in one private GitHub repository:

1. Switch to the **`Review & GitHub`** ribbon tab and click **Connect Repo** (`⇧⌘G`).
2. Sign in with **GitHub CLI (`gh`)** (zero token pasting if `gh auth login` is configured), a **Personal Access Token** (stored in macOS Keychain / Windows Credential Manager), or **SSH (`~/.ssh`)**.
3. Click **New Project** to create an isolated project folder (`projects/<slug>/main.tex`, `references.bib`, `figures/`).
4. Press **`⌘S`** (`Ctrl+S`) anytime to save, commit (`Update <Project> — YYYY-MM-DD HH:mm`), and push in the background!
   - Want to customize the commit message? Click **Review & GitHub → Commit...** (`⌥⌘S`).
   - Want the compiled `main.pdf` included in GitHub commits too? Toggle **Review & GitHub → Commit PDF** on.
   - Browse past versions, diffs, and rendered historical PDFs anytime via **Review & GitHub → History** (`⌥⌘H`).

---

## Step 8: Run Pre-Flight & Export Your Submission

1. Click **Review & GitHub → Spellcheck** (`⌥⌘;`) to underline prose typos while ignoring LaTeX commands and math, and click **Word Budget** to check prose/abstract/page counts against your assignment rubric (you can also toggle **Student Mode** here to hide low-level `expl3` metrics).
2. Click **Review & GitHub → Pre-Flight** to verify there are zero unresolved `\cite` / `\ref` keys, missing figures, or margin overflows. If a TeX error occurs, check the **Plain-English Error Demystifier** card for a **1-Click Auto-Fix** button.
3. Click **Home → Export** (`⇧⌘E`) to save your finished PDF—or open **Home → Export ▾ → Export Submission Bundle (.zip)...** (`⌥⇧⌘E`) to package a self-contained `.zip` archive (`.tex`, `.bib`, `figures/`, custom fonts, with optional comment stripping and blind-review anonymization) ready for Overleaf, arXiv, Canvas, or Gradescope!

---

## Next Steps

- Read **[📖 How to Use LaTeXaP](how-to-use.md)** for deep-dive guides on every workflow.
- Browse **[🧩 Functions & Features Reference](features-and-functions-reference.md)** for an exhaustive reference of every button, menu, and service function.
- Keep **[⌨️ Keyboard Shortcuts & LaTeX Guide](keyboard-shortcuts-and-latex-guide.md)** handy while writing.
