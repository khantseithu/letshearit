#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
cd "$ROOT"
swift build
APP="$ROOT/.build/Let’s Hear It.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp .build/debug/LetsHearIt "$APP/Contents/MacOS/LetsHearIt"
cp Resources/Info.plist "$APP/Contents/Info.plist"
Scripts/build-app-icon.sh "$APP/Contents/Resources/AppIcon.icns"
open "$APP"
