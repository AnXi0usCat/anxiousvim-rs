
#!/usr/bin/env bash

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

cd "$ROOT"

case "$(uname -s)" in
    Darwin)
        LIBRARY="libanxiousvim_native.dylib"
        ;;
    Linux)
        LIBRARY="libanxiousvim_native.so"
        ;;
    *)
        echo "Unsupported operating system" >&2
        exit 1
        ;;
esac

cargo build --locked \
    --release \
    --target-dir "$ROOT/target"

mkdir -p "$ROOT/lua"

cp "$ROOT/target/release/$LIBRARY" \
   "$ROOT/lua/anxiousvim_native.so"

echo "Native Neovim module installed."

file "$ROOT/lua/anxiousvim_native.so"

