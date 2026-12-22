#!/usr/bin/env zsh
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$PROJECT_DIR"

VERSION="0.7.0"
TARGET="x86_64-pc-windows-msvc"

echo "=== Cross-Compiling LaTeXaP v${VERSION} for Windows x64 (${TARGET}) from macOS ==="

if command -v cargo-xwin >/dev/null 2>&1 && command -v rustup >/dev/null 2>&1; then
  if ! rustup target list --installed | grep -q "^${TARGET}$"; then
    echo "Adding Rust target ${TARGET}..."
    rustup target add "$TARGET"
  fi
  echo "Building LaTeXaP.exe natively via cargo-xwin (Pure-Rust hayro SIMD PDF + DirectX 12 / Vulkan wgpu)..."
  cargo xwin build --release --target "$TARGET" --no-default-features -p latexap-app
elif command -v docker >/dev/null 2>&1 && docker info >/dev/null 2>&1; then
  echo "Building LaTeXaP.exe via official messense/cargo-xwin Docker container..."
  docker run --rm \
    -v "$PROJECT_DIR":/workspace \
    -w /workspace \
    ghcr.io/rust-cross/cargo-xwin:latest \
    cargo xwin build --release --target "$TARGET" --no-default-features -p latexap-app
else
  echo "Error: To cross-compile Windows x64 executables from macOS, either:"
  echo "  1) Start Docker Desktop (zero local toolchain setup — uses ghcr.io/rust-cross/cargo-xwin), OR"
  echo "  2) Install rustup + cargo-xwin: 'brew install rustup cargo-xwin && rustup-init -y'"
  exit 1
fi

WIN_CACHE="$PROJECT_DIR/build/tectonic-cache-windows"
mkdir -p "$WIN_CACHE"
if [[ ! -f "$WIN_CACHE/tectonic.exe" ]]; then
  echo "Downloading official prebuilt Tectonic 0.17.0 for Windows x64..."
  curl -fsSL -o "$WIN_CACHE/tectonic-win.zip" \
    "https://github.com/tectonic-typesetting/tectonic/releases/download/tectonic%400.17.0/tectonic-0.17.0-x86_64-pc-windows-msvc.zip"
  unzip -oq "$WIN_CACHE/tectonic-win.zip" -d "$WIN_CACHE"
  rm -f "$WIN_CACHE/tectonic-win.zip"
fi

DIST_ROOT="$PROJECT_DIR/build/windows-dist"
STAGE_DIR="$DIST_ROOT/LaTeXaP"
rm -rf "$DIST_ROOT"
mkdir -p "$STAGE_DIR"

cp "$PROJECT_DIR/target/${TARGET}/release/LaTeXaP.exe" "$STAGE_DIR/LaTeXaP.exe"
cp "$WIN_CACHE/tectonic.exe" "$STAGE_DIR/tectonic.exe"
cp "$PROJECT_DIR/Resources/AppIcon.ico" "$STAGE_DIR/AppIcon.ico"
cp "$PROJECT_DIR/README.md" "$STAGE_DIR/README.md"

WIN_ZIP="$PROJECT_DIR/build/LaTeXaP-Windows-x64.zip"
WIN_VER_ZIP="$PROJECT_DIR/build/LaTeXaP-v${VERSION}-Windows-x64.zip"
rm -f "$WIN_ZIP" "$WIN_VER_ZIP"
(cd "$DIST_ROOT" && zip -rq "$WIN_VER_ZIP" LaTeXaP)
cp "$WIN_VER_ZIP" "$WIN_ZIP"

echo "Packaged Windows x64 portable archives:"
echo "  - $WIN_ZIP"
echo "  - $WIN_VER_ZIP"

if command -v makensis >/dev/null 2>&1; then
  echo "Building Windows NSIS Setup Installer (LaTeXaP-Windows-x64-Setup.exe)..."
  makensis \
    -DAPP_VERSION="$VERSION" \
    -DDIST_DIR="$STAGE_DIR" \
    -DOUT_FILE="$PROJECT_DIR/build/LaTeXaP-Windows-x64-Setup.exe" \
    "$PROJECT_DIR/installer/windows.nsi"
  echo "  - $PROJECT_DIR/build/LaTeXaP-Windows-x64-Setup.exe"
else
  echo "Tip: Install 'brew install makensis' to also generate LaTeXaP-Windows-x64-Setup.exe locally."
fi
