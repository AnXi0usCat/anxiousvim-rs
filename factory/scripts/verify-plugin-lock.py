#!/usr/bin/env python3
"""Validate the Chapter 4 layout. Use only isolated, trusted, freshly seeded checkouts."""
import argparse
import json
from pathlib import Path
import re
import subprocess
import sys
import tempfile


def unique(pairs):
    output = {}
    for k, v in pairs:
        if k in output:
            raise ValueError(f"duplicate key {k!r}")
        output[k] = v
    return output


def read(path):
    data = json.loads(path.read_text(encoding="utf-8"), object_pairs_hook=unique)
    if not isinstance(data, dict) or not data:
        raise ValueError(f"{path}: expected a nonempty object")
    return data


def check_name(name):
    if not re.fullmatch(r"[a-zA-Z0-9_][a-zA-Z0-9._-]*", name):
        raise ValueError(f"invalid plugin name {name!r}")


def plan(lock, catalog):
    if set(lock) != set(catalog):
        raise ValueError(f"lock and catalog differ: {sorted(set(lock) ^ set(catalog))!r}")
    out = []
    for name, spec in lock.items():
        check_name(name)
        repo = catalog[name]
        if not isinstance(repo, str) or len(repo.split("/")) != 2:
            raise ValueError(f"invalid repository for {name}")
        for part in repo.split("/"):
            check_name(part)
        if not isinstance(spec, dict) or not isinstance(spec.get("commit"), str) or not re.fullmatch(
                r"[0-9a-f]{40}", spec["commit"]):
            raise ValueError(f"{name}: expected a full lowercase commit ID")
        out.append((name, "https://github.com/" + repo + ".git", spec["commit"]))
    return sorted(out)


def git(path, *args):
    return subprocess.check_output(
        ["git", "-C", str(path), *args], text=True, timeout=180).strip()


def verify(root, entries):
    if root.is_symlink() or not root.is_dir():
        raise ValueError(f"expected a real cache directory at {root}")
    actual = {p.name for p in root.iterdir()}
    expected = {name for name, _, _ in entries}
    if actual != expected:
        raise ValueError(f"cache directories differ: {sorted(actual ^ expected)!r}")
    for name, url, pinned in entries:
        path = root / name
        meta = path / ".git"
        if path.is_symlink() or meta.is_symlink() or not meta.is_dir():
            raise ValueError(f"{name}: expected a standalone checkout")
        if Path(git(path, "rev-parse", "--show-toplevel")).resolve() != path.resolve():
            raise ValueError(f"{name}: wrong checkout root")
        if git(path, "config", "--get", "remote.origin.url") != url:
            raise ValueError(f"{name}: wrong origin")
        found = git(path, "rev-parse", "HEAD")
        if found != pinned:
            raise ValueError(f"{name}: wanted {pinned}, found {found}")
        if git(path, "status", "--porcelain=v1", "--untracked-files=all", "--ignored"):
            raise ValueError(f"{name}: dirty checkout or unexpected files")


def restore(root, entries):
    if root.exists() or root.is_symlink():
        raise ValueError("choose a new cache directory, existing paths are never repaired")
    root.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=root.parent) as tmp:
        stage = Path(tmp) / "lazy"
        stage.mkdir()
        for name, url, pinned in entries:
            path = stage / name
            path.mkdir()
            git(path, "init", "-q")
            git(path, "remote", "add", "origin", url)
            git(path, "fetch", "--quiet", "--no-tags", "--depth=1", "origin", pinned)
            git(path, "checkout", "--quiet", "--detach", pinned)
        verify(stage, entries)
        stage.rename(root)


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("catalog", type=Path)
    p.add_argument("cache", type=Path, help="directory directly containing plugin checkouts")
    p.add_argument("--lock", type=Path, default=Path("lazy-lock.json"))
    p.add_argument("--restore", action="store_true")
    args = p.parse_args()
    entries = plan(read(args.lock), read(args.catalog))
    if args.restore:
        restore(args.cache, entries)
    verify(args.cache, entries)
    print(f"LOCK_OK entries={len(entries)}")


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError, subprocess.SubprocessError) as exc:
        sys.exit(f"LOCK_FAILED {exc}")
