#!/usr/bin/env zsh
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$PROJECT_DIR"

VERSION="0.7.0"
BUILD_NUM="23"

echo "Building LaTeXaP v${VERSION} for macOS (Release — LTO + native Apple Silicon SIMD)..."
cargo build --release -p latexap-app

APP_DIR="$PROJECT_DIR/build/LaTeXaP.app"
CONTENTS_DIR="$APP_DIR/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"

rm -rf "$APP_DIR"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR"

cp "$PROJECT_DIR/target/release/LaTeXaP" "$MACOS_DIR/LaTeXaP"
chmod +x "$MACOS_DIR/LaTeXaP"

# Embed AppIcon.icns and AppIcon-1024.png
if [[ -f "$PROJECT_DIR/Resources/AppIcon.icns" ]]; then
  cp "$PROJECT_DIR/Resources/AppIcon.icns" "$RESOURCES_DIR/AppIcon.icns"
fi
if [[ -f "$PROJECT_DIR/Resources/AppIcon-1024.png" ]]; then
  cp "$PROJECT_DIR/Resources/AppIcon-1024.png" "$RESOURCES_DIR/AppIcon-1024.png"
fi

# Embed standalone Tectonic binary fallback inside Resources so subprocess hard-kill mode is 100% self-contained
TECTONIC_CACHE="$PROJECT_DIR/build/tectonic-cache-macos"
mkdir -p "$TECTONIC_CACHE"
if [[ ! -x "$TECTONIC_CACHE/tectonic" ]]; then
  if [[ -x "/Users/james/code/LaTeXaP/.build/tectonic-standalone/tectonic" ]]; then
    cp "/Users/james/code/LaTeXaP/.build/tectonic-standalone/tectonic" "$TECTONIC_CACHE/tectonic"
    chmod +x "$TECTONIC_CACHE/tectonic"
  else
    echo "Downloading standalone Tectonic 0.17.0 fallback binary for macOS arm64..."
    curl -fsSL "https://github.com/tectonic-typesetting/tectonic/releases/download/tectonic%400.17.0/tectonic-0.17.0-aarch64-apple-darwin.tar.gz" | tar -xz -C "$TECTONIC_CACHE"
    chmod +x "$TECTONIC_CACHE/tectonic"
  fi
fi

if [[ -x "$TECTONIC_CACHE/tectonic" ]]; then
  echo "Embedding standalone Tectonic fallback binary..."
  cp "$TECTONIC_CACHE/tectonic" "$RESOURCES_DIR/tectonic"
  chmod +x "$RESOURCES_DIR/tectonic"
elif command -v tectonic >/dev/null 2>&1; then
  TECTONIC_PATH="$(command -v tectonic)"
  echo "Embedding local Tectonic fallback binary from $TECTONIC_PATH..."
  cp "$TECTONIC_PATH" "$RESOURCES_DIR/tectonic"
  chmod +x "$RESOURCES_DIR/tectonic"
fi

if [[ -f "$RESOURCES_DIR/tectonic" ]]; then
  xattr -cr "$RESOURCES_DIR/tectonic" 2>/dev/null || true
  codesign --force --sign - "$RESOURCES_DIR/tectonic"
fi

cat << EOF > "$CONTENTS_DIR/Info.plist"
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleExecutable</key>
    <string>LaTeXaP</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>com.latexap.studio</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>LaTeXaP</string>
    <key>CFBundleDisplayName</key>
    <string>LaTeXaP</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>${VERSION}</string>
    <key>CFBundleVersion</key>
    <string>${BUILD_NUM}</string>
    <key>NSHumanReadableCopyright</key>
    <string>https://github.com/jameslloyd/LaTeXaP.git</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSPrincipalClass</key>
    <string>NSApplication</string>
</dict>
</plist>
EOF

xattr -cr "$APP_DIR" 2>/dev/null || true
codesign --force --deep --sign - "$APP_DIR"
codesign --verify --deep --strict --verbose=2 "$APP_DIR"
touch "$APP_DIR"

VERSIONED_ZIP="$PROJECT_DIR/build/LaTeXaP-v${VERSION}-macOS.zip"
LATEST_ZIP="$PROJECT_DIR/build/LaTeXaP-macOS.zip"
rm -f "$VERSIONED_ZIP" "$LATEST_ZIP"
ditto -c -k --sequesterRsrc --keepParent "$APP_DIR" "$VERSIONED_ZIP"
cp "$VERSIONED_ZIP" "$LATEST_ZIP"

echo "Packaged macOS app bundle (v${VERSION}):"
echo "  - App:           $APP_DIR"
echo "  - Versioned Zip: $VERSIONED_ZIP"
echo "  - Stable Zip:    $LATEST_ZIP"
