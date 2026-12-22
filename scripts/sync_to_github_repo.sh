#!/usr/bin/env zsh
set -euo pipefail

# Safely syncs this Rust multi-platform workspace onto the existing `jameslloyd/LaTeXaP`
# Git history (preserving all prior commits, v0.1..v0.6.2 tags, docs/, and CHANGELOG.md)
# WITHOUT pushing until you review `git status` / `git log` and run `git push`.

RUST_DIR="$(cd "$(dirname "$0")/.." && pwd)"
LEGACY_REPO="${1:-/Users/james/code/LaTeXaP}"

if [[ ! -d "$LEGACY_REPO/.git" ]]; then
  echo "Error: Could not find existing .git repository at $LEGACY_REPO"
  exit 1
fi

echo "Syncing Git history from $LEGACY_REPO (origin -> https://github.com/jameslloyd/LaTeXaP.git)..."
rm -rf "$RUST_DIR/.git"
cp -R "$LEGACY_REPO/.git" "$RUST_DIR/.git"

cd "$RUST_DIR"
git checkout -B main

echo ""
echo "Git history connected! Current status against v0.6.2:"
git status -sb
echo ""
echo "When ready to commit and publish v0.7.0 to https://github.com/jameslloyd/LaTeXaP:"
echo "  git add -A"
echo "  git commit -m 'Release v0.7.0: Native Rust multi-platform rewrite (macOS, Windows & Linux)'"
echo "  git tag v0.7.0"
echo "  git push origin main --tags"
