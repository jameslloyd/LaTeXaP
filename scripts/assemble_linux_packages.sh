#!/usr/bin/env bash
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$PROJECT_DIR"

VERSION="0.7.0"
BIN_PATH="${1:?Usage: assemble_linux_packages.sh <path-to-LaTeXaP-binary> [optional-tectonic-binary]}"
OPTIONAL_TECTONIC="${2:-}"

DIST_ROOT="$PROJECT_DIR/build/linux-dist"
TAR_STAGE="$DIST_ROOT/LaTeXaP-v${VERSION}-Linux-x64"
rm -rf "$DIST_ROOT"
mkdir -p "$TAR_STAGE"

cp "$BIN_PATH" "$TAR_STAGE/LaTeXaP"
chmod 755 "$TAR_STAGE/LaTeXaP"
if [[ -n "$OPTIONAL_TECTONIC" && -f "$OPTIONAL_TECTONIC" ]]; then
  cp "$OPTIONAL_TECTONIC" "$TAR_STAGE/tectonic"
  chmod 755 "$TAR_STAGE/tectonic"
fi
cp "$PROJECT_DIR/Resources/AppIcon-1024.png" "$TAR_STAGE/latexap.png"
cp "$PROJECT_DIR/README.md" "$TAR_STAGE/README.md"

cat << 'EOF' > "$TAR_STAGE/latexap.desktop"
[Desktop Entry]
Type=Application
Name=LaTeXaP
GenericName=LaTeX3 Studio
Comment=High-Performance Native Rust LaTeX3 (expl3 + xparse) Studio
Exec=LaTeXaP %F
Icon=latexap
Terminal=false
Categories=Office;Publishing;Development;Science;
MimeType=text/x-tex;text/x-bibtex;
StartupWMClass=LaTeXaP
EOF

TAR_OUT="$PROJECT_DIR/build/LaTeXaP-Linux-x64.tar.gz"
TAR_VER_OUT="$PROJECT_DIR/build/LaTeXaP-v${VERSION}-Linux-x64.tar.gz"
rm -f "$TAR_OUT" "$TAR_VER_OUT"
tar -czf "$TAR_VER_OUT" -C "$DIST_ROOT" "LaTeXaP-v${VERSION}-Linux-x64"
cp "$TAR_VER_OUT" "$TAR_OUT"

echo "Packaged Linux tar.gz archives:"
echo "  - $TAR_OUT"
echo "  - $TAR_VER_OUT"

# Build Debian/Ubuntu `.deb` package whenever `dpkg-deb` is available
if command -v dpkg-deb >/dev/null 2>&1; then
  DEB_ROOT="$DIST_ROOT/deb-pkg"
  mkdir -p "$DEB_ROOT/DEBIAN" \
           "$DEB_ROOT/usr/bin" \
           "$DEB_ROOT/usr/lib/latexap" \
           "$DEB_ROOT/usr/share/applications" \
           "$DEB_ROOT/usr/share/icons/hicolor/512x512/apps"

  cp "$BIN_PATH" "$DEB_ROOT/usr/bin/LaTeXaP"
  chmod 755 "$DEB_ROOT/usr/bin/LaTeXaP"
  ln -sf LaTeXaP "$DEB_ROOT/usr/bin/latexap"

  if [[ -n "$OPTIONAL_TECTONIC" && -f "$OPTIONAL_TECTONIC" ]]; then
    cp "$OPTIONAL_TECTONIC" "$DEB_ROOT/usr/lib/latexap/tectonic"
    chmod 755 "$DEB_ROOT/usr/lib/latexap/tectonic"
  fi

  cp "$TAR_STAGE/latexap.desktop" "$DEB_ROOT/usr/share/applications/latexap.desktop"
  cp "$PROJECT_DIR/Resources/AppIcon-1024.png" "$DEB_ROOT/usr/share/icons/hicolor/512x512/apps/latexap.png"

  cat << EOF > "$DEB_ROOT/DEBIAN/control"
Package: latexap
Version: ${VERSION}
Section: tex
Priority: optional
Architecture: amd64
Depends: libc6, libfontconfig1, libfreetype6, libxkbcommon0
Maintainer: LaTeXaP Contributors <https://github.com/jameslloyd/LaTeXaP>
Homepage: https://github.com/jameslloyd/LaTeXaP
Description: High-Performance Native Rust LaTeX3 (expl3 + xparse) Studio
 GPU-accelerated native Rust LaTeX3 authoring studio with live Tectonic
 compilation, bidirectional SyncTeX, academic citation & pre-flight suite,
 custom font manager, and GitHub multi-project workspace sync.
EOF

  DEB_OUT="$PROJECT_DIR/build/LaTeXaP-Linux-x64.deb"
  DEB_VER_OUT="$PROJECT_DIR/build/LaTeXaP-v${VERSION}-Linux-x64.deb"
  rm -f "$DEB_OUT" "$DEB_VER_OUT"
  dpkg-deb --build --root-owner-group "$DEB_ROOT" "$DEB_VER_OUT"
  cp "$DEB_VER_OUT" "$DEB_OUT"
  echo "Packaged Debian/Ubuntu .deb archives:"
  echo "  - $DEB_OUT"
  echo "  - $DEB_VER_OUT"
fi
