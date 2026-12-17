#!/usr/bin/env bash
set -euo pipefail
umask 077
base=$(realpath "$(dirname "$0")")
action=$1; shift
v=$(<"$base/version")
if [[ $action != install ]]; then v=${1:-$v}; fi
[[ $v =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || exit 2
read -r py sha pysha < "$base/$v.source"
lock=$base/$v.lock
root=$HOME/.local/share/hermes-native
r=$root/$v
bin=$r/venv/bin
cli=$HOME/.local/bin/hermes
unset VIRTUAL_ENV PYTHONPATH PYTHONHOME
if [[ $action == install ]]; then
  archive=${1:-$HOME/.local/share/hermes-sources/$v.tar.gz}
  [[ $(sha256sum < "$archive") == "$sha  -" ]] || { echo 'Source checksum mismatch' >&2; exit 1; }
  python_archive=$(dirname "$archive")/python-$py.tar.gz
  [[ $(sha256sum < "$python_archive") == "$pysha  -" ]] || exit 1
  mkdir -p "$root"
  mkdir "$r" # never overwrite an existing runtime
  mkdir "$r/src"
  tar -xzf "$archive" -C "$r/src" --no-same-owner
  mkdir "$r/python"
  tar -xzf "$python_archive" -C "$r/python" --no-same-owner
  uv venv --python "$r/python/cpython-$py-linux-x86_64-gnu/bin/python3" "$r/venv"
  uv -q pip install --python "$bin/python" --no-deps -r "$lock" -e "$r/src"
fi
scratch=$(mktemp -d)
trap 'rm -rf -- "$scratch"' EXIT
cd "$scratch"
uv pip check --python "$bin/python"
uv -q pip freeze --python "$bin/python" > actual
{ printf '%s\n' "-e file://$r/src"; cat "$lock"; } > expected
diff -u <(sort expected) <(sort actual)
clean=(env -i HOME="$scratch" HERMES_HOME="$scratch/.hermes" PATH="$bin:/usr/bin:/bin" PYTHONDONTWRITEBYTECODE=1)
"${clean[@]}" "$bin/python" -I -c '
import sys, platform, importlib.metadata as m, pathlib
import hermes_cli, gateway.run, gateway.platforms.telegram
assert platform.python_version()==sys.argv[1]
assert m.version("hermes-agent")==sys.argv[2]
assert pathlib.Path(hermes_cli.__file__).resolve().is_relative_to(sys.argv[3])
' "$py" "$v" "$r/src"
"${clean[@]}" "$bin/hermes" --version
case $action in
  update|rollback)
    [[ $# == 1 ]] || exit 2
    mkdir -p "${cli%/*}"
    if [[ -L $cli ]]; then
      old=$(readlink "$cli")
      [[ $old == "$root"/*/venv/bin/hermes ]] || exit 1
      printf 'Previous CLI: %s\n' "$old"
    elif [[ -e $cli ]]; then exit 1; fi
    ln -s "$bin/hermes" "$cli.new.$$"
    mv -Tf "$cli.new.$$" "$cli"
    printf 'CLI only: %s; Gateway units unchanged\n' "$v" ;;
esac
