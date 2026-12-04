#!/usr/bin/env bash
# Prints the GitHub release notes for a version. Usage: scripts/release-notes.sh <version> <sha256>
set -euo pipefail
VERSION="$1"
SHA="$2"
NOTARIZED="${3:-0}"
NOTES_FILE="$(dirname "$0")/../docs/releases/$VERSION.md"
WHATS_NEW=""
[[ -f "$NOTES_FILE" ]] && WHATS_NEW="$(cat "$NOTES_FILE")"

GATEKEEPER_NOTE=""
if [[ "$NOTARIZED" != 1 ]]; then
  GATEKEEPER_NOTE='> [!NOTE]
> Glance is not notarized by Apple yet, so macOS blocks it on first launch. Open **System Settings › Privacy & Security** and click **Open Anyway**, or run:
> ```bash
> xattr -dr com.apple.quarantine /Applications/Glance.app
> ```'
fi

cat <<EOF
<p align="center"><img src="https://raw.githubusercontent.com/M2L-Product-Studio/glance/v$VERSION/assets/logo.png" width="96" alt="Glance"></p>

**CPU and RAM at a glance, right in your macOS menu bar.** A product by [M2L Product Studio](https://m2l.studio).

$WHATS_NEW

## Install

With [Homebrew](https://brew.sh):

\`\`\`bash
brew tap m2l-product-studio/tap
brew trust m2l-product-studio/tap
brew install --cask glance
\`\`\`

\`brew trust\` is a one-time approval Homebrew asks for any tap outside its official repository.

Or download **Glance-$VERSION.zip** below, unzip it and drag \`Glance.app\` to \`/Applications\`.

$GATEKEEPER_NOTE

## Requirements

- macOS 13 Ventura or later
- Apple Silicon or Intel (universal binary)

## Checksum

\`\`\`
SHA-256  $SHA  Glance-$VERSION.zip
\`\`\`
EOF
