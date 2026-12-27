#!/usr/bin/env bash
#
# Explicit provisioning of the external language tools this configuration
# expects: rustup + Rust toolchain (rust-analyzer, clippy, rustfmt), a
# Node.js runtime and Pyright, and the Tree-sitter parsers for rust and
# python.
#
# Nothing here runs during ordinary test execution: scripts/test-language.sh
# consumes what this script provisions and fails with a clear message when
# something is missing. Re-running this script is cheap - every component is
# skipped when it is already present, and the installed versions are recorded
# in $ANXIOUSVIM_TOOLS_DIR/manifest.txt.
#
# Pyright note: this script installs Pyright from the same npm package Mason
# uses (mason-registry's pyright source is pkg:npm/pyright). Interactive
# Mason installation (`:MasonInstall pyright`) works equally well when the
# Mason registry is reachable; the npm-tarball path here exists so CI/sandbox
# environments without access to api.mason-registry.dev can provision
# deterministically.
#
# Usage: scripts/provision-tools.sh [--force]
#
# Environment:
#   ANXIOUSVIM_TOOLS_DIR   install root (default: ~/.local/share/anxiousvim-tools)
#   ANXIOUSVIM_PLUGIN_CACHE  plugin cache to source nvim-treesitter from when
#                          building parsers (default: clone at the locked
#                          lazy-lock.json revision)
#   ANXIOUSVIM_NODE_TARBALL_URL  override the Node.js tarball URL (mirror);
#                          the archive must contain bin/node after extraction
#   NVIM                   nvim binary used to build parsers (default: nvim)

set -eu

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
NVIM_BIN="${NVIM:-nvim}"

TOOLS_DIR="${ANXIOUSVIM_TOOLS_DIR:-$HOME/.local/share/anxiousvim-tools}"
FORCE=0
[ "${1:-}" = "--force" ] && FORCE=1

# Pinned versions. The Pyright pin matches mason-registry's pyright source
# (pkg:npm/pyright@1.1.414); the Node pin is an LTS release Pyright supports.
PYRIGHT_VERSION="1.1.414"
NODE_VERSION="22.24.0"
RUST_CHANNEL="stable"
PARSER_LANGS="rust python"

mkdir -p "$TOOLS_DIR"
MANIFEST="$TOOLS_DIR/manifest.txt"

say() { echo "==> $*"; }

sha_of() {
    if command -v sha256sum >/dev/null 2>&1; then
        sha256sum "$1" | awk '{print $1}'
    else
        shasum -a 256 "$1" | awk '{print $1}'
    fi
}

fetch() {
    # fetch <url> <dest>
    if command -v curl >/dev/null 2>&1; then
        curl -sSfL --retry 3 --max-time 600 -o "$2" "$1"
    else
        wget -q -O "$2" "$1"
    fi
}

# --- rustup + Rust toolchain --------------------------------------------------

export RUSTUP_HOME="${RUSTUP_HOME:-$TOOLS_DIR/rustup}"
export CARGO_HOME="${CARGO_HOME:-$TOOLS_DIR/cargo}"
export PATH="$CARGO_HOME/bin:$PATH"

host_triple() {
    local os arch
    case "$(uname -s)" in
        Linux) os="unknown-linux-gnu" ;;
        Darwin) os="apple-darwin" ;;
        *) echo "unsupported OS: $(uname -s)" >&2; exit 1 ;;
    esac
    case "$(uname -m)" in
        aarch64|arm64) arch="aarch64" ;;
        x86_64) arch="x86_64" ;;
        *) echo "unsupported architecture: $(uname -m)" >&2; exit 1 ;;
    esac
    echo "$arch-$os"
}

if [ ! -x "$CARGO_HOME/bin/rustup" ]; then
    say "installing rustup ($RUST_CHANNEL) into $TOOLS_DIR"
    TMPInit="$(mktemp)"
    fetch "https://static.rust-lang.org/rustup/dist/$(host_triple)/rustup-init" "$TMPInit"
    chmod +x "$TMPInit"
    "$TMPInit" -y --default-toolchain "$RUST_CHANNEL" --profile minimal --no-modify-path
    rm -f "$TMPInit"
fi

if [ "$FORCE" = "1" ] || ! "$CARGO_HOME/bin/rustc" --version >/dev/null 2>&1; then
    say "installing Rust toolchain components (clippy rustfmt rust-analyzer)"
    rustup toolchain install "$RUST_CHANNEL" --profile minimal \
        --component clippy rustfmt rust-analyzer
fi

# --- Node.js -------------------------------------------------------------------

if [ ! -x "$TOOLS_DIR/node/bin/node" ] || [ "$FORCE" = "1" ]; then
    say "installing Node.js $NODE_VERSION"
    node_url="${ANXIOUSVIM_NODE_TARBALL_URL:-}"
    if [ -z "$node_url" ]; then
        case "$(uname -s)/$(uname -m)" in
            Linux/aarch64) node_platform="linux-arm64" ;;
            Linux/x86_64) node_platform="linux-x64" ;;
            Darwin/arm64) node_platform="darwin-arm64" ;;
            Darwin/x86_64) node_platform="darwin-x64" ;;
            *) echo "unsupported platform for Node.js: $(uname -s)/$(uname -m)" >&2; exit 1 ;;
        esac
        node_url="https://nodejs.org/dist/v$NODE_VERSION/node-v$NODE_VERSION-$node_platform.tar.gz"
    fi
    rm -rf "$TOOLS_DIR/node" "$TOOLS_DIR/dl"
    mkdir -p "$TOOLS_DIR/node" "$TOOLS_DIR/dl"
    fetch "$node_url" "$TOOLS_DIR/dl/node.tar.gz"
    tar xzf "$TOOLS_DIR/dl/node.tar.gz" -C "$TOOLS_DIR/node" --strip-components=1
    [ -x "$TOOLS_DIR/node/bin/node" ] || { echo "ERROR: node binary not found in archive" >&2; exit 1; }
    rm -rf "$TOOLS_DIR/dl"
fi

# --- Pyright (same npm package Mason installs) ----------------------------------

if [ ! -f "$TOOLS_DIR/pyright/langserver.index.js" ] || [ "$FORCE" = "1" ]; then
    say "installing Pyright $PYRIGHT_VERSION (npm tarball)"
    rm -rf "$TOOLS_DIR/pyright" "$TOOLS_DIR/dl"
    mkdir -p "$TOOLS_DIR/pyright" "$TOOLS_DIR/dl"
    fetch "https://registry.npmjs.org/pyright/-/pyright-$PYRIGHT_VERSION.tgz" "$TOOLS_DIR/dl/pyright.tgz"
    tar xzf "$TOOLS_DIR/dl/pyright.tgz" -C "$TOOLS_DIR/pyright" --strip-components=1
    [ -f "$TOOLS_DIR/pyright/langserver.index.js" ] || { echo "ERROR: pyright langserver not found in archive" >&2; exit 1; }
    rm -rf "$TOOLS_DIR/dl"
fi

# lspconfig starts pyright as `pyright-langserver --stdio`; provide that shim.
mkdir -p "$TOOLS_DIR/bin"
cat >"$TOOLS_DIR/bin/pyright-langserver" <<SH
#!/bin/sh
exec "$TOOLS_DIR/node/bin/node" "$TOOLS_DIR/pyright/langserver.index.js" "\$@"
SH
chmod +x "$TOOLS_DIR/bin/pyright-langserver"

# --- Tree-sitter parsers (rust, python) ------------------------------------------
#
# Built ONCE with the nvim-treesitter revision pinned in lazy-lock.json (never
# a floating master), then copied into $TOOLS_DIR/parsers. The language test
# runner copies those prebuilt artifacts into its disposable environment, so
# ordinary test runs never compile or download anything.

locked_rev() {
    # locked_rev <plugin-key>  -> commit hash from lazy-lock.json
    awk -v key="\"$1\"" '
        index($0, key) {
            if (match($0, /"commit": *"[0-9a-fA-F]+"/)) {
                s = substr($0, RSTART, RLENGTH)
                # Split on quotes: <empty> commit <sep> <value> <empty>
                n = split(s, parts, "\"")
                print parts[4]
                exit
            }
        }' "$REPO_ROOT/lazy-lock.json"
}

if [ ! -f "$TOOLS_DIR/parsers/rust.so" ] || [ ! -f "$TOOLS_DIR/parsers/python.so" ] || [ "$FORCE" = "1" ]; then
    say "building Tree-sitter parsers ($PARSER_LANGS) with the locked nvim-treesitter"

    TS_SRC=""
    if [ -n "${ANXIOUSVIM_PLUGIN_CACHE:-}" ] && [ -d "${ANXIOUSVIM_PLUGIN_CACHE}/lazy/nvim-treesitter" ]; then
        TS_SRC="${ANXIOUSVIM_PLUGIN_CACHE}/lazy/nvim-treesitter"
    elif [ -d "$ANXIOUSVIM_PLUGIN_CACHE/nvim-treesitter" ]; then
        TS_SRC="$ANXIOUSVIM_PLUGIN_CACHE/nvim-treesitter"
    fi

    PARSER_WORK="$(mktemp -d "${TMPDIR:-/tmp}/anxiousvim-parsers.XXXXXX")"
    trap 'rm -rf "$PARSER_WORK"' EXIT
    mkdir -p "$PARSER_WORK/data/nvim-treesitter-work"

    if [ -n "$TS_SRC" ]; then
        # Reuse the cache's checkout, but verify it sits on the locked revision.
        LOCKED="$(locked_rev nvim-treesitter)"
        ACTUAL="$(git -C "$TS_SRC" rev-parse HEAD 2>/dev/null || echo none)"
        if [ "$ACTUAL" != "$LOCKED" ]; then
            echo "ERROR: cached nvim-treesitter is at $ACTUAL, lockfile pins $LOCKED." >&2
            echo "       Refusing to build parsers from an unlocked revision." >&2
            exit 1
        fi
        cp -R "$TS_SRC"/. "$PARSER_WORK/data/nvim-treesitter-work/"
    else
        LOCKED="$(locked_rev nvim-treesitter)"
        [ -n "$LOCKED" ] || { echo "ERROR: nvim-treesitter not found in lazy-lock.json" >&2; exit 1; }
        git clone --quiet https://github.com/nvim-treesitter/nvim-treesitter "$PARSER_WORK/data/nvim-treesitter-work"
        git -C "$PARSER_WORK/data/nvim-treesitter-work" checkout --quiet "$LOCKED"
    fi

    NVIM_BIN="${NVIM_BIN}"
    env -i HOME="$HOME" PATH="$PATH" \
        XDG_DATA_HOME="$PARSER_WORK/data-root" \
        XDG_STATE_HOME="$PARSER_WORK/state" \
        XDG_CACHE_HOME="$PARSER_WORK/cache" \
        XDG_CONFIG_HOME="$PARSER_WORK/config" \
        "$NVIM_BIN" --headless -i NONE -n -u NONE \
            --cmd "set runtimepath^=$PARSER_WORK/data/nvim-treesitter-work" \
            -c "runtime plugin/nvim-treesitter.lua" \
            -c "TSInstallSync! $PARSER_LANGS" \
            -c "qa!" || { echo "ERROR: parser build failed" >&2; exit 1; }

    mkdir -p "$TOOLS_DIR/parsers"
    for lang in $PARSER_LANGS; do
        src="$PARSER_WORK/data/nvim-treesitter-work/parser/$lang.so"
        [ -f "$src" ] || { echo "ERROR: parser $lang.so was not built" >&2; exit 1; }
        cp "$src" "$TOOLS_DIR/parsers/$lang.so"
    done
    trap - EXIT
fi

# --- Manifest --------------------------------------------------------------------

say "recording versions in $MANIFEST"
{
    echo "# AnxiousVim language toolchain manifest"
    echo "# generated: $(date -u +%Y-%m-%dT%H:%M:%SZ)"
    echo "neovim=$("$NVIM_BIN" --version 2>/dev/null | head -1)"
    echo "rustc=$("$CARGO_HOME/bin/rustc" --version 2>/dev/null)"
    echo "rust-analyzer=$("$CARGO_HOME/bin/rust-analyzer" --version 2>/dev/null)"
    echo "cargo-clippy=$("$CARGO_HOME/bin/cargo-clippy" --version 2>/dev/null)"
    echo "rustfmt=$("$CARGO_HOME/bin/rustfmt" --version 2>/dev/null)"
    echo "node=$("$TOOLS_DIR/node/bin/node" --version 2>/dev/null)"
    echo "pyright=$PYRIGHT_VERSION"
    echo "nvim-treesitter-rev=$(locked_rev nvim-treesitter)"
    for lang in $PARSER_LANGS; do
        echo "parser-$lang-sha256=$(sha_of "$TOOLS_DIR/parsers/$lang.so")"
    done
} >"$MANIFEST"

cat "$MANIFEST"
say "done. Point the language test runner at this directory with ANXIOUSVIM_TOOLS_DIR."