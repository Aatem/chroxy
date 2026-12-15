"""Unit-тесты генератора SSOT, изоляции секретов и сборщика релиза Chroxy."""

from __future__ import annotations

import importlib.util
import os
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
BUILD_DIR = ROOT / "build"
if str(BUILD_DIR) not in sys.path:
    sys.path.insert(0, str(BUILD_DIR))

import chroxy_build_lib as cbl  # noqa: E402


def _load_module(name: str, path: Path):
    spec = importlib.util.spec_from_file_location(name, path)
    assert spec and spec.loader
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


gen_spec = _load_module("gen_spec", BUILD_DIR / "gen-spec.py")
release_mod = _load_module("release_chroxy", BUILD_DIR / "release-chroxy.py")


class BuildLibTests(unittest.TestCase):
    def test_gen_spec_empty_work_pool_and_github_repo(self) -> None:
        spec = cbl.load_spec()
        self.assertEqual(gen_spec.validate_spec(spec), [])
        swift_code = gen_spec.render_swift_spec(spec)
        ps_code = gen_spec.render_ps_spec(spec)
        self.assertIn('static let githubRepo = "Aatem/chroxy"', swift_code)
        self.assertIn("$script:GithubRepo = 'Aatem/chroxy'", ps_code)
        self.assertIn("static let workVpnPool: [String] = []", swift_code)
        self.assertIn("$script:WorkVpnPool = @()", ps_code)

    def test_check_forbidden_literals_detects_private_key_and_external_file(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            td_path = Path(td)
            clean_dir = td_path / "src"
            clean_dir.mkdir()
            (clean_dir / "ok.txt").write_text("hello chroxy\n", encoding="utf-8")

            cbl.check_forbidden_literals([clean_dir])

            (clean_dir / "leak.pem").write_text("-----BEGIN PRIVATE KEY-----\nabc\n", encoding="utf-8")
            with self.assertRaises(AssertionError):
                cbl.check_forbidden_literals([clean_dir])
            (clean_dir / "leak.pem").unlink()

            lit_file = td_path / "forbidden.txt"
            lit_file.write_text("# comment\nsecret-corp-token\n", encoding="utf-8")
            (clean_dir / "cfg.json").write_text('{"x": "secret-corp-token"}', encoding="utf-8")
            old_env = os.environ.get("CHROXY_FORBIDDEN_LITERALS_FILE")
            os.environ["CHROXY_FORBIDDEN_LITERALS_FILE"] = str(lit_file)
            try:
                with self.assertRaises(AssertionError):
                    cbl.check_forbidden_literals([clean_dir])
            finally:
                if old_env is None:
                    os.environ.pop("CHROXY_FORBIDDEN_LITERALS_FILE", None)
                else:
                    os.environ["CHROXY_FORBIDDEN_LITERALS_FILE"] = old_env

    def test_release_collect_and_checksums(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            dist = Path(td)
            (dist / "Chroxy.dmg").write_bytes(b"dmg-bytes")
            (dist / "Chroxy-Windows.zip").write_bytes(b"zip-bytes")
            (dist / "Chroxy-Setup.exe").write_bytes(b"exe-bytes")
            items = release_mod.collect_release_artifacts(dist, fast=False)
            self.assertEqual([p.name for p in items], ["Chroxy.dmg", "Chroxy-Windows.zip", "Chroxy-Setup.exe"])
            sums = dist / "SHA256SUMS.txt"
            release_mod.write_checksums(items, sums)
            lines = sums.read_text(encoding="utf-8").splitlines()
            self.assertEqual(len(lines), 3)
            self.assertTrue(lines[0].endswith("  Chroxy.dmg"))


if __name__ == "__main__":
    unittest.main()
