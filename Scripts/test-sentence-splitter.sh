#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
OUTPUT="${TMPDIR:-/tmp}/letshearit-sentence-tests-$$"
trap 'rm -f "$OUTPUT"' EXIT INT TERM
cd "$ROOT"
swiftc Sources/LetsHearIt/Domain.swift Scripts/test_sentence_splitter.swift \
  -framework NaturalLanguage -o "$OUTPUT"
"$OUTPUT"
