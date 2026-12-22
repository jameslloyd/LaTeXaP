#!/usr/bin/env zsh
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$PROJECT_DIR"

VERSION="0.7.0"
TARGET="x86_64-unknown-linux-gnu"

echo "=== Building LaTeXaP v${VERSION} for Linux x64 (${TARGET}) from macOS ==="

mkdir -p "$PROJECT_DIR/build"

if command -v docker >/dev/null 2>&1 && docker info >/dev/null 2>&1; then
  echo "Docker daemon detected — building full in-process Tectonic + hayro SIMD Linux binary & .deb package..."
  docker run --rm --platform linux/amd64 \
    -v "$PROJECT_DIR":/workspace \
    -w /workspace \
    rust:1-bookworm \
    bash -c '
      set -euo pipefail
      apt-get update -qq
      apt-get install -y -qq --no-install-recommends \
        pkg-config g++ libharfbuzz-dev libicu-dev libfontconfig1-dev \
        libfreetype-dev libgraphite2-dev libpng-dev zlib1g-dev dpkg-dev
      cargo build --release -p latexap-app --target x86_64-unknown-linux-gnu
      bash ./scripts/assemble_linux_packages.sh target/x86_64-unknown-linux-gnu/release/LaTeXaP
    '
elif command -v cargo-zigbuild >/dev/null 2>&1; then
  echo "Docker not running — cross-compiling pure-Rust Linux x64 binary via cargo-zigbuild + bundled Tectonic..."
  if ! rustup target list --installed | grep -q "^${TARGET}$"; then
    rustup target add "$TARGET"
  fi
  cargo zigbuild --release --target "$TARGET" --no-default-features -p latexap-app

  LIN_CACHE="$PROJECT_DIR/build/tectonic-cache-linux"
  mkdir -p "$LIN_CACHE"
  if [[ ! -x "$LIN_CACHE/tectonic" ]]; then
    curl -fsSL "https://github.com/tectonic-typesetting/tectonic/releases/download/tectonic%400.17.0/tectonic-0.17.0-x86_64-unknown-linux-gnu.tar.gz" | tar -xz -C "$LIN_CACHE"
    chmod +x "$LIN_CACHE/tectonic"
  fi
  bash "$PROJECT_DIR/scripts/assemble_linux_packages.sh" \
    "$PROJECT_DIR/target/${TARGET}/release/LaTeXaP" \
    "$LIN_CACHE/tectonic"
else
  echo "Error: To build Linux x64 packages from macOS, either:"
  echo "  1) Start Docker Desktop (recommended — links in-process Tectonic C++ & builds .deb + .tar.gz), OR"
  echo "  2) Install zig + cargo-zigbuild: 'brew install zig cargo-zigbuild'"
  exit 1
fi
