#!/usr/bin/env bash
#
# Language tooling integration test runner.
#
# Runs the real language-server behaviour suites (rust-analyzer, pyright),
# the completion-engine suite, the tree-sitter suite and the repository's
# own tests/lsp_test.lua, each in its own disposable headless Neovim
# instance, plus failure-detection probes.
#
# External tools are NEVER downloaded by this runner: run
# scripts/provision-tools.sh first. It provisions (once) rustup + the Rust
# toolchain (rust-analyzer, clippy, rustfmt), a Node.js runtime and Pyright
# from the same npm package Mason uses, and prebuilt rust/python tree-sitter
# parsers compiled with the nvim-treesitter revision pinned in
# lazy-lock.json. The runner validates the provisioned toolchain up front
# and copies the prebuilt parser artifacts into each disposable environment.
#
# Isolation mirrors scripts/test-plugins.sh: disposable COPY of the
# repository as the config app, throwaway XDG tree, env -i, dedicated
# NVIM_APPNAME, plugins seeded from ANXIOUSVIM_PLUGIN_CACHE (or cloned
# fresh), and every plugin checkout verified against lazy-lock.json.
# Fixtures are copied to a scratch directory: language servers may create
# build artifacts (rust-analyzer's target/) there, never in the repository.
#
# Failure-detection probes (each in its own disposable environment):
#   1. missing-server-executable - rust-analyzer absent from PATH: the
#                                  rust suite must fail on its attach
#                                  assertion, never pass.
#   2. server-init-failure       - a rust-analyzer shim that is spawned but
#                                  exits immediately (marker file proves the
#                                  spawn): the suite must fail on attach.
#   3. missing-parser            - tree-sitter suite without parser
#                                  artifacts: must fail on parser asserts.
#   4. wrong-workspace-root      - python fixture without its own root
#                                  marker plus a stray marker one level up:
#                                  the suite must fail the root assertion.
#   5. incorrect-config          - pyright configured (before start) with a
#                                  bogus cmd: the suite must fail on attach.
#   6. timeout-not-a-pass        - a suite killed by the runner timeout
#                                  (exit 124, no completion marker) must be
#                                  rejected, not counted as a pass. A
#                                  never-initializing rust-analyzer shim
#                                  keeps the suite running so the kill is
#                                  deterministic on any machine speed.
#   7. assertion-failure         - an intentional harness failure must
#                                  produce exit 1 + the failure marker.
#
# Usage: scripts/test-language.sh   (runnable from any working directory)
# Requirements:
#   - provisioned toolchain (scripts/provision-tools.sh)
#   - nvim (0.11 family), or set NVIM=/path/to/nvim
#   - a built lua/anxiousvim_native.so (scripts/build.sh)
#   - git, tar, awk, curl/wget, a C compiler (for parsers, via provision)
#   - 'timeout' (GNU coreutils) or 'gtimeout' (macOS: brew install coreutils)
# Optional:
#   - NVIM_TEST_TIMEOUT: per-instance timeout in seconds (default 600)
#   - ANXIOUSVIM_TOOLS_DIR: provisioned toolchain root
#   - ANXIOUSVIM_PLUGIN_CACHE: plugin seed (see scripts/test-plugins.sh)
#   - ANXIOUSVIM_KEEP_WORK=1: keep the workspace for debugging

set -u

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

NVIM_BIN="${NVIM:-nvim}"
TEST_TIMEOUT="${NVIM_TEST_TIMEOUT:-600}"
NVIM_APPNAME="anxiousvim-lang-test"
TOOLS_DIR="${ANXIOUSVIM_TOOLS_DIR:-$HOME/.local/share/anxiousvim-tools}"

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
            exit 1
        fi
        ;;
esac

TIMEOUT_BIN=""
for candidate in timeout gtimeout; do
    resolved="$(command -v "$candidate" 2>/dev/null)" || resolved=""
    if [ -n "$resolved" ]; then
        TIMEOUT_BIN="$resolved"
        break
    fi
done
if [ -z "$TIMEOUT_BIN" ]; then
    echo "ERROR: neither 'timeout' nor 'gtimeout' found on PATH." >&2
    exit 127
fi

if [ ! -f "$REPO_ROOT/lua/anxiousvim_native.so" ]; then
    echo "ERROR: $REPO_ROOT/lua/anxiousvim_native.so is missing." >&2
    echo "       Run scripts/build.sh first." >&2
    exit 1
fi

# The provisioned toolchain must exist; this runner never downloads tools.
MISSING_TOOLS=0
for required in \
    "$TOOLS_DIR/cargo/bin/rust-analyzer" \
    "$TOOLS_DIR/cargo/bin/cargo-clippy" \
    "$TOOLS_DIR/node/bin/node" \
    "$TOOLS_DIR/bin/pyright-langserver" \
    "$TOOLS_DIR/parsers/rust.so" \
    "$TOOLS_DIR/parsers/python.so" \
    "$TOOLS_DIR/manifest.txt"; do
    if [ ! -e "$required" ]; then
        echo "ERROR: missing provisioned tool: $required" >&2
        MISSING_TOOLS=1
    fi
done
if [ "$MISSING_TOOLS" = "1" ]; then
    echo "       Run scripts/provision-tools.sh first (ANXIOUSVIM_TOOLS_DIR='$TOOLS_DIR')." >&2
    exit 1
fi

echo "Neovim:   $NVIM_VERSION_LINE"
echo "Timeout:  $TIMEOUT_BIN (${TEST_TIMEOUT}s per instance)"
echo "Repo:     $REPO_ROOT"
echo "Tools:    $TOOLS_DIR"
sed 's/^/          /' "$TOOLS_DIR/manifest.txt" 2>/dev/null | grep -v '^ *#' || true
if [ -n "${ANXIOUSVIM_PLUGIN_CACHE:-}" ]; then
    echo "Seed:     $ANXIOUSVIM_PLUGIN_CACHE"
else
    echo "Seed:     (none - plugins will be cloned fresh from GitHub)"
fi

# --- Workspace ---------------------------------------------------------------

WORK_DIR="$(mktemp -d "${TMPDIR:-/tmp}/anxiousvim-language-tests.XXXXXX")"
if [ -z "$WORK_DIR" ] || [ ! -d "$WORK_DIR" ]; then
    echo "ERROR: failed to create temporary working directory." >&2
    exit 1
fi
if [ "${ANXIOUSVIM_KEEP_WORK:-0}" = "1" ]; then
    echo "Work dir kept at: $WORK_DIR"
else
    trap 'rm -rf "$WORK_DIR"' EXIT
fi

# Fixtures live in a scratch copy: language servers write build artifacts
# (rust-analyzer target/) into the project directory.
FIXTURES="$WORK_DIR/fixtures"
cp -R "$REPO_ROOT/tests/language/fixtures" "$FIXTURES" || {
    echo "ERROR: failed to copy fixtures" >&2
    exit 1
}

# PATH handed to every env -i instance: timeout + nvim dirs (macOS prefixes),
# then the provisioned toolchain (rust-analyzer/cargo proxies, node, the
# pyright-langserver shim), then system paths.
INSTANCE_PATH="$(dirname "$TIMEOUT_BIN"):$(dirname "$(command -v "$NVIM_BIN")"):$TOOLS_DIR/cargo/bin:$TOOLS_DIR/node/bin:$TOOLS_DIR/bin:/usr/local/bin:/usr/bin:/bin"

# Probes may override PATH (missing-executable, crashing-shim scenarios).
PATH_OVERRIDE=""

REAL_HOME="$HOME"

if ! env -i HOME="$REAL_HOME" PATH="$INSTANCE_PATH" "$NVIM_BIN" --version >/dev/null 2>&1; then
    echo "ERROR: '$NVIM_BIN' does not run inside the stripped test environment." >&2
    exit 127
fi

# --- Environment / suite plumbing --------------------------------------------

seed_plugins() {
    local env_dir="$1" src="$2"
    if [ -d "$src/lazy" ]; then
        src="$src/lazy"
    fi
    mkdir -p "$env_dir/data/$NVIM_APPNAME" &&
        cp -R "$src" "$env_dir/data/$NVIM_APPNAME/lazy"
}

# setup_env <name> <seed|fresh> [parsers:yes|no]
setup_env() {
    local name="$1" seeding="$2" with_parsers="${3:-yes}"
    local env_dir="$WORK_DIR/$name"

    mkdir -p "$env_dir/home" \
        "$env_dir/config" "$env_dir/data" "$env_dir/state" "$env_dir/cache" \
        "$env_dir/empty-config" "$env_dir/empty-data" || return 1

    touch "$env_dir/home/gitconfig" || return 1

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

    if [ "$with_parsers" = "yes" ]; then
        # Prebuilt parsers from provisioning; the runner never compiles.
        local parser_dir="$env_dir/data/$NVIM_APPNAME/lazy/nvim-treesitter/parser"
        mkdir -p "$parser_dir" || return 1
        cp "$TOOLS_DIR"/parsers/*.so "$parser_dir/" || return 1
    fi

    echo "$env_dir"
}

# run_nvim <env_dir> [-e K=V ...] -- [timeout_s] <nvim-args...>
# One headless instance in a fully stripped environment (see
# scripts/test-plugins.sh for the rationale of every variable). The
# RUSTUP_HOME/CARGO_HOME pair makes the rustup proxies under
# $TOOLS_DIR/cargo/bin resolve the provisioned toolchain.
run_nvim() {
    local env_dir="$1"
    shift
    local extra_env=()
    local timeout_s="$TEST_TIMEOUT"
    if [ "${1:-}" = "-e" ]; then
        shift
        while [ "${1:-}" != "--" ]; do
            extra_env+=("$1")
            shift
        done
        shift
        if [ "$#" -gt 0 ]; then
            case "$1" in
                *[!0-9]*) ;;
                *) timeout_s="$1"; shift ;;
            esac
        fi
    fi
    env -i \
        HOME="$REAL_HOME" \
        PATH="${PATH_OVERRIDE:-$INSTANCE_PATH}" \
        RUSTUP_HOME="$TOOLS_DIR/rustup" \
        CARGO_HOME="$TOOLS_DIR/cargo" \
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
        LANG_RUST_PROJECT="$FIXTURES/rust-project" \
        LANG_RUST_BROKEN="$FIXTURES/rust-broken" \
        LANG_PYTHON_PROJECT="$FIXTURES/python-project" \
        ${extra_env[@]+"${extra_env[@]}"} \
        "$TIMEOUT_BIN" "$timeout_s" "$NVIM_BIN" "$@"
}

FAILED=0

probe_result() {
    if [ "$2" -eq 1 ]; then
        echo "--> $1: OK ($3)"
    else
        echo "--> $1: FAILED ($3)"
        FAILED=1
    fi
}

# A suite passes only on: expected exit code, the harness completion marker
# with the expected counts, and no startup errors in the log. Timeouts
# (124), missing executables (127) and crashes therefore never count.
check_suite() {
    local name="$1" log="$2" status="$3" marker="$4"
    if [ "$status" -eq 0 ] \
        && grep -qE "$marker" "$log" \
        && ! grep -q 'Error detected while processing' "$log"; then
        echo "--> $name: OK (exit 0; harness completion verified)"
        return 0
    fi
    echo "--> $name: FAILED (exit $status; marker/startup-error checks)"
    return 1
}

run_lua_suite() {
    # run_lua_suite <env_dir> <suite-name> <log> <test-file> [extra nvim args...]
    local env_dir="$1" name="$2" log="$3" test_file="$4"
    shift 4
    run_nvim "$env_dir" --headless -i NONE -n "$@" \
        -c "lua dofile([[$test_file]])" \
        -c 'cquit 1' >"$log" 2>&1
    local status=$?
    sed 's/\x1b\[[0-9;]*m//g' "$log"
    check_suite "$name" "$log" "$status" "^HARNESS_DONE $name passed=[1-9][0-9]* failed=0\$"
}

# --- 0. Plugin revisions vs lazy-lock.json ------------------------------------

if [ -n "${ANXIOUSVIM_PLUGIN_CACHE:-}" ]; then
    echo
    echo "=== plugin revisions vs lazy-lock.json ==="
    LOCK_BAD=0
    LAZY_DIR="$ANXIOUSVIM_PLUGIN_CACHE"
    [ -d "$LAZY_DIR/lazy" ] && LAZY_DIR="$LAZY_DIR/lazy"
    while read -r plugin_name locked_commit; do
        [ -n "$plugin_name" ] || continue
        plugin_dir="$LAZY_DIR/$plugin_name"
        if [ ! -d "$plugin_dir" ]; then
            echo "ERROR: locked plugin '$plugin_name' missing from the seed cache" >&2
            LOCK_BAD=1
            continue
        fi
        actual="$(git -C "$plugin_dir" rev-parse HEAD 2>/dev/null || echo none)"
        if [ "$actual" != "$locked_commit" ]; then
            echo "ERROR: $plugin_name at $actual, lazy-lock.json pins $locked_commit" >&2
            LOCK_BAD=1
        fi
    done < <(awk '
        match($0, /"[A-Za-z0-9_.-]+": *\{/) {
            k = substr($0, RSTART, RLENGTH)
            sub(/": *\{$/, "", k)
            sub(/^"/, "", k)
            name = k
        }
        match($0, /"commit": *"[0-9a-fA-F]+"/) {
            s = substr($0, RSTART, RLENGTH)
            n = split(s, parts, "\"")
            if (name != "") print name, parts[4]
            name = ""
        }
    ' "$REPO_ROOT/lazy-lock.json")
    if [ "$LOCK_BAD" = "0" ]; then
        echo "All seeded plugin checkouts match lazy-lock.json."
    else
        echo "Plugin revision verification FAILED." >&2
        FAILED=1
    fi
else
    echo
    echo "=== plugin revisions vs lazy-lock.json ==="
    echo "Skipped (no ANXIOUSVIM_PLUGIN_CACHE); fresh clones are verified by scripts/test-plugins.sh."
fi

# --- Main suites ----------------------------------------------------------------

echo
echo "=== rust-lsp (real rust-analyzer) ==="
RUST_ENV="$(setup_env rust-lsp seed)"
run_lua_suite "$RUST_ENV" "rust-lsp" "$WORK_DIR/rust-lsp.log" \
    "$REPO_ROOT/tests/language/rust_lsp_test.lua" || FAILED=1

echo
echo "=== completion (cmp + LuaSnip engine level) ==="
COMPLETION_ENV="$(setup_env completion seed)"
run_lua_suite "$COMPLETION_ENV" "completion" "$WORK_DIR/completion.log" \
    "$REPO_ROOT/tests/language/completion_test.lua" || FAILED=1

echo
echo "=== treesitter ==="
TS_ENV="$(setup_env treesitter seed)"
run_lua_suite "$TS_ENV" "treesitter" "$WORK_DIR/treesitter.log" \
    "$REPO_ROOT/tests/language/treesitter_test.lua" || FAILED=1

echo
echo "=== python-lsp (real pyright) ==="
PYTHON_ENV="$(setup_env python-lsp seed)"
run_lua_suite "$PYTHON_ENV" "python-lsp" "$WORK_DIR/python-lsp.log" \
    "$REPO_ROOT/tests/language/python_lsp_test.lua" || FAILED=1

echo
echo "=== repository lsp_test.lua (rust-analyzer + treesitter) ==="
USER_ENV="$(setup_env user-lsp seed)"
USER_LOG="$WORK_DIR/user-lsp.log"
run_nvim "$USER_ENV" --headless -i NONE -n \
    "$FIXTURES/rust-broken/src/main.rs" \
    -c "lua dofile([[$REPO_ROOT/tests/lsp_test.lua]])" \
    -c 'qa!' >"$USER_LOG" 2>&1
USER_STATUS=$?
sed 's/\x1b\[[0-9;]*m//g' "$USER_LOG"
if [ "$USER_STATUS" -eq 0 ] \
    && grep -q '^LSP_TESTS_PASSED$' "$USER_LOG" \
    && ! grep -q 'Error detected while processing' "$USER_LOG"; then
    echo "--> user-lsp: OK (exit 0; LSP_TESTS_PASSED marker)"
else
    echo "--> user-lsp: FAILED (exit $USER_STATUS; marker checks)"
    FAILED=1
fi

# --- Probe 1: missing server executable ------------------------------------------

echo
echo "=== probe: missing-server-executable ==="
P1_ENV="$(setup_env probe-missing-server seed)"
P1_LOG="$WORK_DIR/probe-missing-server.log"
PATH_OVERRIDE="$(dirname "$TIMEOUT_BIN"):$(dirname "$(command -v "$NVIM_BIN")"):/usr/local/bin:/usr/bin:/bin"
run_nvim "$P1_ENV" -e LANG_LSP_ATTACH_TIMEOUT=5000 -- 120 \
    --headless -i NONE -n \
    -c "lua dofile([[$REPO_ROOT/tests/language/rust_lsp_test.lua]])" \
    -c 'cquit 1' >"$P1_LOG" 2>&1
P1_STATUS=$?
PATH_OVERRIDE=""
if [ "$P1_STATUS" -ne 0 ] && [ "$P1_STATUS" -ne 124 ] && [ "$P1_STATUS" -ne 127 ] \
    && grep -qE '^HARNESS_DONE rust-lsp passed=[0-9]+ failed=[1-9]' "$P1_LOG" \
    && grep -q 'FAIL:.*attach' "$P1_LOG"; then
    probe_result "probe: missing-server-executable" 1 "suite rejected the missing rust-analyzer (exit $P1_STATUS)"
else
    probe_result "probe: missing-server-executable" 0 "missing server not provably rejected (exit $P1_STATUS)"
fi

# --- Probe 2: server initialisation failure --------------------------------------

echo
echo "=== probe: server-init-failure ==="
P2_ENV="$(setup_env probe-init-failure seed)"
P2_LOG="$WORK_DIR/probe-init-failure.log"
SHIM_DIR="$WORK_DIR/shim"
mkdir -p "$SHIM_DIR"
cat >"$SHIM_DIR/rust-analyzer" <<'SHIM'
#!/bin/sh
# Spawned like the real server, then dies before initializing.
touch "${LANG_SHIM_MARKER:-/tmp/anxiousvim-lang-shim-marker}"
exit 70
SHIM
chmod +x "$SHIM_DIR/rust-analyzer"
P2_MARKER="$WORK_DIR/shim-marker"
PATH_OVERRIDE="$SHIM_DIR:$INSTANCE_PATH"
run_nvim "$P2_ENV" -e LANG_LSP_ATTACH_TIMEOUT=5000 "LANG_SHIM_MARKER=$P2_MARKER" -- 120 \
    --headless -i NONE -n \
    -c "lua dofile([[$REPO_ROOT/tests/language/rust_lsp_test.lua]])" \
    -c 'cquit 1' >"$P2_LOG" 2>&1
P2_STATUS=$?
PATH_OVERRIDE=""
if [ -f "$P2_MARKER" ] \
    && [ "$P2_STATUS" -ne 0 ] && [ "$P2_STATUS" -ne 124 ] && [ "$P2_STATUS" -ne 127 ] \
    && grep -qE '^HARNESS_DONE rust-lsp passed=[0-9]+ failed=[1-9]' "$P2_LOG" \
    && grep -q 'FAIL:.*attach' "$P2_LOG"; then
    probe_result "probe: server-init-failure" 1 "spawned-then-dead server rejected (exit $P2_STATUS, shim marker present)"
else
    probe_result "probe: server-init-failure" 0 "init failure not provably rejected (exit $P2_STATUS, marker $([ -f "$P2_MARKER" ] && echo present || echo missing))"
fi

# --- Probe 3: missing parsers ------------------------------------------------------

echo
echo "=== probe: missing-parser ==="
P3_ENV="$(setup_env probe-missing-parser seed no)"
P3_LOG="$WORK_DIR/probe-missing-parser.log"
run_nvim "$P3_ENV" --headless -i NONE -n \
    -c "lua dofile([[$REPO_ROOT/tests/language/treesitter_test.lua]])" \
    -c 'cquit 1' >"$P3_LOG" 2>&1
P3_STATUS=$?
if [ "$P3_STATUS" -ne 0 ] && [ "$P3_STATUS" -ne 124 ] && [ "$P3_STATUS" -ne 127 ] \
    && grep -qE '^HARNESS_DONE treesitter passed=[0-9]+ failed=[1-9]' "$P3_LOG" \
    && grep -q 'FAIL:.*parser' "$P3_LOG"; then
    probe_result "probe: missing-parser" 1 "suite rejected the missing parsers (exit $P3_STATUS)"
else
    probe_result "probe: missing-parser" 0 "missing parsers not provably rejected (exit $P3_STATUS)"
fi

# --- Probe 4: wrong workspace root ---------------------------------------------------

echo
echo "=== probe: wrong-workspace-root ==="
P4_ENV="$(setup_env probe-wrong-root seed)"
P4_LOG="$WORK_DIR/probe-wrong-root.log"
# The fixture copy has no root marker of its own; a stray pyproject.toml one
# level up becomes pyright's root, so the suite's root assertion must fail.
mkdir -p "$WORK_DIR/fixtures-wrong/python-wrongroot"
cp "$FIXTURES/python-project/main.py" "$WORK_DIR/fixtures-wrong/python-wrongroot/"
printf '[project]\nname = "stray-root"\nversion = "0.1.0"\n' >"$WORK_DIR/fixtures-wrong/pyproject.toml"
run_nvim "$P4_ENV" -e "LANG_PYTHON_PROJECT=$WORK_DIR/fixtures-wrong/python-wrongroot" LANG_LSP_ATTACH_TIMEOUT=15000 -- 180 \
    --headless -i NONE -n \
    -c "lua dofile([[$REPO_ROOT/tests/language/python_lsp_test.lua]])" \
    -c 'cquit 1' >"$P4_LOG" 2>&1
P4_STATUS=$?
if [ "$P4_STATUS" -ne 0 ] && [ "$P4_STATUS" -ne 124 ] && [ "$P4_STATUS" -ne 127 ] \
    && grep -qE '^HARNESS_DONE python-lsp passed=[0-9]+ failed=[1-9]' "$P4_LOG" \
    && grep -q 'FAIL:.*root' "$P4_LOG"; then
    probe_result "probe: wrong-workspace-root" 1 "suite rejected the wrong root (exit $P4_STATUS)"
else
    probe_result "probe: wrong-workspace-root" 0 "wrong root not provably rejected (exit $P4_STATUS)"
fi

# --- Probe 5: incorrect configuration --------------------------------------------------

echo
echo "=== probe: incorrect-config ==="
P5_ENV="$(setup_env probe-bad-config seed)"
P5_LOG="$WORK_DIR/probe-bad-config.log"
# Misconfigure pyright (bogus cmd) BEFORE the suite opens its buffer; the
# server can never start, so the attach assertion must fail.
run_nvim "$P5_ENV" -e LANG_LSP_ATTACH_TIMEOUT=5000 -- 120 \
    --headless -i NONE -n \
    -c 'lua local ok = pcall(vim.lsp.config, "pyright", { cmd = { "/bin/false", "--stdio" } }); if not ok then vim.lsp.config.pyright = { cmd = { "/bin/false", "--stdio" }, filetypes = { "python" } } end' \
    -c "lua dofile([[$REPO_ROOT/tests/language/python_lsp_test.lua]])" \
    -c 'cquit 1' >"$P5_LOG" 2>&1
P5_STATUS=$?
if [ "$P5_STATUS" -ne 0 ] && [ "$P5_STATUS" -ne 124 ] && [ "$P5_STATUS" -ne 127 ] \
    && grep -qE '^HARNESS_DONE python-lsp passed=[0-9]+ failed=[1-9]' "$P5_LOG" \
    && grep -q 'FAIL:.*attach' "$P5_LOG"; then
    probe_result "probe: incorrect-config" 1 "suite rejected the bogus server cmd (exit $P5_STATUS)"
else
    probe_result "probe: incorrect-config" 0 "bogus config not provably rejected (exit $P5_STATUS)"
fi

# --- Probe 6: timeouts are not passes ---------------------------------------------------

echo
echo "=== probe: timeout-not-a-pass ==="
P6_ENV="$(setup_env probe-timeout seed)"
P6_LOG="$WORK_DIR/probe-timeout.log"
# A rust-analyzer shim that is spawned but never answers initialize keeps
# the suite running (its attach wait is 60s), so the runner's 3s kill is
# deterministic regardless of machine speed: the instance must die with
# exit 124 and no completion marker, and the acceptance logic must refuse
# to call that a pass. (A real, warm rust-analyzer can finish the suite in
# well under 3s, which made the old "3s is never enough" premise flaky.)
SHIM6_DIR="$WORK_DIR/shim-hang"
mkdir -p "$SHIM6_DIR"
cat >"$SHIM6_DIR/rust-analyzer" <<'SHIM'
#!/bin/sh
# Spawned like rust-analyzer, proves the spawn, then never responds.
touch "${LANG_SHIM_MARKER:-/tmp/anxiousvim-lang-shim-hang-marker}"
exec cat > /dev/null
SHIM
chmod +x "$SHIM6_DIR/rust-analyzer"
P6_MARKER="$WORK_DIR/shim-hang-marker"
PATH_OVERRIDE="$SHIM6_DIR:$INSTANCE_PATH"
run_nvim "$P6_ENV" -e LANG_LSP_ATTACH_TIMEOUT=60000 "LANG_SHIM_MARKER=$P6_MARKER" -- 3 \
    --headless -i NONE -n \
    -c "lua dofile([[$REPO_ROOT/tests/language/rust_lsp_test.lua]])" \
    -c 'cquit 1' >"$P6_LOG" 2>&1
P6_STATUS=$?
PATH_OVERRIDE=""
if [ "$P6_STATUS" -eq 124 ] \
    && [ -f "$P6_MARKER" ] \
    && ! grep -q 'HARNESS_DONE' "$P6_LOG"; then
    probe_result "probe: timeout-not-a-pass" 1 "timeout killed the hung-server instance (exit 124, shim spawned, no completion marker)"
else
    probe_result "probe: timeout-not-a-pass" 0 "timeout not distinguished (exit $P6_STATUS, marker $([ -f "$P6_MARKER" ] && echo present || echo missing))"
fi

# --- Probe 7: assertion failures are detected ------------------------------------------

echo
echo "=== probe: assertion-failure ==="
P7_ENV="$(setup_env probe-assert seed)"
P7_LOG="$WORK_DIR/probe-assertion.log"
run_nvim "$P7_ENV" --headless -i NONE -n \
    -c "lua dofile([[$REPO_ROOT/tests/language/probe_assert.lua]])" \
    -c 'cquit 1' >"$P7_LOG" 2>&1
P7_STATUS=$?
if [ "$P7_STATUS" -eq 1 ] \
    && grep -qE '^HARNESS_DONE probe-assert passed=0 failed=1$' "$P7_LOG" \
    && grep -q 'FAIL: intentional failure' "$P7_LOG"; then
    probe_result "probe: assertion-failure" 1 "exit 1, harness reported the failure"
else
    probe_result "probe: assertion-failure" 0 "exit $P7_STATUS, expected 1 with failure marker"
fi

# --- Summary -----------------------------------------------------------------------------

echo
if [ "$FAILED" -eq 0 ]; then
    echo "ALL LANGUAGE TESTS AND PROBES PASSED"
else
    echo "LANGUAGE TESTS FAILED"
fi
exit "$FAILED"