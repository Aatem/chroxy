"""Unit tests for scripts/lint-ps.py cache persistence."""

from __future__ import annotations

import importlib.util
import json
import tempfile
import unittest
from pathlib import Path
from unittest import mock

REPO_ROOT = Path(__file__).resolve().parent.parent
SCRIPT_PATH = REPO_ROOT / "scripts" / "lint-ps.py"

_spec = importlib.util.spec_from_file_location("chroxy_lint_ps", SCRIPT_PATH)
assert _spec is not None and _spec.loader is not None
lint_ps = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(lint_ps)


class LintPsCacheTests(unittest.TestCase):
    def test_save_cache_writes_atomically_and_cleans_up_temp_on_failure(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            cache_path = Path(td) / "pssa-cache.json"
            with mock.patch.object(lint_ps, "_cache_file", return_value=cache_path):
                lint_ps._save_cache("hash-1", {"win/scripts/a.ps1": "abc"})
                self.assertEqual(
                    json.loads(cache_path.read_text(encoding="utf-8")),
                    {"settings_sha256": "hash-1", "clean_files": {"win/scripts/a.ps1": "abc"}},
                )
                self.assertEqual([p.name for p in Path(td).iterdir()], ["pssa-cache.json"])

                with mock.patch("os.replace", side_effect=OSError("boom")):
                    lint_ps._save_cache("hash-2", {"win/scripts/b.ps1": "def"})

                self.assertEqual(
                    json.loads(cache_path.read_text(encoding="utf-8")),
                    {"settings_sha256": "hash-1", "clean_files": {"win/scripts/a.ps1": "abc"}},
                )
                self.assertEqual([p.name for p in Path(td).iterdir()], ["pssa-cache.json"])


if __name__ == "__main__":
    unittest.main()
