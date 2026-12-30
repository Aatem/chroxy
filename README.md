# Chroxy v1.3

Автономный split-tunnel VPN-клиент для **macOS (Apple Silicon)** и **Windows 10/11** на базе [`sing-box`](https://github.com/SagerNet/sing-box) (`1.14.12`) и общего Go-ядра `chroxy-core`.

Chroxy работает в фоне после однократной настройки и автоматически разделяет трафик:
1. **Напрямую** — российские сервисы (`ru-only`), банки, Госуслуги, локальная сеть, заданные домены и программы (`direct-apps.txt`).
2. **Через подписку VPN** — заблокированные сайты (`ru-blocked-all`), YouTube, Telegram, Meta, Discord, X, Spotify, ИИ-сервисы и ваши списки.
3. **ИИ-сервисы отдельно (опционально)** — выделенные узлы и жёсткий **Kill-Switch** (DNS + Firewall) для Claude, ChatGPT, Gemini / Antigravity, Cursor и Perplexity.
4. **Дополнительный IKEv2 VPN (опционально)** — второй split-tunnel туннель `Chroxy-Work` для любой частной или корпоративной IPv4-подсети (например, `10.10.0.0/16`) параллельно с основным VPN. По умолчанию отключён.

---

## Установка (GitHub Releases)

Скачайте готовую сборку со страницы [**Releases**](https://github.com/Aatem/chroxy/releases/latest):

- **macOS (Apple Silicon):** [`Chroxy.dmg`](https://github.com/Aatem/chroxy/releases/latest/download/Chroxy.dmg) — перетащите `Chroxy.app` в «Программы». Если macOS покажет предупреждение неподписанного приложения, выберите «Открыть в любом случае» в *Системные настройки → Конфиденциальность и безопасность*. Подробнее: [mac/README.md](mac/README.md).
- **Windows 10 / 11:** [`Chroxy-Setup.exe`](https://github.com/Aatem/chroxy/releases/latest/download/Chroxy-Setup.exe) (единый установщик) или [`Chroxy-Windows.zip`](https://github.com/Aatem/chroxy/releases/latest/download/Chroxy-Windows.zip) (портативный архив). Подробнее: [win/README.md](win/README.md).

Проверка обновлений встроена прямо в приложение (шапка окна + баннер при выходе нового релиза на GitHub). Контрольные суммы всех артефактов публикуются в `SHA256SUMS.txt`.

---

## Быстрая настройка и пресет `work-preset.json`

1. Введите **ссылку подписки VPN** (`vless://`, `trojan://`, `ss://`, `hy2://`, Clash YAML или base64/JSON-подписку).\*
2. При необходимости включите **Дополнительный IKEv2 VPN**:
   - укажите **IPv4-подсеть (CIDR)** (например, `10.10.0.0/16`), логин/пароль и адрес сервера IKEv2 (или список серверов через запятую с автоподбором по UDP 500 и необязательным проверочным хостом);
   - либо нажмите **«Импорт»** на вкладке «Списки» и загрузите заранее подготовленный JSON-пресет `work-preset.json` (без паролей и вашей подписки):

```json
{
  "format": "chroxy-profile",
  "version": 1,
  "is_template": true,
  "settings": {
    "work_vpn_enabled": true,
    "work_vpn_auto_host": true,
    "work_vpn_host": "vpn1.example.com",
    "work_vpn_pool": ["vpn1.example.com", "vpn2.example.com"],
    "work_vpn_subnet": "10.10.0.0/16",
    "work_vpn_check_host": "intranet.example.com",
    "ai_dedicated_enabled": true,
    "ai_killswitch_enabled": false,
    "ads_block_enabled": false,
    "global_vpn_mode": false
  },
  "lists": {
    "work": ["corp.example.com", "portal.example.org"]
  }
}
```

> В открытый репозиторий включена **изоляция публичной кодовой базы**: личные и корпоративные адреса не хранятся в исходниках, а передаются только через импорт профиля / настройки пользователя или локальный файл `CHROXY_FORBIDDEN_LITERALS_FILE`.

---

## Архитектура репозитория

- [`shared/spec.json`](shared/spec.json) — единый источник истины (SSOT) для версий, тегов outbound, ИИ-сервисов, CIDR Kill-Switch и подсказок UI. Синхронизируется скриптом [`build/gen-spec.py`](build/gen-spec.py).
- [`core/`](core/) — Go-модуль `chroxy-core` (парсер подписок, генерация конфигов `sing-box`, маршрутизация доменов, пинг пула IKEv2, санитайзер отчётов, `check-update` через GitHub Releases API).
- [`mac/`](mac/) — нативный клиент macOS (SwiftPM + SwiftUI + AppKit/MenuBar + strongSwan/charon + LaunchDaemons).
- [`win/`](win/) — клиент Windows 10/11 (PowerShell 5.1 + WPF Fluent 2 + Win32 `ChroxyRasDialer` + Scheduled Tasks).
- [`build/`](build/) — Python-сборщики `Chroxy.dmg`, `Chroxy-Windows.zip` и `Chroxy-Setup.exe` (NSIS).

---

## Разработка и тесты

Требования: Go 1.27.5+, Python 3.11+, [`just`](https://github.com/casey/just), PowerShell 7 (`pwsh`) + Pester + PSScriptAnalyzer, для сборки DMG — macOS + Xcode Command Line Tools (`swift`), для `.exe` — `makensis`.

```bash
just sync          # синхронизировать производные spec-файлы из shared/spec.json
just check         # параллельная проверка: lint, sync, Go, Swift, Pester, gitleaks
just test-chroxy   # быстрые тесты Go + Swift + PowerShell
just release       # полная сборка macOS + Windows + SHA256SUMS.txt в dist/
```

---

## Безопасность

Подробности по приватному репорту уязвимостей и политике обезличивания диагностических отчётов см. в [SECURITY.md](SECURITY.md).

---

\* Если у вас ещё нет подписки VPN, её можно оформить в [BulbaVPN (Telegram)](https://telegram.me/bulba_vpn_bot/app?startapp=ref_jqgu3vr4).
