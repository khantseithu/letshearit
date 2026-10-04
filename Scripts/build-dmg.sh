#!/bin/sh
set -eu

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
cd "$ROOT"
swift build -c release --arch arm64
UV=$(command -v uv) || { echo "Install uv to package the speech setup tool." >&2; exit 1; }
VERSION=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Resources/Info.plist)
OUTPUT=${1:-"$ROOT/dist/LetsHearIt-$VERSION-arm64.dmg"}
mkdir -p "$(dirname "$OUTPUT")"
STAGING=$(mktemp -d "${TMPDIR:-/tmp}/letshearit-dmg.XXXXXX")
trap 'rm -rf "$STAGING"' EXIT INT TERM
APP="$STAGING/Let’s Hear It.app"
RUNTIME="$APP/Contents/Resources/SpeechRuntime"
mkdir -p "$APP/Contents/MacOS" "$RUNTIME/Scripts" "$RUNTIME/bin" "$RUNTIME/Licenses"
cp .build/arm64-apple-macosx/release/LetsHearIt "$APP/Contents/MacOS/LetsHearIt"
cp Resources/Info.plist "$APP/Contents/Info.plist"
Scripts/embed-sparkle.sh "$APP"
Scripts/build-app-icon.sh "$APP/Contents/Resources/AppIcon.icns"
cp Scripts/tts_worker.py Scripts/setup-local-tts.sh "$RUNTIME/Scripts/"
cp pyproject.toml uv.lock "$RUNTIME/"
cp "$UV" "$RUNTIME/bin/uv"
UV_VERSION=$("$UV" --version | awk '{print $2}')
"$UV" --version > "$RUNTIME/Licenses/uv-version.txt"
for LICENSE in LICENSE-MIT LICENSE-APACHE; do
  curl --fail --location --silent --show-error \
    "https://raw.githubusercontent.com/astral-sh/uv/$UV_VERSION/$LICENSE" \
    -o "$RUNTIME/Licenses/$LICENSE"
done
codesign --force --sign - "$RUNTIME/bin/uv"
codesign --force --sign - "$APP"
codesign --verify --deep --strict "$APP"
ln -s /Applications "$STAGING/Applications"
cat > "$STAGING/Installation.txt" <<'EOF'
Let’s Hear It — Apple Silicon, macOS 15 or later

Drag Let’s Hear It.app into Applications, then open it from Applications.

Choose Set up speech to install Python and the pinned speech dependencies.
Choose Download voice to download the narration model. Setup requires an
internet connection; listening runs locally after setup.

Books and runtime files are stored under ~/Library/Application Support/LetsHearIt.

This local build is ad-hoc signed and has not been notarized by Apple.
EOF
hdiutil create -volname "Let’s Hear It" -srcfolder "$STAGING" -format UDZO -ov "$OUTPUT"
hdiutil verify "$OUTPUT"
echo "Created $OUTPUT"
