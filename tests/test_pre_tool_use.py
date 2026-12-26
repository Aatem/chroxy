"""Unit tests for .codex/hooks/pre_tool_use.py and OSS hygiene boundaries."""

from __future__ import annotations

import importlib.util
import io
import json
import subprocess
import unittest
from contextlib import redirect_stderr
from pathlib import Path
from unittest import mock

REPO_ROOT = Path(__file__).resolve().parent.parent
HOOK_PATH = REPO_ROOT / ".codex" / "hooks" / "pre_tool_use.py"

_spec = importlib.util.spec_from_file_location("chroxy_pre_tool_use", HOOK_PATH)
assert _spec is not None and _spec.loader is not None
pre_tool_use = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(pre_tool_use)


def _run_hook(payload: dict | str) -> tuple[int, str]:
    raw = payload if isinstance(payload, str) else json.dumps(payload)
    err_buf = io.StringIO()
    with mock.patch("sys.stdin", io.StringIO(raw)), redirect_stderr(err_buf):
        rc = pre_tool_use.main()
    return rc, err_buf.getvalue()


class ChroxyPreToolUseTest(unittest.TestCase):
    def test_s01_git_push_blocked(self):
        for cmd in (
            "git push origin main",
            "git push --force-with-lease origin main",
            "git push --force origin main",
            "git push -f",
            "git -C . push origin main",
            "env FOO=1 /usr/bin/git push origin main",
            "sudo git push origin main",
        ):
            with self.subTest(cmd=cmd):
                rc, err = _run_hook({"cwd": str(REPO_ROOT), "tool_name": "Bash", "tool_input": {"command": cmd}})
                self.assertEqual(rc, 2, f"expected exit 2 for {cmd}")
                self.assertIn("Blocked:", err)

    def test_s02_glued_operators_subshells_and_unparseable_fail_closed(self):
        for cmd in (
            "/usr/bin/git push --force",
            "echo ok;git push",
            "true&&rm -rf mac",
            'sh -c "git push"',
            'bash -lc "git reset --hard"',
            'cat ".env',
            "echo $(git push origin main)",
            "echo `cat .env`",
            "cat .env.local",
            "cat ~/.ssh/id_ed25519",
            "cat server.key",
        ):
            with self.subTest(cmd=cmd):
                rc, err = _run_hook({"cwd": str(REPO_ROOT), "tool_name": "Bash", "tool_input": {"command": cmd}})
                self.assertEqual(rc, 2, f"expected exit 2 for {cmd}")
                self.assertIn("Blocked:", err)

    def test_s03_destructive_commands_vs_safe_allowlist(self):
        for bad_cmd in (
            "rm -rf tasks/",
            "rm -rf mac",
            "rm -rf /tmp/../etc",
            "rm -rf /tmp",
            "git reset --hard",
            "git reset --hard HEAD~1",
            "git clean -fd",
            "git clean -fdx",
            "git clean --force",
        ):
            with self.subTest(bad_cmd=bad_cmd):
                rc, _ = _run_hook({"cwd": str(REPO_ROOT), "tool_name": "Bash", "tool_input": {"command": bad_cmd}})
                self.assertEqual(rc, 2, f"expected exit 2 for {bad_cmd}")

        for ok_cmd in (
            "rm -rf /tmp/safe",
            "rm -rf /private/tmp/chroxy-test",
            "rm -rf __pycache__",
            "rm -rf .pytest_cache",
            "rm -rf dist",
            "rm -rf mac/.build",
            "git status && git diff --stat",
            "cat .env.example",
            "cat ~/.ssh/id_ed25519.pub",
        ):
            with self.subTest(ok_cmd=ok_cmd):
                rc, err = _run_hook({"cwd": str(REPO_ROOT), "tool_name": "Bash", "tool_input": {"command": ok_cmd}})
                self.assertEqual(rc, 0, f"expected exit 0 for {ok_cmd}: {err}")

    def test_s05_apply_patch_boundaries_and_fail_closed(self):
        for bad_patch in (
            "*** Begin Patch\n*** Update File: ../../other-repo/README.md\n*** End Patch",
            "*** Begin Patch\n*** Update File: README.md\n*** Move to: /tmp/evil\n*** End Patch",
            "*** Begin Patch\nplain text without headers\n*** End Patch",
            "",
            "*** Begin Patch\n*** Update File: .env\n*** End Patch",
        ):
            with self.subTest(patch=bad_patch[:40]):
                rc, _ = _run_hook(
                    {"cwd": str(REPO_ROOT), "tool_name": "apply_patch", "tool_input": {"input": bad_patch}}
                )
                self.assertEqual(rc, 2)

        ok_patch = "*** Begin Patch\n*** Update File: README.md\n*** End Patch"
        rc_ok, err_ok = _run_hook(
            {"cwd": str(REPO_ROOT), "tool_name": "apply_patch", "tool_input": {"input": ok_patch}}
        )
        self.assertEqual(rc_ok, 0, err_ok)

        # Malformed JSON / missing tool_input -> fail-closed
        rc_bad_json, _ = _run_hook("{broken")
        self.assertEqual(rc_bad_json, 2)
        rc_missing, _ = _run_hook({"tool_name": "Bash"})
        self.assertEqual(rc_missing, 2)

    def test_s10_oss_hygiene_gitignore_and_no_local_user_paths(self):
        for name in ("HANDOFF.md", "HANDOFF.feat-branch.md"):
            res = subprocess.run(
                ["git", "-C", str(REPO_ROOT), "check-ignore", "-q", name],
                check=False,
            )
            self.assertEqual(res.returncode, 0, f"{name} must be ignored by .gitignore")

        local_pat = "/" + "[U]sers/[A-Za-z0-9._-]+/"
        grep_res = subprocess.run(
            ["git", "-C", str(REPO_ROOT), "grep", "-nIE", local_pat],
            capture_output=True,
            text=True,
            check=False,
        )
        self.assertEqual(grep_res.returncode, 1, f"Unexpected local user paths:\n{grep_res.stdout}")

    def test_s11_public_ca_certs_allowed_narrowly(self):
        for rel in ("shared/certs/isrg-root-x1.pem", "./shared/certs/isrg-root-x2.pem"):
            with self.subTest(allowed_rel=rel):
                rc, err = _run_hook(
                    {"cwd": str(REPO_ROOT), "tool_name": "Bash", "tool_input": {"command": f"cat {rel}"}}
                )
                self.assertEqual(rc, 0, f"expected exit 0 for {rel}: {err}")
                rc_read, err_read = _run_hook(
                    {"cwd": str(REPO_ROOT), "tool_name": "Read", "tool_input": {"file_path": rel}}
                )
                self.assertEqual(rc_read, 0, f"expected exit 0 for Read {rel}: {err_read}")

        abs_x1 = str(REPO_ROOT / "shared" / "certs" / "isrg-root-x1.pem")
        rc_abs, err_abs = _run_hook(
            {"cwd": str(REPO_ROOT), "tool_name": "Bash", "tool_input": {"command": f"cat {abs_x1}"}}
        )
        self.assertEqual(rc_abs, 0, f"expected exit 0 for abs path: {err_abs}")

        for bad_path in (
            "isrg-root-x1.pem",
            "/tmp/shared/certs/isrg-root-x1.pem",
            "evil/shared/certs/isrg-root-x1.pem",
            "shared/certs/other.pem",
            "shared/certs/isrg-root-x3.pem",
            "shared/certs/isrg-root-x1.pem.key",
            "shared/certs/../secret.pem",
            "shared/certs/../isrg-root-x1.pem",
        ):
            with self.subTest(blocked_path=bad_path):
                rc, err = _run_hook(
                    {"cwd": str(REPO_ROOT), "tool_name": "Bash", "tool_input": {"command": f"cat {bad_path}"}}
                )
                self.assertEqual(rc, 2, f"expected exit 2 for {bad_path}: {err}")
                self.assertIn("Blocked:", err)


if __name__ == "__main__":
    unittest.main()
