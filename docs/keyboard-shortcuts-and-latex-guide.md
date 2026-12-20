> **LaTeXaP Documentation**  
> [🏠 Main README](../README.md) · [📚 Docs Home](README.md) · [⚡ Quick Start](quick-start-guide.md) · [📖 How to Use](how-to-use.md) · [🧩 Functions Reference](features-and-functions-reference.md) · [**⌨️ Shortcuts & LaTeX Guide**](keyboard-shortcuts-and-latex-guide.md) · [📝 Changelog](../CHANGELOG.md)  
> **Specs:** [Academic Arch](academic-suite-architecture.md) · [Academic UX](academic-suite-ux.md) · [Fonts Arch](custom-fonts-architecture.md) · [Fonts UX](custom-fonts-ux.md) · [GitHub Arch](github-repo-storage-architecture.md) · [GitHub UX](github-repo-storage-ux.md)

---

# Keyboard Shortcuts & LaTeX / LaTeX3 Quick Reference

---

## 1. Keyboard Shortcuts (macOS & Windows)

### Document & Export
| Action | macOS Shortcut | Windows Shortcut | Ribbon Location |
| :--- | :--- | :--- | :--- |
| **New Blank Document** | `⌘N` | `Ctrl+N` | **Home → New** |
| **New Academic Paper Wizard** | `⇧⌘N` | `Ctrl+Shift+N` | **Home → New ▾** / **Insert → Paper Wizard** |
| **Open `.tex` File** | `⌘O` | `Ctrl+O` | **Home → Open** |
| **Save / Quick Save & Sync to GitHub** | `⌘S` | `Ctrl+S` | **Home → Save / Save & Sync** |
| **Save & Commit with Custom Message...** | `⌥⌘S` | `Ctrl+Alt+S` | **Review & GitHub → Commit...** |
| **Save As...** | `⇧⌘S` | `Ctrl+Shift+S` | **File → Save As...** |
| **Export Compiled PDF...** | `⇧⌘E` | — *(Home → Export PDF)* | **Home → Export** |
| **Export Submission Bundle (`.zip`)...** | `⌥⇧⌘E` | `Ctrl+Shift+Alt+E` | **Home → Export ▾** |

### Typesetting, SyncTeX & Citations
| Action | macOS Shortcut | Windows Shortcut | Ribbon Location |
| :--- | :--- | :--- | :--- |
| **Compile Now (Full Tectonic Pass)** | `⌘B` | `Ctrl+B` | **Home → Compile** |
| **Forward SyncTeX (Editor → PDF)** | `⇧⌘J` | `Ctrl+Shift+J` | **Home → Sync PDF** |
| **Follow Cursor in PDF (Auto-SyncTeX)** | `⌥⌘J` | `Ctrl+Alt+J` | **Home → Follow Cursor** & PDF Header |
| **Backward SyncTeX (PDF → Editor)** | `⌘-Click` *(or Double-Click)* | `Ctrl+Click` *(or Double-Click)* | Click directly in PDF Preview |
| **Quick Citation Picker & CrossRef** | `⇧⌘K` | `Ctrl+Shift+K` | **Home → Cite** / **Insert → Citation** |
| **Paste Clipboard Image as Figure** | `⌘V` *(with image on clipboard)* | `Ctrl+V` *(with image on clipboard)* | Code Editor |
| **Accept Autocomplete / Ghost Text** | `Tab` or `Return` | `Tab` or `Enter` | Code Editor |

### Editing, Formatting, Find & Replace, and Multi-Language Spell Checker
| Action | macOS Shortcut | Windows Shortcut | Ribbon / Editor Location |
| :--- | :--- | :--- | :--- |
| **Find in Editor (`.tex` / `.bib` / Subfile)** | `⌘F` | `Ctrl+F` | **Home → Find** & Editor Header `Find` |
| **Find and Replace in Editor** | `⌥⌘F` | `Ctrl+H` | **Home → Replace** |
| **Find Next / Previous Match** | `⌘G` / `⌥⌘G` *(or `Return` / `⇧Return`)* | `F3` / `Shift+F3` *(or `Enter` / `Shift+Enter`)* | Editor Find Bar `▼ / ▲` |
| **Use Selection for Find** | `⌘E` | — *(auto-seeds on `Ctrl+F`)* | **Edit → Use Selection for Find** |
| **Go to Line...** | `⌘L` | `Ctrl+G` | **Edit → Go to Line...** & Editor `Ln X` Pill |
| **Toggle `%` Line Comment** | `⌘/` | `Ctrl+/` | **Home → Comment %** & **Edit** Menu |
| **Indent / Outdent Selected Lines** | `⌘]` / `⌘[` | `Tab` / `Shift+Tab` | **Edit → Indent / Outdent Lines** |
| **Bold / Italic / Monospace Wrapper** | `⌃⌘B` / `⌘I` / `⇧⌘M` | — | **Edit → LaTeX Formatting** (`\textbf`, `\emph`, `\texttt`) |
| **Inline Math / Environment Wrapper** | `⌃⌘M` / `⌃⌘E` | — | **Edit → LaTeX Formatting** (`$...$`, `\begin{...}`) |
| **Open Multi-Language Spell Checker Bar** | `⇧⌘;` | `Ctrl+Shift+;` | **Home → Spelling** / Editor Language Pill |
| **Toggle Live Prose Spellcheck** | `⌥⌘;` | `Ctrl+Alt+;` | **Review & GitHub → Spellcheck** |

### View, Typography, Proofing & GitHub
| Action | macOS Shortcut | Windows Shortcut | Ribbon Location |
| :--- | :--- | :--- | :--- |
| **Show / Hide Live PDF Preview** | `⇧⌘P` | — *(View → PDF Preview)* | **View → PDF Preview** & Status Bar |
| **Toggle Diagnostics & Log Drawer** | `⇧⌘L` | — *(Status Bar / Ribbon)* | **Review & GitHub → Diagnostics** |
| **Open Font Manager** | `⇧⌘F` | — | **Design → Font Manager** |
| **Increase / Decrease Editor Font Size** | `⌘+` / `⌘-` | — *(Design → Size + / −)* | **Design → Size + / Size −** |
| **Zoom In / Zoom Out PDF Preview** | `⌥⌘+` / `⌥⌘-` *(or Trackpad Pinch)* | — *(Status Bar `− / +`)* | **View → Zoom In / Out** & Status Bar |
| **Reset PDF Preview to Fit Width** | `⌥⌘0` | — *(Click `%` in Status Bar)* | **View → Fit** & Status Bar `%` |
| **Connect / Configure GitHub Repo** | `⇧⌘G` | `Ctrl+Shift+G` *(Sync)* | **Review & GitHub → Repo Settings** |
| **Project Commit History & Restore** | `⌥⌘H` | `Ctrl+Alt+H` | **Review & GitHub → History** |

---

## 2. Essential LaTeX Math, Table & Figure Idioms

### Equations: Single-Line (`equation`) vs. Multi-Line (`align`)

> [!IMPORTANT]
> - `\begin{equation}` is **single-line by the LaTeX spec** (`\\` will not break lines inside it unless you nest `\begin{split}`).
> - `\begin{align}` (`\usepackage{amsmath}`) supports **multiple lines**: separate each line with `\\`, mark alignment points with `&`, and **do not leave empty blank lines** inside math environments.

```latex
% 1. Single-line numbered equation
\begin{equation}
  E = mc^2 \label{eq:mass-energy}
\end{equation}

% 2. Multi-line equation sharing ONE equation number
\begin{equation}
  \begin{split}
    \mathcal{L}(\theta) &= \sum_{i=1}^{n} \log p(y_i \mid x_i; \theta) \\
                        &= -\frac{1}{2\sigma^2} \sum_{i=1}^{n} (y_i - \theta^\top x_i)^2 + C
  \end{split}
  \label{eq:log-likelihood}
\end{equation}

% 3. Multi-line aligned equations (each line numbered separately; use align* for unnumbered)
\begin{align}
  f(x) &= (x + 1)^2 \\
       &= x^2 + 2x + 1
\end{align}
```

### Publication `booktabs` Tables
```latex
\usepackage{booktabs}

\begin{table}[htbp]
  \centering
  \caption{Experimental comparison on validation split.}
  \label{tab:results}
  \begin{tabular}{@{}lcc@{}}
    \toprule
    \textbf{Model} & \textbf{Latency (ms)} & \textbf{Accuracy (\%)} \\
    \midrule
    Baseline       & 142.0                 & 88.4                   \\
    Proposed       & \textbf{64.5}         & \textbf{94.1}          \\
    \bottomrule
  \end{tabular}
\end{table}
```

### Physical Units (`siunitx`) & Chemical Formulas (`mhchem`)
```latex
\usepackage{siunitx}
\usepackage[version=4]{mhchem}

Acceleration reached \qty{9.81}{m/s^2} at \qty{298.15}{K} during \ce{2H2 + O2 -> 2H2O}.
```

---

## 3. LaTeX3 (`expl3` + `xparse` + `l3keys`) Quick Reference

![LaTeX3 and Python Scientific Computing](screenshots/03-python-scientific-and-snippets.png)

Inside `\ExplSyntaxOn ... \ExplSyntaxOff`, spaces and newlines are ignored (use `~` for a literal space), and `_` and `:` become letters used to structure module names and argument signatures (`\module_function:argspec`):

### Common `expl3` Argument Specifiers
| Specifier | Meaning |
| :--- | :--- |
| `N` | Single unbraced token (e.g. a macro or variable `\l_tmpa_tl`) |
| `n` | Standard braced token list `{...}` |
| `V` | Value of a variable before passing to base function |
| `v` | Value of a variable referenced by csname |
| `e` / `x` | Exhaustively expanded braced argument |
| `TF` / `T` / `F` | Branching true/false clauses |

### `expl3` Variable Naming Convention (Checked by `Expl3Linter`)
- `\l_<module>_<name>_<type>` — **Local** variable (`tl`, `int`, `fp`, `seq`, `clist`, `prop`, `bool`)
- `\g_<module>_<name>_<type>` — **Global** variable
- `\c_<module>_<name>_<type>` — **Constant**

### Minimal `xparse` + `expl3` Example
```latex
\usepackage{xparse}

\ExplSyntaxOn
\int_new:N \l_demo_acc_int

\cs_new_protected:Npn \demo_sum_up_to:n #1
  {
    \int_zero:N \l_demo_acc_int
    \int_step_inline:nn { #1 }
      { \int_add:Nn \l_demo_acc_int { ##1 } }
    \int_use:N \l_demo_acc_int
  }

% Public document-level command: \SumUpTo{10} -> 55
\NewDocumentCommand{\SumUpTo}{ m }
  { \demo_sum_up_to:n { #1 } }
\ExplSyntaxOff
```
