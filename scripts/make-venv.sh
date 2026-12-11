#!/usr/bin/env bash
# make-venv.sh — build daemon/.venv on a Python the daemon is tested with
# (3.10-3.12), with no Homebrew. `make setup` runs it from the repo root.
#
# Order: SETUP_PYTHON=<path> when set, else python3.12, python3.11 or
# python3.10 on PATH, else uv (astral.sh), which fetches its own Python 3.12.
# macOS's own python3 is 3.9, too old. With no uv either, the uv installer runs
# only after a y answer on the terminal: it puts the one uv binary in
# ~/.local/bin and edits no shell files. VOICE_SAY_INSTALL_UV=1 answers yes
# without asking (CI).
set -euo pipefail

VENV=daemon/.venv
UV_PYTHON=3.12
UV_INSTALLER=https://astral.sh/uv/install.sh
UV_HOME_BIN="$HOME/.local/bin"

python_ok() { "$1" -c 'import sys; sys.exit(sys.version_info[:2] < (3, 10))' 2>/dev/null; }

py="${SETUP_PYTHON:-}"
if [ -z "$py" ]; then
  for candidate in python3.12 python3.11 python3.10; do
    command -v "$candidate" >/dev/null && { py="$candidate"; break; }
  done
fi
if [ -n "$py" ]; then
  python_ok "$py" || { echo "$py is not Python 3.10 or newer (SETUP_PYTHON=<path> picks another)." >&2; exit 1; }
  echo "==> Daemon venv with $py ($("$py" -c 'import platform; print(platform.python_version())'))"
  "$py" -m venv "$VENV"
  exit 0
fi

uv="$(command -v uv || true)"
[ -z "$uv" ] && [ -x "$UV_HOME_BIN/uv" ] && uv="$UV_HOME_BIN/uv"
if [ -z "$uv" ]; then
  echo "==> No Python 3.10-3.12 found (macOS's python3 is 3.9). uv brings its own Python."
  echo "    To install uv this script would download and run uv's official installer:"
  echo "      curl -LsSf $UV_INSTALLER | sh"
  echo "    It puts one file, uv, in $UV_HOME_BIN and changes no shell files."
  if [ "${VOICE_SAY_INSTALL_UV:-}" != 1 ]; then
    answer=""
    printf "    Install uv now? [y/N] " >&2
    read -r answer </dev/tty 2>/dev/null || true
    case "$answer" in
      y|Y|yes|YES) ;;
      *) echo >&2
         echo "Aborted. Install uv yourself with: curl -LsSf $UV_INSTALLER | sh   (then rerun make setup)" >&2
         exit 1 ;;
    esac
  fi
  curl -LsSf "$UV_INSTALLER" | env UV_INSTALL_DIR="$UV_HOME_BIN" UV_NO_MODIFY_PATH=1 sh
  uv="$UV_HOME_BIN/uv"
fi
echo "==> Daemon venv with uv's Python $UV_PYTHON (downloaded once, kept under ~/.local/share/uv)"
"$uv" venv --seed --allow-existing --python "$UV_PYTHON" "$VENV"
