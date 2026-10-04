#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
APP=${1:?Usage: embed-sparkle.sh /path/to/App.app}
SPARKLE="$ROOT/.build/artifacts/sparkle/Sparkle"
mkdir -p "$APP/Contents/Frameworks" "$APP/Contents/Resources/Licenses"
ditto "$SPARKLE/Sparkle.xcframework/macos-arm64_x86_64/Sparkle.framework" \
  "$APP/Contents/Frameworks/Sparkle.framework"
cp "$SPARKLE/LICENSE" "$APP/Contents/Resources/Licenses/Sparkle.txt"
codesign --verify --deep --strict "$APP/Contents/Frameworks/Sparkle.framework"
