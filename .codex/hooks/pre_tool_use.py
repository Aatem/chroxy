#!/usr/bin/env python3
"""Minimal portable PreToolUse guard for Codex in this OSS repository.

Stdlib only, Python 3.9+ compatible, fail-closed on malformed payloads.
Blocks secret-file reads/writes, destructive force pushes, and apply_patch
paths that escape the repository root.
"""

from __future__ import annotations

import json
import os
import re
import shlex
import subprocess
import sys
from pathlib import Path

PATCH_HEADER_RE = re.compile(
    r"^\*\*\* (?:Add|Update|Delete) File:\s*(.+?)\s*$|^\*\*\* Move to:\s*(.+?)\s*$", re.MULTILINE
)
SECRET_BASENAMES = frozenset({"auth.json", "id_rsa", "id_ed25519", "id_ecdsa", "credentials.json"})
SECRET_SUFFIXES = (".pem", ".key", ".p12", ".pfx", ".link")
SHELL_SEPARATORS = frozenset({"&&", "||", ";", "|", "&"})
FORCE_PUSH_FLAGS = frozenset({"--force", "-f", "--force-with-lease", "--mirror"})


def _block(reason: str) -> int:
    sys.stderr.write(f"Blocked: {reason}\n")
    return 2


def _workspace_root(payload: dict) -> Path:
    cwd = payload.get("cwd")
    if isinstance(cwd, str) and cwd.strip():
        base = Path(os.path.expanduser(cwd.strip())).resolve()
    else:
        base = Path.cwd().resolve()
    try:
        res = subprocess.run(
            ["git", "-C", str(base), "rev-parse", "--show-toplevel"],
            capture_output=True,
            text=True,
            timeout=5,
            check=False,
        )
        if res.returncode == 0 and res.stdout.strip():
            return Path(res.stdout.strip()).resolve()
    except (OSError, subprocess.SubprocessError):
        pass
    return Path(__file__).resolve().parents[2]


def _is_secret_token(raw_path: str) -> bool:
    cleaned = raw_path.strip().strip("\"'")
    if not cleaned:
        return False
    name = os.path.basename(cleaned.rstrip("/"))
    if not name:
        return False
    if name == ".env.example":
        return False
    if name == ".env" or name.startswith(".env."):
        return True
    if name.lower() in SECRET_BASENAMES:
        return True
    return name.lower().endswith(SECRET_SUFFIXES)


def _inside_root(raw_path: str, root: Path) -> bool:
    try:
        cand = Path(os.path.expanduser(raw_path.strip()))
        resolved = (cand if cand.is_absolute() else (root / cand)).resolve()
    except (OSError, RuntimeError, ValueError):
        return False
    return resolved == root or root in resolved.parents


def _check_command(cmd: str) -> str | None:
    if re.search(r"(^|[;&|\s])git\b[^\n;&|]*\bpush\b", cmd):
        try:
            tokens = shlex.split(cmd, posix=True)
        except ValueError:
            return "Unable to safely parse git push command (fail-closed)."
        seg: list[str] = []
        for tok in [*tokens, ";"]:
            if tok in SHELL_SEPARATORS:
                if seg and os.path.basename(seg[0]) == "git":
                    idx = 1
                    while idx < len(seg):
                        cur = seg[idx]
                        if cur in ("-C", "-c", "--git-dir", "--work-tree", "--exec-path"):
                            idx += 2
                            continue
                        if cur.startswith("-"):
                            idx += 1
                            continue
                        if cur == "push":
                            for arg in seg[idx + 1 :]:
                                if arg == "--":
                                    break
                                if arg in FORCE_PUSH_FLAGS or arg.startswith("--force-with-lease="):
                                    return f"Destructive git push flag is forbidden: {arg}"
                        break
                seg = []
            else:
                seg.append(tok)

    try:
        tokens = shlex.split(cmd, posix=True)
    except ValueError:
        return None
    for tok in tokens:
        if "=" in tok and not tok.startswith(("~", "/", "./", "../")):
            _, rhs = tok.split("=", 1)
            if _is_secret_token(rhs):
                return f"Access to secret file is forbidden: {rhs}"
        elif _is_secret_token(tok):
            return f"Access to secret file is forbidden: {tok}"
    return None


def _check_patch(patch: str, root: Path) -> str | None:
    if not isinstance(patch, str) or not patch.strip():
        return "Invalid apply_patch payload (fail-closed)."
    paths = [m.group(1) or m.group(2) for m in PATCH_HEADER_RE.finditer(patch) if (m.group(1) or m.group(2))]
    if not paths:
        return "apply_patch payload missing file headers (fail-closed)."
    for fp in paths:
        if _is_secret_token(fp):
            return f"Modifying secret file is forbidden: {fp}"
        if not _inside_root(fp, root):
            return f"Path outside repository root is forbidden: {fp}"
    return None


def main() -> int:
    try:
        raw = sys.stdin.read()
        payload = json.loads(raw) if raw.strip() else None
    except ValueError:
        return _block("Invalid hook input JSON (fail-closed).")
    if not isinstance(payload, dict):
        return _block("Hook payload must be a JSON object (fail-closed).")

    tool = str(payload.get("tool_name") or "").strip()
    tool_input = payload.get("tool_input")
    if not isinstance(tool_input, dict):
        return _block("Missing tool_input in hook payload (fail-closed).")

    root = _workspace_root(payload)

    if tool in ("apply_patch", "functions.apply_patch"):
        patch = tool_input.get("command") or tool_input.get("input") or tool_input.get("patch") or ""
        reason = _check_patch(str(patch), root)
        return _block(reason) if reason else 0

    if tool in ("Bash", "exec_command", "shell", "exec", "functions.exec"):
        cmd = tool_input.get("command") or tool_input.get("cmd") or ""
        if isinstance(cmd, list):
            cmd = " ".join(str(x) for x in cmd)
        if not isinstance(cmd, str):
            return _block("Invalid command payload (fail-closed).")
        reason = _check_command(cmd)
        return _block(reason) if reason else 0

    file_path = tool_input.get("file_path") or tool_input.get("path")
    if isinstance(file_path, str) and file_path.strip():
        if _is_secret_token(file_path):
            return _block(f"Access to secret file is forbidden: {file_path}")
        if not _inside_root(file_path, root):
            return _block(f"Path outside repository root is forbidden: {file_path}")
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except Exception as exc:  # noqa: BLE001
        raise SystemExit(_block(f"Hook internal error (fail-closed): {type(exc).__name__}"))
