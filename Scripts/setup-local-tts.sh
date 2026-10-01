#!/bin/sh
set -eu

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
cd "$ROOT"
if ! command -v uv >/dev/null 2>&1; then
  for candidate in /opt/homebrew/bin/uv /usr/local/bin/uv "$HOME/.local/bin/uv"; do
    if [ -x "$candidate" ]; then PATH="$(dirname "$candidate"):$PATH"; export PATH; break; fi
  done
fi
command -v uv >/dev/null 2>&1 || {
  echo "Install uv first: https://docs.astral.sh/uv/getting-started/installation/" >&2
  exit 1
}
uv sync --python 3.12
echo "Local speech runtime installed. The app downloads the voice model only when you choose Download voice."
