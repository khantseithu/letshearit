#!/bin/sh
set -eu

BUNDLED_ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
ROOT=${1:-$BUNDLED_ROOT}
if [ "$ROOT" != "$BUNDLED_ROOT" ]; then
  mkdir -p "$ROOT"
  cp "$BUNDLED_ROOT/pyproject.toml" "$BUNDLED_ROOT/uv.lock" "$ROOT/"
fi
cd "$ROOT"
if [ -x "$BUNDLED_ROOT/bin/uv" ]; then
  UV="$BUNDLED_ROOT/bin/uv"
else
  if ! command -v uv >/dev/null 2>&1; then
    for candidate in /opt/homebrew/bin/uv /usr/local/bin/uv "$HOME/.local/bin/uv"; do
      if [ -x "$candidate" ]; then PATH="$(dirname "$candidate"):$PATH"; export PATH; break; fi
    done
  fi
  UV=$(command -v uv) || {
    echo "Install uv first: https://docs.astral.sh/uv/getting-started/installation/" >&2
    exit 1
  }
fi
UV_PROJECT_ENVIRONMENT="$ROOT/.venv" "$UV" sync --locked --python 3.12
echo "Local speech runtime installed. The app downloads the voice model only when you choose Download voice."
