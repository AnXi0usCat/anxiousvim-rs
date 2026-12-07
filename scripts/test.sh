#!/usr/bin/env bash
#
# Headless integration test runner for this Neovim configuration.
#
# Isolation strategy:
#   - All XDG base directories (config/data/state/cache) point at a
#     throwaway temporary directory, and NVIM_APPNAME is set to
#     "anxiousvim-test", so the real user configuration is never read
#     or modified and no third-party plugins are involved.
#   - The repository is symlinked to $XDG_CONFIG_HOME/$NVIM_APPNAME,
#     which makes it the Neovim config app: init.lua, plugin/ and
#     after/ are loaded exactly as they would be for a real user, and
#     the repository (including its lua/ modules) is on the runtime path.
#
# Usage: scripts/test.sh
# Requirements: nvim on PATH (or set NVIM=/path/to/nvim), timeout, mktemp.

set -u

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

if command -v timeout >/dev/null 2>&1; then
    TIMEOUT_BIN=timeout
elif command -v gtimeout >/dev/null 2>&1; then
    TIMEOUT_BIN=gtimeout
else
    echo "ERROR: timeout or gtimeout is required" >&2
    echo "On macOS: brew install coreutils" >&2
    exit 127
fi

NVIM_BIN="${NVIM:-nvim}"

if ! command -v "$NVIM_BIN" >/dev/null 2>&1; then
    echo "ERROR: nvim not found on PATH. Install Neovim or set NVIM=/path/to/nvim." >&2
    exit 127
fi

echo "Neovim: $("$NVIM_BIN" --version | head -1)"
echo "Repo:   $REPO_ROOT"

WORK_DIR="$(mktemp -d \
    "${TMPDIR:-/tmp}/anxiousvim-tests.XXXXXX")" || {
    echo "ERROR: Unable to create test directory" >&2
    exit 1
}
trap 'rm -rf "$WORK_DIR"' EXIT

export XDG_CONFIG_HOME="$WORK_DIR/config"
export XDG_DATA_HOME="$WORK_DIR/data"
export XDG_STATE_HOME="$WORK_DIR/state"
export XDG_CACHE_HOME="$WORK_DIR/cache"
export NVIM_APPNAME="anxiousvim-test"

mkdir -p "$XDG_CONFIG_HOME" "$XDG_DATA_HOME" "$XDG_STATE_HOME" "$XDG_CACHE_HOME"
ln -s "$REPO_ROOT" "$XDG_CONFIG_HOME/$NVIM_APPNAME"

# Sample Rust file for the ftplugin tests (lives inside the temp dir).
export ANXIOUSVIM_TEST_RS_FILE="$WORK_DIR/sample.rs"
printf 'fn main() {\n    println!("hello");\n}\n' > "$ANXIOUSVIM_TEST_RS_FILE"

FAILED=0

# run_nvim_test <name> <luafile> <pass|fail>
#
# Starts one headless Neovim instance with the isolated config, runs the
# given test file, prints its output and checks the exit code against the
# expectation. "fail" is used for the negative control suite.
run_nvim_test() {
    local name="$1" luafile="$2" expect="$3"
    local log="$WORK_DIR/${name}.log"

    echo
    echo "=== ${name} ==="
    "$TIMEOUT_BIN" 60 "$NVIM_BIN" --headless -i NONE -n \
        -c "lua dofile([[$REPO_ROOT/tests/${luafile}]])" >"$log" 2>&1
    local status=$?
    cat "$log"

    local ok=1
    if [ "$expect" = "pass" ] && [ "$status" -ne 0 ]; then
        ok=0
    fi

    if [ "$expect" = "fail" ]; then
        if [ "$status" -ne 1 ]; then
            ok=0
        elif ! grep -Fq "one is not two" "$log"; then
            ok=0
        fi
    fi

    if [ "$ok" -eq 1 ]; then
        echo "--> ${name}: OK (exit ${status}, expected ${expect})"
    else
        echo "--> ${name}: FAILED (exit ${status}, expected ${expect})"
        FAILED=1
    fi
}

# 1. Startup smoke test: the configuration must load without errors.
#    Startup errors are printed by Neovim itself; we surface any of them
#    instead of suppressing them.
echo
echo "=== startup-smoke ==="
SMOKE_LOG="$WORK_DIR/startup-smoke.log"
"$TIMEOUT_BIN" 60 "$NVIM_BIN" --headless -i NONE -n -c 'qa' >"$SMOKE_LOG" 2>&1
SMOKE_STATUS=$?
cat "$SMOKE_LOG"
if [ "$SMOKE_STATUS" -ne 0 ]; then
    echo "--> startup-smoke: FAILED (exit ${SMOKE_STATUS})"
    FAILED=1
elif grep -Eq 'Error detected|E[0-9]{3,}:' "$SMOKE_LOG"; then
    echo "--> startup-smoke: FAILED (errors reported during startup)"
    FAILED=1
else
    echo "--> startup-smoke: OK"
fi

# 2. Core configuration tests (no file argument).
run_nvim_test "config-test" "config_test.lua" pass

# 3. Rust ftplugin + BufWritePost tests (sample file passed via env var).
run_nvim_test "rust-ftplugin-test" "rust_ftplugin_test.lua" pass

# 4. Negative control: a suite with a failing assertion must exit non-zero.
run_nvim_test "failure-probe" "failure_probe.lua" fail

echo
if [ "$FAILED" -eq 0 ]; then
    echo "ALL TESTS PASSED"
else
    echo "TESTS FAILED"
fi
exit "$FAILED"
