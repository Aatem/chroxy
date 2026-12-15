#!/usr/bin/env python3
"""Пакетный релиз Chroxy сразу под macOS и Windows с контрольными суммами.

Пайплайн:
1. `just sync` + `just check` + `just lint-go` (остановка при любой ошибке).
2. Предварительная подготовка общих `.srs` правил и `chroxy-core` (без гонок между сборщиками).
3. Параллельная сборка macOS (`build-mac.py`) и Windows (`build-win.py --offline --exe`).
4. Печать таблицы размеров и SHA-256 + запись `dist/SHA256SUMS.txt`.

Использование:
    python3 build/release-chroxy.py [--fast] [--refresh-rules] [--copy-desktop]
"""

from __future__ import annotations

import argparse
import concurrent.futures
import subprocess
import sys
import time
from pathlib import Path

BUILD_DIR = Path(__file__).resolve().parent
if str(BUILD_DIR) not in sys.path:
    sys.path.insert(0, str(BUILD_DIR))

from chroxy_build_lib import (  # noqa: E402
    DIST_DIR,
    REPO_ROOT,
    ensure_chroxy_core,
    ensure_rule_sets,
    load_spec,
    sha256_file,
)


def _run_step(label: str, cmd: list[str]) -> tuple[str, int, float, str]:
    t0 = time.monotonic()
    res = subprocess.run(cmd, cwd=REPO_ROOT, capture_output=True, text=True, check=False)
    elapsed = time.monotonic() - t0
    out = ((res.stdout or "") + ("\n" + res.stderr if res.stderr else "")).strip()
    return label, res.returncode, elapsed, out


def collect_release_artifacts(dist_dir: Path = DIST_DIR, *, fast: bool = False) -> list[Path]:
    names = ["Chroxy-Windows.zip", "Chroxy-Setup.exe"]
    if not fast:
        names.insert(0, "Chroxy.dmg")
    return [dist_dir / name for name in names if (dist_dir / name).is_file()]


def write_checksums(artifacts: list[Path], out_file: Path) -> list[tuple[Path, str]]:
    digests = [(p, sha256_file(p)) for p in artifacts]
    lines = [f"{digest}  {p.name}" for p, digest in digests]
    content = "\n".join(lines) + ("\n" if lines else "")
    out_file.write_text(content, encoding="utf-8")
    return digests


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Пакетный релиз Chroxy для macOS и Windows.")
    parser.add_argument("--fast", action="store_true", help="Быстрая сборка (build-mac --fast, build-win --fast-exe).")
    parser.add_argument("--refresh-rules", action="store_true", help="Принудительно перекачать 11 .srs правил.")
    parser.add_argument("--copy-desktop", action="store_true", help="Скопировать Chroxy.dmg на Рабочий стол.")
    parser.add_argument("--skip-checks", action="store_true", help="Пропустить предварительные just check / lint-go.")
    ns = parser.parse_args(argv)

    t_total = time.monotonic()
    if not ns.skip_checks:
        for label, cmd in (
            ("sync", ["just", "sync"]),
            ("check", ["just", "check"]),
            ("lint-go", ["just", "lint-go"]),
        ):
            name, rc, dt, out = _run_step(label, cmd)
            if rc != 0:
                print(f"✗ {name} (rc={rc}, {dt:.2f}s)\n{out}", file=sys.stderr)
                return rc
            print(f"✓ {name} ({dt:.2f}s)")

    # Предварительно прогреваем общие .srs правила и бинарники chroxy-core, чтобы не было гонок за кэш.
    t_rules = time.monotonic()
    ensure_rule_sets(load_spec(), force_refresh=ns.refresh_rules)
    ensure_chroxy_core("darwin", "arm64")
    ensure_chroxy_core("windows", "amd64")
    print(f"✓ shared-rules + core ({time.monotonic() - t_rules:.2f}s)")

    mac_cmd = [sys.executable, "build/build-mac.py"]
    if ns.fast:
        mac_cmd.append("--fast")
    if ns.copy_desktop:
        mac_cmd.append("--copy-desktop")

    win_cmd = [sys.executable, "build/build-win.py", "--offline", "--exe"]
    if ns.fast:
        win_cmd.append("--fast-exe")

    print("Сборка macOS и Windows параллельно...")
    with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
        futs = [
            pool.submit(_run_step, "build-mac", mac_cmd),
            pool.submit(_run_step, "build-win", win_cmd),
        ]
        results = [f.result() for f in futs]

    failed = False
    for name, rc, dt, out in results:
        if rc != 0:
            failed = True
            print(f"✗ {name} (rc={rc}, {dt:.2f}s)\n{out}", file=sys.stderr)
        else:
            print(f"✓ {name} ({dt:.2f}s)")
    if failed:
        return 1

    artifacts = collect_release_artifacts(DIST_DIR, fast=ns.fast)
    sums_path = DIST_DIR / "SHA256SUMS.txt"
    digests = write_checksums(artifacts, sums_path)

    print(f"\nРелиз готов за {time.monotonic() - t_total:.1f}s ({DIST_DIR}):")
    for p, digest in digests:
        size_mb = p.stat().st_size / (1024 * 1024)
        print(f"  {p.name:22} {size_mb:6.2f} MB  {digest[:16]}...")
    print(f"  Контрольные суммы: {sums_path.name}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
