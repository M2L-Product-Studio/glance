#!/usr/bin/env bash
# Prints the GitHub release notes for a version. Usage: scripts/release-notes.sh <version> <sha256>
set -euo pipefail
VERSION="$1"
SHA="$2"
NOTES_FILE="$(dirname "$0")/../docs/releases/$VERSION.md"
WHATS_NEW=""
[[ -f "$NOTES_FILE" ]] && WHATS_NEW="$(cat "$NOTES_FILE")"

cat <<EOF
<p align="center"><img src="https://raw.githubusercontent.com/M2L-Product-Studio/glance/v$VERSION/assets/logo.png" width="96" alt="Glance"></p>

**CPU and RAM at a glance, right in your macOS menu bar.** A product by [M2L Product Studio](https://m2l.studio).

$WHATS_NEW

## Install

With [Homebrew](https://brew.sh):

\`\`\`bash
brew tap m2l-product-studio/tap
brew trust --cask m2l-product-studio/tap/glance
brew install --cask m2l-product-studio/tap/glance
\`\`\`

Or download **Glance-$VERSION.zip** below, unzip it and drag \`Glance.app\` to \`/Applications\`.

> [!NOTE]
> Glance is ad-hoc signed, not notarized by Apple. If macOS blocks it on first launch, right-click \`Glance.app\` → **Open**, or run:
> \`\`\`bash
> xattr -dr com.apple.quarantine /Applications/Glance.app
> \`\`\`

## Requirements

- macOS 13 Ventura or later
- Apple Silicon or Intel (universal binary)

## Checksum

\`\`\`
SHA-256  $SHA  Glance-$VERSION.zip
\`\`\`
EOF
