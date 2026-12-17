#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
archive=$(realpath "$1")
export UV_CACHE_DIR=$(uv cache dir)
sandbox=$(mktemp -d)
export HOME=$sandbox
trap 'rm -rf -- "$HOME"' EXIT
unset HERMES_HOME VIRTUAL_ENV
cli=$HOME/.local/bin/hermes
./install.sh "$archive"
test ! -L "$cli"
./update.sh 0.14.0
test -x "$cli"
if ./update.sh invalid; then exit 1; fi
./doctor.sh 0.14.0
./rollback.sh 0.14.0
test ! -e "$HOME/.hermes"
