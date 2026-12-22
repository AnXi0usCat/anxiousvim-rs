#!/usr/bin/env bash
#
# Plugin integration test runner for this Neovim configuration.
#
# Unlike scripts/test.sh (which runs the core suites with the plugin
# subsystem disabled via ANXIOUSVIM_CORE_ONLY=1), this runner exercises
# the full plugin stack in its own isolated environment:
#
#   - A disposable COPY of the repository (minus .git and target/) becomes
#     $XDG_CONFIG_HOME/$NVIM_APPNAME, so lazy-lock.json handling and any
#     runtime writes never touch the real repository.
#   - All XDG base directories point at a throwaway temp tree and the
#     environment is stripped (env -i), with a dedicated NVIM_APPNAME, so
#     the user's real plugins/config are neither read nor modified.
#   - The real HOME is passed through because version-manager launchers
#     (bob on macOS) locate their managed Neovim under $HOME; nothing in
#     the setup writes there. Git is kept deterministic by pinning
#     GIT_CONFIG_GLOBAL to a per-environment file and disabling the system
#     config, so the user's global git config cannot interfere and the
#     missing-dependency probe can sabotage clones safely.
#   - Plugin sources are restored from lazy-lock.json, never silently
#     upgraded: lazy.nvim's checker is disabled by the configuration and
#     the test suite verifies every checkout sits exactly on its locked
#     commit.
#
# Plugin source seeding (optional):
#   ANXIOUSVIM_PLUGIN_CACHE=/path/to/data   seeds the throwaway data dir
#     from an existing plugin installation (the directory containing a
#     lazy/ folder, e.g. a previous $XDG_DATA_HOME/$NVIM_APPNAME). This
#     avoids re-cloning from the network and makes runs reproducible and
#     fast. Without it, every run clones all plugins fresh from GitHub
#     (slow; needs network).
#
# Failure-detection probes (each in its own disposable environment):
#   1. assertion-failure  - a failing assertion must produce exit code 1
#                           and the harness failure marker, never a clean
#                           pass.
#   2. crash-exit         - an aborted process (SIGABRT via LuaJIT FFI)
#                           must never be accepted as a pass: non-0/1 exit
#                           and no completion marker.
#   3. startup-error      - a config that errors while loading must be
#                           caught from its log output.
#   4. missing-dependency - with git rewritten to an unreachable host, the
#                           runner must surface the anxiousvim-rs error
#                           and the plugins-configured marker must stay
#                           unset (exit stays 0 by design: the entrypoint
#                           must never crash the editor).
#   5. invalid-lockfile   - a lockfile pointing at a nonexistent commit
#                           must make the suite fail, not silently pass.
#                           Always seeded from existing checkouts (via
#                           ANXIOUSVIM_PLUGIN_CACHE or the main suite's
#                           installation): on a fresh install lazy.nvim
#                           re-resolves and rewrites bogus lock entries,
#                           which would mask the rejection.
#
# Usage: scripts/test-plugins.sh   (runnable from any working directory)
# Requirements:
#   - nvim on PATH (0.11 family), or set NVIM=/path/to/nvim
#   - a built lua/anxiousvim_native.so (scripts/build.sh)
#   - git, tar, awk
#   - 'timeout' (GNU coreutils, Linux) or 'gtimeout' (macOS: brew
#     install coreutils)
# Optional:
#   - NVIM_TEST_TIMEOUT: per-instance timeout in seconds (default 600;
#     fresh plugin clones on slow networks can take a while)
#   - ANXIOUSVIM_PLUGIN_CACHE: see above

set -u

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

NVIM_BIN="${NVIM:-nvim}"
TEST_TIMEOUT="${NVIM_TEST_TIMEOUT:-600}"
NVIM_APPNAME="anxiousvim-plugin-test"

# --- Dependency validation --------------------------------------------------

if ! command -v "$NVIM_BIN" >/dev/null 2>&1; then
    echo "ERROR: nvim not found (NVIM='$NVIM_BIN'). Install Neovim or set NVIM=/path/to/nvim." >&2
    exit 127
fi

for tool in git tar awk; do
    if ! command -v "$tool" >/dev/null 2>&1; then
        echo "ERROR: required tool not found: $tool" >&2
        exit 127
    fi
done

# Same rationale as scripts/test.sh: the native module is built against
# nvim-oxi's neovim-0-11 feature; other version families can hard-crash.
NVIM_VERSION_LINE="$("$NVIM_BIN" --version 2>/dev/null | head -1)"
NVIM_VERSION="${NVIM_VERSION_LINE#NVIM v}"
case "$NVIM_VERSION" in
    0.11.*)
        ;;
    *)
        if [ "${ANXIOUSVIM_SKIP_NVIM_VERSION_CHECK:-0}" = "1" ]; then
            echo "WARNING: Neovim '$NVIM_VERSION_LINE' is outside the supported 0.11 family." >&2
        else
            echo "ERROR: unsupported Neovim version: '$NVIM_VERSION_LINE'." >&2
            echo "       Set NVIM=/path/to/nvim, or waive with" >&2
            echo "       ANXIOUSVIM_SKIP_NVIM_VERSION_CHECK=1 (not recommended)." >&2
            exit 1
        fi
        ;;
esac

TIMEOUT_BIN=""
for candidate in timeout gtimeout; do
    # Resolve to an ABSOLUTE path: the runner invokes this binary inside
    # `env -i` with a stripped PATH, so a bare name would only work if it
    # happened to live in one of the fixed stripped-PATH directories
    # (true on Linux via /usr/bin, NOT on macOS where brew installs it
    # under /opt/homebrew/... or another prefix).
    resolved="$(command -v "$candidate" 2>/dev/null)" || resolved=""
    if [ -n "$resolved" ]; then
        TIMEOUT_BIN="$resolved"
        break
    fi
done
if [ -z "$TIMEOUT_BIN" ]; then
    echo "ERROR: neither 'timeout' nor 'gtimeout' found on PATH." >&2
    echo "Linux: coreutils. macOS: brew install coreutils." >&2
    exit 127
fi

# The plugin suites are meaningless without the native module: init.lua
# loads it first, and the plugin phase runs inside it.
if [ ! -f "$REPO_ROOT/lua/anxiousvim_native.so" ]; then
    echo "ERROR: $REPO_ROOT/lua/anxiousvim_native.so is missing." >&2
    echo "       Run scripts/build.sh first." >&2
    exit 1
fi

echo "Neovim:   $("$NVIM_BIN" --version | head -1)"
echo "Timeout:  $TIMEOUT_BIN (${TEST_TIMEOUT}s per instance)"
echo "Repo:     $REPO_ROOT"
if [ -n "${ANXIOUSVIM_PLUGIN_CACHE:-}" ]; then
    echo "Seed:     $ANXIOUSVIM_PLUGIN_CACHE"
else
    echo "Seed:     (none - plugins will be cloned fresh from GitHub;" >&2
    echo "          set ANXIOUSVIM_PLUGIN_CACHE to a data dir containing" >&2
    echo "          lazy/ for fast, offline-capable runs)" >&2
fi

# --- Workspace ---------------------------------------------------------------

WORK_DIR="$(mktemp -d "${TMPDIR:-/tmp}/anxiousvim-plugin-tests.XXXXXX")"
if [ -z "$WORK_DIR" ] || [ ! -d "$WORK_DIR" ]; then
    echo "ERROR: failed to create temporary working directory." >&2
    exit 1
fi
if [ "${ANXIOUSVIM_KEEP_WORK:-0}" = "1" ]; then
    echo "Work dir kept at: $WORK_DIR"
else
    trap 'rm -rf "$WORK_DIR"' EXIT
fi

# PATH handed to every env -i instance. It must contain the resolved
# timeout binary's directory (on macOS brew installs it under
# /opt/homebrew/bin or /usr/local/bin, which are not in a default
# stripped PATH), nvim's directory, and the usual system paths (git
# lives in one of them on every supported platform).
INSTANCE_PATH="$(dirname "$TIMEOUT_BIN"):$(dirname "$(command -v "$NVIM_BIN")"):/usr/local/bin:/usr/bin:/bin"

# Fail fast if the timeout binary is not runnable inside the stripped
# environment the probes use (e.g. brew's coreutils living outside the
# default PATH on macOS) - before any plugin cloning is attempted.
if ! env -i PATH="$INSTANCE_PATH" "$TIMEOUT_BIN" 5 true >/dev/null 2>&1; then
    echo "ERROR: '$TIMEOUT_BIN' is not runnable inside the stripped test environment." >&2
    echo "       Stripped PATH: $INSTANCE_PATH" >&2
    echo "       Check that coreutils is installed (macOS: brew install coreutils)." >&2
    exit 127
fi

# The real HOME is passed through to every test instance on purpose:
# version-manager launchers (bob on macOS is one) locate their managed
# Neovim through files under $HOME, and an empty throwaway HOME makes
# them fail before Neovim even starts. Nothing in the test setup writes
# to $HOME (all writable Neovim state lives under the XDG overrides),
# and git is kept deterministic by pinning GIT_CONFIG_GLOBAL/NOSYSTEM
# per environment (see run_nvim), so the user's global git configuration
# can neither leak in nor break the probes.
REAL_HOME="$HOME"

# Fail fast if nvim itself does not run in the stripped environment, so
# an incompatible executable is reported once, up front, instead of as
# six mysterious per-suite failures.
if ! env -i HOME="$REAL_HOME" PATH="$INSTANCE_PATH" "$NVIM_BIN" --version >/dev/null 2>&1; then
    echo "ERROR: '$NVIM_BIN' does not run inside the stripped test environment." >&2
    echo "       If it is a version-manager launcher that needs more of your" >&2
    echo "       environment, point NVIM at the underlying nvim binary instead." >&2
    exit 127
fi

# seed_plugins <env_dir> <source>
# Copies a plugin tree into the environment's throwaway data dir. The
# source may be a directory containing lazy/ (e.g. a $XDG_DATA_HOME/
# $NVIM_APPNAME) or the lazy/ directory itself.
seed_plugins() {
    local env_dir="$1" src="$2"
    if [ -d "$src/lazy" ]; then
        src="$src/lazy"
    fi
    mkdir -p "$env_dir/data/$NVIM_APPNAME" &&
        cp -R "$src" "$env_dir/data/$NVIM_APPNAME/lazy"
}

# setup_env <name> <seed|fresh>
# Creates $WORK_DIR/<name> with an isolated XDG tree, a disposable config
# copy, and (for "seed") the plugin cache copied in. Prints the directory.
setup_env() {
    local name="$1" seeding="$2"
    local env_dir="$WORK_DIR/$name"

    mkdir -p "$env_dir/home" \
        "$env_dir/config" "$env_dir/data" "$env_dir/state" "$env_dir/cache" \
        "$env_dir/empty-config" "$env_dir/empty-data" || return 1

    # The per-environment git global config (pinned via GIT_CONFIG_GLOBAL
    # in run_nvim): empty by default, sabotaged by the missing-dependency
    # probe. Keeps clones independent of the user's real git configuration.
    touch "$env_dir/home/gitconfig" || return 1

    # Disposable config copy: everything except the git directory and build
    # artifacts. tar is used for portability (GNU and BSD agree on these
    # exclude patterns).
    local cfg="$env_dir/config/$NVIM_APPNAME"
    mkdir -p "$cfg" || return 1
    if ! (cd "$REPO_ROOT" && tar -cf - --exclude='./.git' --exclude='./target' --exclude='.git' --exclude='target' .) \
        | (cd "$cfg" && tar -xf -); then
        echo "ERROR: failed to copy the repository into $cfg" >&2
        return 1
    fi
    if [ ! -f "$cfg/init.lua" ] || [ ! -f "$cfg/lazy-lock.json" ]; then
        echo "ERROR: config copy incomplete in $cfg" >&2
        return 1
    fi

    if [ "$seeding" = "seed" ] && [ -n "${ANXIOUSVIM_PLUGIN_CACHE:-}" ]; then
        if ! seed_plugins "$env_dir" "$ANXIOUSVIM_PLUGIN_CACHE"; then
            echo "ERROR: failed to seed plugins from $ANXIOUSVIM_PLUGIN_CACHE" >&2
            return 1
        fi
    fi

    echo "$env_dir"
}

# run_nvim <env_dir> <nvim-args...>
# One headless instance in a fully stripped environment. HOME is passed
# through (version-manager launchers like bob need it; see the note above
# run_nvim's callers) while every writable Neovim path is an XDG override
# inside the throwaway tree, and git reads only the per-environment global
# config plus no system config. ANXIOUSVIM_CORE_ONLY is deliberately NOT
# set: this runner tests the full plugin stack.
run_nvim() {
    local env_dir="$1"
    shift
    env -i \
        HOME="$REAL_HOME" \
        PATH="$INSTANCE_PATH" \
        GIT_CONFIG_GLOBAL="$env_dir/home/gitconfig" \
        GIT_CONFIG_NOSYSTEM=1 \
        XDG_CONFIG_HOME="$env_dir/config" \
        XDG_DATA_HOME="$env_dir/data" \
        XDG_STATE_HOME="$env_dir/state" \
        XDG_CACHE_HOME="$env_dir/cache" \
        XDG_CONFIG_DIRS="$env_dir/empty-config" \
        XDG_DATA_DIRS="$env_dir/empty-data" \
        NVIM_APPNAME="$NVIM_APPNAME" \
        ANXIOUSVIM_TEST_ROOT="$REPO_ROOT" \
        "$TIMEOUT_BIN" "$TEST_TIMEOUT" "$NVIM_BIN" "$@"
}

FAILED=0

# --- 1. Main plugin integration suite ----------------------------------------

echo
echo "=== plugin-integration ==="
MAIN_ENV="$(setup_env main seed)"
MAIN_LOG="$WORK_DIR/plugin-integration.log"
run_nvim "$MAIN_ENV" --headless -i NONE -n \
    -c "lua dofile([[$REPO_ROOT/tests/plugin_test.lua]])" \
    -c 'cquit 1' >"$MAIN_LOG" 2>&1
MAIN_STATUS=$?
sed 's/\x1b\[[0-9;]*m//g' "$MAIN_LOG"
if [ "$MAIN_STATUS" -eq 0 ] \
    && grep -qE '^HARNESS_DONE plugins passed=[1-9][0-9]* failed=0$' "$MAIN_LOG" \
    && ! grep -q 'Error detected while processing' "$MAIN_LOG"; then
    echo "--> plugin-integration: OK (exit 0; harness completion verified)"
else
    echo "--> plugin-integration: FAILED (exit $MAIN_STATUS; marker/startup-error checks)"
    FAILED=1
fi

# --- Probe helper -------------------------------------------------------------

# probe_result <name> <ok:0|1> <detail>
probe_result() {
    if [ "$2" -eq 1 ]; then
        echo "--> $1: OK ($3)"
    else
        echo "--> $1: FAILED ($3)"
        FAILED=1
    fi
}

# --- Probe 1: assertion failures are detected ---------------------------------

echo
echo "=== probe: assertion-failure ==="
P1_ENV="$(setup_env probe-assert seed)"
P1_LOG="$WORK_DIR/probe-assertion.log"
run_nvim "$P1_ENV" --headless -i NONE -n \
    -c "lua dofile([[$REPO_ROOT/tests/failure_probe.lua]])" \
    -c 'cquit 1' >"$P1_LOG" 2>&1
P1_STATUS=$?
if [ "$P1_STATUS" -eq 1 ] \
    && grep -qE '^HARNESS_DONE failure-probe passed=0 failed=1$' "$P1_LOG" \
    && grep -q 'FAIL: intentional failure' "$P1_LOG"; then
    probe_result "probe: assertion-failure" 1 "exit 1, harness reported the failure"
else
    probe_result "probe: assertion-failure" 0 "exit $P1_STATUS, expected 1 with failure marker"
fi

# --- Probe 2: crashes are detected ---------------------------------------------

echo
echo "=== probe: crash-exit ==="
P2_ENV="$(setup_env probe-crash seed)"
P2_LOG="$WORK_DIR/probe-crash.log"
# A genuine process abort (SIGABRT), like the class of crash nvim-oxi's
# Err-across-FFI boundary used to cause.
cat >"$WORK_DIR/probe_crash.lua" <<'EOF'
local ffi = require("ffi")
ffi.cdef([[ void abort(void); ]])
ffi.C.abort()
EOF
run_nvim "$P2_ENV" --headless -i NONE -n \
    -c "lua dofile([[$WORK_DIR/probe_crash.lua]])" \
    -c 'cquit 1' >"$P2_LOG" 2>&1
P2_STATUS=$?
# A real crash shows up as death by signal (exit >= 128, e.g. 134 for
# SIGABRT). 124 (timeout) and 127 (executable not found) are infrastructure
# failures, NOT crash detections - the whole point of this probe is that
# the runner never confuses them with a detected crash.
if [ "$P2_STATUS" -ge 128 ] \
    && ! grep -q '^HARNESS_DONE' "$P2_LOG"; then
    probe_result "probe: crash-exit" 1 "signal exit $P2_STATUS (>=128), no completion marker"
else
    probe_result "probe: crash-exit" 0 "exit $P2_STATUS is not a signal death (or marker present); crash not distinguished"
fi

# --- Probe 3: startup errors are detected --------------------------------------

echo
echo "=== probe: startup-error ==="
P3_ENV="$(setup_env probe-startup seed)"
P3_LOG="$WORK_DIR/probe-startup.log"
# Break the config copy: init.lua must die loading a nonexistent module
# BEFORE the native module (and thus the plugin phase) loads.
{
    printf '\nrequire("anxiousvim_probe_missing_module")\n'
    cat "$P3_ENV/config/$NVIM_APPNAME/init.lua"
} >"$P3_ENV/config/$NVIM_APPNAME/init.lua.tmp" \
    && mv "$P3_ENV/config/$NVIM_APPNAME/init.lua.tmp" "$P3_ENV/config/$NVIM_APPNAME/init.lua"
run_nvim "$P3_ENV" --headless -i NONE -n \
    -c 'lua print("PROBE_CONFIGURED=" .. tostring(vim.g.anxiousvim_plugins_configured == true))' \
    -c 'cquit 1' >"$P3_LOG" 2>&1
P3_STATUS=$?
if { grep -q 'Error detected while processing' "$P3_LOG" \
        || grep -q 'module .anxiousvim_probe_missing_module. not found' "$P3_LOG"; } \
    && grep -q 'PROBE_CONFIGURED=false' "$P3_LOG"; then
    probe_result "probe: startup-error" 1 "startup error surfaced, plugin marker unset"
else
    probe_result "probe: startup-error" 0 "startup error not surfaced (exit $P3_STATUS)"
fi

# --- Probe 4: missing dependencies are detected --------------------------------

echo
echo "=== probe: missing-dependency ==="
P4_ENV="$(setup_env probe-nodeps fresh)"
P4_LOG="$WORK_DIR/probe-nodeps.log"
# Sabotage git for this probe: every GitHub URL resolves to an unreachable
# host, so no plugin can be cloned. The write goes to the per-environment
# global config that run_nvim pins via GIT_CONFIG_GLOBAL.
cat >"$P4_ENV/home/gitconfig" <<'EOF'
[url "https://nonexistent.invalid/"]
	insteadOf = https://github.com/
EOF
run_nvim "$P4_ENV" --headless -i NONE -n \
    -c 'lua print("PROBE_CONFIGURED=" .. tostring(vim.g.anxiousvim_plugins_configured == true))' \
    -c 'cquit 1' >"$P4_LOG" 2>&1
P4_STATUS=$?
if grep -q 'anxiousvim-rs:' "$P4_LOG" \
    && grep -q 'PROBE_CONFIGURED=false' "$P4_LOG"; then
    probe_result "probe: missing-dependency" 1 "clone failure reported, plugin marker unset (exit $P4_STATUS by design)"
else
    probe_result "probe: missing-dependency" 0 "failure not surfaced (exit $P4_STATUS)"
fi

# --- Probe 5: an invalid lockfile is detected ----------------------------------
#
# This probe must run against EXISTING checkouts. On a fresh install
# lazy.nvim re-resolves a lock entry whose commit does not exist and
# rewrites the lockfile to the revision it actually checked out, so the
# suite would legitimately end in a consistent state and pass - the
# invalid lock would be silently repaired instead of rejected. With
# existing checkouts the locked-revision checkout fails outright and the
# suite's revision check rejects the mismatch. Seed source: explicit
# ANXIOUSVIM_PLUGIN_CACHE, else the plugin tree the main suite just
# installed.

echo
echo "=== probe: invalid-lockfile ==="
P5_SEED_SRC=""
if [ -n "${ANXIOUSVIM_PLUGIN_CACHE:-}" ]; then
    P5_SEED_SRC="$ANXIOUSVIM_PLUGIN_CACHE"
elif [ -d "$WORK_DIR/main/data/$NVIM_APPNAME/lazy" ]; then
    P5_SEED_SRC="$WORK_DIR/main/data/$NVIM_APPNAME"
fi

if [ -z "$P5_SEED_SRC" ]; then
    probe_result "probe: invalid-lockfile" 0 \
        "no plugin tree to seed from (main suite installed nothing and ANXIOUSVIM_PLUGIN_CACHE is unset)"
else
    P5_ENV="$(setup_env probe-lock fresh)"
    if ! seed_plugins "$P5_ENV" "$P5_SEED_SRC"; then
        probe_result "probe: invalid-lockfile" 0 "failed to seed plugins from $P5_SEED_SRC"
    else
        P5_LOG="$WORK_DIR/probe-lock.log"
        # Point telescope.nvim at a commit that exists nowhere.
        LOCKFILE="$P5_ENV/config/$NVIM_APPNAME/lazy-lock.json"
        awk '{
            if ($0 ~ /"telescope\.nvim"/) {
                sub(/"commit": *"[0-9a-fA-F]+"/, "\"commit\": \"0000000000000000000000000000000000000000\"")
            }
            print
        }' "$LOCKFILE" >"$LOCKFILE.tmp" && mv "$LOCKFILE.tmp" "$LOCKFILE"
        run_nvim "$P5_ENV" --headless -i NONE -n \
            -c "lua dofile([[$REPO_ROOT/tests/plugin_test.lua]])" \
            -c 'cquit 1' >"$P5_LOG" 2>&1
        P5_STATUS=$?
        # The suite must have actually run and rejected the lockfile: 0
        # (accepted), 124 (timeout) and 127 (infrastructure) do not count,
        # and the log must carry failure evidence rather than just any
        # non-zero exit.
        if [ "$P5_STATUS" -ne 0 ] && [ "$P5_STATUS" -ne 124 ] && [ "$P5_STATUS" -ne 127 ] \
            && grep -qE 'FAIL:|HARNESS_DONE plugins passed=[0-9]+ failed=[1-9]|Error detected while processing' "$P5_LOG"; then
            probe_result "probe: invalid-lockfile" 1 "suite rejected the bogus lockfile (exit $P5_STATUS)"
        else
            probe_result "probe: invalid-lockfile" 0 "bogus lockfile not provably rejected (exit $P5_STATUS)"
        fi
    fi
fi

# --- Summary --------------------------------------------------------------------

echo
if [ "$FAILED" -eq 0 ]; then
    echo "ALL PLUGIN TESTS AND PROBES PASSED"
else
    echo "PLUGIN TESTS FAILED"
fi
exit "$FAILED"