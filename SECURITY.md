# Политика безопасности

## Приватность и конфиденциальные данные

Chroxy спроектирован для локальной работы без телеметрии:
- Ссылки подписок, пароли IKEv2 (Keychain на macOS / DPAPI LocalMachine на Windows), ключи Clash API и прямые URI узлов не записываются в диагностические отчёты (`chroxy-core sanitize-diag`).
- При экспорте шаблона профиля (`profile-normalize --template`) ссылка подписки, локальный секрет и привязки к персональным узлам очищаются автоматически.
- В публичном репозитории не хранятся корпоративные домены, частные IP-адреса и учётные данные (`build/chroxy_build_lib.py` + `gitleaks`).

## Сообщение об уязвимостях

Если вы обнаружили проблему безопасности в Chroxy (утечку трафика при Kill-Switch, ошибку повышения привилегий, утечку секретов в логах или скриптах установки):

1. **Не публикуйте** эксплойт или чувствительные детали в публичных GitHub Issues.
2. Отправьте приватное сообщение через [GitHub Security Advisories](https://github.com/Aatem/chroxy/security/advisories/new).
3. Укажите версию Chroxy, ОС (macOS или Windows), шаги воспроизведения и, по возможности, обезличенный отчёт диагностики.

Мы подтвердим получение отчёта и подготовим исправление в ближайшем релизе.

## Code Signing & Release Verification

- **Build & signing policy (SignPath Foundation):** Windows release artifacts (`Chroxy-Windows.zip`, `Chroxy-Setup.exe`) are intended to be built exclusively on GitHub-hosted runners via `.github/workflows/release.yml`. Source changes, workflow edits, and releases are reviewed and approved by the repository maintainer (`Aatem`).
- **Release verification:** Published GitHub Releases include `SHA256SUMS.txt` and SLSA build provenance attestations (`actions/attest-build-provenance`). Verify downloaded binaries with `sha256sum -c SHA256SUMS.txt` and `gh attestation verify <file> --owner Aatem`.
- **macOS signing status:** `Chroxy.dmg` is currently ad-hoc signed without Apple Developer ID notarization. Users may need to allow the application via macOS Gatekeeper settings on first launch.
