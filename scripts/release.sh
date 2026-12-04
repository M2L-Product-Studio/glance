#!/usr/bin/env bash
# Publishes a GitHub release for the given version and bumps the Homebrew cask.
# Usage: scripts/release.sh <version> <zip> [app]     (normally via `make release`)
# Requires: gh (authenticated), git push access to M2L-Product-Studio/glance and M2L-Product-Studio/homebrew-tap.
set -euo pipefail

VERSION="$1"
ZIP="$2"
APP="${3:-}"
REPO="M2L-Product-Studio/glance"
TAP_REPO="M2L-Product-Studio/homebrew-tap"
TAG="v$VERSION"
SHA=$(shasum -a 256 "$ZIP" | cut -d' ' -f1)

# Notarized builds (make release DEVELOPER_ID=... NOTARY_PROFILE=...) carry a stapled ticket.
NOTARIZED=0
if [[ -n "$APP" ]] && xcrun stapler validate "$APP" >/dev/null 2>&1; then NOTARIZED=1; fi
echo "Notarized: $([[ $NOTARIZED == 1 ]] && echo yes || echo no)"

if [[ -n "$(git status --porcelain)" ]]; then
  echo "error: working tree has uncommitted changes" >&2; exit 1
fi
if gh release view "$TAG" --repo "$REPO" >/dev/null 2>&1; then
  echo "error: release $TAG already exists; bump CFBundleShortVersionString in Resources/Info.plist" >&2; exit 1
fi

git push origin HEAD

NOTES=$(scripts/release-notes.sh "$VERSION" "$SHA" "$NOTARIZED")
gh release create "$TAG" "$ZIP" --repo "$REPO" --target "$(git rev-parse HEAD)" \
  --title "Glance $VERSION" --notes "$NOTES"

# Bump the cask in the tap.
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
git clone --quiet --depth 1 "git@github.com:$TAP_REPO.git" "$TMP/tap"
CASK="$TMP/tap/Casks/glance.rb"
sed -i '' -E "s/^  version \".*\"/  version \"$VERSION\"/; s/^  sha256 \".*\"/  sha256 \"$SHA\"/" "$CASK"
if [[ $NOTARIZED == 1 ]]; then
  # The Gatekeeper workaround is no longer needed: drop the caveats block.
  perl -0pi -e 's/\n  caveats <<~EOS\n.*?\n  EOS\n//s' "$CASK"
fi
git -C "$TMP/tap" commit --quiet -am "glance $VERSION"
git -C "$TMP/tap" push --quiet

echo "Released Glance $VERSION ($SHA)"
