#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
cache="${ANXIOUSVIM_PLUGIN_CACHE:?set an absolute path to a new test-only plugin directory}"
case "$cache" in /*) ;; *) echo "use an absolute path" >&2; exit 2;; esac
work="$(mktemp -d "${TMPDIR:-/tmp}/anx-catalog.XXXXXX")"
trap 'rm -rf "$work"' EXIT
export XDG_CONFIG_HOME="$work/config" XDG_DATA_HOME="$work/data"
export XDG_STATE_HOME="$work/state" XDG_CACHE_HOME="$work/cache"
export XDG_DATA_DIRS="$work/empty" XDG_CONFIG_DIRS="$work/empty"
mkdir -p "$work"/{config,data,state,cache,empty}
export ANXIOUSVIM_CORE_ONLY=1 ANXIOUSVIM_EXPORT_CATALOG=1 ANX_CATALOG_FILE="$work/catalog.json"
unset VIMINIT EXINIT
"${NVIM:-nvim}" --headless -u NONE -i NONE -n -l scripts/export-catalog.lua
export GIT_TERMINAL_PROMPT=0
python3 scripts/verify-plugin-lock.py "$work/catalog.json" "$cache" "$@"
