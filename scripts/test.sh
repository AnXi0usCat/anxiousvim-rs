#!/usr/bin/env bash
#
# Headless integration test runner for this Neovim configuration.
#
# Isolation strategy:
#   - All XDG base directories (config/data/state/cache) point at a
#     throwaway temporary directory, and NVIM_APPNAME is set to
#     "anxiousvim-test", so the real user configuration is never read
#     or modified and no third-party plugins are involved.
#   - XDG_CONFIG_DIRS / XDG_DATA_DIRS are repointed at empty temp dirs
#     and VIMINIT / EXINIT are unset, so inherited environment cannot
#     inject additional configuration.
#   - ANXIOUSVIM_CORE_ONLY=1 is exported, so the Rust configuration skips
#     the plugin subsystem entirely: these suites test the core config and
#     never clone or load third-party plugins. Plugin behaviour is covered
#     by scripts/test-plugins.sh in its own isolated environment.
#   - The repository is symlinked to $XDG_CONFIG_HOME/$NVIM_APPNAME,
#     which makes it the Neovim config app: init.lua, plugin/ and
#     after/ are loaded exactly as they would be for a real user, and
#     the repository (including its lua/ modules) is on the runtime path.
#     See tests/README.md for the limits of this isolation.
#
# Result checking:
#   A suite only counts as successful when its process exits with the
#   expected code AND its log contains the harness completion marker
#   "HARNESS_DONE <suite> passed=... failed=..." with the expected
#   counts. Timeouts (exit 124), missing executables, crashes and early
#   exits produce no marker and are always reported as failures.
#
# Usage: scripts/test.sh   (runnable from any working directory)
# Requirements:
#   - nvim on PATH, or set NVIM=/path/to/nvim
#   - 'timeout' (GNU coreutils, Linux) or 'gtimeout' (macOS: brew
#     install coreutils)
#   - mktemp
# Optional:
#   - NVIM_TEST_TIMEOUT: per-instance timeout in seconds (default 60)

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
TEST_TIMEOUT="${NVIM_TEST_TIMEOUT:-60}"

# --- Dependency validation (before running anything) ---------------------

if ! command -v "$NVIM_BIN" >/dev/null 2>&1; then
    echo "ERROR: nvim not found (NVIM='$NVIM_BIN'). Install Neovim or set NVIM=/path/to/nvim." >&2
    exit 127
fi

# --- Neovim version family validation --------------------------------------
# The native module (lua/anxiousvim_native.so) is compiled against nvim-oxi's
# `neovim-0-11` feature. A successful cargo build does NOT prove runtime ABI
# compatibility: running the module in a Neovim from another version family
# can hard-crash the editor instead of failing cleanly (observed in this
# repository: Neovim 0.10.4 aborts inside a Rust command callback with a
# non-unwinding panic). Refuse to run rather than report a confusing crash,
# unless the check is explicitly waived.
NVIM_VERSION_LINE="$("$NVIM_BIN" --version 2>/dev/null | head -1)"
NVIM_VERSION="${NVIM_VERSION_LINE#NVIM v}"
case "$NVIM_VERSION" in
    0.11.*)
        ;;
    *)
        if [ "${ANXIOUSVIM_SKIP_NVIM_VERSION_CHECK:-0}" = "1" ]; then
            echo "WARNING: Neovim '$NVIM_VERSION_LINE' is outside the supported 0.11 family;"
            echo "         the native module may crash. Version check waived by"
            echo "         ANXIOUSVIM_SKIP_NVIM_VERSION_CHECK=1." >&2
        else
            echo "ERROR: unsupported Neovim version: '$NVIM_VERSION_LINE'." >&2
            echo "       This configuration requires the 0.11.x family (the native module is"
            echo "       built with nvim-oxi's neovim-0-11 feature; other versions can crash"
            echo "       the editor). Set NVIM=/path/to/nvim to choose the executable, or set"
            echo "       ANXIOUSVIM_SKIP_NVIM_VERSION_CHECK=1 to run anyway (not recommended)." >&2
            exit 1
        fi
        ;;
esac

TIMEOUT_BIN=""
for candidate in timeout gtimeout; do
    if command -v "$candidate" >/dev/null 2>&1; then
        TIMEOUT_BIN="$candidate"
        break
    fi
done
if [ -z "$TIMEOUT_BIN" ]; then
    {
        echo "ERROR: neither 'timeout' nor 'gtimeout' found on PATH."
        echo "Linux: provided by coreutils. macOS: brew install coreutils (provides gtimeout)."
    } >&2
    exit 127
fi
if ! "$TIMEOUT_BIN" 5 true >/dev/null 2>&1; then
    echo "ERROR: '$TIMEOUT_BIN' is not usable (sanity check failed)." >&2
    exit 127
fi

echo "Neovim:   $("$NVIM_BIN" --version | head -1)"
echo "Timeout:  $TIMEOUT_BIN (${TEST_TIMEOUT}s per instance)"
echo "Repo:     $REPO_ROOT"

# Hint only (not a hard failure): the tests are what must detect a missing
# or broken native module, so the runner does not gate on it here.
if [ ! -f "$REPO_ROOT/lua/anxiousvim_native.so" ]; then
    echo "WARNING: $REPO_ROOT/lua/anxiousvim_native.so is missing."
    echo "         Run scripts/build.sh first; the native-test suite is"
    echo "         expected to fail without the built module." >&2
fi

# --- Isolated test environment -------------------------------------------

WORK_DIR="$(mktemp -d "${TMPDIR:-/tmp}/anxiousvim-tests.XXXXXX")"
if [ -z "$WORK_DIR" ] || [ ! -d "$WORK_DIR" ]; then
    echo "ERROR: failed to create temporary working directory." >&2
    exit 1
fi
trap 'rm -rf "$WORK_DIR"' EXIT

export XDG_CONFIG_HOME="$WORK_DIR/config"
export XDG_DATA_HOME="$WORK_DIR/data"
export XDG_STATE_HOME="$WORK_DIR/state"
export XDG_CACHE_HOME="$WORK_DIR/cache"
export NVIM_APPNAME="anxiousvim-test"

# Neutralize inherited configuration-injection points.
unset VIMINIT EXINIT
export XDG_CONFIG_DIRS="$WORK_DIR/empty-xdg-config"
export XDG_DATA_DIRS="$WORK_DIR/empty-xdg-data"

# Core suites must never download or load third-party plugins.
export ANXIOUSVIM_CORE_ONLY=1

if ! mkdir -p \
        "$XDG_CONFIG_HOME" "$XDG_DATA_HOME" "$XDG_STATE_HOME" "$XDG_CACHE_HOME" \
        "$XDG_CONFIG_DIRS" "$XDG_DATA_DIRS"; then
    echo "ERROR: failed to create the isolated XDG directory tree." >&2
    exit 1
fi

if ! ln -s "$REPO_ROOT" "$XDG_CONFIG_HOME/$NVIM_APPNAME"; then
    echo "ERROR: failed to symlink the repository into \$XDG_CONFIG_HOME." >&2
    exit 1
fi
if [ ! -f "$XDG_CONFIG_HOME/$NVIM_APPNAME/init.lua" ]; then
    echo "ERROR: repository symlink is not usable (init.lua not visible through it)." >&2
    exit 1
fi

# Sample Rust file for the ftplugin tests (lives inside the temp dir).
export ANXIOUSVIM_TEST_RS_FILE="$WORK_DIR/sample.rs"
if ! printf 'fn main() {\n    println!("hello");\n}\n' > "$ANXIOUSVIM_TEST_RS_FILE"; then
    echo "ERROR: failed to create the sample Rust file." >&2
    exit 1
fi

# Absolute repo root, so test files can load the helper via dofile()
# regardless of the working directory the runner is invoked from.
export ANXIOUSVIM_TEST_ROOT="$REPO_ROOT"

FAILED=0

# run_nvim_test <name> <luafile> <pass|fail> <marker-regex> [required-log-grep]
#
# Starts one headless Neovim instance with the isolated config and runs
# the given test file. Success requires BOTH:
#   - the process exit code matches the expectation (0 for "pass",
#     exactly 1 for "fail"; anything else - e.g. 124 from a timeout,
#     127 from a missing executable - is a failure), AND
#   - the log contains a line matching <marker-regex>, i.e. the test
#     harness reached its completion point with the expected result.
# [required-log-grep] optionally demands one more line in the log (used
# to verify that the intentional assertion failure really occurred).
run_nvim_test() {
    local name="$1" luafile="$2" expect="$3" marker_re="$4" required_grep="${5:-}"
    local log="$WORK_DIR/${name}.log"

    echo
    echo "=== ${name} ==="
    # The trailing `-c "cquit 1"` is a safety net: if the suite file
    # errors before reaching the harness completion point, Neovim would
    # otherwise linger in headless mode; this exits with code 1 and no
    # completion marker, which the checks below reject.
    "$TIMEOUT_BIN" "$TEST_TIMEOUT" "$NVIM_BIN" --headless -i NONE -n \
        -c "lua dofile([[$REPO_ROOT/tests/${luafile}]])" \
        -c "cquit 1" >"$log" 2>&1
    local status=$?
    cat "$log"

    local ok=1
    if [ "$expect" = "pass" ]; then
        [ "$status" -eq 0 ] || ok=0
    else
        # Exact expected exit code: 1 is the harness's assertion-failure
        # code; timeouts (124), missing executables (127) and crashes
        # must NOT be accepted as "the test failed as intended".
        [ "$status" -eq 1 ] || ok=0
    fi
    if ! grep -qE "$marker_re" "$log"; then
        ok=0
    fi

    if [ -n "$required_grep" ] && ! grep -q "$required_grep" "$log"; then
        ok=0
    fi

    if [ "$ok" -eq 1 ]; then
        echo "--> ${name}: OK (exit ${status}, expected ${expect}; harness completion verified)"
    else
        echo "--> ${name}: FAILED (exit ${status}, expected ${expect}; harness completion marker/required output missing or mismatched)"
        FAILED=1
    fi
}

# 1. Startup smoke test: the configuration must load without errors.
#    Startup errors are printed by Neovim itself; we surface any of them
#    instead of suppressing them.
echo
echo "=== startup-smoke ==="
SMOKE_LOG="$WORK_DIR/startup-smoke.log"
"$TIMEOUT_BIN" "$TEST_TIMEOUT" "$NVIM_BIN" --headless -i NONE -n -c 'qa' >"$SMOKE_LOG" 2>&1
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

# 2. Core configuration tests: must pass with a clean completion marker
#    (at least one test actually ran, zero failures).
run_nvim_test "config-test" "config_test.lua" pass \
    '^HARNESS_DONE config passed=[1-9][0-9]* failed=0$'

# 3. Rust ftplugin + BufWritePost tests (sample file passed via env var).
run_nvim_test "rust-ftplugin-test" "rust_ftplugin_test.lua" pass \
    '^HARNESS_DONE rust-ftplugin passed=[1-9][0-9]* failed=0$'

# 4. Native Rust module tests: loading, marker, options, commands,
#    mappings, floating window and coexistence with the Lua config.
run_nvim_test "native-test" "native_test.lua" pass \
    '^HARNESS_DONE native passed=[1-9][0-9]* failed=0$'

# 5. Negative control: the suite with one intentional assertion failure
#    must exit with EXACTLY the harness failure code (1), print the
#    completion marker with failed=1, and contain the expected FAIL line.
#    Timeouts, crashes and other non-1 exits are rejected here.
run_nvim_test "failure-probe" "failure_probe.lua" fail \
    '^HARNESS_DONE failure-probe passed=0 failed=1$' \
    '^FAIL: intentional failure'

echo
if [ "$FAILED" -eq 0 ]; then
    echo "ALL TESTS PASSED"
else
    echo "TESTS FAILED"
fi
exit "$FAILED"
