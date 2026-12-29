import importlib.util
import json
from pathlib import Path
import subprocess
import tempfile
import unittest
from unittest.mock import patch

script = Path(__file__).parent / "scripts/verify-plugin-lock.py"
spec = importlib.util.spec_from_file_location("lock", script)
lock = importlib.util.module_from_spec(spec)
spec.loader.exec_module(lock)


class TestLock(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        self.cache = self.root / "cache"
        repo = self.root / "local"
        repo.mkdir()
        self.repo = repo
        lock.git(repo, "init", "-q", "--template=")
        (repo / ".gitignore").write_text("build.tmp\n")
        (repo / "test.lua").write_text("return 42\n")
        lock.git(repo, "add", ".")
        lock.git(repo, "-c", "user.name=Fixture", "-c", "user.email=test@example.invalid",
                 "-c", "commit.gpgSign=false", "-c", "core.hooksPath=/dev/null", "commit", "-qm", "fixture")
        self.sha = lock.git(repo, "rev-parse", "HEAD")
        self.catalog = {"demo": "org/demo"}
        self.pins = {"demo": {"commit": self.sha}}
        self.entries = lock.plan(self.pins, self.catalog)
        real_git = lock.git
        def local_fetch(path, *args):
            if args[0] == "fetch":
                return real_git(path, *args[:-2], str(repo), args[-1])
            return real_git(path, *args)
        with patch.object(lock, "git", local_fetch):
            lock.restore(self.cache, self.entries)

    def test_good(self):
        lock.verify(self.cache, self.entries)
        self.assertEqual(lock.git(self.cache/"demo", "rev-parse", "HEAD"), self.sha)

    def test_mismatch(self):
        with self.assertRaisesRegex(ValueError, "wanted"):
            lock.verify(self.cache, [("demo", self.entries[0][1], "0"*40)])

    def test_untracked_ignored(self):
        (self.cache / "demo/build.tmp").write_text("not a plugin")
        with self.assertRaisesRegex(ValueError, "dirty"):
            lock.verify(self.cache, self.entries)

    def test_dirty_and_untracked(self):
        for name in ("test.lua", "stray.lua"):
            target = self.cache / "demo" / name
            target.write_text("edited")
            with self.assertRaisesRegex(ValueError, "dirty"):
                lock.verify(self.cache, self.entries)
            target.unlink()
            if name == "test.lua":
                lock.git(target.parent, "restore", name)

    def test_missing(self):
        (self.cache / "demo").rename(self.root / "missing")
        with self.assertRaisesRegex(ValueError, "differ"):
            lock.verify(self.cache, self.entries)

    def test_extra(self):
        (self.cache / "surprise").mkdir()
        with self.assertRaisesRegex(ValueError, "differ"):
            lock.verify(self.cache, self.entries)

    def test_origin(self):
        lock.git(self.cache / "demo", "remote", "set-url", "origin", "wrong")
        with self.assertRaisesRegex(ValueError, "origin"):
            lock.verify(self.cache, self.entries)

    def test_refuse_overwrite(self):
        with self.assertRaises(ValueError):
            lock.restore(self.cache, self.entries)

    def test_duplicate_key(self):
        f = self.root / "test.json"
        f.write_text('{"demo":1, "demo":2}')
        with self.assertRaisesRegex(ValueError, "duplicate"):
            lock.read(f)

    def test_plan(self):
        for bad in ["0"*39, "z"*40, True, "main"]:
            with self.assertRaises(ValueError):
                lock.plan({"demo": {"commit": bad}}, self.catalog)
        for bad in ["../a", "org/../a", "a/..", "org/--debug", "org/x?"]:
            with self.assertRaises(ValueError):
                lock.plan(self.pins, {"demo": bad})
        with self.assertRaises(ValueError):
            lock.plan(self.pins, {"another": "org/demo"})


if __name__ == "__main__":
    unittest.main()
