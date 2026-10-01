#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
OUTPUT=${1:?Usage: build-app-icon.sh OUTPUT.icns}
ICONSET=$(mktemp -d "${TMPDIR:-/tmp}/letshearit-icon.XXXXXX").iconset
mkdir -p "$ICONSET"
trap 'rm -rf "${ICONSET%.iconset}" "$ICONSET"' EXIT

for SIZE in 16 32 128 256 512; do
    sips -z "$SIZE" "$SIZE" "$ROOT/Resources/AppLogo.png" --out "$ICONSET/icon_${SIZE}x${SIZE}.png" >/dev/null
    DOUBLE=$((SIZE * 2))
    sips -z "$DOUBLE" "$DOUBLE" "$ROOT/Resources/AppLogo.png" --out "$ICONSET/icon_${SIZE}x${SIZE}@2x.png" >/dev/null
done

iconutil -c icns "$ICONSET" -o "$OUTPUT"
