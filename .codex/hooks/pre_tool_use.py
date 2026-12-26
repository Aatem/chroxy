#!/usr/bin/env python3
"""Minimal portable PreToolUse guard for Codex in this OSS repository.

Stdlib only, Python 3.9+ compatible, fail-closed on malformed payloads and
unparseable shell commands. Blocks secret-file reads/writes, any git push,
destructive git reset/clean, recursive rm outside safe build/temp allowlist,
and apply_patch paths that escape the repository root.
"""

from __future__ import annotations

import json
import os
import posixpath
import re
import shlex
import subprocess
import sys
from pathlib import Path

PATCH_HEADER_RE = re.compile(
    r"^\*\*\* (?:Add|Update|Delete) File:\s*(.+?)\s*$|^\*\*\* Move to:\s*(.+?)\s*$", re.MULTILINE
)
SECRET_BASENAMES = frozenset({"auth.json", "id_rsa", "id_ed25519", "id_ecdsa", "credentials.json"})
SECRET_SSH_PREFIXES = ("id_rsa", "id_ed25519", "id_ecdsa")
SECRET_SUFFIXES = (".pem", ".key", ".p12", ".pfx", ".link")
PUBLIC_CA_CERT_RELPATHS = frozenset(
    {
        "shared/certs/isrg-root-x1.pem",
        "shared/certs/isrg-root-x2.pem",
    }
)
SHELL_SEPARATORS = frozenset({"&&", "||", ";", "|", "&", "\n"})
SHELL_WRAPPERS = frozenset({"env", "sudo", "command", "time", "exec", "nohup", "nice", "ionice"})
SUBSHELL_INTERPRETERS = frozenset({"sh", "bash", "zsh", "dash"})
SAFE_RM_TEMP_PREFIXES = ("/tmp", "/private/tmp", "/var/tmp")
SAFE_RM_RELATIVE_TARGETS = frozenset({"dist", "mac/.build", "__pycache__", ".pytest_cache"})
SAFE_RM_CACHE_NAMES = frozenset({"__pycache__", ".pytest_cache"})
SUBSHELL_DANGER_RE = re.compile(
    r"(?:\bgit\b|\brm\b|\.env(?:\b|\.)|\.(?:pem|key|p12|pfx|link)\b|"
    r"\b(?:auth\.json|credentials\.json|id_rsa|id_ed25519|id_ecdsa)\b)",
    re.IGNORECASE,
)
ENV_ASSIGN_RE = re.compile(r"^[A-Za-z_][A-Za-z0-9_]*=.*$")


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


def _is_public_ca_cert(cleaned: str, root: Path | None) -> bool:
    norm = posixpath.normpath(cleaned.replace("\\", "/"))
    if root is None:
        return norm in PUBLIC_CA_CERT_RELPATHS
    try:
        cand = Path(os.path.expanduser(cleaned))
        if cand.is_absolute():
            rel = cand.resolve().relative_to(root.resolve()).as_posix()
            return rel in PUBLIC_CA_CERT_RELPATHS
        if norm not in PUBLIC_CA_CERT_RELPATHS:
            return False
        rel = (root / norm).resolve().relative_to(root.resolve()).as_posix()
        return rel in PUBLIC_CA_CERT_RELPATHS
    except (OSError, RuntimeError, ValueError):
        return False


def _is_secret_token(raw_path: str, root: Path | None = None) -> bool:
    cleaned = raw_path.strip().strip("\"'")
    if not cleaned:
        return False
    low_cleaned = cleaned.lower()
    if low_cleaned.startswith(("http://", "https://")):
        return False
    if _is_public_ca_cert(cleaned, root):
        return False
    name = os.path.basename(cleaned.rstrip("/"))
    if not name:
        return False
    low = name.lower()
    if low == ".env.example":
        return False
    if low == ".env" or low.startswith(".env."):
        return True
    if low in SECRET_BASENAMES:
        return True
    if low.startswith(SECRET_SSH_PREFIXES) and not low.endswith(".pub"):
        return True
    return low.endswith(SECRET_SUFFIXES)


def _inside_root(raw_path: str, root: Path) -> bool:
    try:
        cand = Path(os.path.expanduser(raw_path.strip()))
        resolved = (cand if cand.is_absolute() else (root / cand)).resolve()
    except (OSError, RuntimeError, ValueError):
        return False
    return resolved == root or root in resolved.parents


def _tokenize_segments(cmd: str) -> list[list[str]]:
    lx = shlex.shlex(cmd, posix=True, punctuation_chars="();<>|&\n")
    lx.whitespace = " \t\r"
    lx.whitespace_split = True
    tokens = list(lx)
    segments: list[list[str]] = []
    cur: list[str] = []
    for tok in tokens:
        if tok in SHELL_SEPARATORS:
            if cur:
                segments.append(cur)
                cur = []
        else:
            cur.append(tok)
    if cur:
        segments.append(cur)
    return segments


def _strip_wrappers(tokens: list[str]) -> list[str]:
    i = 0
    while i < len(tokens):
        tok = tokens[i]
        if ENV_ASSIGN_RE.match(tok):
            i += 1
            continue
        base = os.path.basename(tok)
        if base in SHELL_WRAPPERS:
            i += 1
            while i < len(tokens) and tokens[i].startswith("-") and tokens[i] != "--":
                if (base, tokens[i]) in {("env", "-u"), ("env", "--unset"), ("sudo", "-u"), ("sudo", "-g")}:
                    i += 2
                else:
                    i += 1
            if i < len(tokens) and tokens[i] == "--":
                i += 1
            continue
        return [base, *tokens[i + 1 :]]
    return []


def _parse_git_subcommand(words: list[str]) -> tuple[str | None, list[str]]:
    idx = 1
    while idx < len(words):
        cur = words[idx]
        if cur in ("-C", "-c", "--git-dir", "--work-tree", "--exec-path", "--namespace", "--config-env"):
            idx += 2
            continue
        if cur.startswith("-"):
            idx += 1
            continue
        return cur, words[idx + 1 :]
    return None, []


def _is_safe_rm_target(target: str) -> bool:
    raw = target.strip().rstrip("/")
    if not raw:
        return False
    if raw.startswith(("/tmp/", "/private/tmp/", "/var/tmp/")):
        norm = os.path.normpath(raw)
        return any(norm.startswith(prefix + "/") for prefix in SAFE_RM_TEMP_PREFIXES)
    if any(ch in raw for ch in ("*", "?", "[", "~", "$")):
        return False
    if ".." in Path(raw).parts:
        return False
    norm = os.path.normpath(raw)
    if norm in SAFE_RM_RELATIVE_TARGETS:
        return True
    parts = Path(norm).parts
    return bool(parts and parts[-1] in SAFE_RM_CACHE_NAMES)


def _check_rm_segment(words: list[str]) -> str | None:
    recursive = False
    targets: list[str] = []
    after_sep = False
    for tok in words[1:]:
        if after_sep:
            targets.append(tok)
        elif tok == "--":
            after_sep = True
        elif tok.startswith("--"):
            if tok == "--recursive":
                recursive = True
        elif tok.startswith("-") and len(tok) > 1:
            if "r" in tok[1:] or "R" in tok[1:]:
                recursive = True
        else:
            targets.append(tok)
    if recursive and (not targets or any(not _is_safe_rm_target(t) for t in targets)):
        return "Recursive rm outside safe build/temp allowlist is forbidden."
    return None


def _check_command(cmd: str, *, _depth: int = 0, root: Path | None = None) -> str | None:
    if not cmd or not cmd.strip():
        return None
    if ("$(" in cmd or "`" in cmd) and SUBSHELL_DANGER_RE.search(cmd):
        return "Command substitution referencing git, rm, or secret files is forbidden (fail-closed)."
    try:
        segments = _tokenize_segments(cmd)
    except ValueError:
        return "Unable to safely parse shell command (fail-closed)."

    for seg in segments:
        for tok in seg:
            if tok in ("<", ">", ">>", ">|", "<<", "<<<", "(", ")"):
                continue
            if "=" in tok and not tok.startswith(("~", "/", "./", "../")):
                _, rhs = tok.split("=", 1)
                if _is_secret_token(rhs, root):
                    return f"Access to secret file is forbidden: {rhs}"
            elif _is_secret_token(tok, root):
                return f"Access to secret file is forbidden: {tok}"

        clean_seg = [t for t in seg if t not in ("<", ">", ">>", ">|", "<<", "<<<", "(", ")")]
        words = _strip_wrappers(clean_seg)
        if not words:
            continue

        cmd_name = words[0]
        if cmd_name == "git":
            sub, rest = _parse_git_subcommand(words)
            if sub == "push":
                return "git push is forbidden in Codex; push manually after review."
            if sub == "reset":
                for arg in rest:
                    if arg == "--":
                        break
                    if arg == "--hard":
                        return "Destructive git reset --hard is forbidden."
            if sub == "clean":
                for arg in rest:
                    if arg == "--":
                        break
                    if arg == "--force" or (
                        arg.startswith("-") and not arg.startswith("--") and any(ch in arg[1:] for ch in "fdx")
                    ):
                        return "Destructive git clean is forbidden."
        elif cmd_name == "rm":
            if reason := _check_rm_segment(words):
                return reason
        elif cmd_name in SUBSHELL_INTERPRETERS and _depth < 4:
            i = 1
            while i < len(words):
                arg = words[i]
                if arg == "--":
                    break
                if arg == "-c" or (arg.startswith("-") and not arg.startswith("--") and "c" in arg[1:]):
                    if i + 1 < len(words) and (reason := _check_command(words[i + 1], _depth=_depth + 1, root=root)):
                        return reason
                    break
                i += 1
    return None


def _check_patch(patch: str, root: Path) -> str | None:
    if not isinstance(patch, str) or not patch.strip():
        return "Invalid apply_patch payload (fail-closed)."
    paths = [m.group(1) or m.group(2) for m in PATCH_HEADER_RE.finditer(patch) if (m.group(1) or m.group(2))]
    if not paths:
        return "apply_patch payload missing file headers (fail-closed)."
    for fp in paths:
        if _is_secret_token(fp, root):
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
        reason = _check_command(cmd, root=root)
        return _block(reason) if reason else 0

    file_path = tool_input.get("file_path") or tool_input.get("path")
    if isinstance(file_path, str) and file_path.strip():
        if _is_secret_token(file_path, root):
            return _block(f"Access to secret file is forbidden: {file_path}")
        if not _inside_root(file_path, root):
            return _block(f"Path outside repository root is forbidden: {file_path}")
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except Exception as exc:  # noqa: BLE001
        raise SystemExit(_block(f"Hook internal error (fail-closed): {type(exc).__name__}"))
