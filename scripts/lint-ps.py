#!/usr/bin/env python3
"""Быстрый запуск PSScriptAnalyzer для PowerShell-скриптов Chroxy с SHA-256 кэшем.

Использование:
    python3 scripts/lint-ps.py [--no-cache] [файл1.ps1 файл2.ps1 ...]

PSScriptAnalyzer анализирует каждый `.ps1` файл независимо, поэтому чистый
результат для пары `(sha256(файла), sha256(PSScriptAnalyzerSettings.psd1))`
безопасно кэшируется в пользовательском кэше. Файлы с ошибками не кэшируются.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import os
import platform
import shutil
import subprocess
import sys
import tempfile
from contextlib import suppress
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
WIN_DIR = ROOT / "win"
SCRIPTS_DIR = WIN_DIR / "scripts"
SETTINGS_FILE = WIN_DIR / "PSScriptAnalyzerSettings.psd1"


def _cache_file() -> Path:
    if platform.system() == "Darwin":
        base = Path.home() / "Library" / "Caches" / "chroxy-build"
    else:
        base = Path.home() / ".cache" / "chroxy-build"
    return base / "pssa-cache.json"


def _sha256(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def _load_cache(settings_hash: str) -> dict[str, str]:
    cf = _cache_file()
    if not cf.is_file():
        return {}
    try:
        data = json.loads(cf.read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return {}
    if not isinstance(data, dict) or data.get("settings_sha256") != settings_hash:
        return {}
    clean = data.get("clean_files")
    if not isinstance(clean, dict):
        return {}
    return {str(k): str(v) for k, v in clean.items()}


def _save_cache(settings_hash: str, clean_files: dict[str, str]) -> None:
    cf = _cache_file()
    tmp_path: Path | None = None
    try:
        cf.parent.mkdir(parents=True, exist_ok=True)
        payload = {"settings_sha256": settings_hash, "clean_files": clean_files}
        data = json.dumps(payload, indent=2, sort_keys=True) + "\n"
        fd, tmp_name = tempfile.mkstemp(prefix=f"{cf.name}.", suffix=".tmp", dir=cf.parent)
        tmp_path = Path(tmp_name)
        with os.fdopen(fd, "w", encoding="utf-8") as fh:
            fh.write(data)
            fh.flush()
            os.fsync(fh.fileno())
        os.replace(tmp_path, cf)
        tmp_path = None
    except OSError:
        if tmp_path is not None:
            with suppress(OSError):
                tmp_path.unlink(missing_ok=True)


def _ps_quote(text: str) -> str:
    return "'" + text.replace("'", "''") + "'"


def _run_pssa(pwsh: str, files: list[Path]) -> tuple[int, dict[str, list[str]], str]:
    files_expr = ", ".join(_ps_quote(str(p)) for p in files)
    settings_expr = _ps_quote(str(SETTINGS_FILE))
    script = (
        "$ErrorActionPreference = 'Stop'; "
        "Import-Module PSScriptAnalyzer; "
        f"$settings = {settings_expr}; "
        "$out = @(); "
        f"foreach ($f in @({files_expr})) {{ "
        "  $res = @(Invoke-ScriptAnalyzer -Path $f -Settings $settings); "
        "  foreach ($r in $res) { "
        "    $out += @{ file = $f; msg = ('{0}:{1} [{2}] {3}' -f $r.ScriptName, $r.Line, $r.RuleName, $r.Message) } "
        "  } "
        "}; "
        "ConvertTo-Json -InputObject @($out) -Compress"
    )
    proc = subprocess.run(
        [pwsh, "-NoProfile", "-Command", script],
        cwd=ROOT,
        capture_output=True,
        text=True,
        check=False,
    )
    if proc.returncode != 0:
        return proc.returncode, {}, (proc.stderr or proc.stdout).strip()
    raw = proc.stdout.strip()
    if not raw:
        return 0, {}, ""
    try:
        parsed = json.loads(raw)
    except ValueError:
        return 1, {}, f"Неожиданный вывод PSScriptAnalyzer: {raw}"
    if isinstance(parsed, dict):
        parsed = [parsed]
    by_file: dict[str, list[str]] = {}
    for item in parsed:
        if isinstance(item, dict):
            key = str(item.get("file") or "")
            msg = str(item.get("msg") or "")
            if msg:
                by_file.setdefault(key, []).append(msg)
    return 0, by_file, ""


def collect_targets(args: list[str]) -> list[Path]:
    if not args:
        return sorted(SCRIPTS_DIR.glob("*.ps1"))
    targets: list[Path] = []
    for raw in args:
        p = Path(raw)
        if not p.is_absolute():
            p = ROOT / p
        p = p.resolve()
        if p.is_file() and p.suffix.lower() == ".ps1":
            targets.append(p)
    return sorted(set(targets))


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Проверка PowerShell-скриптов Chroxy через PSScriptAnalyzer.")
    parser.add_argument("--no-cache", action="store_true", help="Игнорировать SHA-256 кэш чистых файлов.")
    parser.add_argument("files", nargs="*", help="Необязательный список .ps1 файлов.")
    ns = parser.parse_args(argv)

    pwsh = shutil.which("pwsh")
    if not pwsh:
        print("Ошибка: pwsh не найден в PATH", file=sys.stderr)
        return 1

    files = collect_targets(ns.files)
    if not files:
        print("OK: нет .ps1 файлов для проверки")
        return 0

    settings_hash = _sha256(SETTINGS_FILE)
    cache = {} if ns.no_cache else _load_cache(settings_hash)

    hashes: dict[Path, str] = {}
    to_check: list[Path] = []
    for p in files:
        rel = p.resolve().relative_to(ROOT.resolve()).as_posix() if p.is_relative_to(ROOT.resolve()) else str(p)
        h = _sha256(p)
        hashes[p] = h
        if ns.no_cache or cache.get(rel) != h:
            to_check.append(p)

    if not to_check:
        print(f"OK: PSScriptAnalyzer — все {len(files)} .ps1 без изменений (кэш)")
        return 0

    rc, issues_by_file, err = _run_pssa(pwsh, to_check)
    if rc != 0:
        print(err or f"pwsh rc={rc}", file=sys.stderr)
        return 1

    all_issues: list[str] = []
    for p in to_check:
        p_issues = issues_by_file.get(str(p), [])
        rel = p.resolve().relative_to(ROOT.resolve()).as_posix() if p.is_relative_to(ROOT.resolve()) else str(p)
        if p_issues:
            all_issues.extend(p_issues)
            cache.pop(rel, None)
        else:
            cache[rel] = hashes[p]

    if not ns.no_cache:
        _save_cache(settings_hash, cache)

    if all_issues:
        for line in sorted(all_issues):
            print(line, file=sys.stderr)
        print(f"PSScriptAnalyzer: найдено проблем: {len(all_issues)}", file=sys.stderr)
        return 1

    cached_count = len(files) - len(to_check)
    suffix = f", кэш {cached_count}" if cached_count else ""
    print(f"OK: PSScriptAnalyzer проверил {len(to_check)} .ps1{suffix} — 0 проблем")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
