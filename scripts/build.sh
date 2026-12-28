#!/usr/bin/env bash
#
# Build the native Rust module (cdylib `anxiousvim_native`) and install it
# as lua/anxiousvim_native.so.
#
# Usage:
#   scripts/build.sh              # release build (default)
#   scripts/build.sh debug        # debug build
#   scripts/build.sh release      # explicit release build
#
# Runnable from any working directory: the repository root is derived from
# this script's location, and Cargo's target directory is pinned to
# $ROOT/target regardless of the caller's cwd or CARGO_TARGET_DIR.
#
# Requirements:
#   - Rust toolchain with edition 2024 support (rustc >= 1.85).
#   - Linux (aarch64/x86_64) or macOS (aarch64/x86_64).
#   - A committed Cargo.lock; builds use `--locked` for reproducibility.
#     If you change dependencies or features in any workspace manifest, run
#     a plain `cargo build` once to regenerate the root Cargo.lock and
#     commit it, otherwise `--locked` will refuse to build. The repository
#     root is a virtual workspace manifest (no package of its own): the
#     plugin package lives in crates/anxiousvim-rs/ and is selected with
#     `-p` below, so installing the module never builds the test crate in
#     crates/native-tests/.
#
# Notes and limitations:
#   - The artifact is a platform-native shared library: an ELF object on
#     Linux, a Mach-O object on macOS. A library built on Linux CANNOT be
#     loaded by Neovim on macOS, and vice versa: the object formats differ
#     and their dynamic loaders (ld.so vs dyld) are not interchangeable.
#     Build (or cross-build) on the OS where the module will run. A
#     successful `cargo build` says nothing about the target platform's
#     runtime.
#   - On macOS the installed file keeps the `.so` extension on purpose:
#     Neovim's `require("anxiousvim_native")` searches package.cpath for
#     `anxiousvim_native.so`, and the dynamic loader accepts a Mach-O file
#     regardless of its extension. The cargo artifact itself remains
#     libanxiousvim_native.dylib.
#   - A successful build does NOT prove runtime ABI compatibility with any
#     particular Neovim: the plugin is compiled against nvim-oxi's
#     `neovim-0-11` feature. Loading it in a Neovim from another version
#     family can crash the editor (observed: Neovim 0.10.x aborts inside a
#     Rust command callback). scripts/test.sh enforces the 0.11 family.
#   - Installation is atomic: the artifact is copied to a staging file next
#     to the destination and moved into place, so a failed build or copy
#     never leaves a partially written lua/anxiousvim_native.so behind. On
#     failure the previously installed module (if any) is left untouched.

set -euo pipefail

MODE="${1:-release}"
case "$MODE" in
    debug | release) ;;
    *)
        echo "Usage: $0 [debug|release]" >&2
        exit 2
        ;;
esac

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

case "$(uname -s)" in
    Darwin)
        ARTIFACT_NAME="libanxiousvim_native.dylib"
        EXPECTED_FORMAT="Mach-O"
        ;;
    Linux)
        ARTIFACT_NAME="libanxiousvim_native.so"
        EXPECTED_FORMAT="ELF"
        ;;
    *)
        echo "Unsupported operating system: $(uname -s) (supported: Linux, macOS)" >&2
        exit 1
        ;;
esac

TARGET_DIR="$ROOT/target"
ARTIFACT="$TARGET_DIR/$MODE/$ARTIFACT_NAME"
DEST="$ROOT/lua/anxiousvim_native.so"

echo "Building ($MODE) with cargo --locked ..."
if [ "$MODE" = "release" ]; then
    cargo build --locked --release --target-dir "$TARGET_DIR" -p anxiousvim-rs
else
    # Debug is cargo's default profile; there is no --debug flag.
    cargo build --locked --target-dir "$TARGET_DIR" -p anxiousvim-rs
fi

if [ ! -f "$ARTIFACT" ]; then
    echo "ERROR: cargo reported success but the artifact is missing:" >&2
    echo "       $ARTIFACT" >&2
    exit 1
fi

mkdir -p "$ROOT/lua"

# --- Atomic installation ---------------------------------------------------
# Stage the copy next to the destination (same filesystem) and move it into
# place. If anything fails before the `mv`, the trap removes the staging
# file and the previously installed module stays as it was.
STAGE="$DEST.staging.$$"
cleanup() { rm -f "$STAGE"; }
trap cleanup EXIT

cp "$ARTIFACT" "$STAGE"

# Optional sanity check: the staged file must be a shared library of the
# format expected on this OS. Skipped gracefully when `file` is unavailable.
if command -v file >/dev/null 2>&1; then
    FORMAT_INFO="$(file -b "$STAGE")"
    case "$FORMAT_INFO" in
        *"$EXPECTED_FORMAT"*) ;;
        *)
            echo "ERROR: staged artifact is not a $EXPECTED_FORMAT library:" >&2
            echo "       $FORMAT_INFO" >&2
            exit 1
            ;;
    esac
fi

mv -f "$STAGE" "$DEST"
trap - EXIT

echo "Native Neovim module installed: $DEST"
echo "  built from: $ARTIFACT ($MODE)"
if command -v file >/dev/null 2>&1; then
    file "$DEST"
fi