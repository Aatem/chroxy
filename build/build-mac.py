#!/usr/bin/env python3
"""Сборщик автономного Chroxy.app и образа Chroxy.dmg для macOS Apple Silicon (arm64, macOS 13+).

Использование:
    python3 build/build-mac.py [--validate-only] [--fast] [--live-tests]
                                      [--refresh-rules] [--copy-desktop] [--also-zip]
                                      [--codesign-id ID] [--notary-profile PROFILE]
"""

from __future__ import annotations

import argparse
import os
import plistlib
import re
import shutil
import struct
import subprocess
import tarfile
import tempfile
import time
import unicodedata
from pathlib import Path

from chroxy_build_lib import (
    CORE_DIR,
    DIST_DIR,
    MAC_CACHE_DIR,
    MAC_DIR,
    SHARED_ASSETS_DIR,
    SHARED_CERTS_DIR,
    SHARED_LISTS_DIR,
    SHARED_ROOT,
    cached_asset_path,
    check_forbidden_literals,
    check_sing_box_config,
    collect_list_sources,
    download_cached,
    ensure_chroxy_core,
    ensure_quickstart_card,
    ensure_rule_sets,
    fill_vertical_gradient,
    load_cyrillic_font,
    load_spec,
    sha256_file,
)
from chroxy_build_lib import run_cmd as _lib_run_cmd

APP_OUT = DIST_DIR / "Chroxy.app"
DMG_OUT = DIST_DIR / "Chroxy.dmg"
ZIP_OUT = DIST_DIR / "Chroxy.zip"

SPEC = load_spec()
SING_BOX_VER = SPEC["sing_box_version"]
SING_BOX_SRC_URL = f"https://github.com/SagerNet/sing-box/archive/refs/tags/v{SING_BOX_VER}.tar.gz"
SING_BOX_SRC_SHA256 = "0ab5b568826632ee4e38354b269bf30d6737ac20639c48da03d4bc8c191beef3"

OPENSSL_VER = "3.5.0"
OPENSSL_URL = f"https://github.com/openssl/openssl/releases/download/openssl-{OPENSSL_VER}/openssl-{OPENSSL_VER}.tar.gz"
OPENSSL_SHA256 = "344d0a79f1a9b08029b0744e2cc401a43f9c90acd1044d09a530b4885a8e9fc0"

STRONGSWAN_VER = "6.1.0"
STRONGSWAN_URL = f"https://download.strongswan.org/strongswan-{STRONGSWAN_VER}.tar.bz2"
STRONGSWAN_SHA256 = "fe6c97481298767213cfc2e9a1da29fdd8018d481ff4cb9cf0283099654f20d4"


def _safe_extract_tar(tf: tarfile.TarFile, dest: Path) -> None:
    dest_resolved = dest.resolve()
    for member in tf.getmembers():
        target = (dest / member.name).resolve()
        if dest_resolved != target and dest_resolved not in target.parents:
            raise RuntimeError(f"Unsafe tar path: {member.name}")
    tf.extractall(dest)  # noqa: S202


def run_cmd(cmd: list[str], cwd: Path | None = None, env: dict[str, str] | None = None) -> None:
    _lib_run_cmd(cmd, cwd=cwd, env=env, echo=True)


def validate_sources(*, skip_isolation: bool = False) -> None:
    shared_names = {p.name for p in SHARED_LISTS_DIR.glob("*.txt")}
    expected_shared = {"ai-domains.txt", "direct-domains.txt", "work-domains.txt"}
    assert shared_names == expected_shared, (
        f"Expected shared lists {sorted(expected_shared)}, got {sorted(shared_names)}"
    )

    all_lists = collect_list_sources(MAC_DIR / "lists")
    assert len(all_lists) == 5, f"Expected 5 total list files, got {len(all_lists)}: {sorted(all_lists)}"
    assert (SHARED_CERTS_DIR / "isrg-root-x1.pem").exists(), "Missing shared isrg-root-x1.pem"
    assert (SHARED_CERTS_DIR / "isrg-root-x2.pem").exists(), "Missing shared isrg-root-x2.pem"
    assert (SHARED_ASSETS_DIR / "app-icon.png").exists(), "Missing shared app-icon.png"
    assert (MAC_DIR / "Package.swift").exists(), "Missing mac/Package.swift"

    if not skip_isolation:
        check_forbidden_literals([MAC_DIR, SHARED_ROOT, CORE_DIR])
    print("Source & isolation check passed.")


def verify_binary_portable(bin_path: Path, max_minos: float = 13.0) -> None:
    ot = subprocess.run(["otool", "-L", str(bin_path)], capture_output=True, text=True, check=True)
    for line in ot.stdout.splitlines()[1:]:
        dep = line.strip().split(" ")[0]
        if not dep:
            continue
        assert dep.startswith(("/usr/lib/", "/System/Library/")), f"Non-system dependency in {bin_path}: {dep}"
    ol = subprocess.run(["otool", "-l", str(bin_path)], capture_output=True, text=True, check=True)
    m = re.search(r"minos\s+(\d+\.\d+)", ol.stdout)
    if m:
        minos = float(m.group(1))
        assert minos <= max_minos, f"{bin_path} minos={minos} exceeds {max_minos}"
    print(f"Verified portable arm64 binary: {bin_path.name} (minos <= {max_minos}, system dylibs only)")


def ensure_sing_box_darwin() -> Path:
    bin_out = MAC_CACHE_DIR / f"sing-box-{SING_BOX_VER}-macos13-arm64" / "sing-box"
    if bin_out.exists() and bin_out.stat().st_size > 1_000_000:
        return bin_out
    go_bin = shutil.which("go") or ("/opt/homebrew/bin/go" if Path("/opt/homebrew/bin/go").exists() else "")
    assert go_bin, "go compiler not found; install with: brew install go"

    tgz = download_cached(SING_BOX_SRC_URL, MAC_CACHE_DIR, f"sing-box-v{SING_BOX_VER}-src.tar.gz", SING_BOX_SRC_SHA256)
    bin_out.parent.mkdir(parents=True, exist_ok=True)
    tmp_bin = bin_out.with_name("sing-box.tmp")
    with tempfile.TemporaryDirectory(prefix="sing-box-build-") as tmp_dir:
        tmp_path = Path(tmp_dir)
        with tarfile.open(tgz, "r:gz") as tf:
            _safe_extract_tar(tf, tmp_path)
        src_dirs = [p for p in tmp_path.iterdir() if p.is_dir() and (p / "cmd" / "sing-box").is_dir()]
        assert src_dirs, f"sing-box source root not found in {tgz}"
        src_dir = src_dirs[0]

        env = os.environ.copy()
        env.update(
            {
                "GOOS": "darwin",
                "GOARCH": "arm64",
                "CGO_ENABLED": "1",
                "MACOSX_DEPLOYMENT_TARGET": "13.0",
                "CGO_CFLAGS": "-mmacosx-version-min=13.0",
                "CGO_LDFLAGS": "-mmacosx-version-min=13.0",
            }
        )
        tags = "with_gvisor,with_quic,with_utls,with_clash_api"
        ldflags = f"-s -w -X 'github.com/sagernet/sing-box/constant.Version={SING_BOX_VER}'"
        run_cmd(
            [
                go_bin,
                "build",
                "-v",
                "-trimpath",
                "-tags",
                tags,
                "-ldflags",
                ldflags,
                "-o",
                str(tmp_bin),
                "./cmd/sing-box",
            ],
            cwd=src_dir,
            env=env,
        )
    tmp_bin.chmod(0o755)
    verify_binary_portable(tmp_bin, max_minos=13.0)
    tmp_bin.replace(bin_out)
    return bin_out


def ensure_static_strongswan() -> tuple[Path, Path]:
    out_dir = MAC_CACHE_DIR / f"strongswan-{STRONGSWAN_VER}-ikev2-static-arm64"
    charon_bin = out_dir / "charon"
    swanctl_bin = out_dir / "swanctl"
    if charon_bin.exists() and swanctl_bin.exists():
        assert b"initiating IKE_SA" in charon_bin.read_bytes(), "cached charon built without IKEv2 support!"
        verify_binary_portable(charon_bin)
        verify_binary_portable(swanctl_bin)
        return charon_bin, swanctl_bin

    ssl_prefix = MAC_CACHE_DIR / f"openssl-{OPENSSL_VER}-static-arm64"
    cpus = str(os.cpu_count() or 8)

    if not (ssl_prefix / "lib" / "libcrypto.a").exists():
        ssl_tgz = download_cached(OPENSSL_URL, MAC_CACHE_DIR, f"openssl-{OPENSSL_VER}.tar.gz", OPENSSL_SHA256)
        with tempfile.TemporaryDirectory(prefix="build-ssl-") as td:
            td_path = Path(td)
            with tarfile.open(ssl_tgz, "r:gz") as tf:
                _safe_extract_tar(tf, td_path)
            src = td_path / f"openssl-{OPENSSL_VER}"
            run_cmd(
                [
                    "./Configure",
                    "darwin64-arm64-cc",
                    "no-shared",
                    "no-apps",
                    "no-docs",
                    "no-tests",
                    "no-dso",
                    f"--prefix={ssl_prefix}",
                    f"--openssldir={ssl_prefix}/ssl",
                    "-mmacosx-version-min=13.0",
                ],
                cwd=src,
            )
            run_cmd(["make", f"-j{cpus}"], cwd=src)
            run_cmd(["make", "install_sw"], cwd=src)

    sw_tbz = download_cached(STRONGSWAN_URL, MAC_CACHE_DIR, f"strongswan-{STRONGSWAN_VER}.tar.bz2", STRONGSWAN_SHA256)
    with tempfile.TemporaryDirectory(prefix="build-sw-") as td:
        td_path = Path(td)
        with tarfile.open(sw_tbz, "r:bz2") as tf:
            _safe_extract_tar(tf, td_path)
        src = td_path / f"strongswan-{STRONGSWAN_VER}"
        sw_prefix = td_path / "prefix"
        env = os.environ.copy()
        env["CFLAGS"] = f"-O2 -arch arm64 -mmacosx-version-min=13.0 -I{ssl_prefix}/include"
        env["LDFLAGS"] = f"-arch arm64 -mmacosx-version-min=13.0 -L{ssl_prefix}/lib"
        env["PKG_CONFIG_PATH"] = f"{ssl_prefix}/lib/pkgconfig"
        run_cmd(
            [
                "./configure",
                f"--prefix={sw_prefix}",
                "--sysconfdir=/tmp/macvpn-unused-etc",
                "--disable-dependency-tracking",
                "--enable-monolithic",
                "--enable-static",
                "--disable-shared",
                "--disable-defaults",
                "--enable-charon",
                "--enable-ikev2",
                "--enable-swanctl",
                "--enable-vici",
                "--enable-nonce",
                "--enable-random",
                "--enable-drbg",
                "--enable-cmac",
                "--enable-xcbc",
                "--enable-sha1",
                "--enable-sha2",
                "--enable-md4",
                "--enable-md5",
                "--enable-des",
                "--enable-aes",
                "--enable-hmac",
                "--enable-kdf",
                "--enable-curve25519",
                "--enable-openssl",
                "--enable-x509",
                "--enable-pubkey",
                "--enable-pem",
                "--enable-pkcs1",
                "--enable-pkcs8",
                "--enable-constraints",
                "--enable-eap-identity",
                "--enable-eap-mschapv2",
                "--enable-eap-dynamic",
                "--enable-kernel-pfkey",
                "--enable-kernel-pfroute",
                "--enable-socket-default",
            ],
            cwd=src,
            env=env,
        )
        run_cmd(["make", f"-j{cpus}"], cwd=src, env=env)
        run_cmd(["make", "install"], cwd=src, env=env)

        out_dir.mkdir(parents=True, exist_ok=True)
        shutil.copy2(sw_prefix / "libexec" / "ipsec" / "charon", charon_bin)
        shutil.copy2(sw_prefix / "sbin" / "swanctl", swanctl_bin)
        charon_bin.chmod(0o755)
        swanctl_bin.chmod(0o755)

    assert b"initiating IKE_SA" in charon_bin.read_bytes(), "charon built without IKEv2 support!"
    verify_binary_portable(charon_bin)
    verify_binary_portable(swanctl_bin)
    return charon_bin, swanctl_bin


SWIFT_TESTING_PLUGIN = Path("/Library/Developer/CommandLineTools/usr/lib/swift/host/plugins/testing")


def swift_debug_extra_flags() -> list[str]:
    """Единые флаги SwiftPM для debug-сборки и тестов (исключает инвалидацию кэша)."""
    if SWIFT_TESTING_PLUGIN.is_dir():
        return ["-Xswiftc", "-plugin-path", "-Xswiftc", str(SWIFT_TESTING_PLUGIN)]
    return []


def build_swift_products(*, release: bool, build_tests: bool | None = None) -> tuple[Path, Path]:
    """Инкрементальная сборка chroxy-ctl и Chroxy через SwiftPM (единый debug-кэш .build/dev и отдельный .build/rel).

    В debug-режиме всегда передаём `--build-tests`, чтобы `.build/dev` имел идентичные флаги компиляции
    (`-enable-testing` + `-plugin-path`) с `just test-chroxy-mac` и не пересобирал все модули с нуля.
    """
    config = "release" if release else "debug"
    scratch = ".build/rel" if release else ".build/dev"
    extra = [] if release else swift_debug_extra_flags()
    with_tests = (not release) if build_tests is None else (build_tests and not release)
    cmd = ["swift", "build", "-c", config, "--scratch-path", scratch]
    if with_tests:
        cmd.append("--build-tests")
    cmd.extend(extra)
    run_cmd(cmd, cwd=MAC_DIR)
    bin_path_res = subprocess.run(
        [*cmd, "--show-bin-path"],
        cwd=MAC_DIR,
        capture_output=True,
        text=True,
        check=True,
    )
    bin_dir = Path(bin_path_res.stdout.strip())
    ctl_bin = bin_dir / "chroxy-ctl"
    gui_bin = bin_dir / "Chroxy"
    assert ctl_bin.is_file(), f"Missing built binary: {ctl_bin}"
    assert gui_bin.is_file(), f"Missing built binary: {gui_bin}"
    return ctl_bin, gui_bin


def ensure_app_icon(td_path: Path) -> Path:
    custom_png = SHARED_ASSETS_DIR / "app-icon.png"
    key = (sha256_file(custom_png) + ":icns-v1").encode("utf-8")
    cached = cached_asset_path("AppIcon.icns", key)
    if cached.is_file() and cached.stat().st_size > 0:
        return cached

    from PIL import Image  # ty: ignore[import-not-found]

    iconset = td_path / "AppIcon.iconset"
    iconset.mkdir(parents=True, exist_ok=True)
    specs = [
        ("icon_16x16.png", 16),
        ("icon_16x16@2x.png", 32),
        ("icon_32x32.png", 32),
        ("icon_32x32@2x.png", 64),
        ("icon_128x128.png", 128),
        ("icon_128x128@2x.png", 256),
        ("icon_256x256.png", 256),
        ("icon_256x256@2x.png", 512),
        ("icon_512x512.png", 512),
        ("icon_512x512@2x.png", 1024),
    ]
    src_img = Image.open(custom_png).convert("RGBA")
    for name, px in specs:
        src_img.resize((px, px), Image.Resampling.LANCZOS).save(iconset / name, "PNG")
    tmp_icns = cached.with_suffix(".tmp.icns")
    run_cmd(["iconutil", "-c", "icns", str(iconset), "-o", str(tmp_icns)])
    tmp_icns.replace(cached)
    return cached


def ensure_dmg_background(use_tiff: bool) -> Path:
    ext = ".tiff" if use_tiff else ".png"
    cached = cached_asset_path(f"dmg-bg{ext}", f"dmg-bg-v2:{ext}".encode())
    if cached.is_file() and cached.stat().st_size > 0:
        return cached

    from PIL import Image, ImageDraw, ImageFilter  # ty: ignore[import-not-found]

    w, h, s = 660, 440, 2
    w2, h2 = w * s, h * s
    img = Image.new("RGBA", (w2, h2))
    fill_vertical_gradient(img, (11, 18, 33), (22, 35, 62))

    glow = Image.new("RGBA", (w2, h2), (0, 0, 0, 0))
    gd = ImageDraw.Draw(glow)
    gd.ellipse([75 * s, 47 * s, 265 * s, 237 * s], fill=(56, 189, 248, 46))
    gd.ellipse([395 * s, 47 * s, 585 * s, 237 * s], fill=(99, 102, 241, 44))
    glow = glow.filter(ImageFilter.GaussianBlur(32 * s))
    img = Image.alpha_composite(img, glow)

    cards = Image.new("RGBA", (w2, h2), (0, 0, 0, 0))
    cd = ImageDraw.Draw(cards)
    cd.rounded_rectangle(
        [80 * s, 82 * s, 260 * s, 226 * s],
        radius=20 * s,
        fill=(255, 255, 255, 16),
        outline=(56, 189, 248, 95),
        width=int(1.5 * s),
    )
    cd.rounded_rectangle(
        [400 * s, 82 * s, 580 * s, 226 * s],
        radius=20 * s,
        fill=(255, 255, 255, 18),
        outline=(129, 140, 248, 130),
        width=2 * s,
    )
    cd.line([(44 * s, 244 * s), (616 * s, 244 * s)], fill=(148, 163, 184, 55), width=s)
    cd.rounded_rectangle(
        [135 * s, 280 * s, 315 * s, 408 * s],
        radius=16 * s,
        fill=(255, 255, 255, 14),
        outline=(148, 163, 184, 70),
        width=s,
    )
    cd.rounded_rectangle(
        [345 * s, 280 * s, 525 * s, 408 * s],
        radius=16 * s,
        fill=(255, 255, 255, 14),
        outline=(148, 163, 184, 70),
        width=s,
    )
    for px0, py0, px1, py1 in ((114, 188, 226, 212), (434, 188, 546, 212), (150, 372, 300, 396), (379, 372, 491, 396)):
        cd.rounded_rectangle(
            [px0 * s, py0 * s, px1 * s, py1 * s],
            radius=10 * s,
            fill=(241, 245, 249, 232),
            outline=(255, 255, 255, 255),
            width=s,
        )
    img = Image.alpha_composite(img, cards)

    arr_layer = Image.new("RGBA", (w2, h2), (0, 0, 0, 0))
    ad = ImageDraw.Draw(arr_layer)
    y_mid, x0, x1, shaft_h = 142 * s, 278 * s, 382 * s, int(4.5 * s)
    ad.rounded_rectangle([x0, y_mid - shaft_h, x1 - 16 * s, y_mid + shaft_h], radius=shaft_h, fill=(103, 232, 249, 240))
    ad.polygon([(x1 - 24 * s, y_mid - 15 * s), (x1, y_mid), (x1 - 24 * s, y_mid + 15 * s)], fill=(96, 165, 250, 250))
    img = Image.alpha_composite(img, arr_layer)

    draw = ImageDraw.Draw(img)
    f_title = load_cyrillic_font(20 * s, bold=True)
    f_sub = load_cyrillic_font(13 * s, bold=False)
    f_drag = load_cyrillic_font(round(12.5 * s), bold=True)
    f_hint = load_cyrillic_font(12 * s, bold=False)

    def draw_centered_text(y_pt: float, text: str, font_obj, fill: tuple[int, int, int, int]) -> None:
        bbox = draw.textbbox((0, 0), text, font=font_obj)
        draw.text(((w2 - (bbox[2] - bbox[0])) / 2, y_pt * s), text, fill=fill, font=font_obj)

    draw_centered_text(18, "Установка Chroxy", f_title, (248, 250, 252, 255))
    draw_centered_text(46, "Перетащите иконку Chroxy на папку Программы (Applications)", f_sub, (203, 213, 225, 245))
    draw_centered_text(164, "Перетащите", f_drag, (125, 211, 252, 245))
    draw_centered_text(
        256, "Если macOS не пускает первый запуск — откройте инструкцию двойным кликом:", f_hint, (148, 163, 184, 240)
    )

    rgb_2x = img.convert("RGB")
    rgb_1x = rgb_2x.resize((w, h), Image.Resampling.LANCZOS)
    tmp_out = cached.with_name(f".tmp-{cached.name}")
    if use_tiff and Path("/usr/bin/tiffutil").exists():
        with tempfile.TemporaryDirectory(prefix="chroxy-bg-") as tmp_bg:
            p1, p2 = Path(tmp_bg) / "bg_1x.png", Path(tmp_bg) / "bg_2x.png"
            rgb_1x.save(p1, "PNG")
            rgb_2x.save(p2, "PNG")
            run_cmd(["/usr/bin/tiffutil", "-cathidpicheck", str(p1), str(p2), "-out", str(tmp_out)])
    else:
        rgb_1x.save(tmp_out, "PNG")
    tmp_out.replace(cached)
    return cached


def ensure_quickstart_card_macos() -> Path:
    return ensure_quickstart_card(
        "quickstart-macos.png",
        b"quickstart-macos-v3",
        header_title="Chroxy для macOS — первый запуск за 3 шага",
        header_subtitle="Короткая памятка при установке на новый Mac (без подписи Apple Developer)",
        steps=[
            (
                "1",
                (56, 189, 248, 255),
                "Перетащите Chroxy.app в папку Программы (Applications)",
                [
                    "В открытом окне образа Chroxy.dmg перетяните иконку Chroxy на ярлык Applications.",
                    "Запускайте программу именно из папки «Программы», не с Рабочего стола или DMG.",
                ],
            ),
            (
                "2",
                (99, 102, 241, 255),
                "Если macOS заблокировала запуск (предупреждение Gatekeeper)",
                [
                    "Нажмите «Готово» / закройте предупреждение, затем откройте:",
                    "Системные настройки -> Конфиденциальность и безопасность -> пролистайте вниз",
                    "и нажмите «Всё равно открыть» -> введите пароль Mac.",
                ],
            ),
            (
                "3",
                (16, 185, 129, 255),
                "Введите ссылку подписки и нажмите «Установить и запустить»",
                [
                    "Вставьте ссылку подписки (или оформите по кнопке BulbaVPN). Доп. IKEv2 VPN — опционально.",
                    "Если коллега дал файл пресета .json — импортируйте его на вкладке «Списки».",
                ],
            ),
        ],
        footer_text="После настройки окно можно закрыть — Chroxy работает в фоне через значок у часов.",
    )


def _build_mac_alias_v2(
    vol_name: str, vol_created: int, rel_parts: list[str], target_inode: int, parent_inode: int, target_created: int
) -> bytes:
    vol_b = vol_name.encode("mac_roman", errors="replace")[:27]
    target_b = rel_parts[-1].encode("mac_roman", errors="replace")[:63]

    def tag(t: int, data: bytes) -> bytes:
        pad = b"\x00" if len(data) % 2 else b""
        return struct.pack(">hH", t, len(data)) + data + pad

    parent_name = rel_parts[-2] if len(rel_parts) >= 2 else vol_name
    posix_path = "/" + "/".join(rel_parts)
    vol_posix = "/Volumes/" + vol_name
    tags = b"".join(
        [
            tag(0, parent_name.encode("mac_roman", errors="replace")),
            tag(2, (vol_name + ":" + ":".join(rel_parts)).encode("mac_roman", errors="replace")),
            tag(14, struct.pack(">H", len(rel_parts[-1])) + rel_parts[-1].encode("utf-16-be")),
            tag(15, struct.pack(">H", len(vol_name)) + vol_name.encode("utf-16-be")),
            tag(18, posix_path.encode("utf-8")),
            tag(19, vol_posix.encode("utf-8")),
            struct.pack(">hH", -1, 0),
        ]
    )
    total_len = 150 + len(tags)
    hdr = struct.pack(
        ">4sHHH B27s I2sH I B63s II4s4s hhIH10s",
        b"\x00\x00\x00\x00",
        total_len,
        2,
        0,
        len(vol_b),
        vol_b.ljust(27, b"\x00"),
        vol_created & 0xFFFFFFFF,
        b"H+",
        5,
        parent_inode & 0xFFFFFFFF,
        len(target_b),
        target_b.ljust(63, b"\x00"),
        target_inode & 0xFFFFFFFF,
        target_created & 0xFFFFFFFF,
        b"\x00\x00\x00\x00",
        b"\x00\x00\x00\x00",
        -1,
        -1,
        0x00000D02,
        0,
        b"\x00" * 10,
    )
    return hdr + tags


def _build_mac_bookmark(file_path: Path) -> bytes | None:
    try:
        with tempfile.TemporaryDirectory(prefix="chroxy-bm-") as td_bm:
            out_file = Path(td_bm) / "bm.bin"
            swift_src = (
                "import Foundation\n"
                'let p = ProcessInfo.processInfo.environment["CHROXY_BM_PATH"]!\n'
                'let out = ProcessInfo.processInfo.environment["CHROXY_BM_OUT"]!\n'
                "let d = try URL(fileURLWithPath: p).bookmarkData(options: [.suitableForBookmarkFile], includingResourceValuesForKeys: nil, relativeTo: nil)\n"
                "try d.write(to: URL(fileURLWithPath: out))\n"
            )
            env = dict(os.environ, CHROXY_BM_PATH=str(file_path), CHROXY_BM_OUT=str(out_file))
            res = subprocess.run(
                ["swift", "-e", swift_src], env=env, capture_output=True, text=True, timeout=15, check=False
            )
            if res.returncode == 0 and out_file.exists():
                return out_file.read_bytes()
    except (OSError, subprocess.SubprocessError):
        return None
    return None


def _write_ds_store(path: Path, records: list[tuple[str, str, str, bytes]]) -> None:
    recs = sorted(records, key=lambda r: (r[0].lower(), r[1]))
    encoded = []
    for filename, code, dtype, value in recs:
        u16 = filename.encode("utf-16-be")
        rec = struct.pack(">I", len(filename)) + u16 + code.encode("ascii") + dtype.encode("ascii")
        rec += (struct.pack(">I", len(value)) + value) if dtype == "blob" else value
        encoded.append(rec)

    leaf_body = struct.pack(">II", 0, len(encoded)) + b"".join(encoded)
    leaf_exp = 12
    while (1 << leaf_exp) < len(leaf_body):
        leaf_exp += 1
    leaf_size = 1 << leaf_exp
    leaf_block = leaf_body.ljust(leaf_size, b"\x00")

    dsdb_off, dsdb_exp = 0x0020, 5
    leaf_off = max(0x1000, leaf_size)
    alloc_off, alloc_exp = leaf_off + leaf_size, 11
    alloc_size = 1 << alloc_exp

    dsdb_data = struct.pack(">IIIII", 2, 0, len(encoded), 1, leaf_size).ljust(32, b"\x00")
    offsets = [alloc_off | alloc_exp, dsdb_off | dsdb_exp, leaf_off | leaf_exp]
    alloc_body = struct.pack(">II", len(offsets), 0) + struct.pack(
        ">" + "I" * 256, *(offsets + [0] * (256 - len(offsets)))
    )
    alloc_body += (
        struct.pack(">I", 1) + struct.pack(">B", 4) + b"DSDB" + struct.pack(">I", 1) + struct.pack(">I", 0) * 32
    )
    alloc_block = alloc_body.ljust(alloc_size, b"\x00")

    buf = bytearray(4 + alloc_off + alloc_size)
    struct.pack_into(">I4sIII16s", buf, 0, 1, b"Bud1", alloc_off, alloc_size, alloc_off, b"\x00" * 16)
    buf[4 + dsdb_off : 4 + dsdb_off + 32] = dsdb_data
    buf[4 + leaf_off : 4 + leaf_off + leaf_size] = leaf_block
    buf[4 + alloc_off : 4 + alloc_off + alloc_size] = alloc_block
    path.write_bytes(bytes(buf))


def write_dmg_ds_store(
    mount_point: Path,
    bg_rel_parts: list[str],
    item_positions: dict[str, tuple[int, int]],
    win_size: tuple[int, int] = (660, 496),
    icon_size: float = 80.0,
    text_size: float = 13.0,
    vol_name: str = "Chroxy",
) -> None:
    vol_st = mount_point.stat()
    bg_path = mount_point.joinpath(*bg_rel_parts)
    bg_st, par_st = bg_path.stat(), bg_path.parent.stat()
    vol_created = int(getattr(vol_st, "st_birthtime", vol_st.st_mtime)) + 2082844800
    target_created = int(getattr(bg_st, "st_birthtime", bg_st.st_mtime)) + 2082844800

    alias_bytes = _build_mac_alias_v2(vol_name, vol_created, bg_rel_parts, bg_st.st_ino, par_st.st_ino, target_created)
    bm_bytes = _build_mac_bookmark(bg_path) if mount_point.name == vol_name else None

    bwsp = plistlib.dumps(
        {
            "ContainerShowSidebar": False,
            "ShowPathbar": False,
            "ShowSidebar": False,
            "ShowStatusBar": False,
            "ShowTabView": False,
            "ShowToolbar": False,
            "WindowBounds": f"{{{{200, 260}}, {{{win_size[0]}, {win_size[1]}}}}}",
        },
        fmt=plistlib.FMT_BINARY,
    )
    icvp_dict: dict[str, object] = {
        "arrangeBy": "none",
        "backgroundColorBlue": 0.129,
        "backgroundColorGreen": 0.071,
        "backgroundColorRed": 0.043,
        "backgroundImageAlias": alias_bytes,
        "backgroundType": 2,
        "gridOffsetX": 0.0,
        "gridOffsetY": 0.0,
        "gridSpacing": 100.0,
        "iconSize": float(icon_size),
        "labelOnBottom": True,
        "showIconPreview": True,
        "showItemInfo": False,
        "textSize": float(text_size),
        "viewOptionsVersion": 1,
    }
    if bm_bytes:
        icvp_dict["backgroundImageBookmark"] = bm_bytes
    icvp = plistlib.dumps(icvp_dict, fmt=plistlib.FMT_BINARY)

    records: list[tuple[str, str, str, bytes]] = [
        (".", "bwsp", "blob", bwsp),
        (".", "icvp", "blob", icvp),
        (".", "vSrn", "long", struct.pack(">I", 1)),
    ]
    nfc_to_disk = {unicodedata.normalize("NFC", name): name for name in os.listdir(mount_point)}
    for item_name, (x, y) in item_positions.items():
        disk_name = nfc_to_disk.get(unicodedata.normalize("NFC", item_name))
        if not disk_name:
            raise RuntimeError(f"DMG item missing on mounted volume: {item_name}")
        records.append((disk_name, "Iloc", "blob", struct.pack(">II8s", x, y, b"\xff\xff\xff\xff\xff\xff\x00\x00")))
    _write_ds_store(mount_point / ".DS_Store", records)


def main() -> None:
    parser = argparse.ArgumentParser(description="Сборка Chroxy для macOS Apple Silicon (SwiftPM + chroxy-core).")
    parser.add_argument(
        "--validate-only",
        action="store_true",
        help="Быстрая проверка изоляции и инкрементальная сборка SwiftPM debug (без DMG)",
    )
    parser.add_argument(
        "--skip-swift-build",
        action="store_true",
        help="Пропустить swift build в --validate-only (если сборка уже выполнена)",
    )
    parser.add_argument(
        "--skip-isolation", action="store_true", help="Пропустить повторную проверку запрещённых литералов"
    )
    parser.add_argument("--fast", action="store_true", help="Быстрая сборка Chroxy.app (debug, без DMG и сетевых проб)")
    parser.add_argument(
        "--live-tests", action="store_true", help="Дополнительно прогнать живые сетевые пробы pick-work/dns-audit"
    )
    parser.add_argument("--refresh-rules", action="store_true", help="Принудительно перескачать 11 .srs списков правил")
    parser.add_argument(
        "--copy-desktop", action="store_true", help="Скопировать Chroxy.dmg (и zip при --also-zip) на Рабочий стол"
    )
    parser.add_argument("--also-zip", action="store_true", help="Дополнительно собрать Chroxy.zip")
    parser.add_argument(
        "--codesign-id", default="-", help="Сертификат Developer ID Application (по умолчанию ad-hoc '-')"
    )
    parser.add_argument("--notary-profile", default="", help="Профиль keychain для xcrun notarytool")
    args = parser.parse_args()

    if args.notary_profile and args.codesign_id == "-":
        raise SystemExit("--notary-profile требует указания --codesign-id (Developer ID Application)")

    validate_sources(skip_isolation=args.skip_isolation)
    if args.validate_only:
        if not args.skip_swift_build:
            build_swift_products(release=False)
        print("Validation-only check passed (SwiftPM debug build OK).")
        return

    app_version = SPEC["app_version"]
    DIST_DIR.mkdir(parents=True, exist_ok=True)

    print("Preparing bundled dependencies (chroxy-core, sing-box darwin-arm64, 11 .srs, static strongSwan)...")
    core_bin = ensure_chroxy_core("darwin", "arm64")
    sb_bin = ensure_sing_box_darwin()
    charon_bin, swanctl_bin = ensure_static_strongswan()
    srs_paths = ensure_rule_sets(SPEC, force_refresh=args.refresh_rules)

    ctl_bin, gui_bin = build_swift_products(release=not args.fast)

    with tempfile.TemporaryDirectory(prefix="chroxy-build-") as td:
        td_path = Path(td)
        icns_file = ensure_app_icon(td_path)

        verify_binary_portable(ctl_bin)
        verify_binary_portable(gui_bin)
        verify_binary_portable(core_bin)
        verify_binary_portable(sb_bin, max_minos=13.0)

        staged_app = td_path / "Chroxy.app"
        contents = staged_app / "Contents"
        macos_dir = contents / "MacOS"
        res_dir = contents / "Resources"
        res_bin, res_rules, res_lists, res_certs = (
            res_dir / "bin",
            res_dir / "rules",
            res_dir / "lists",
            res_dir / "certs",
        )
        for d in (macos_dir, res_bin, res_rules, res_lists, res_certs):
            d.mkdir(parents=True, exist_ok=True)

        info_plist = f"""<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key><string>ru</string>
    <key>CFBundleDisplayName</key><string>Chroxy</string>
    <key>CFBundleExecutable</key><string>Chroxy</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>CFBundleIdentifier</key><string>{SPEC["bundle_id"]}</string>
    <key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
    <key>CFBundleName</key><string>Chroxy</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>{app_version}</string>
    <key>CFBundleVersion</key><string>{app_version}</string>
    <key>LSMinimumSystemVersion</key><string>13.0</string>
    <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
"""
        (contents / "Info.plist").write_text(info_plist, encoding="utf-8")
        (contents / "PkgInfo").write_text("APPL????", encoding="utf-8")

        shutil.copy2(gui_bin, macos_dir / "Chroxy")
        (macos_dir / "Chroxy").chmod(0o755)

        shutil.copy2(ctl_bin, res_bin / "chroxy-ctl")
        shutil.copy2(core_bin, res_bin / "chroxy-core")
        shutil.copy2(sb_bin, res_bin / "sing-box")
        shutil.copy2(charon_bin, res_bin / "charon")
        shutil.copy2(swanctl_bin, res_bin / "swanctl")
        for b in res_bin.iterdir():
            b.chmod(0o755)

        shutil.copy2(icns_file, res_dir / "AppIcon.icns")
        for asset_name in ("app-icon.png", "bulba-logo.png"):
            src_asset = SHARED_ASSETS_DIR / asset_name
            if src_asset.exists():
                shutil.copy2(src_asset, res_dir / asset_name)
        shutil.copy2(MAC_DIR / "README.md", res_dir / "README.md")
        for tag, p in srs_paths.items():
            shutil.copy2(p, res_rules / f"{tag}.srs")
        for name, p in sorted(collect_list_sources(MAC_DIR / "lists").items()):
            raw = p.read_bytes()
            if raw.startswith(b"\xef\xbb\xbf"):
                raw = raw[3:]
            text_lf = raw.decode("utf-8").replace("\r\n", "\n").replace("\r", "\n")
            (res_lists / name).write_bytes(text_lf.encode("utf-8"))
        for p in sorted(SHARED_CERTS_DIR.glob("*.pem")):
            shutil.copy2(p, res_certs / p.name)

        run_cmd(["xattr", "-cr", str(staged_app)])
        if args.codesign_id == "-":
            run_cmd(["codesign", "--force", "--deep", "--sign", "-", str(staged_app)])
        else:
            for b in sorted(res_bin.iterdir()):
                run_cmd(
                    ["codesign", "--force", "--options", "runtime", "--timestamp", "--sign", args.codesign_id, str(b)]
                )
            run_cmd(
                [
                    "codesign",
                    "--force",
                    "--options",
                    "runtime",
                    "--timestamp",
                    "--sign",
                    args.codesign_id,
                    str(staged_app),
                ]
            )
        run_cmd(["codesign", "--verify", "--deep", "--strict", "--verbose=2", str(staged_app)])

        if APP_OUT.exists():
            shutil.rmtree(APP_OUT)
        run_cmd(["ditto", "--norsrc", str(staged_app), str(APP_OUT)])

        # Офлайн smoke-тесты (быстро, без сети и без мутации хоста)
        dist_res_bin = APP_OUT / "Contents" / "Resources" / "bin"
        dist_res_rules = APP_OUT / "Contents" / "Resources" / "rules"
        dist_res_lists = APP_OUT / "Contents" / "Resources" / "lists"
        bundled_ctl = dist_res_bin / "chroxy-ctl"
        run_cmd([str(bundled_ctl), "--version"])
        run_cmd([str(dist_res_bin / "chroxy-core"), "version"])
        run_cmd([str(dist_res_bin / "sing-box"), "version"])
        smoke_sw_conf = td_path / "strongswan-smoke.conf"
        smoke_sw_conf.write_text("charon {}\n", encoding="utf-8")
        sw_env = {**os.environ, "STRONGSWAN_CONF": str(smoke_sw_conf)}
        run_cmd([str(dist_res_bin / "charon"), "--version"], env=sw_env)
        run_cmd([str(dist_res_bin / "swanctl"), "--help"], env=sw_env)
        bundled_srs = {p.stem: p for p in dist_res_rules.glob("*.srs")}
        check_sing_box_config(
            "macos",
            bundled_srs,
            spec=SPEC,
            sb_bin=dist_res_bin / "sing-box",
            core_bin=dist_res_bin / "chroxy-core",
        )
        if args.live_tests:
            if SPEC.get("work_vpn_pool"):
                run_cmd([str(bundled_ctl), "pick-work"])
            run_cmd([str(bundled_ctl), "dns-audit"])
            run_cmd([str(bundled_ctl), "route-test", "chatgpt.com", str(dist_res_lists)])

        if args.fast:
            print(f"Fast build complete: {APP_OUT}")
            return

        quickstart_card = ensure_quickstart_card_macos()
        use_tiff = Path("/usr/bin/tiffutil").exists()
        bg_cached = ensure_dmg_background(use_tiff)
        bg_name = "bg.tiff" if use_tiff else "bg.png"

        stage_dmg_dir = td_path / "dmg-stage"
        stage_dmg_dir.mkdir()
        run_cmd(["ditto", "--norsrc", str(staged_app), str(stage_dmg_dir / "Chroxy.app")])
        os.symlink("/Applications", stage_dmg_dir / "Applications")
        shutil.copy2(MAC_DIR / "README.md", stage_dmg_dir / "README.md")
        shutil.copy2(quickstart_card, stage_dmg_dir / "Первый-запуск.png")
        bg_dir = stage_dmg_dir / ".background"
        bg_dir.mkdir()
        shutil.copy2(bg_cached, bg_dir / bg_name)

        rw_dmg = td_path / "Chroxy-rw.dmg"
        if DMG_OUT.exists():
            DMG_OUT.unlink()
        run_cmd(
            [
                "hdiutil",
                "create",
                "-volname",
                "Chroxy",
                "-srcfolder",
                str(stage_dmg_dir),
                "-ov",
                "-format",
                "UDRW",
                "-fs",
                "HFS+",
                str(rw_dmg),
            ]
        )

        mnt_point, dev_node = None, None
        try:
            if Path("/Volumes/Chroxy").exists():
                subprocess.run(
                    ["hdiutil", "detach", "/Volumes/Chroxy", "-force", "-quiet"], capture_output=True, check=False
                )
            att = subprocess.run(
                ["hdiutil", "attach", str(rw_dmg), "-readwrite", "-noverify", "-noautoopen", "-plist"],
                capture_output=True,
                check=True,
            )
            pl = plistlib.loads(att.stdout)
            for ent in pl.get("system-entities", []):
                if ent.get("mount-point"):
                    mnt_point = ent["mount-point"]
                    dev_node = ent.get("dev-entry")
                    break
            if mnt_point:
                mnt_p = Path(mnt_point)
                write_dmg_ds_store(
                    mnt_p,
                    [".background", bg_name],
                    {
                        "Chroxy.app": (170, 142),
                        "Applications": (490, 142),
                        "Первый-запуск.png": (225, 326),
                        "README.md": (435, 326),
                    },
                )
                setfile = shutil.which("SetFile")
                if setfile and (mnt_p / ".background").exists():
                    subprocess.run(
                        [setfile, "-a", "V", str(mnt_p / ".background")], capture_output=True, text=True, check=False
                    )
                subprocess.run(["sync"], check=False)
                print("Applied styled Finder DMG .DS_Store layout.")
        finally:
            detach_target = dev_node or mnt_point
            if detach_target:
                for _ in range(3):
                    det = subprocess.run(
                        ["hdiutil", "detach", detach_target, "-quiet"], capture_output=True, text=True, check=False
                    )
                    if det.returncode == 0:
                        break
                    time.sleep(1)

        run_cmd(["hdiutil", "convert", str(rw_dmg), "-format", "UDZO", "-imagekey", "zlib-level=9", "-o", str(DMG_OUT)])
        run_cmd(["hdiutil", "verify", str(DMG_OUT)])

        if args.codesign_id != "-":
            run_cmd(["codesign", "--force", "--sign", args.codesign_id, "--timestamp", str(DMG_OUT)])
            if args.notary_profile:
                run_cmd(
                    ["xcrun", "notarytool", "submit", str(DMG_OUT), "--keychain-profile", args.notary_profile, "--wait"]
                )
                run_cmd(["xcrun", "stapler", "staple", str(DMG_OUT)])
                run_cmd(["xcrun", "stapler", "validate", str(DMG_OUT)])

        if args.also_zip:
            stage_zip_dir = td_path / "zip-stage"
            stage_zip_dir.mkdir()
            run_cmd(["ditto", "--norsrc", str(staged_app), str(stage_zip_dir / "Chroxy.app")])
            shutil.copy2(MAC_DIR / "README.md", stage_zip_dir / "README.md")
            shutil.copy2(quickstart_card, stage_zip_dir / "Первый-запуск.png")
            if ZIP_OUT.exists():
                ZIP_OUT.unlink()
            run_cmd(["ditto", "-c", "-k", "--sequesterRsrc", str(stage_zip_dir), str(ZIP_OUT)])
        elif ZIP_OUT.exists():
            ZIP_OUT.unlink()

    print(f"Packed: {DMG_OUT} ({DMG_OUT.stat().st_size / 1048576:.2f} MB)")
    if args.also_zip and ZIP_OUT.exists():
        print(f"Packed: {ZIP_OUT} ({ZIP_OUT.stat().st_size / 1048576:.2f} MB)")
    if args.copy_desktop:
        desktop_dmg = Path.home() / "Desktop" / "Chroxy.dmg"
        shutil.copy2(DMG_OUT, desktop_dmg)
        print(f"Copied to Desktop: {desktop_dmg}")
        desktop_zip = Path.home() / "Desktop" / "Chroxy.zip"
        if args.also_zip and ZIP_OUT.exists():
            shutil.copy2(ZIP_OUT, desktop_zip)
            print(f"Copied to Desktop: {desktop_zip}")
        elif desktop_zip.exists():
            desktop_zip.unlink()


if __name__ == "__main__":
    main()
