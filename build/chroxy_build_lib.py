"""Общая библиотека сборщиков и валидаторов Chroxy (macOS + Windows)."""

from __future__ import annotations

import hashlib
import json
import os
import platform
import shutil
import subprocess
import sys
import tempfile
import urllib.request
from pathlib import Path

BUILD_DIR = Path(__file__).resolve().parent
CHROXY_ROOT = BUILD_DIR.parent
REPO_ROOT = CHROXY_ROOT
SHARED_ROOT = CHROXY_ROOT / "shared"
SHARED_SPEC_PATH = SHARED_ROOT / "spec.json"
SHARED_LISTS_DIR = SHARED_ROOT / "lists"
SHARED_ASSETS_DIR = SHARED_ROOT / "assets"
SHARED_CERTS_DIR = SHARED_ROOT / "certs"
SHARED_TESTS_DIR = SHARED_ROOT / "tests"
CORE_DIR = CHROXY_ROOT / "core"
MAC_DIR = CHROXY_ROOT / "mac"
WIN_DIR = CHROXY_ROOT / "win"
DIST_DIR = CHROXY_ROOT / "dist"

_DEFAULT_CACHE_BASE = (
    Path.home() / "Library" / "Caches" / "chroxy-build"
    if sys.platform == "darwin"
    else Path.home() / ".cache" / "chroxy-build"
)
CACHE_BASE = Path(os.environ.get("CHROXY_CACHE_DIR") or _DEFAULT_CACHE_BASE)
MAC_CACHE_DIR = Path(os.environ.get("CHROXY_MAC_CACHE_DIR") or (CACHE_BASE / "mac"))
WIN_CACHE_DIR = Path(os.environ.get("CHROXY_WIN_CACHE_DIR") or (CACHE_BASE / "win"))
SHARED_RULES_CACHE = CACHE_BASE / "shared-rules"
ASSETS_CACHE_DIR = CACHE_BASE / "assets-cache"
CORE_CACHE_DIR = CACHE_BASE / "core-bin"

# Базовые публичные маркеры утечки приватных ключей.
# Личные/корпоративные литералы проверяются через внешний файл в CHROXY_FORBIDDEN_LITERALS_FILE.
_PEM_PREFIX = "-----BEGIN "
_PEM_SUFFIX = " PRIVATE KEY-----"
PUBLIC_FORBIDDEN_LITERALS = (
    f"{_PEM_PREFIX}OPENSSH{_PEM_SUFFIX}",
    f"{_PEM_PREFIX}RSA{_PEM_SUFFIX}",
    f"{_PEM_PREFIX}EC{_PEM_SUFFIX}",
    f"{_PEM_PREFIX.rstrip()}{_PEM_SUFFIX}",
)


def load_forbidden_literals() -> tuple[str, ...]:
    literals = list(PUBLIC_FORBIDDEN_LITERALS)
    extra_path = os.environ.get("CHROXY_FORBIDDEN_LITERALS_FILE", "").strip()
    if extra_path:
        p = Path(extra_path).expanduser()
        if p.is_file():
            for raw_line in p.read_text(encoding="utf-8").splitlines():
                line = raw_line.strip()
                if line and not line.startswith("#"):
                    literals.append(line)
    return tuple(literals)


BINARY_EXTS = frozenset(
    {".ico", ".icns", ".png", ".jpg", ".jpeg", ".bmp", ".tiff", ".dll", ".exe", ".srs", ".dmg", ".zip"}
)


def load_spec() -> dict:
    return json.loads(SHARED_SPEC_PATH.read_text(encoding="utf-8"))


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(65536), b""):
            h.update(chunk)
    return h.hexdigest().lower()


def sha256_bytes(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest().lower()


def read_text_stripped(path: Path) -> str:
    raw = path.read_bytes()
    if raw.startswith(b"\xef\xbb\xbf"):
        raw = raw[3:]
    return raw.decode("utf-8")


def run_cmd(
    cmd: list[str],
    *,
    cwd: Path | None = None,
    env: dict[str, str] | None = None,
    capture: bool = False,
    echo: bool = False,
) -> subprocess.CompletedProcess:
    if echo:
        print("+", " ".join(str(x) for x in cmd))
    return subprocess.run(
        cmd,
        cwd=str(cwd) if cwd else None,
        env=env,
        check=True,
        text=True,
        capture_output=capture,
    )


def download_cached(
    url: str,
    dest_dir: Path,
    filename: str,
    expected_sha256: str = "",
    *,
    force_refresh: bool = False,
    timeout: int = 180,
) -> Path:
    dest_dir.mkdir(parents=True, exist_ok=True)
    dest = dest_dir / filename
    if (
        not force_refresh
        and dest.exists()
        and dest.stat().st_size > 0
        and (not expected_sha256 or sha256_file(dest) == expected_sha256.lower())
    ):
        return dest
    tmp = dest_dir / f"{filename}.tmp"
    req = urllib.request.Request(url, headers={"User-Agent": "Chroxy-Builder/1.3"})
    with urllib.request.urlopen(req, timeout=timeout) as resp, tmp.open("wb") as out:
        shutil.copyfileobj(resp, out)
    if expected_sha256:
        actual = sha256_file(tmp)
        if actual != expected_sha256.lower():
            tmp.unlink(missing_ok=True)
            raise RuntimeError(f"SHA-256 mismatch for {url}: expected {expected_sha256}, got {actual}")
    tmp.replace(dest)
    return dest


def ensure_rule_sets(spec: dict, *, force_refresh: bool = False) -> dict[str, Path]:
    """Обеспечивает единый кэш 11 .srs файлов для обеих платформ (мигрирует из старого кэша при наличии)."""
    SHARED_RULES_CACHE.mkdir(parents=True, exist_ok=True)
    result: dict[str, Path] = {}
    for tag in spec["rule_set_order"]:
        url = spec["rule_set_sources"][tag]
        fname = f"{tag}.srs"
        dest = SHARED_RULES_CACHE / fname
        if not force_refresh and (not dest.exists() or dest.stat().st_size == 0):
            # Мягкая миграция из прежних раздельных кэшей mac/win без повторного скачивания.
            for legacy_dir in (MAC_CACHE_DIR, WIN_CACHE_DIR):
                legacy = legacy_dir / fname
                if legacy.is_file() and legacy.stat().st_size > 0:
                    shutil.copy2(legacy, dest)
                    break
        result[tag] = download_cached(url, SHARED_RULES_CACHE, fname, force_refresh=force_refresh, timeout=120)
    return result


def find_local_sing_box(spec: dict | None = None) -> Path | None:
    """Находит локальный sing-box (предпочитает кэшированный 1.14.12, затем Homebrew / PATH)."""
    ver = (spec or load_spec())["sing_box_version"]
    candidates = [
        MAC_CACHE_DIR / f"sing-box-{ver}-macos13-arm64" / "sing-box",
        MAC_CACHE_DIR / f"sing-box-{ver}-darwin-arm64" / "sing-box",
        Path("/opt/homebrew/opt/sing-box/bin/sing-box"),
        Path("/opt/homebrew/bin/sing-box"),
    ]
    for cand in candidates:
        if cand.is_file() and os.access(cand, os.X_OK):
            return cand
    found = shutil.which("sing-box")
    return Path(found) if found else None


def collect_list_sources(platform_lists_dir: Path) -> dict[str, Path]:
    merged: dict[str, Path] = {}
    for p in sorted(SHARED_LISTS_DIR.glob("*.txt")):
        merged[p.name] = p
    for p in sorted(platform_lists_dir.glob("*.txt")):
        if p.name in merged:
            raise AssertionError(f"Duplicate list file in shared and platform dir: {p.name}")
        merged[p.name] = p
    return merged


def check_forbidden_literals(roots: list[Path]) -> None:
    """Проверяет исходники Chroxy на утечку запрещённых литералов и приватных ключей."""
    skip_dirs = {".git", ".build", ".swiftpm", "__pycache__", "dist"}
    literals = load_forbidden_literals()
    for root in roots:
        if not root.exists():
            continue
        for p in sorted(root.rglob("*")):
            if not p.is_file() or p.name == ".DS_Store" or p.suffix.lower() in BINARY_EXTS:
                continue
            if any(part in skip_dirs for part in p.relative_to(root).parts):
                continue
            txt = read_text_stripped(p)
            for lit in literals:
                assert lit not in txt, f"Forbidden literal {lit!r} found in {p}"


def _core_source_fingerprint() -> str:
    h = hashlib.sha256()
    for p in sorted(CORE_DIR.rglob("*")):
        if not p.is_file():
            continue
        if p.suffix in (".go", ".mod", ".sum", ".json"):
            h.update(str(p.relative_to(CORE_DIR)).encode("utf-8"))
            h.update(b"\0")
            h.update(p.read_bytes())
            h.update(b"\0")
    return h.hexdigest()[:16]


def host_goos_goarch() -> tuple[str, str]:
    """Определяет пару (GOOS, GOARCH) для текущей хостовой ОС."""
    if sys.platform == "darwin":
        goos = "darwin"
    elif sys.platform.startswith("linux"):
        goos = "linux"
    elif sys.platform.startswith("win") or sys.platform == "cygwin":
        goos = "windows"
    else:
        goos = sys.platform

    mach = platform.machine().lower()
    arch_map = {
        "arm64": "arm64",
        "aarch64": "arm64",
        "x86_64": "amd64",
        "amd64": "amd64",
    }
    goarch = arch_map.get(mach, mach)
    return goos, goarch


def ensure_host_chroxy_core(*, force_rebuild: bool = False) -> Path:
    """Возвращает бинарник chroxy-core для текущей хостовой ОС (учитывает CHROXY_CORE_BIN)."""
    env_bin = os.environ.get("CHROXY_CORE_BIN", "").strip()
    if not force_rebuild and env_bin:
        cand = Path(env_bin)
        if cand.is_file() and os.access(cand, os.X_OK):
            return cand
    goos, goarch = host_goos_goarch()
    return ensure_chroxy_core(goos, goarch, force_rebuild=force_rebuild)


def ensure_chroxy_core(goos: str, goarch: str, *, force_rebuild: bool = False) -> Path:
    """Кросс-компилирует chroxy-core из chroxy/core/ с кэшированием по хэшу исходников."""
    if not (CORE_DIR / "go.mod").is_file():
        raise RuntimeError(f"chroxy/core/go.mod not found at {CORE_DIR}")
    fp = _core_source_fingerprint()
    ext = ".exe" if goos == "windows" else ""
    CORE_CACHE_DIR.mkdir(parents=True, exist_ok=True)
    cached = CORE_CACHE_DIR / f"chroxy-core-{goos}-{goarch}-{fp}{ext}"
    if not force_rebuild and cached.is_file() and cached.stat().st_size > 0:
        return cached

    tmp = CORE_CACHE_DIR / f".tmp-chroxy-core-{goos}-{goarch}-{os.getpid()}{ext}"
    env = os.environ.copy()
    env["CGO_ENABLED"] = "0"
    env["GOOS"] = goos
    env["GOARCH"] = goarch
    if goos == "darwin":
        env["MACOSX_DEPLOYMENT_TARGET"] = "13.0"
    try:
        run_cmd(
            ["go", "build", "-trimpath", "-ldflags=-s -w", "-o", str(tmp), "."],
            cwd=CORE_DIR,
            env=env,
        )
        tmp.replace(cached)
        # Подчищаем старые хэши для той же пары OS/ARCH.
        prefix = f"chroxy-core-{goos}-{goarch}-"
        for old in CORE_CACHE_DIR.glob(f"{prefix}*{ext}"):
            if old != cached:
                old.unlink(missing_ok=True)
    except Exception:
        tmp.unlink(missing_ok=True)
        raise
    return cached


def load_cyrillic_font(size: int, *, bold: bool = False):
    from PIL import ImageFont  # ty: ignore[import-not-found]

    candidates = (
        [
            "/System/Library/Fonts/Supplemental/Arial Bold.ttf",
            "/System/Library/Fonts/HelveticaNeue.ttc",
            "/System/Library/Fonts/SFNS.ttf",
            "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf",
            "/usr/share/fonts/truetype/liberation/LiberationSans-Bold.ttf",
        ]
        if bold
        else [
            "/System/Library/Fonts/Supplemental/Arial.ttf",
            "/System/Library/Fonts/HelveticaNeue.ttc",
            "/System/Library/Fonts/SFNS.ttf",
            "/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf",
            "/usr/share/fonts/truetype/liberation/LiberationSans-Regular.ttf",
        ]
    )
    for fp in candidates:
        if os.path.exists(fp):
            try:
                return ImageFont.truetype(fp, size)
            except OSError:
                pass
    return ImageFont.load_default()


def fill_vertical_gradient(img, c_top: tuple[int, int, int], c_bot: tuple[int, int, int]) -> None:
    """Быстрая заливка вертикальным градиентом через ImageDraw.line (в ~100× быстрее попиксельного цикла)."""
    from PIL import ImageDraw  # ty: ignore[import-not-found]

    w, h = img.size
    draw = ImageDraw.Draw(img)
    denom = float(max(h - 1, 1))
    for y in range(h):
        t = y / denom
        r = int(c_top[0] + (c_bot[0] - c_top[0]) * t)
        g = int(c_top[1] + (c_bot[1] - c_top[1]) * t)
        b = int(c_top[2] + (c_bot[2] - c_top[2]) * t)
        draw.line([(0, y), (w - 1, y)], fill=(r, g, b, 255))


def cached_asset_path(name: str, key_material: bytes) -> Path:
    ASSETS_CACHE_DIR.mkdir(parents=True, exist_ok=True)
    digest = sha256_bytes(key_material)[:16]
    stem, suffix = os.path.splitext(name)
    return ASSETS_CACHE_DIR / f"{stem}-{digest}{suffix}"


def ensure_quickstart_card(
    cache_name: str,
    cache_key: bytes,
    *,
    header_title: str,
    header_subtitle: str,
    steps: list[tuple[str, tuple[int, int, int, int], str, list[str]]],
    footer_text: str,
) -> Path:
    """Генерирует и кэширует 3-шаговую карточку быстрого старта (macOS / Windows)."""
    cached = cached_asset_path(cache_name, cache_key)
    if cached.is_file() and cached.stat().st_size > 0:
        return cached

    from PIL import Image, ImageDraw  # ty: ignore[import-not-found]

    w, h = 1200, 840
    img = Image.new("RGBA", (w, h))
    fill_vertical_gradient(img, (11, 18, 33), (22, 35, 62))

    draw = ImageDraw.Draw(img)
    f_title = load_cyrillic_font(40, bold=True)
    f_sub = load_cyrillic_font(22, bold=False)
    f_badge = load_cyrillic_font(24, bold=True)
    f_step_t = load_cyrillic_font(26, bold=True)
    f_step_b = load_cyrillic_font(20, bold=False)
    f_foot = load_cyrillic_font(18, bold=False)

    draw.text((70, 52), header_title, fill=(248, 250, 252, 255), font=f_title)
    draw.text((70, 106), header_subtitle, fill=(148, 163, 184, 240), font=f_sub)

    overlay = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    od = ImageDraw.Draw(overlay)
    y_cur = 172
    card_boxes = []
    for num, badge_col, title, lines in steps:
        card_h = 152 if len(lines) <= 2 else 178
        od.rounded_rectangle(
            [64, y_cur, w - 64, y_cur + card_h],
            radius=22,
            fill=(255, 255, 255, 20),
            outline=(148, 163, 184, 70),
            width=2,
        )
        card_boxes.append((y_cur, card_h, num, badge_col, title, lines))
        y_cur += card_h + 22
    img = Image.alpha_composite(img, overlay)
    draw = ImageDraw.Draw(img)

    for y_cur, _card_h, num, badge_col, title, lines in card_boxes:
        draw.ellipse([94, y_cur + 26, 146, y_cur + 78], fill=badge_col)
        nb = draw.textbbox((0, 0), num, font=f_badge)
        draw.text(
            (94 + (52 - (nb[2] - nb[0])) / 2, y_cur + 26 + (52 - (nb[3] - nb[1])) / 2 - 3),
            num,
            fill=(11, 18, 33, 255),
            font=f_badge,
        )
        draw.text((170, y_cur + 28), title, fill=(248, 250, 252, 255), font=f_step_t)
        ly = y_cur + 72
        for line in lines:
            draw.text((170, ly), line, fill=(203, 213, 225, 255), font=f_step_b)
            ly += 30

    draw.text((70, h - 56), footer_text, fill=(125, 211, 252, 230), font=f_foot)
    tmp_out = cached.with_suffix(".tmp.png")
    img.convert("RGB").save(tmp_out, "PNG")
    tmp_out.replace(cached)
    return cached


def check_sing_box_config(
    target_platform: str,
    srs_paths: dict[str, Path],
    *,
    spec: dict | None = None,
    sb_bin: Path | None = None,
    core_bin: Path | None = None,
) -> None:
    """Генерирует конфиги (smart/global/killswitch) через chroxy-core и проверяет sing-box check."""
    cfg_spec = spec or load_spec()
    resolved_sb = sb_bin or find_local_sing_box(cfg_spec)
    if not resolved_sb:
        print("Warning: local sing-box not found, skipping sing-box check.")
        return

    resolved_core = core_bin or ensure_host_chroxy_core()
    raw_sub = (SHARED_TESTS_DIR / "sub-clash.yaml").read_text(encoding="utf-8")
    direct_apps = ["mstsc.exe", "qbittorrent.exe"] if target_platform == "windows" else ["Telegram", "Transmission"]

    with tempfile.TemporaryDirectory(prefix=f"chroxy-{target_platform}-sbcheck-") as td:
        td_path = Path(td)
        rules_dir = td_path / "rules"
        rules_dir.mkdir()
        avail: list[str] = []
        for tag in cfg_spec["rule_set_order"]:
            if tag in srs_paths:
                shutil.copy2(srs_paths[tag], rules_dir / f"{tag}.srs")
                avail.append(tag)

        for preset_name in ("settings-smart.json", "settings-global.json", "settings-killswitch.json"):
            settings = json.loads((SHARED_TESTS_DIR / preset_name).read_text(encoding="utf-8"))
            req = {
                "platform": target_platform,
                "raw_subscription": raw_sub,
                "settings": settings,
                "lists": {
                    "direct_domains": ["gosuslugi.ru"],
                    "vpn_domains": ["example.org"],
                    "work_domains": ["corp.example.com"],
                    "ai_domains": [],
                    "direct_apps": direct_apps,
                },
                "rules_dir": str(rules_dir) if avail else "",
                "available_rules": avail,
                "cache_db_path": str(td_path / "cache.db"),
                "log_path": str(td_path / "sing-box.log"),
            }
            cfg_path = td_path / f"{target_platform}-{preset_name}"
            gen = subprocess.run(
                [str(resolved_core), "build-config", "--out", str(cfg_path)],
                input=json.dumps(req),
                capture_output=True,
                text=True,
                check=False,
            )
            assert gen.returncode == 0, (
                f"chroxy-core build-config ({target_platform}/{preset_name}) failed: {gen.stderr}"
            )
            res = subprocess.run(
                [str(resolved_sb), "check", "-c", str(cfg_path)], capture_output=True, text=True, check=False
            )
            assert res.returncode == 0, f"sing-box check ({target_platform}/{preset_name}) failed: {res.stderr}"
            assert "deprecated" not in (res.stdout + res.stderr).lower(), (
                f"Deprecated warning in {target_platform}/{preset_name}: {res.stderr}"
            )
    print(
        f"Real chroxy-core + {resolved_sb.name} ({target_platform}) check passed (smart + global + killswitch, rc=0)."
    )
