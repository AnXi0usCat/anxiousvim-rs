#!/usr/bin/env bash
# Use --propose once in a trusted checkout. Review before saving the output.
set -euo pipefail
cd "$(dirname "$0")/.."
if [ "${1:-}" = "--propose" ]; then
  python3 - <<'PY'
import json, re, urllib.request
url = "https://api.github.com/repos/neovim/neovim/releases/tags/v0.11.6"
with urllib.request.urlopen(url, timeout=30) as f:
    release = json.load(f)
if release["tag_name"] != "v0.11.6":
    raise SystemExit("unexpected release")
rows = []
for platform in ("linux-arm64", "macos-arm64"):
    name = "nvim-" + platform + ".tar.gz"
    [asset] = [a for a in release["assets"] if a["name"] == name]
    digest = asset.get("digest") or ""
    if not re.fullmatch("sha256:[a-f0-9]{64}", digest):
        raise SystemExit("No usable SHA-256. Review the official release checksums manually.")
    rows.append(digest[7:] + "  " + name)
print("\n".join(rows))
PY
  exit 0
fi
dest="${1:?pass an absolute path to a new directory}"
case "$dest" in /*) ;; *) exit 2;; esac
case "$(uname -s)/$(uname -m)" in
  Darwin/arm64) name=nvim-macos-arm64.tar.gz ;;
  Linux/aarch64|Linux/arm64) name=nvim-linux-arm64.tar.gz ;;
  *) echo "This CI example targets arm64 only" >&2; exit 2 ;;
esac
expected="$(awk -v name="$name" '$2==name {print $1}' scripts/neovim-0.11.6.sha256)"
[[ "$expected" =~ ^[0-9a-f]{64}$ ]] || { echo "Missing or ambiguous checksum" >&2; exit 1; }
temp="$(mktemp -d "${TMPDIR:-/tmp}/anx-install.XXXXXX")"
trap 'rm -rf "$temp"' EXIT
curl --fail --location --silent --show-error --retry 2 --max-time 180 --proto '=https' \
  "https://github.com/neovim/neovim/releases/download/v0.11.6/$name" -o "$temp/$name"
found="$(shasum -a 256 "$temp/$name" | awk '{print $1}')"
[ "$found" = "$expected" ] || { echo "Neovim checksum mismatch" >&2; exit 1; }
mkdir "$dest"
tar -xzf "$temp/$name" -C "$dest" --strip-components=1
ver="$("$dest/bin/nvim" --version)"
[ "${ver%%$'\n'*}" = "NVIM v0.11.6" ]
echo "$dest/bin/nvim"
