#!/usr/bin/env bash
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root"
bin="$(command -v "${NVIM:-nvim}")"
case "$bin" in /*) ;; *) bin="$PWD/$bin";; esac
test -x "$bin"
ver="$("$bin" --version)"
case "${ver%%$'\n'*}" in 'NVIM v0.11.'*) ;; *) echo "Need Neovim 0.11.x" >&2; exit 2;; esac
test -s lua/anxiousvim_native.so || { echo 'Run scripts/build.sh first' >&2; exit 2; }
test -s Cargo.lock || { echo 'Missing native-tests/Cargo.lock' >&2; exit 2; }
timer="$(command -v timeout || command -v gtimeout)" || { echo 'Install GNU coreutils' >&2; exit 2; }
work="$(mktemp -d "${TMPDIR:-/tmp}/anx-oxi.XXXXXX")"
trap 'rm -rf "$work"' EXIT
mkdir -p "$work/bin" "$work"/{config,data,cache,state,empty}
cat >"$work/bin/nvim" <<'WRAPPER'
#!/usr/bin/env bash
exec "$ANX_TEST_NVIM" "$@"
WRAPPER
chmod +x "$work/bin/nvim"
export ANX_TEST_NVIM="$bin" PATH="$work/bin:$PATH"
export XDG_CONFIG_HOME="$work/config" XDG_DATA_HOME="$work/data"
export XDG_CACHE_HOME="$work/cache" XDG_STATE_HOME="$work/state"
export XDG_CONFIG_DIRS="$work/empty" XDG_DATA_DIRS="$work/empty"
export ANXIOUSVIM_CORE_ONLY=1 ANXIOUSVIM_TEST_ROOT="$root" NVIM_APPNAME=anxiousvim-native-tests
unset VIMINIT EXINIT NVIM ANXIOUSVIM_EXPORT_CATALOG
cd crates/native-tests
"$timer" -k 10 600 cargo test --locked --lib -- --test-threads=1 --color never 2>&1 | tee "$work/log"
grep -Eq '^test result: ok\. 6 passed; 0 failed; 0 ignored; .*0 filtered out;' "$work/log" || {
  echo "Expected all six native tests. Update the count when extending the suite." >&2
  exit 1
}

