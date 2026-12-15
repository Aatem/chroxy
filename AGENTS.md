# Chroxy — автономный VPN-клиент (macOS + Windows)

Открытый кроссплатформенный клиент поверх `sing-box` с умной маршрутизацией, выделенными узлами для ИИ-сервисов, DNS/Firewall Kill-Switch, блокировкой рекламы и опциональным дополнительным IKEv2 VPN (внешние пресеты `work-preset.json`).

## Архитектура и SSOT

| Папка | Назначение | Стек / тесты |
|---|---|---|
| `shared/` | SSOT `spec.json` (версии, 5 ИИ-сервисов, 11 `.srs`, регулярки, `github_repo`), `lists/`, `assets/`, `certs/`, золотые фикстуры `tests/` | `python3 build/gen-spec.py [--check]` |
| `core/` | Единое кроссплатформенное ядро CLI `chroxy-core` (`parse-sub`, `load-sub`, `build-config`, `probe-ai`, `auto-pick-ai`, `pick-work`, `route-test`, `filter-top-nodes`, `clash-groups`, `sanitize-diag`, `ai-dns`, `humanize-error`, `profile-normalize`, `check-update`) | Go 1.27 (`CGO_ENABLED=0`), `go test -race ./...` |
| `mac/` | macOS 13+ Apple Silicon: SwiftPM (`Package.swift`: `ChroxyShared`, `chroxy-ctl`, `Chroxy`, `ChroxyTests`), SwiftUI UI + системные хуки (`launchd`, `PF`, `strongSwan`) | `swift test`, `swift build`, `swift format lint` |
| `win/` | Windows 10/11 amd64: PowerShell 5.1 + WPF GUI (`gui.ps1`, `xaml-layout.ps1`, `gui-worker.ps1`, `common.ps1`, системные хуки NRPT/Firewall/IKEv2) + тесты `tests/*.Tests.ps1` | `pwsh` AST + `PSScriptAnalyzer` + `Pester` |
| `build/` | Сборщики `build-mac.py`, `build-win.py`, релиз `release-chroxy.py`, общая библиотека `chroxy_build_lib.py`, генератор `gen-spec.py` | Python 3.9+, `ruff`, `ty` |

## Критические правила

- **Чистый Open-Source контур:** в репозитории запрещены приватные ключи, токены, личные IP, корпоративные хосты и пароли (`CHROXY_FORBIDDEN_LITERALS_FILE` поддерживается в `chroxy_build_lib.py` и `gitleaks`).
- **Единый источник констант:** версии, списки AI-доменов/CIDR, URL `.srs`, регулярки и `github_repo` править только в `shared/spec.json`, затем запускать `python3 build/gen-spec.py`.
- **Общая бизнес-логика — в `core/`:** парсинг подписок, генерация `sing-box.json`, AI-пробы, IKEv2-подбор, `route-test`, `humanize-error`, нормализация профилей и проверка обновлений реализуются один раз на Go и вызываются из Swift и PowerShell.
- **Совместимость Windows PS 5.1:** в `win/scripts/*.ps1` запрещены конструкции PS 7 (`-AsHashtable`, `??`, `&&`, `||`). Кодировка исходников в Git — UTF-8 LF (BOM/CRLF делаются только в staging при сборке). Каждый `$window.FindName('...')` в `gui*.ps1` обязан иметь соответствующий `x:Name` в `xaml-layout.ps1`.
- **macOS 13+ переносимость:** все 6 бинарников в `Chroxy.app` (`Chroxy`, `chroxy-ctl`, `chroxy-core`, `sing-box`, `charon`, `swanctl`) должны быть `arm64`, `minos <= 13.0` и линковаться только с `/usr/lib/` и `/System/Library/`.

## Быстрые команды

```sh
just sync             # Синхронизировать производные файлы из shared/spec.json
just check            # Полная параллельная проверка (Go + Swift + PS + Python + gitleaks)
just test-chroxy      # Быстрые тесты Chroxy (core + mac + win + линтеры)
just build-mac-fast   # Быстрая сборка dist/Chroxy.app без DMG
just build-mac        # Полная сборка dist/Chroxy.dmg
just build-win-fast   # Валидация + быстрая упаковка ZIP/EXE
just build-win        # Полная офлайн-сборка Chroxy-Windows.zip и Chroxy-Setup.exe
just release          # Пакетный релиз macOS + Windows + SHA256SUMS.txt
```
