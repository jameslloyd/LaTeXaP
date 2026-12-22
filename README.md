> **LaTeXaP Documentation**  
> [**🏠 Main README**](README.md) · [📚 Docs Home](docs/README.md) · [⚡ Quick Start](docs/quick-start-guide.md) · [📖 How to Use](docs/how-to-use.md) · [🧩 Functions Reference](docs/features-and-functions-reference.md) · [⌨️ Shortcuts & LaTeX Guide](docs/keyboard-shortcuts-and-latex-guide.md) · [📝 Changelog](CHANGELOG.md)  
> **Specs:** [Academic Arch](docs/academic-suite-architecture.md) · [Academic UX](docs/academic-suite-ux.md) · [Fonts Arch](docs/custom-fonts-architecture.md) · [Fonts UX](docs/custom-fonts-ux.md) · [GitHub Arch](docs/github-repo-storage-architecture.md) · [GitHub UX](docs/github-repo-storage-ux.md)

---

<p align="center">
  <img src="Resources/AppIcon-1024.png" width="136" alt="LaTeXaP Icon" />
</p>

<h1 align="center">LaTeXaP — High-Performance Native Rust LaTeX3 Studio</h1>

<p align="center">
  <strong>100% Native Rust + GPU (<code>eframe</code> / <code>egui</code> + <code>wgpu</code> on Metal, DirectX 12 &amp; Vulkan) Studio for Authoring LaTeX3 (<code>expl3</code> + <code>xparse</code>) Documents with Live Tectonic Rendering &amp; Bidirectional SyncTeX</strong><br/>
  <sub>Latest Release: <strong>v0.7.0</strong> (Build 23) • macOS 14.0+ (arm64), Windows 10/11 (x64) &amp; Linux (x64 Wayland/X11) • Embedded Tectonic 0.17.0</sub>
</p>

<p align="center">
  <a href="https://github.com/jameslloyd/LaTeXaP/releases/latest">
    <img src="https://img.shields.io/github/v/release/jameslloyd/LaTeXaP?color=3949AB&label=release" alt="Latest Release" />
  </a>
  <a href="https://github.com/jameslloyd/LaTeXaP/releases">
    <img src="https://img.shields.io/github/downloads/jameslloyd/LaTeXaP/total?color=00897B" alt="Total Downloads" />
  </a>
  <a href="https://github.com/jameslloyd/LaTeXaP/actions/workflows/release.yml">
    <img src="https://img.shields.io/github/actions/workflow/status/jameslloyd/LaTeXaP/release.yml?label=macOS%20%7C%20Windows%20%7C%20Linux" alt="Cross-Platform Build" />
  </a>
  <img src="https://img.shields.io/badge/macOS-14.0%2B%20arm64-000000?logo=apple&logoColor=white" alt="macOS 14.0+" />
  <img src="https://img.shields.io/badge/Windows-10%2F11%20x64-0078D6?logo=windows&logoColor=white" alt="Windows 10/11 x64" />
  <img src="https://img.shields.io/badge/Linux-x64%20(Wayland%2FX11)-FCC624?logo=linux&logoColor=black" alt="Linux x64" />
  <img src="https://img.shields.io/badge/Rust-Native%20GPU-DEA584?logo=rust&logoColor=black" alt="Native Rust" />
  <img src="https://img.shields.io/badge/Tectonic-0.17.0-00897B?logo=latex&logoColor=white" alt="Embedded Tectonic 0.17.0" />
</p>

<p align="center">
  <a href="#quick-install"><strong>⚡ Quick Install (macOS)</strong></a> •
  <a href="#windows-install"><strong>🪟 Windows Installer</strong></a> •
  <a href="#linux-install"><strong>🐧 Linux (.deb &amp; .tar.gz)</strong></a> •
  <a href="#performance-architecture"><strong>🚀 Performance Benchmarks</strong></a> •
  <a href="docs/quick-start-guide.md"><strong>Quick Start Guide</strong></a> •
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

<a id="performance-architecture"></a>
## Native Rust Performance Architecture (`v0.7.0`)

Rebuilt from the ground up in **100% Native Rust** with zero WebView / Node / Electron runtime overhead across macOS, Windows, and Linux:

| Pipeline Stage | Measured Latency (Apple M-Series `--release` LTO) | Engine / Technique |
|---|---|---|
| **Incremental Keystroke Lexer** | **9 µs** (`0.009 ms`) | `xxh3_64` per-line token cache + single-pass byte DFA |
| **Cold Full-Buffer `expl3` Lexer** | **123 µs** (`0.12 ms`) | Zero-regex single-pass `expl3` + `xparse` scanner |
| **Full Static Analysis + UK Spellcheck** | **1.09 ms** (`1,091 µs`) | BibTeX + Outline + `expl3` Linter + Embedded SCOWL `en_GB` Hunspell & STEM Lexicon |
| **SyncTeX `.synctex.gz` Parse (569 boxes)** | **86 µs** (`0.086 ms`) | Zero-allocation raw `&[u8]` numeric scanner |
| **Bidirectional SyncTeX Query** | **1.68 µs** (`1,687 ns`) | `BTreeMap` forward + page-bucketed `FxHashMap` backward |
| **2.0× HiDPI PDF Page Rasterization** | **11.27 ms** | macOS `CoreGraphics.framework` / Windows & Linux pure-Rust `hayro` (`vello_cpu` AVX2/NEON SIMD) |
| **In-Process Tectonic (Incremental Prose)** | **134 ms** | Embedded `tectonic 0.17.0` (`PassSetting::Tex`, `reruns = 0`, zero spawn) |
| **In-Process Tectonic (Cold Multi-Pass)** | **339 ms** | Embedded `tectonic 0.17.0` (`expl3` + `xparse` + `l3fp` + `hyperref`) |

---

## Key Features

1. **Real-Time Incremental LaTeX3 (`expl3` & `xparse`) Compilation**
   - Links **Tectonic 0.17.0** directly in-process on macOS & Linux (and bundles standalone `tectonic.exe` with silent `CREATE_NO_WINDOW` isolation on Windows) with debounced live compilation, persistent `.aux`/`.bbl` reuse, automatic single-pass prose rebuilds via `xxh3_64` structural hashing, and a line-preserving **Fast Draft** toggle.
   - Zero TeX Live / MiKTeX setup required: Tectonic automatically fetches and caches missing CTAN packages on demand.

2. **5-Tab Collapsible Ribbon, Native OS Menu Bar & Split-Pane Editor + GPU PDF Preview**
   - **Office-Style 2-Tier Vector Ribbon**: Organizes studio tools into **Home**, **Insert**, **Design**, **Review & GitHub**, and **View**, paired with a native AppKit `NSMenu` bar on macOS (`⌘`/`⌥`) and a compact top menu bar on Windows & Linux (`Ctrl`/`Alt`).
   - **Single-Pass GPU Code Editor**: Word wrap (`ON` by default, `⌥Z` / `Alt+Z`), synchronized wrapped line-number & diagnostic gutter, inline regex Find & Replace (`⌘F` / `Ctrl+F`), smart `expl3`/`xparse` auto-completion, and hover spelling correction popovers over red-underlined words.
   - **Bidirectional SyncTeX**: **`⌘-Click` / `Ctrl-Click`** (or double-click) anywhere on the PDF preview to jump to the corresponding `.tex` line, or enable **Follow Cursor** (`⌥⌘J` / `Ctrl+Alt+J`) for live cursor-to-PDF tracking.

3. **Academic Authoring Suite, 3-Tier Font Studio & GitHub Multi-Project Sync**
   - **13 Starter Templates & Paper Setup Wizard (`⇧⌘N` / `Ctrl+Shift+N`)**: APA 7th, IEEE, ACM, MLA, STEM Lab Report, Thesis, Beamer, `expl3` Showcase, Python Scientific, and TikZ.
   - **CrossRef / DOI / arXiv / ISBN Citation Picker (`⇧⌘K` / `Ctrl+Shift+K`)**, Visual Math/Matrix/Spreadsheet Table/`pgfplots` Chart Studio, Plain-English Error Demystifier with 1-Click Auto-Fix, Pre-Flight Checklist, and Rubric Budgets.
   - **3-Tier Font Manager (`⇧⌘F` / `Ctrl+Shift+F`)**: Live specimen previews across **Custom Imported Fonts**, **CTAN Font Packages**, and **OS System Fonts** (macOS, Windows, and Linux) with one-click XeTeX `fontspec` role injection.
   - **GitHub Multi-Project Workspace (`⇧⌘G` / `Ctrl+Shift+G`)**: OS Keychain / Windows Credential Manager / Linux Secret Service integration, `projects/<slug>/` multi-manuscript repositories, commit history & version restore, and local AI commit message suggestions (`llama.cpp` GGUF, local Ollama, or sub-millisecond LaTeX Diff Analyzer).

---

## Installation

<a id="quick-install"></a>
### macOS (Apple Silicon, macOS 14.0+)
Run these commands in Terminal to install the latest release directly into `/Applications` without Gatekeeper prompts:

```bash
curl -fsSL -o /tmp/LaTeXaP.zip https://github.com/jameslloyd/LaTeXaP/releases/latest/download/LaTeXaP-macOS.zip
ditto -x -k /tmp/LaTeXaP.zip /Applications
xattr -cr /Applications/LaTeXaP.app
rm -f /tmp/LaTeXaP.zip
open /Applications/LaTeXaP.app
```

<a id="windows-install"></a>
### Windows (Windows 10/11 x64 — Native DirectX 12 / Vulkan)
1. **Installer (`Setup.exe`)**: Download and run [**`LaTeXaP-Windows-x64-Setup.exe`**](https://github.com/jameslloyd/LaTeXaP/releases/latest/download/LaTeXaP-Windows-x64-Setup.exe) (per-user installer with Start Menu & Desktop shortcuts and bundled `tectonic.exe` — no Administrator UAC prompt or MiKTeX required).
2. **Portable (`.zip`)**: Or download [**`LaTeXaP-Windows-x64.zip`**](https://github.com/jameslloyd/LaTeXaP/releases/latest/download/LaTeXaP-Windows-x64.zip), extract anywhere, and run `LaTeXaP.exe`.

<a id="linux-install"></a>
### Linux (x86_64 — Wayland & X11 Vulkan / OpenGL)
- **Ubuntu / Debian (`.deb`)**:
  ```bash
  curl -fsSL -o /tmp/LaTeXaP-Linux-x64.deb https://github.com/jameslloyd/LaTeXaP/releases/latest/download/LaTeXaP-Linux-x64.deb
  sudo apt install /tmp/LaTeXaP-Linux-x64.deb
  latexap
  ```
- **Portable Tarball (`.tar.gz`)**:
  ```bash
  curl -fsSL https://github.com/jameslloyd/LaTeXaP/releases/latest/download/LaTeXaP-Linux-x64.tar.gz | tar -xz
  ./LaTeXaP-v0.7.0-Linux-x64/LaTeXaP
  ```

---

## Building & Cross-Packaging from Source

### Native Build & Test Suite
```bash
cargo test --workspace
cargo run --release -p latexap-app
```

### Package Releases Locally (from macOS)
```bash
# 1. macOS .app bundle + LaTeXaP-macOS.zip
./scripts/package_app.sh

# 2. Windows x64 LaTeXaP.exe + LaTeXaP-Windows-x64.zip (+ Setup.exe via makensis)
#    Requires: brew install cargo-xwin makensis
./scripts/package_windows_from_mac.sh

# 3. Linux x64 LaTeXaP + .tar.gz + .deb (via Docker or cargo-zigbuild)
./scripts/package_linux_from_mac.sh
```
