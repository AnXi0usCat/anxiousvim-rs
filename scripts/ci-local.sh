#!/usr/bin/env bash
#
# Local mirror of .github/workflows/ci.yaml: runs every check the CI
# "verify" job runs, in the same order, on this machine.
#
# Usage:
#   scripts/ci-local.sh                 # core + native + locked-plugin checks
#   scripts/ci-local.sh --with-language # also run the language suites
#   scripts/ci-local.sh --skip-plugins  # skip the locked-plugin step
#   scripts/ci-local.sh --install-nvim  # install the pinned v0.11.6 nvim
#                                       # (scripts/install-neovim.sh) and use it
#
# Like CI (fail-fast: false), a failing step does not stop the run: every
# step executes, a summary is printed at the end, and the exit code is 1
# if anything failed. The lockfile-integrity check always runs, even after
# failures (mirrors the workflow's `if: always()` step).
#
# Requirements:
#   - Rust toolchain (cargo), git, bash
#   - nvim 0.11.x on PATH, or set NVIM=/path/to/nvim, or pass
#     --install-nvim to fetch the exact version CI uses
#   - 'timeout' (Linux) or 'gtimeout' (macOS: brew install coreutils)
#
# Plugin cache:
#   The locked-plugin step needs ANXIOUSVIM_PLUGIN_CACHE, an absolute
#   directory that will contain the pinned plugin checkouts. By default a
#   fresh one is created under a temp work dir and removed afterwards
#   (exactly what CI does with $RUNNER_TEMP). Set ANXIOUSVIM_PLUGIN_CACHE
#   yourself to keep/reuse one: an existing directory is NOT re-fetched
#   (prepare-plugins.sh refuses to repair it), it is only re-verified.
#
# The language step is opt-in here for the same reason CI gates it behind
# a manual dispatch on main: it downloads toolchains and is slow.

set -u

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

WITH_LANGUAGE=0
SKIP_PLUGINS=0
INSTALL_NVIM=0
for arg in "$@"; do
    case "$arg" in
        --with-language) WITH_LANGUAGE=1 ;;
        --skip-plugins)  SKIP_PLUGINS=1 ;;
        --install-nvim)  INSTALL_NVIM=1 ;;
        *) echo "Usage: $0 [--with-language] [--skip-plugins] [--install-nvim]" >&2; exit 2 ;;
    esac
done

WORK="$(mktemp -d "${TMPDIR:-/tmp}/anx-ci-local.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT

FAILED=0
run_step() {
    local name="$1"; shift
    echo
    echo "=== $name ==="
    if "$@"; then
        echo "--> $name: OK"
    else
        echo "--> $name: FAILED (exit $?)"
        FAILED=1
    fi
}

# --- Neovim (mirrors the "Toolchain and Neovim" step) -------------------------

if [ "$INSTALL_NVIM" = 1 ]; then
    run_step "install-nvim" bash scripts/install-neovim.sh "$WORK/nvim"
    [ "$FAILED" -eq 0 ] || exit 1
    PATH="$WORK/nvim/bin:$PATH"
    export PATH
fi

if [ -n "${NVIM:-}" ]; then
    export NVIM
else
    NVIM="$(command -v nvim)" || { echo "nvim not found; pass --install-nvim or set NVIM" >&2; exit 1; }
    export NVIM
fi

TIMEOUT_BIN="$(command -v timeout || command -v gtimeout)" || {
    echo "No timeout/gtimeout found (macOS: brew install coreutils)" >&2
    exit 1
}

echo "Neovim:  $("$NVIM" --version | head -1)"
rustc -Vv 2>/dev/null | head -2 || echo "(rustc not on PATH)"

# --- Native module and core (mirrors the "Native module and core" step) -------

run_step "cargo-fmt"     cargo fmt --all -- --check
run_step "cargo-clippy"  cargo clippy --locked --lib
run_step "build"         bash scripts/build.sh
run_step "probe-guard"   "$NVIM" --headless -u NONE -i NONE -n -l scripts/probe-guard.lua
run_step "core-tests"    bash scripts/test.sh
run_step "native-tests"  bash scripts/test-native-rust.sh

# --- Locked plugins (mirrors the "Locked plugins" step) ------------------------

if [ "$SKIP_PLUGINS" = 1 ]; then
    echo
    echo "=== locked-plugins: SKIPPED (--skip-plugins) ==="
else
    if [ -n "${ANXIOUSVIM_PLUGIN_CACHE:-}" ]; then
        case "$ANXIOUSVIM_PLUGIN_CACHE" in /*) ;; *)
            echo "ANXIOUSVIM_PLUGIN_CACHE must be an absolute path" >&2; exit 2 ;;
        esac
    else
        export ANXIOUSVIM_PLUGIN_CACHE="$WORK/plugins"
    fi
    if [ -d "$ANXIOUSVIM_PLUGIN_CACHE" ]; then
        echo
        echo "=== plugins-restore: SKIPPED (cache already exists, will verify only) ==="
    else
        run_step "plugins-restore" bash scripts/prepare-plugins.sh --restore
    fi
    run_step "plugins-suite"  bash scripts/test-plugins.sh
    run_step "plugins-verify" bash scripts/prepare-plugins.sh
fi

# --- Language integration (opt-in; CI runs this only on manual main dispatch) --

if [ "$WITH_LANGUAGE" = 1 ]; then
    export ANXIOUSVIM_TOOLS_DIR="${ANXIOUSVIM_TOOLS_DIR:-$WORK/lang-tools}"
    run_step "provision-tools" env -u RUSTUP_HOME -u CARGO_HOME bash scripts/provision-tools.sh
    run_step "language-tests"  bash scripts/test-language.sh
fi

# --- Check tracked lockfiles (always runs, mirrors `if: always()`) -------------

echo
echo "=== lockfile-check ==="
if git ls-files --error-unmatch Cargo.lock lazy-lock.json >/dev/null 2>&1 \
    && git diff --exit-code HEAD -- Cargo.lock lazy-lock.json; then
    echo "--> lockfile-check: OK (tracked and unmodified)"
else
    echo "--> lockfile-check: FAILED (lockfiles untracked or modified by this run)"
    FAILED=1
fi

# --- Summary --------------------------------------------------------------------

echo
if [ "$FAILED" -eq 0 ]; then
    echo "LOCAL CI PASSED"
else
    echo "LOCAL CI FAILED (see the FAILED steps above)"
fi
exit "$FAILED"