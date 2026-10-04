#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
cd "$ROOT"
PREPARE_ONLY=false
if [ "${1:-}" = "--prepare-only" ]; then PREPARE_ONLY=true; shift; fi
NOTES=${1:?Usage: publish-release.sh [--prepare-only] /path/to/release-notes.md}
[ -f "$NOTES" ] || { echo "Release notes not found: $NOTES" >&2; exit 1; }
VERSION=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Resources/Info.plist)
TAG="v$VERSION"
REPO="khantseithu/letshearit-updates"
OUTPUT="$ROOT/dist/$TAG"
TOOLS="$ROOT/.build/artifacts/sparkle/Sparkle/bin"
if [ "$PREPARE_ONLY" = false ]; then
  [ -z "$(git status --porcelain)" ] || { echo "Commit release changes before publishing." >&2; exit 1; }
  [ "$(gh repo view "$REPO" --json visibility --jq .visibility)" = PUBLIC ] || {
    echo "The update repository must be public." >&2; exit 1;
  }
  if gh api "repos/$REPO/releases/tags/$TAG" >/dev/null 2>&1; then
    echo "$TAG already exists. Increment both versions in Resources/Info.plist." >&2; exit 1
  fi
fi
swift package resolve
PUBLIC_KEY=$("$TOOLS/generate_keys" --account letshearit -p)
[ "$PUBLIC_KEY" = "$(/usr/libexec/PlistBuddy -c 'Print :SUPublicEDKey' Resources/Info.plist)" ] || {
  echo "The letshearit Keychain signing key does not match SUPublicEDKey." >&2; exit 1;
}
mkdir -p "$OUTPUT"
ARCHIVE="LetsHearIt-$VERSION-arm64.dmg"
Scripts/build-dmg.sh "$OUTPUT/$ARCHIVE"
cp "$NOTES" "$OUTPUT/LetsHearIt-$VERSION-arm64.md"
rm -f "$OUTPUT/appcast.xml"
"$TOOLS/generate_appcast" --account letshearit --maximum-deltas 0 --embed-release-notes \
  --download-url-prefix "https://github.com/$REPO/releases/download/$TAG/" \
  --link "https://github.com/$REPO/releases/tag/$TAG" "$OUTPUT"
"$TOOLS/sign_update" --verify --account letshearit "$OUTPUT/appcast.xml"
(cd "$OUTPUT" && shasum -a 256 "$ARCHIVE" appcast.xml > SHA256SUMS.txt)
if [ "$PREPARE_ONLY" = true ]; then echo "Release prepared in $OUTPUT"; exit 0; fi
COMMIT=$(git rev-parse HEAD)
git push origin HEAD
if git rev-parse --verify "refs/tags/$TAG" >/dev/null 2>&1; then
  [ "$(git rev-parse "$TAG^{commit}")" = "$COMMIT" ] || {
    echo "$TAG already points to a different source commit." >&2; exit 1;
  }
else
  git tag "$TAG" "$COMMIT"
fi
git push origin "$TAG"
gh release create "$TAG" "$OUTPUT/$ARCHIVE" "$OUTPUT/appcast.xml" "$OUTPUT/SHA256SUMS.txt" \
  --repo "$REPO" --title "Let’s Hear It $VERSION" --notes-file "$NOTES" --latest
