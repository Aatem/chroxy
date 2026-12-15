#!/usr/bin/env python3
"""Генератор производных файлов из SSOT shared/spec.json.

Обновляет:
- shared/lists/ai-domains.txt
- mac/src/Shared/GeneratedSpec.swift
- win/scripts/generated-spec.ps1
- core/spec.json (копия для go:embed)

Использование:
    python3 build/gen-spec.py [--check]
"""

from __future__ import annotations

import argparse
import ipaddress
import json
import sys
from pathlib import Path

CHROXY_ROOT = Path(__file__).resolve().parents[1]
SPEC_PATH = CHROXY_ROOT / "shared" / "spec.json"


def _swift_str(value: str) -> str:
    escaped = value.replace("\\", "\\\\").replace('"', '\\"').replace("\r", "\\r").replace("\n", "\\n")
    return f'"{escaped}"'


def _ps_str(value: str) -> str:
    if "\n" not in value:
        return "'" + value.replace("'", "''") + "'"
    parts = ["'" + part.replace("'", "''") + "'" for part in value.split("\n")]
    return "(" + ' + "`n" + '.join(parts) + ")"


def render_ai_domains_txt(spec: dict) -> str:
    lines = [
        "# Домены ИИ-сервисов (сгенерировано из shared/spec.json — не править вручную).",
        "# Направляются через отдельный стабильный узел (если включён в настройках)",
        "# или через общий VPN. При включённом Kill-Switch блокируются вне туннеля.",
        "# После редактирования этого файла нажмите «Обновить подписку».",
        "",
    ]
    headers = {
        "claude": "# Claude / Anthropic",
        "chatgpt": "# OpenAI / ChatGPT",
        "gemini": "# Google Gemini / Antigravity",
        "cursor": "# Cursor",
        "perplexity": "# Perplexity",
    }
    for idx, svc in enumerate(spec["ai_services"]):
        if idx > 0:
            lines.append("")
        lines.append(headers.get(svc["id"], f"# {svc['label']}"))
        lines.extend(svc["domains"])
    return "\n".join(lines) + "\n"


def render_swift_spec(spec: dict) -> str:
    pool = spec.get("work_vpn_pool", [])
    lines = [
        "// Автогенерация из shared/spec.json (python3 build/gen-spec.py).",
        "// Не редактируйте этот файл вручную.",
        "import Foundation",
        "",
        "enum ChroxySpec {",
        f"    static let appName = {_swift_str(spec['app_name'])}",
        f"    static let appVersion = {_swift_str(spec['app_version'])}",
        f"    static let singBoxVersion = {_swift_str(spec['sing_box_version'])}",
        f"    static let githubRepo = {_swift_str(spec.get('github_repo', 'Aatem/chroxy'))}",
        f"    static let subscriptionReferralUrl = {_swift_str(spec['subscription_referral_url'])}",
        f"    static let workVpnHostDefault = {_swift_str(spec['work_vpn_host_default'])}",
        f"    static let workVpnSubnet = {_swift_str(spec['work_vpn_subnet'])}",
        f"    static let workVpnCheckHostDefault = {_swift_str(spec.get('work_vpn_check_host_default', ''))}",
    ]
    if pool:
        lines.append("    static let workVpnPool: [String] = [")
        for host in pool:
            lines.append(f"        {_swift_str(host)},")
        lines.append("    ]")
    else:
        lines.append("    static let workVpnPool: [String] = []")
    lines.append("    static let aiBlockedCidrsV4: [String] = [")
    for cidr in spec["ai_blocked_cidrs_v4"]:
        lines.append(f"        {_swift_str(cidr)},")
    lines.append("    ]")
    lines.append("    static let aiBlockedCidrsV6: [String] = [")
    for cidr in spec["ai_blocked_cidrs_v6"]:
        lines.append(f"        {_swift_str(cidr)},")
    lines.append("    ]")
    lines.append("    static let ruleSetOrder: [String] = [")
    for tag in spec["rule_set_order"]:
        lines.append(f"        {_swift_str(tag)},")
    lines.append("    ]")
    lines.append("    static let ruleSetSources: [String: String] = [")
    for tag in spec["rule_set_order"]:
        lines.append(f"        {_swift_str(tag)}: {_swift_str(spec['rule_set_sources'][tag])},")
    lines.append("    ]")
    lines.append("")
    lines.append("    static let aiServices: [MacVPNConst.AiServiceDef] = [")
    for svc in spec["ai_services"]:
        doms = ", ".join(_swift_str(d) for d in svc["domains"])
        v4 = ", ".join(_swift_str(c) for c in svc["cidrs_v4"])
        v6 = ", ".join(_swift_str(c) for c in svc["cidrs_v6"])
        lines.extend(
            [
                "        MacVPNConst.AiServiceDef(",
                f"            id: {_swift_str(svc['id'])},",
                f"            label: {_swift_str(svc['label'])},",
                f"            selectorTag: {_swift_str(svc['selector_tag'])},",
                f"            domains: [{doms}],",
                f"            cidrsV4: [{v4}],",
                f"            cidrsV6: [{v6}]",
                "        ),",
            ]
        )
    lines.append("    ]")
    lines.append("")
    lines.append("    static let uiHints: [String: MacVPNConst.UiHintDef] = [")
    for key, hint in spec["ui_hints"].items():
        lines.append(
            f"        {_swift_str(key)}: MacVPNConst.UiHintDef(title: {_swift_str(hint['title'])}, body: {_swift_str(hint['body'])}),"
        )
    lines.append("    ]")
    lines.append("}")
    return "\n".join(lines) + "\n"


def render_ps_spec(spec: dict) -> str:
    win_dl = spec["windows_downloads"]
    pool = spec.get("work_vpn_pool", [])
    lines = [
        "# Автогенерация из shared/spec.json (python3 build/gen-spec.py).",
        "# Не редактируйте этот файл вручную.",
        "",
        f"$script:WinVpnVersion = {_ps_str(spec['app_version'])}",
        f"$script:SingBoxVersion = {_ps_str(spec['sing_box_version'])}",
        f"$script:GithubRepo = {_ps_str(spec.get('github_repo', 'Aatem/chroxy'))}",
        f"$script:SubscriptionReferralUrl = {_ps_str(spec['subscription_referral_url'])}",
        f"$script:WorkVpnHost = {_ps_str(spec['work_vpn_host_default'])}",
        f"$script:WorkVpnSubnet = {_ps_str(spec['work_vpn_subnet'])}",
        f"$script:WorkVpnCheckHost = {_ps_str(spec.get('work_vpn_check_host_default', ''))}",
    ]
    if pool:
        lines.extend(
            [
                "$script:WorkVpnPool = @(",
                "    " + ", ".join(_ps_str(h) for h in pool),
                ")",
            ]
        )
    else:
        lines.append("$script:WorkVpnPool = @()")
    lines.extend(
        [
            "$script:AiBlockedCidrsV4 = @(" + ", ".join(_ps_str(c) for c in spec["ai_blocked_cidrs_v4"]) + ")",
            "$script:AiBlockedCidrsV6 = @(" + ", ".join(_ps_str(c) for c in spec["ai_blocked_cidrs_v6"]) + ")",
            "$script:SingBoxDownloads = @{",
            "    'amd64' = @{",
            f"        Url    = {_ps_str(win_dl['sing_box_amd64']['url'])}",
            f"        Sha256 = {_ps_str(win_dl['sing_box_amd64']['sha256'])}",
            "    }",
            "    'arm64' = @{",
            f"        Url    = {_ps_str(win_dl['sing_box_arm64']['url'])}",
            f"        Sha256 = {_ps_str(win_dl['sing_box_arm64']['sha256'])}",
            "    }",
            "}",
            f"$script:WintunUrl = {_ps_str(win_dl['wintun']['url'])}",
            f"$script:WintunZipSha256 = {_ps_str(win_dl['wintun']['sha256'])}",
            "$script:AiServices = @(",
        ]
    )
    for idx, svc in enumerate(spec["ai_services"]):
        doms = ", ".join(_ps_str(d) for d in svc["domains"])
        v4 = ", ".join(_ps_str(c) for c in svc["cidrs_v4"])
        v6 = ", ".join(_ps_str(c) for c in svc["cidrs_v6"])
        comma = "," if idx + 1 < len(spec["ai_services"]) else ""
        lines.extend(
            [
                "    @{",
                f"        Id          = {_ps_str(svc['id'])}",
                f"        Label       = {_ps_str(svc['label'])}",
                f"        SelectorTag = {_ps_str(svc['selector_tag'])}",
                f"        Domains     = @({doms})",
                f"        CidrsV4     = @({v4})",
                f"        CidrsV6     = @({v6})",
                f"    }}{comma}",
            ]
        )
    lines.append(")")
    lines.append("$script:RuleSetSources = [ordered]@{")
    for tag in spec["rule_set_order"]:
        lines.append(f"    {_ps_str(tag):<16} = {_ps_str(spec['rule_set_sources'][tag])}")
    lines.append("}")
    lines.append("$script:UiHints = [ordered]@{")
    for key, hint in spec["ui_hints"].items():
        lines.append(f"    {_ps_str(key)} = @{{ Title = {_ps_str(hint['title'])}; Body = {_ps_str(hint['body'])} }}")
    lines.append("}")
    return "\n".join(lines) + "\n"


def validate_spec(spec: dict) -> list[str]:
    """Проверяет целостность SSOT spec.json (валидность CIDR, отсутствие пересечений между сервисами)."""
    errors: list[str] = []
    seen_v4: list[tuple[str, ipaddress.IPv4Network]] = []
    seen_v6: list[tuple[str, ipaddress.IPv6Network]] = []
    union_v4: set[str] = set()
    union_v6: set[str] = set()
    seen_domains: dict[str, str] = {}

    for svc in spec.get("ai_services", []):
        svc_id = str(svc.get("id", "<unknown>"))
        for dom in svc.get("domains", []):
            low = dom.strip().lower()
            if low in seen_domains:
                errors.append(f"дубликат домена {low!r} в сервисах {seen_domains[low]!r} и {svc_id!r}")
            else:
                seen_domains[low] = svc_id

        for raw in svc.get("cidrs_v4", []):
            try:
                net4 = ipaddress.IPv4Network(raw, strict=False)
            except ValueError as exc:
                errors.append(f"невалидный IPv4 CIDR {raw!r} в сервисе {svc_id!r}: {exc}")
                continue
            for other_id, other_net in seen_v4:
                if other_id != svc_id and net4.overlaps(other_net):
                    errors.append(f"пересечение IPv4 CIDR между {other_id!r} ({other_net}) и {svc_id!r} ({net4})")
            seen_v4.append((svc_id, net4))
            union_v4.add(str(net4))

        for raw in svc.get("cidrs_v6", []):
            try:
                net6 = ipaddress.IPv6Network(raw, strict=False)
            except ValueError as exc:
                errors.append(f"невалидный IPv6 CIDR {raw!r} в сервисе {svc_id!r}: {exc}")
                continue
            for other_id, other_net in seen_v6:
                if other_id != svc_id and net6.overlaps(other_net):
                    errors.append(f"пересечение IPv6 CIDR между {other_id!r} ({other_net}) и {svc_id!r} ({net6})")
            seen_v6.append((svc_id, net6))
            union_v6.add(str(net6))

    top_v4: set[str] = set()
    for raw in spec.get("ai_blocked_cidrs_v4", []):
        try:
            top_v4.add(str(ipaddress.IPv4Network(raw, strict=False)))
        except ValueError as exc:
            errors.append(f"невалидный IPv4 CIDR в ai_blocked_cidrs_v4 ({raw!r}): {exc}")
    if top_v4 != union_v4:
        errors.append(
            f"ai_blocked_cidrs_v4 ({sorted(top_v4)}) не совпадает с объединением сервисов ({sorted(union_v4)})"
        )

    top_v6: set[str] = set()
    for raw in spec.get("ai_blocked_cidrs_v6", []):
        try:
            top_v6.add(str(ipaddress.IPv6Network(raw, strict=False)))
        except ValueError as exc:
            errors.append(f"невалидный IPv6 CIDR в ai_blocked_cidrs_v6 ({raw!r}): {exc}")
    if top_v6 != union_v6:
        errors.append(
            f"ai_blocked_cidrs_v6 ({sorted(top_v6)}) не совпадает с объединением сервисов ({sorted(union_v6)})"
        )

    ui_hints = spec.get("ui_hints")
    if not isinstance(ui_hints, dict) or not ui_hints:
        errors.append("ui_hints должен быть непустым объектом")
    else:
        for key, val in ui_hints.items():
            if not isinstance(val, dict):
                errors.append(f"ui_hints[{key!r}] должен быть объектом {{title, body}}")
                continue
            if not isinstance(val.get("title"), str) or not val["title"].strip():
                errors.append(f"ui_hints[{key!r}].title должен быть непустой строкой")
            if not isinstance(val.get("body"), str) or not val["body"].strip():
                errors.append(f"ui_hints[{key!r}].body должен быть непустой строкой")

    return errors


def main() -> int:
    parser = argparse.ArgumentParser(description="Генерация/проверка производных файлов Chroxy из spec.json.")
    parser.add_argument("--check", action="store_true", help="Только проверить синхронность без записи")
    args = parser.parse_args()

    raw_spec = SPEC_PATH.read_text(encoding="utf-8")
    spec = json.loads(raw_spec)

    spec_errors = validate_spec(spec)
    if spec_errors:
        for err in spec_errors:
            print(f"✗ Ошибка spec.json: {err}", file=sys.stderr)
        return 1

    targets: list[tuple[Path, str]] = [
        (CHROXY_ROOT / "shared" / "lists" / "ai-domains.txt", render_ai_domains_txt(spec)),
        (CHROXY_ROOT / "mac" / "src" / "Shared" / "GeneratedSpec.swift", render_swift_spec(spec)),
        (CHROXY_ROOT / "win" / "scripts" / "generated-spec.ps1", render_ps_spec(spec)),
        (CHROXY_ROOT / "core" / "spec.json", raw_spec),
    ]

    drifted: list[Path] = []
    for path, content in targets:
        existing = path.read_text(encoding="utf-8") if path.is_file() else None
        if existing != content:
            drifted.append(path)
            if not args.check:
                path.parent.mkdir(parents=True, exist_ok=True)
                path.write_bytes(content.encode("utf-8"))

    if args.check:
        if drifted:
            for p in drifted:
                print(f"✗ Рассинхрон с shared/spec.json: {p.relative_to(CHROXY_ROOT)}", file=sys.stderr)
            return 1
        print(f"✓ Все {len(targets)} файла(ов) синхронизированы с shared/spec.json")
        return 0

    print(f"✓ Обновлено файлов из shared/spec.json: {len(drifted)}/{len(targets)}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
