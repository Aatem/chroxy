#!/usr/bin/env python3
"""Валидатор и сборщик архива и установщика Chroxy для Windows (chroxy-core.exe + sing-box + wintun + .srs).

Использование:
    python3 build/build-win.py [--validate-only] [--offline] [--exe] [--fast-exe] [--refresh-rules] [--copy-desktop]
"""

from __future__ import annotations

import argparse
import shutil
import subprocess
import tempfile
import zipfile
from pathlib import Path

from chroxy_build_lib import (
    BINARY_EXTS,
    CORE_DIR,
    DIST_DIR,
    SHARED_ASSETS_DIR,
    SHARED_LISTS_DIR,
    SHARED_ROOT,
    WIN_CACHE_DIR,
    WIN_DIR,
    check_forbidden_literals,
    check_sing_box_config,
    collect_list_sources,
    download_cached,
    ensure_chroxy_core,
    ensure_quickstart_card,
    ensure_rule_sets,
    load_spec,
)

SPEC = load_spec()
APP_VERSION = SPEC["app_version"]
SING_BOX_VER = SPEC["sing_box_version"]
ZIP_OUT = DIST_DIR / "Chroxy-Windows.zip"
EXE_OUT = DIST_DIR / "Chroxy-Setup.exe"

_WIN_DL = SPEC["windows_downloads"]
SING_BOX_AMD64_URL = _WIN_DL["sing_box_amd64"]["url"]
SING_BOX_AMD64_SHA256 = _WIN_DL["sing_box_amd64"]["sha256"]
WINTUN_URL = _WIN_DL["wintun"]["url"]
WINTUN_SHA256 = _WIN_DL["wintun"]["sha256"]


def validate_sources(*, skip_isolation: bool = False) -> None:
    """Read-only валидация структуры win/ и shared/ (AST/PS5.1/XAML проверяет Pester)."""
    ps1_files = sorted((WIN_DIR / "scripts").glob("*.ps1"))
    bat_files = sorted(WIN_DIR.glob("*.bat"))
    vbs_files = sorted(WIN_DIR.glob("*.vbs"))
    shared_names = {p.name for p in SHARED_LISTS_DIR.glob("*.txt")}
    expected_shared = {"ai-domains.txt", "direct-domains.txt", "work-domains.txt"}
    assert shared_names == expected_shared, (
        f"Expected shared lists {sorted(expected_shared)}, got {sorted(shared_names)}"
    )

    all_lists = collect_list_sources(WIN_DIR / "lists")
    assert len(ps1_files) >= 14, f"Expected >= 14 ps1 files, got {len(ps1_files)}"
    assert len(bat_files) == 6, f"Expected 6 bat files, got {len(bat_files)}"
    assert len(vbs_files) == 1 and (WIN_DIR / "Chroxy.vbs").exists(), f"Expected Chroxy.vbs, got {len(vbs_files)}"
    assert len(all_lists) == 5, f"Expected 5 total list files, got {len(all_lists)}: {sorted(all_lists)}"

    for p in bat_files:
        data = p.read_bytes()
        assert not data.startswith(b"\xef\xbb\xbf"), f"Unexpected BOM in bat: {p}"
        assert "chcp 65001" in data.decode("utf-8"), f"Missing chcp 65001 in {p}"

    for p in vbs_files:
        data = p.read_bytes()
        assert not data.startswith(b"\xef\xbb\xbf"), f"Unexpected BOM in vbs: {p}"
        data.decode("ascii")

    if not skip_isolation:
        check_forbidden_literals([WIN_DIR, SHARED_ROOT, CORE_DIR])

    print(
        f"Windows sources validated (read-only): {len(ps1_files)} .ps1, {len(bat_files)} .bat, {len(vbs_files)} .vbs, {len(all_lists)} lists."
    )


def stage_win_tree(stage_dir: Path) -> None:
    """Копирует win/ + общие lists/assets в staging и нормализует CRLF/BOM только там."""
    stage_dir.mkdir(parents=True, exist_ok=True)

    def write_normalized(src: Path, dst: Path) -> None:
        dst.parent.mkdir(parents=True, exist_ok=True)
        if src.suffix.lower() in BINARY_EXTS:
            shutil.copy2(src, dst)
            return
        raw = src.read_bytes()
        if raw.startswith(b"\xef\xbb\xbf"):
            raw = raw[3:]
        text_crlf = raw.decode("utf-8").replace("\r\n", "\n").replace("\r", "\n").replace("\n", "\r\n")
        if src.suffix == ".ps1":
            dst.write_bytes(b"\xef\xbb\xbf" + text_crlf.encode("utf-8"))
        else:
            dst.write_bytes(text_crlf.encode("utf-8"))

    for path in sorted(WIN_DIR.rglob("*")):
        if not path.is_file() or path.name == ".DS_Store":
            continue
        rel = path.relative_to(WIN_DIR)
        if rel.parts and rel.parts[0] == "tests":
            continue
        if path.suffix.lower() == ".psd1" or path.name == "PSScriptAnalyzerSettings.psd1":
            continue
        write_normalized(path, stage_dir / rel)

    for name, src in sorted(collect_list_sources(WIN_DIR / "lists").items()):
        write_normalized(src, stage_dir / "lists" / name)

    for asset_name in ("app-icon.png", "bulba-logo.png"):
        src_asset = SHARED_ASSETS_DIR / asset_name
        if src_asset.exists():
            dst_asset = stage_dir / "assets" / asset_name
            dst_asset.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(src_asset, dst_asset)

    for p in sorted(stage_dir.rglob("*")):
        if not p.is_file() or p.suffix.lower() in BINARY_EXTS:
            continue
        data = p.read_bytes()
        if p.suffix == ".ps1":
            assert data.startswith(b"\xef\xbb\xbf"), f"Staged PS1 missing UTF-8 BOM: {p}"
            txt = data[3:].decode("utf-8")
            assert "\r\n" in txt and "\n" not in txt.replace("\r\n", ""), f"Staged PS1 not CRLF: {p}"
        elif p.suffix in (".bat", ".vbs"):
            assert not data.startswith(b"\xef\xbb\xbf"), f"Staged {p.suffix} has BOM: {p}"
            txt = data.decode("ascii" if p.suffix == ".vbs" else "utf-8")
            assert "\r\n" in txt and "\n" not in txt.replace("\r\n", ""), f"Staged {p.suffix} not CRLF: {p}"
        else:
            assert not data.startswith(b"\xef\xbb\xbf"), f"Staged {p.name} has BOM"
            txt = data.decode("utf-8")
            assert "\n" not in txt.replace("\r\n", ""), f"Staged {p.name} has lone LF"


def prepare_offline_bundle(bundle_dir: Path, *, refresh_rules: bool = False) -> dict[str, Path]:
    sb_zip = download_cached(
        SING_BOX_AMD64_URL, WIN_CACHE_DIR, f"sing-box-{SING_BOX_VER}-windows-amd64.zip", SING_BOX_AMD64_SHA256
    )
    wt_zip = download_cached(WINTUN_URL, WIN_CACHE_DIR, "wintun-0.14.1.zip", WINTUN_SHA256)
    core_win_exe = ensure_chroxy_core("windows", "amd64")

    bin_amd64 = bundle_dir / "bin" / "amd64"
    bin_arm64 = bundle_dir / "bin" / "arm64"
    rules_dir = bundle_dir / "rules"
    for d in (bin_amd64, bin_arm64, rules_dir):
        d.mkdir(parents=True, exist_ok=True)

    with zipfile.ZipFile(sb_zip) as zf:
        exe_names = [n for n in zf.namelist() if n.endswith("/sing-box.exe") or n == "sing-box.exe"]
        assert exe_names, "sing-box.exe not found in archive"
        (bin_amd64 / "sing-box.exe").write_bytes(zf.read(exe_names[0]))

    with zipfile.ZipFile(wt_zip) as zf:
        (bin_amd64 / "wintun.dll").write_bytes(zf.read("wintun/bin/amd64/wintun.dll"))
        (bin_arm64 / "wintun.dll").write_bytes(zf.read("wintun/bin/arm64/wintun.dll"))

    shutil.copy2(core_win_exe, bin_amd64 / "chroxy-core.exe")

    srs_paths: dict[str, Path] = {}
    for tag, cached_srs in ensure_rule_sets(SPEC, force_refresh=refresh_rules).items():
        target = rules_dir / f"{tag}.srs"
        shutil.copy2(cached_srs, target)
        srs_paths[tag] = target
    return srs_paths


def ensure_quickstart_card_windows() -> Path:
    return ensure_quickstart_card(
        "quickstart-windows.png",
        b"quickstart-windows-v3",
        header_title="Chroxy для Windows — первый запуск за 3 шага",
        header_subtitle="Короткая памятка при установке на новый ПК (без цифровой подписи)",
        steps=[
            (
                "1",
                (56, 189, 248, 255),
                "Запустите Chroxy-Setup.exe (или распакуйте ZIP и откройте Chroxy.vbs)",
                [
                    "Если используете Chroxy-Windows.zip — сначала нажмите «Извлечь всё...»,",
                    "и затем запускайте Chroxy.vbs (тихий запуск без чёрного окна консоли).",
                ],
            ),
            (
                "2",
                (99, 102, 241, 255),
                "Если Windows SmartScreen покажет синее окно защиты",
                [
                    "Это нормально для нового приложения без платной подписи Microsoft.",
                    "Нажмите ссылку «Подробнее» -> затем кнопку «Выполнить в любом случае»",
                    "и подтвердите запрос прав администратора (UAC).",
                ],
            ),
            (
                "3",
                (16, 185, 129, 255),
                "Введите ссылку подписки и нажмите «Установить и запустить»",
                [
                    "Вставьте ссылку подписки (или оформите по кнопке BulbaVPN). Доп. IKEv2 VPN — опционально.",
                    "Если коллега передал пресет .json — импортируйте его на вкладке «Списки».",
                ],
            ),
        ],
        footer_text="После настройки окно можно закрыть — Chroxy работает в фоне через значок в трее.",
    )


def build_nsis_exe(
    stage_dir: Path,
    bundle_dir: Path,
    exe_out: Path,
    td_path: Path,
    app_version: str,
    *,
    quickstart_png: Path | None = None,
    fast_exe: bool = False,
) -> None:
    makensis_bin = shutil.which("makensis")
    if not makensis_bin:
        raise RuntimeError("makensis not found in PATH. Install it via: brew install makensis")

    root_files = [p for p in sorted(stage_dir.iterdir()) if p.is_file() and p.suffix.lower() in (".vbs", ".bat", ".md")]
    script_files = sorted((stage_dir / "scripts").glob("*.ps1"))
    list_files = sorted((stage_dir / "lists").glob("*.txt"))
    assets_dir = stage_dir / "assets"
    asset_files = (
        [p for p in sorted(assets_dir.glob("*")) if p.is_file() and p.name != ".DS_Store"]
        if assets_dir.exists()
        else []
    )

    ver_parts = (app_version.split(".") + ["0", "0", "0", "0"])[:4]
    vi_ver = ".".join(p if p.isdigit() else "0" for p in ver_parts)
    ico_path = stage_dir / "assets" / "chroxy.ico"
    compressor = "SetCompressor zlib" if fast_exe else "SetCompressor /SOLID lzma"

    lines = [
        "Unicode True",
        compressor,
        '!include "LogicLib.nsh"',
        '!include "x64.nsh"',
        'LoadLanguageFile "${NSISDIR}\\Contrib\\Language files\\Russian.nlf"',
        *([f'Icon "{ico_path.resolve().as_posix()}"'] if ico_path.exists() else []),
        f'Name "Chroxy v{app_version}"',
        f'Caption "Chroxy v{app_version} — подготовка"',
        f'BrandingText "Chroxy v{app_version}"',
        f'OutFile "{exe_out.as_posix()}"',
        'InstallDir "C:\\ProgramData\\Chroxy"',
        "RequestExecutionLevel admin",
        "AutoCloseWindow true",
        "ShowInstDetails nevershow",
        "",
        f'VIProductVersion "{vi_ver}"',
        'VIAddVersionKey /LANG=${LANG_RUSSIAN} "ProductName" "Chroxy"',
        'VIAddVersionKey /LANG=${LANG_RUSSIAN} "FileDescription" "Установщик Chroxy"',
        f'VIAddVersionKey /LANG=${{LANG_RUSSIAN}} "FileVersion" "{app_version}"',
        'VIAddVersionKey /LANG=${LANG_RUSSIAN} "CompanyName" "Chroxy"',
        'VIAddVersionKey /LANG=${LANG_RUSSIAN} "LegalCopyright" "Chroxy"',
        "",
        "Page instfiles",
        "",
        'Section "Chroxy"',
        "  SetOverwrite on",
        '  SetOutPath "$INSTDIR"',
    ]
    for f in root_files:
        lines.append(f'  File "{f.resolve().as_posix()}"')
    if quickstart_png is not None and quickstart_png.exists():
        lines.append(f'  File "{quickstart_png.resolve().as_posix()}"')

    lines.append('  SetOutPath "$INSTDIR\\scripts"')
    for f in script_files:
        lines.append(f'  File "{f.resolve().as_posix()}"')

    if asset_files:
        lines.append('  SetOutPath "$INSTDIR\\assets"')
        for f in asset_files:
            lines.append(f'  File "{f.resolve().as_posix()}"')

    lines.extend(
        [
            '  SetOutPath "$INSTDIR\\bundle\\bin\\amd64"',
            f'  File "{(bundle_dir / "bin" / "amd64" / "sing-box.exe").resolve().as_posix()}"',
            f'  File "{(bundle_dir / "bin" / "amd64" / "chroxy-core.exe").resolve().as_posix()}"',
            f'  File "{(bundle_dir / "bin" / "amd64" / "wintun.dll").resolve().as_posix()}"',
            '  SetOutPath "$INSTDIR\\bundle\\bin\\arm64"',
            f'  File "{(bundle_dir / "bin" / "arm64" / "wintun.dll").resolve().as_posix()}"',
            '  SetOutPath "$INSTDIR\\bundle\\rules"',
        ]
    )
    for f in sorted((bundle_dir / "rules").glob("*.srs")):
        lines.append(f'  File "{f.resolve().as_posix()}"')

    lines.extend(["  SetOverwrite off", '  SetOutPath "$INSTDIR\\lists"'])
    for f in list_files:
        lines.append(f'  File "{f.resolve().as_posix()}"')

    lines.extend(
        [
            "  SetOverwrite on",
            "  ${If} ${RunningX64}",
            "    SetRegView 64",
            "  ${Else}",
            "    SetRegView 32",
            "  ${EndIf}",
            '  DeleteRegKey HKLM "Software\\Microsoft\\Windows\\CurrentVersion\\Uninstall\\WinVPN"',
            '  WriteRegStr HKLM "Software\\Microsoft\\Windows\\CurrentVersion\\Uninstall\\Chroxy" "DisplayName" "Chroxy"',
            f'  WriteRegStr HKLM "Software\\Microsoft\\Windows\\CurrentVersion\\Uninstall\\Chroxy" "DisplayVersion" "{app_version}"',
            '  WriteRegStr HKLM "Software\\Microsoft\\Windows\\CurrentVersion\\Uninstall\\Chroxy" "Publisher" "Chroxy"',
            '  WriteRegStr HKLM "Software\\Microsoft\\Windows\\CurrentVersion\\Uninstall\\Chroxy" "DisplayIcon" "$INSTDIR\\assets\\chroxy.ico"',
            '  WriteRegStr HKLM "Software\\Microsoft\\Windows\\CurrentVersion\\Uninstall\\Chroxy" "InstallLocation" "$INSTDIR"',
            '  WriteRegStr HKLM "Software\\Microsoft\\Windows\\CurrentVersion\\Uninstall\\Chroxy" "UninstallString" \'$\\"$INSTDIR\\Uninstall.bat$\\"\'',
            '  WriteRegDWORD HKLM "Software\\Microsoft\\Windows\\CurrentVersion\\Uninstall\\Chroxy" "NoModify" 1',
            '  WriteRegDWORD HKLM "Software\\Microsoft\\Windows\\CurrentVersion\\Uninstall\\Chroxy" "NoRepair" 1',
            "",
            "  ${If} ${RunningX64}",
            '    Exec \'$\\"$WINDIR\\Sysnative\\WindowsPowerShell\\v1.0\\powershell.exe$\\" -STA -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File $\\"$INSTDIR\\scripts\\gui.ps1$\\"\'',
            "  ${Else}",
            '    Exec \'$\\"$WINDIR\\System32\\WindowsPowerShell\\v1.0\\powershell.exe$\\" -STA -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File $\\"$INSTDIR\\scripts\\gui.ps1$\\"\'',
            "  ${EndIf}",
            "SectionEnd",
            "",
        ]
    )

    nsi_path = td_path / "chroxy.nsi"
    nsi_path.write_bytes(b"\xef\xbb\xbf" + "\r\n".join(lines).encode("utf-8"))

    res = subprocess.run([makensis_bin, "-V2", str(nsi_path)], capture_output=True, text=True, check=False)
    if res.returncode != 0:
        raise RuntimeError(f"makensis failed ({res.returncode}):\n{res.stdout}\n{res.stderr}")
    assert exe_out.exists() and exe_out.stat().st_size > 10 * 1024 * 1024, (
        "Generated .exe missing or unexpectedly small"
    )
    print(f"Built EXE: {exe_out} ({exe_out.stat().st_size / 1048576:.2f} MB)")


def main() -> None:
    parser = argparse.ArgumentParser(description="Сборка Chroxy для Windows (chroxy-core.exe + PS5.1 + WPF).")
    parser.add_argument(
        "--offline", action="store_true", help="Включить chroxy-core.exe, sing-box.exe, wintun.dll и .srs"
    )
    parser.add_argument("--exe", action="store_true", help="Собрать единый Chroxy-Setup.exe через NSIS")
    parser.add_argument("--fast-exe", action="store_true", help="Быстрое сжатие NSIS (zlib вместо /SOLID lzma)")
    parser.add_argument("--refresh-rules", action="store_true", help="Принудительно перескачать 11 .srs списков правил")
    parser.add_argument("--copy-desktop", action="store_true", help="Скопировать итоговые артефакты на Рабочий стол")
    parser.add_argument(
        "--validate-only", action="store_true", help="Только read-only валидация PS5.1, XAML и staging CRLF/BOM"
    )
    parser.add_argument(
        "--skip-isolation", action="store_true", help="Пропустить повторную проверку запрещённых литералов"
    )
    parser.add_argument(
        "--with-sing-box", action="store_true", help="Также прогнать sing-box check в режиме --validate-only"
    )
    args = parser.parse_args()

    validate_sources(skip_isolation=args.skip_isolation)
    need_offline = args.offline or args.exe

    with tempfile.TemporaryDirectory(prefix="chroxy-win-stage-") as td:
        td_path = Path(td)
        stage_dir = td_path / "stage"
        stage_win_tree(stage_dir)

        if args.validate_only:
            if args.with_sing_box:
                check_sing_box_config("windows", ensure_rule_sets(SPEC, force_refresh=args.refresh_rules), spec=SPEC)
            print("Validation-only check passed.")
            return

        DIST_DIR.mkdir(parents=True, exist_ok=True)

        bundle_dir = td_path / "bundle"
        srs_paths: dict[str, Path] = {}
        if need_offline:
            print("Preparing offline bundle (chroxy-core.exe, sing-box amd64, wintun, 11 .srs)...")
            srs_paths = prepare_offline_bundle(bundle_dir, refresh_rules=args.refresh_rules)
        else:
            # Ядро chroxy-core.exe обязательно пакуется всегда, даже без --offline.
            bin_amd64 = bundle_dir / "bin" / "amd64"
            bin_amd64.mkdir(parents=True, exist_ok=True)
            shutil.copy2(ensure_chroxy_core("windows", "amd64"), bin_amd64 / "chroxy-core.exe")

        check_sing_box_config("windows", srs_paths, spec=SPEC)

        quickstart_png = ensure_quickstart_card_windows()
        with zipfile.ZipFile(ZIP_OUT, "w", compression=zipfile.ZIP_DEFLATED) as zf:
            for path in sorted(stage_dir.rglob("*")):
                if not path.is_file() or path.name == ".DS_Store":
                    continue
                zf.write(path, (Path("Chroxy") / path.relative_to(stage_dir)).as_posix())
            zf.write(quickstart_png, (Path("Chroxy") / "Первый-запуск.png").as_posix())
            if bundle_dir.exists():
                for path in sorted(bundle_dir.rglob("*")):
                    if not path.is_file():
                        continue
                    zf.write(path, (Path("Chroxy") / "bundle" / path.relative_to(bundle_dir)).as_posix())

        print(f"Packed: {ZIP_OUT} ({ZIP_OUT.stat().st_size / 1048576:.2f} MB)")

        if args.exe:
            build_nsis_exe(
                stage_dir,
                bundle_dir,
                EXE_OUT,
                td_path,
                APP_VERSION,
                quickstart_png=quickstart_png,
                fast_exe=args.fast_exe,
            )

    if args.copy_desktop:
        desktop_dir = Path.home() / "Desktop"
        shutil.copy2(ZIP_OUT, desktop_dir / "Chroxy-Windows.zip")
        print(f"Copied to Desktop: {desktop_dir / 'Chroxy-Windows.zip'}")
        if args.exe:
            shutil.copy2(EXE_OUT, desktop_dir / "Chroxy-Setup.exe")
            print(f"Copied to Desktop: {desktop_dir / 'Chroxy-Setup.exe'}")


if __name__ == "__main__":
    main()
