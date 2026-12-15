import SwiftUI
import AppKit
import UniformTypeIdentifiers
import ChroxyShared

extension AppViewModel {
    private static func fetchDiagnostics() throws -> DiagnosticsReport {
        let out = try PrivilegeRunner.runCtl(["check", NSHomeDirectory()], timeoutSec: 35)
        return try JSONDecoder().decode(DiagnosticsReport.self, from: Data(out.utf8))
    }

    func runCheck(label: String = "Проверяем каналы...", syncForm: Bool = true) {
        guard !isBusy else { return }
        isBusy = true
        progressLabel = label
        appendLog("Запущена проверка работы Chroxy...")

        DispatchQueue.global(qos: .userInitiated).async {
            do {
                let diag = try Self.fetchDiagnostics()
                DispatchQueue.main.async {
                    self.applyDiagnostics(diag, syncSettingsForm: syncForm)
                    self.appendLog("Проверка завершена.")
                    self.isBusy = false
                    self.progressLabel = "Готово"
                }
            } catch {
                self.handleUiError(error, openCheckAndLog: true)
            }
        }
    }

    func checkForUpdates(silent: Bool) {
        guard !isCheckingUpdate else { return }
        isCheckingUpdate = true
        if !silent {
            progressLabel = "Проверяем обновления на GitHub..."
        }
        DispatchQueue.global(qos: .utility).async {
            let res = CoreBridge.checkUpdate(platform: "macos", timeoutMs: silent ? 5000 : 8000)
            DispatchQueue.main.async {
                self.isCheckingUpdate = false
                if !silent {
                    self.progressLabel = "Готово"
                }
                if let res {
                    if res.update_available {
                        self.availableUpdate = res
                        self.dismissedUpdateBanner = false
                        self.appendLog("Доступно обновление Chroxy v\(res.latest_version) (\(res.release_url)).")
                    } else if !silent {
                        self.showMessage("Обновления Chroxy", "У вас установлена актуальная версия v\(MacVPNConst.appVersion).")
                    }
                } else if !silent {
                    self.showMessage("Обновления Chroxy", "Не удалось проверить обновления. Попробуйте позже или откройте GitHub Releases.")
                }
            }
        }
    }

    func pickBestWorkHost() {
        let user = workUser.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !user.isEmpty && (!workPass.isEmpty || hasSavedPass) else {
            workHostInfo = "Введите логин и пароль IKEv2 VPN перед подбором сервера."
            workHostInfoIsOk = false
            showMessage(
                "Chroxy — Подбор сервера",
                "Сначала введите логин и пароль дополнительного VPN.\n\nПодбор проверяет реальное подключение по IKEv2 и выбирает рабочий узел автоматически.")
            return
        }
        var pool = MacVPNHelpers.parseHostPool(workPoolText)
        let normSingle = MacVPNHelpers.normalizeHost(workHost)
        if pool.isEmpty && MacVPNHelpers.isValidHostOrIP(normSingle) {
            pool = [normSingle]
        }
        guard !pool.isEmpty else {
            workHostInfo = "Укажите адрес сервера или пул серверов (через запятую)."
            workHostInfoIsOk = false
            return
        }
        let normSubnet = MacVPNHelpers.normalizeIPv4CIDR(workSubnet)
        guard !normSubnet.isEmpty else {
            workHostInfo = "Укажите подсеть в формате CIDR (например, 10.10.0.0/16)."
            workHostInfoIsOk = false
            return
        }
        guard !isBusy else { return }
        isBusy = true
        progressLabel = "Проверяем серверы IKEv2 с вашими данными..."
        appendLog("Ищем доступный сервер IKEv2 из пула (\(pool.count))...")

        let pass = workPass
        let bundleResDir = Bundle.main.resourcePath ?? ""
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                let req = PickWorkAuthRequest(
                    username: user,
                    password: pass,
                    bundle_resources_dir: bundleResDir,
                    work_vpn_host: normSingle,
                    work_vpn_pool: pool,
                    work_vpn_subnet: normSubnet
                )
                let res = try PrivilegeRunner.runPickWorkLiveAsAdmin(req)
                DispatchQueue.main.async {
                    if !res.tried_hosts.isEmpty {
                        self.appendLog("Проверены узлы IKEv2: \(res.tried_hosts.joined(separator: ", "))")
                    }
                    if let best = res.best_host {
                        self.workHost = best
                        let rttPart = res.best_rtt_ms > 0 ? " (\(res.best_rtt_ms) мс)" : ""
                        let saveHint = self.isInstalled ? " · нажмите «Сохранить и применить»" : ""
                        self.workHostInfo = "Проверено (IKEv2): \(best)\(rttPart)\(saveHint)"
                        self.workHostInfoIsOk = true
                        self.appendLog("Подобран IKEv2-сервер: \(best)\(rttPart)")
                    } else {
                        let msg = res.error ?? "Ни один сервер из указанного пула не принял IKEv2-подключение."
                        self.workHostInfo = msg
                        self.workHostInfoIsOk = false
                        self.appendLog("Подбор сервера не удался: \(msg)")
                    }
                    self.isBusy = false
                    self.progressLabel = "Готово"
                }
            } catch {
                let msg = MacVPNHelpers.humanizeError(error)
                DispatchQueue.main.async {
                    if msg == "Действие отменено пользователем." {
                        self.appendLog("Отменено пользователем.")
                    } else {
                        self.workHostInfo = msg
                        self.workHostInfoIsOk = false
                        self.appendLog("Ошибка подбора сервера: \(msg)")
                    }
                    self.isBusy = false
                    self.progressLabel = "Готово"
                }
            }
        }
    }

    func loadSubNodes(silent: Bool = false) {
        let sub = subUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        if sub.isEmpty && hasSavedSub {
            let count = loadCachedSubNodes()
            if count > 0 {
                if !silent {
                    appendLog("Загружено узлов из кэша подписки: \(count)")
                }
                return
            }
        }
        guard sub.hasPrefix("http://") || sub.hasPrefix("https://"), !sub.contains(" ") else {
            if !silent {
                showMessage("Chroxy", "Сначала вставьте корректную ссылку подписки VPN (начинается с http:// или https://).")
            }
            return
        }
        if silent && sub == lastLoadedSubUrl && !loadedSubNodes.isEmpty {
            return
        }
        guard !isLoadingSubNodes && !isBusy else { return }
        isLoadingSubNodes = true
        if !silent {
            progressLabel = "Загружаем и пингуем узлы подписки..."
        }

        DispatchQueue.global(qos: .userInitiated).async {
            do {
                let out = try PrivilegeRunner.runCtl(["load-sub", sub], timeoutSec: 35)
                let parsed = try JSONDecoder().decode(SubNodesResponse.self, from: Data(out.utf8))
                let entries = parsed.nodes ?? parsed.tags.map { SubNodeEntry(tag: $0, delay_ms: nil) }
                let pingedCount = entries.filter { ($0.delay_ms ?? 0) > 0 }.count
                DispatchQueue.main.async {
                    self.loadedSubNodeEntries = entries
                    self.loadedSubNodes = entries.map(\.tag)
                    self.lastLoadedSubUrl = sub
                    if pingedCount > 0 {
                        self.appendLog("Загружено узлов: \(entries.count) (ответили по пингу: \(pingedCount), отсортированы по скорости)")
                    } else {
                        self.appendLog("Загружено узлов из подписки: \(entries.count)")
                    }
                    self.isLoadingSubNodes = false
                    if !silent {
                        self.progressLabel = "Готово"
                    }
                }
            } catch {
                let msg = MacVPNHelpers.humanizeError(error)
                DispatchQueue.main.async {
                    self.appendLog("Ошибка загрузки узлов: \(msg)")
                    self.isLoadingSubNodes = false
                    if !silent {
                        self.progressLabel = "Готово"
                        self.showMessage("Chroxy — Ошибка", msg)
                    }
                }
            }
        }
    }

    func installOrSave() {
        let sub = subUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        if sub.isEmpty {
            if !hasSavedSub {
                showMessage("Chroxy", "Введите корректную ссылку подписки (начинается с http:// или https://).")
                return
            }
        } else if !(sub.hasPrefix("http://") || sub.hasPrefix("https://")) || sub.contains(" ") {
            showMessage("Chroxy", "Введите корректную ссылку подписки (начинается с http:// или https://).")
            return
        }

        var normPool = MacVPNHelpers.parseHostPool(workPoolText)
        let normHost = MacVPNHelpers.normalizeHost(workHost)
        let normSubnet = MacVPNHelpers.normalizeIPv4CIDR(workSubnet)
        let normCheckHost = MacVPNHelpers.normalizeHost(workCheckHost)
        let u = workUser.trimmingCharacters(in: .whitespacesAndNewlines)
        if workEnabled {
            if normSubnet.isEmpty {
                showMessage("Chroxy", "Введите подсеть в формате CIDR (например, 10.10.0.0/16).")
                return
            }
            if workAutoHost {
                if normPool.isEmpty && MacVPNHelpers.isValidHostOrIP(normHost) {
                    normPool = [normHost]
                }
                if normPool.isEmpty {
                    showMessage("Chroxy", "Укажите пул серверов (через запятую, например vpn1.example.com, vpn2.example.com).")
                    return
                }
            } else if !MacVPNHelpers.isValidHostOrIP(normHost) {
                showMessage("Chroxy", "Введите корректный адрес сервера дополнительного VPN (домен или IPv4, например vpn.example.com).")
                return
            }
            if !normCheckHost.isEmpty && !MacVPNHelpers.isValidHostOrIP(normCheckHost) {
                showMessage("Chroxy", "Укажите корректный проверочный хост (домен или IPv4) либо оставьте поле пустым.")
                return
            }
            if u.isEmpty {
                showMessage("Chroxy", "Введите логин дополнительного VPN или снимите галочку.")
                return
            }
            if workPass.isEmpty && !hasSavedPass {
                showMessage("Chroxy", "Введите пароль дополнительного VPN.")
                return
            }
        }
        var aiServicesReq: [String: AiServiceConfig] = [:]
        for svc in MacVPNConst.aiServices {
            let isAuto = aiServiceAuto[svc.id] ?? true
            let nodeVal = (aiServiceNode[svc.id] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let hasSaved = aiServiceSavedLink[svc.id] ?? false
            if aiDedicated && !isAuto && nodeVal.isEmpty && !hasSaved {
                showMessage(
                    "Chroxy",
                    "Для \(svc.label) снята галочка «Автоузел» — выберите узел из подписки или вставьте ссылку (vless://, trojan://, ss://, hy2://)."
                )
                return
            }
            aiServicesReq[svc.id] = AiServiceConfig(
                auto: isAuto,
                node: nodeVal,
                has_saved_link: nil,
                killswitch: aiServiceKillSwitch[svc.id] ?? false
            )
        }

        guard !isBusy else { return }
        isBusy = true
        workHostInfo = ""
        progressLabel = "Применяем настройки Chroxy..."
        appendLog("Начинаем настройку Chroxy...")

        let req = InstallRequest(
            sub_url: sub,
            keep_saved_sub: sub.isEmpty && hasSavedSub,
            work_vpn_enabled: workEnabled,
            work_vpn_auto_host: workAutoHost,
            work_vpn_host: normHost,
            work_vpn_pool: normPool.isEmpty ? nil : normPool,
            work_vpn_subnet: normSubnet.isEmpty ? nil : normSubnet,
            work_vpn_check_host: normCheckHost.isEmpty ? nil : normCheckHost,
            work_user: u,
            work_pass: workPass,
            keep_saved_pass: hasSavedPass,
            ai_dedicated_enabled: aiDedicated,
            ai_node: aiNode.trimmingCharacters(in: .whitespacesAndNewlines),
            ai_services: aiServicesReq,
            ai_killswitch_enabled: aiKillSwitch,
            tray_enabled: trayEnabled,
            ads_block_enabled: adsBlock,
            console_user: NSUserName(),
            bundle_resources_dir: PrivilegeRunner.resourcesDir,
            global_vpn_mode: globalVpnMode
        )

        DispatchQueue.global(qos: .userInitiated).async {
            do {
                try PrivilegeRunner.runInstallAsAdmin(req)
                DispatchQueue.main.async {
                    self.progressLabel = "Проверяем и подбираем чистые узлы для всех ИИ..."
                }
                if let pickOut = try? PrivilegeRunner.runCtl(["auto-pick-all-ai", "25"], timeoutSec: 40),
                    let pickRes = try? JSONDecoder().decode(AutoPickAllAiResult.self, from: Data(pickOut.utf8))
                {
                    DispatchQueue.main.async {
                        self.appendLog(pickRes.summary)
                    }
                }
                DispatchQueue.main.async {
                    self.progressLabel = "Проверяем каналы..."
                }
                let diag = try Self.fetchDiagnostics()
                DispatchQueue.main.async {
                    self.workPass = ""
                    self.showWorkPass = false
                    self.applyDiagnostics(diag, syncSettingsForm: true)
                    self.refreshListItems()
                    self.appendLog("Настройка завершена.")
                    self.activeTab = .check
                    self.isBusy = false
                    self.progressLabel = "Готово"
                }
            } catch {
                self.handleUiError(error, openCheckAndLog: true)
            }
        }
    }

    func runAdminAction(_ ctlArgs: [String], label: String, switchToCheck: Bool = false) {
        guard !isBusy else { return }
        isBusy = true
        if ctlArgs.first == "restart" { workHostInfo = "" }
        progressLabel = label
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                _ = try PrivilegeRunner.runCtlAsAdmin(ctlArgs, timeoutSec: 120)
                let diag = try Self.fetchDiagnostics()
                DispatchQueue.main.async {
                    if ctlArgs.first == "uninstall" {
                        self.resetAllLocalState()
                    }
                    self.applyDiagnostics(
                        diag, syncSettingsForm: ctlArgs.first == "uninstall" || ctlArgs.first == "toggle-global" || ctlArgs.first == "restart")
                    if ctlArgs.first == "uninstall" {
                        self.refreshListItems()
                        self.activeTab = .setup
                    } else if switchToCheck {
                        self.activeTab = .check
                    }
                    self.isBusy = false
                    self.progressLabel = "Готово"
                }
            } catch {
                self.handleUiError(error, openCheckAndLog: true)
            }
        }
    }

    func switchNode(group: String, tag: String) {
        guard !tag.isEmpty, !isBusy else { return }
        isBusy = true
        progressLabel = "Переключаем \(group == "VPN" ? "узел" : "ИИ-узел (\(group))") на \(tag)..."
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                let args = group == "VPN" ? ["switch-node", tag] : ["switch-ai-node", group, tag]
                _ = try PrivilegeRunner.runCtl(args, timeoutSec: 10)
                let diag = try Self.fetchDiagnostics()
                DispatchQueue.main.async {
                    self.applyDiagnostics(diag, syncSettingsForm: group == "AI")
                    self.appendLog("Узел (\(group)) переключён на: \(tag)")
                    self.isBusy = false
                    self.progressLabel = "Готово"
                }
            } catch {
                self.handleUiError(error)
            }
        }
    }

    func pingNodes(group: String) {
        guard !isBusy else { return }
        isBusy = true
        progressLabel = group == "VPN" ? "Замеряем пинг всех узлов..." : "Замеряем пинг ИИ-узлов (\(group))..."
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                let args = group == "VPN" ? ["ping-nodes"] : ["ping-ai-nodes", group]
                _ = try PrivilegeRunner.runCtl(args, timeoutSec: 25)
                let diag = try Self.fetchDiagnostics()
                DispatchQueue.main.async {
                    self.applyDiagnostics(diag, syncSettingsForm: false)
                    self.appendLog("Замер задержки (\(group)) завершён.")
                    self.isBusy = false
                    self.progressLabel = "Готово"
                }
            } catch {
                self.handleUiError(error)
            }
        }
    }

    func pickCleanAiNode(service: String) {
        guard !isBusy else { return }
        let svcNorm = service.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let svcTitle: String
        switch svcNorm {
        case "claude": svcTitle = "Claude"
        case "chatgpt": svcTitle = "ChatGPT"
        case "cursor": svcTitle = "Cursor"
        case "perplexity": svcTitle = "Perplexity"
        default: svcTitle = "Google AI"
        }
        isBusy = true
        progressLabel = "Проверяем узлы подписки для \(svcTitle)..."
        appendLog("Ищем узел подписки, который \(svcTitle) принимает без ограничения региона...")
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                let out = try PrivilegeRunner.runCtl(["pick-clean-ai", svcNorm], timeoutSec: 95)
                let res = try JSONDecoder().decode(CleanGooglePickResult.self, from: Data(out.utf8))
                let diag = try Self.fetchDiagnostics()
                DispatchQueue.main.async {
                    self.applyDiagnostics(diag, syncSettingsForm: false)
                    self.appendLog(res.detail)
                    self.isBusy = false
                    self.progressLabel = "Готово"
                    if !res.found {
                        self.showMessage("Chroxy — Подбор для \(svcTitle)", res.detail)
                    }
                }
            } catch {
                self.handleUiError(error, logPrefix: "Ошибка подбора для \(svcTitle)")
            }
        }
    }

    func autoPickAllAiNodes() {
        guard !isBusy else { return }
        isBusy = true
        progressLabel = "Проверяем и подбираем чистые узлы для всех ИИ..."
        appendLog("Запущен автоподбор чистых узлов для всех ИИ-сервисов...")
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                let out = try PrivilegeRunner.runCtl(["auto-pick-all-ai", "45"], timeoutSec: 60)
                let res = try JSONDecoder().decode(AutoPickAllAiResult.self, from: Data(out.utf8))
                let diag = try Self.fetchDiagnostics()
                DispatchQueue.main.async {
                    self.applyDiagnostics(diag, syncSettingsForm: false)
                    self.appendLog(res.summary)
                    self.isBusy = false
                    self.progressLabel = "Готово"
                }
            } catch {
                self.handleUiError(error, logPrefix: "Ошибка автоподбора ИИ")
            }
        }
    }

    private static func canWriteUserListsDirectly() -> Bool {
        let fm = FileManager.default
        if fm.fileExists(atPath: MacVPNConst.listsDir) {
            return fm.isWritableFile(atPath: MacVPNConst.listsDir)
        }
        if fm.fileExists(atPath: MacVPNConst.dataRoot) {
            return fm.isWritableFile(atPath: MacVPNConst.dataRoot)
        }
        return fm.isWritableFile(atPath: "/Library/Application Support")
    }

    func addCustomEntry() {
        guard !isBusy else { return }
        let raw = customDomainInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return }
        let key = selectedListKey.rawValue
        let doUpdate = isInstalled
        isBusy = true
        progressLabel = "Добавляем '\(raw)'..."

        DispatchQueue.global(qos: .userInitiated).async {
            do {
                let added: String
                if doUpdate {
                    let out = try PrivilegeRunner.runCtlAsAdmin(["add-list", key, raw, PrivilegeRunner.bundledListsDir, "--apply"], timeoutSec: 180)
                    let trimmed = out.trimmingCharacters(in: .whitespacesAndNewlines)
                    added = trimmed.isEmpty ? raw : trimmed
                } else if Self.canWriteUserListsDirectly() {
                    if key == "apps" {
                        added = try ListsAndProfile.addApp(rawInput: raw, fallbackListsDir: PrivilegeRunner.bundledListsDir).app
                    } else {
                        added = try ListsAndProfile.addDomain(key: key, rawInput: raw, fallbackListsDir: PrivilegeRunner.bundledListsDir).domain
                    }
                } else {
                    let out = try PrivilegeRunner.runCtlAsAdmin(["add-list", key, raw, PrivilegeRunner.bundledListsDir], timeoutSec: 60)
                    let trimmed = out.trimmingCharacters(in: .whitespacesAndNewlines)
                    added = trimmed.isEmpty ? raw : trimmed
                }
                DispatchQueue.main.async {
                    self.customDomainInput = ""
                    self.refreshListItems()
                    self.appendLog("Добавлено '\(added)' в список '\(key)'.")
                    self.isBusy = false
                    self.progressLabel = "Готово"
                }
            } catch {
                self.handleUiError(error, title: "Chroxy")
            }
        }
    }

    func removeSelectedEntry() {
        guard !isBusy else { return }
        guard let item = selectedListItem else {
            showMessage("Chroxy", "Выберите элемент в списке, чтобы удалить его.")
            return
        }
        let key = selectedListKey.rawValue
        let doUpdate = isInstalled
        isBusy = true
        progressLabel = "Удаляем '\(item)'..."
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                let removed: Bool
                if doUpdate {
                    let out = try PrivilegeRunner.runCtlAsAdmin(["remove-list", key, item, PrivilegeRunner.bundledListsDir, "--apply"], timeoutSec: 180)
                    removed = out.trimmingCharacters(in: .whitespacesAndNewlines) == "removed"
                } else if Self.canWriteUserListsDirectly() {
                    if key == "apps" {
                        removed = try ListsAndProfile.removeApp(appName: item, fallbackListsDir: PrivilegeRunner.bundledListsDir)
                    } else {
                        removed = try ListsAndProfile.removeDomain(key: key, domain: item, fallbackListsDir: PrivilegeRunner.bundledListsDir)
                    }
                } else {
                    let out = try PrivilegeRunner.runCtlAsAdmin(["remove-list", key, item, PrivilegeRunner.bundledListsDir], timeoutSec: 60)
                    removed = out.trimmingCharacters(in: .whitespacesAndNewlines) == "removed"
                }
                DispatchQueue.main.async {
                    self.selectedListItem = nil
                    self.refreshListItems()
                    if removed {
                        self.appendLog("Удалено '\(item)' из списка '\(key)'.")
                    }
                    self.isBusy = false
                    self.progressLabel = "Готово"
                }
            } catch {
                self.handleUiError(error, title: "Chroxy")
            }
        }
    }

    func testDomainRoute() {
        let raw = customDomainInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else {
            showMessage("Chroxy", "Введите домен или ссылку, чтобы проверить маршрут.")
            return
        }
        guard !isBusy else { return }
        isBusy = true
        progressLabel = "Проверяем маршрут сайта..."
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                let out = try PrivilegeRunner.runCtl(["route-test", raw, PrivilegeRunner.bundledListsDir], timeoutSec: 15)
                let rr = try JSONDecoder().decode(DomainRouteResult.self, from: Data(out.utf8))
                DispatchQueue.main.async {
                    self.routeResult = rr
                    self.isBusy = false
                    self.progressLabel = "Готово"
                }
            } catch {
                self.handleUiError(error, title: "Chroxy", logPrefix: nil)
            }
        }
    }

    func exportDiagReport() {
        guard !isBusy else { return }
        isBusy = true
        progressLabel = "Собираем отчёт для помощи..."
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                let desktop = "\(NSHomeDirectory())/Desktop"
                let out = try PrivilegeRunner.runCtl(["diag", desktop, NSHomeDirectory()], timeoutSec: 30)
                let p = out.trimmingCharacters(in: .whitespacesAndNewlines)
                if !p.isEmpty {
                    _ = MacVPNHelpers.runCommand("/usr/bin/open", args: ["-R", p], timeoutSec: 4)
                }
                DispatchQueue.main.async {
                    self.isBusy = false
                    self.progressLabel = "Готово"
                    self.showMessage("Отчёт готов", "Обезличенный отчёт (без паролей и ссылки подписки) сохранён:\n\(p)")
                }
            } catch {
                self.handleUiError(error, title: "Ошибка", logPrefix: "Ошибка отчёта")
            }
        }
    }

    func currentFormSafeSettings() -> SafeProfileSettings {
        let normHost = MacVPNHelpers.normalizeHost(workHost)
        let normPool = MacVPNHelpers.parseHostPool(workPoolText)
        let normSubnet = MacVPNHelpers.normalizeIPv4CIDR(workSubnet)
        let normCheckHost = MacVPNHelpers.normalizeHost(workCheckHost)
        var svcs: [String: AiServiceConfig] = [:]
        for svc in MacVPNConst.aiServices {
            let isAuto = aiServiceAuto[svc.id] ?? true
            let rawN = (aiServiceNode[svc.id] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let isUri = rawN.contains("://")
            svcs[svc.id] = AiServiceConfig(
                auto: isAuto,
                node: isUri ? "" : rawN,
                has_saved_link: isUri || (aiServiceSavedLink[svc.id] == true),
                killswitch: aiServiceKillSwitch[svc.id] ?? false
            )
        }
        return SafeProfileSettings(
            sub_url: nil,
            work_vpn_enabled: workEnabled,
            work_vpn_auto_host: workAutoHost,
            work_vpn_host: normHost.isEmpty ? (normPool.first ?? MacVPNConst.workVpnHostDefault) : normHost,
            work_vpn_pool: normPool,
            work_vpn_subnet: normSubnet,
            work_vpn_check_host: normCheckHost,
            ai_dedicated_enabled: aiDedicated,
            ai_node: "",
            ai_services: svcs,
            ai_killswitch_enabled: aiKillSwitch,
            tray_enabled: trayEnabled,
            ads_block_enabled: adsBlock,
            strict_route: true,
            include_node_regex: "",
            exclude_node_regex: "",
            global_vpn_mode: globalVpnMode
        )
    }

    func exportProfileDialog(asTemplate: Bool = false) {
        guard !isBusy else { return }
        let panel = NSSavePanel()
        panel.title = asTemplate ? "Шаблон настроек для коллеги Chroxy" : "Экспорт списков и настроек Chroxy"
        panel.allowedContentTypes = [UTType.json]
        let df = DateFormatter()
        df.dateFormat = "yyyyMMdd"
        let prefix = asTemplate ? "Chroxy-Template" : "Chroxy-Profile"
        panel.nameFieldStringValue = "\(prefix)-\(df.string(from: Date())).json"
        if panel.runModal() == .OK, let url = panel.url {
            do {
                try ListsAndProfile.exportProfile(
                    to: url.path,
                    fallbackListsDir: PrivilegeRunner.bundledListsDir,
                    asTemplate: asTemplate,
                    settingsOverride: currentFormSafeSettings()
                )
                if asTemplate {
                    appendLog("Шаблон для коллеги сохранён в \(url.path).")
                    showMessage(
                        "Шаблон для коллеги готов",
                        "Файл сохранён:\n\(url.path)\n\nВ шаблон вошли: рабочий VPN-пул, списки доменов и программ, блокировка рекламы, ИИ-режим и Kill-Switch.\nВаша ссылка подписки, логин, пароль и привязка к личным узлам автоматически удалены."
                    )
                } else {
                    appendLog("Профиль экспортирован в \(url.path).")
                    showMessage("Экспорт завершён", "Списки и настройки сохранены в:\n\(url.path)\n\nПароли и ссылка подписки в файл не включаются.")
                }
            } catch {
                showMessage(asTemplate ? "Ошибка экспорта шаблона" : "Ошибка экспорта", MacVPNHelpers.humanizeError(error))
            }
        }
    }

    func importProfileDialog() {
        let panel = NSOpenPanel()
        panel.title = "Импорт списков и настроек Chroxy"
        panel.allowedContentTypes = [UTType.json]
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url {
            guard !isBusy else { return }
            isBusy = true
            progressLabel = "Импортируем профиль..."
            let installed = isInstalled
            DispatchQueue.global(qos: .userInitiated).async {
                do {
                    let res: ImportProfileResult
                    if installed {
                        let out = try PrivilegeRunner.runCtlAsAdmin(["import-profile", url.path, PrivilegeRunner.bundledListsDir, "--apply"], timeoutSec: 180)
                        res = try JSONDecoder().decode(ImportProfileResult.self, from: Data(out.utf8))
                    } else if Self.canWriteUserListsDirectly() {
                        res = try ListsAndProfile.importProfile(from: url.path, fallbackListsDir: PrivilegeRunner.bundledListsDir)
                    } else {
                        let out = try PrivilegeRunner.runCtlAsAdmin(["import-profile", url.path, PrivilegeRunner.bundledListsDir], timeoutSec: 60)
                        res = try JSONDecoder().decode(ImportProfileResult.self, from: Data(out.utf8))
                    }
                    DispatchQueue.main.async {
                        if let s = res.settings {
                            self.applySafeSettings(s)
                        }
                        self.refreshListItems()
                        self.appendLog("Импортировано записей в списки: \(res.added_count).")
                        self.isBusy = false
                        self.progressLabel = "Готово"
                        if res.is_template == true {
                            if !installed {
                                self.activeTab = .setup
                            }
                            self.showMessage(
                                "Шаблон коллеги загружен",
                                "Новых записей в списки добавлено: \(res.added_count).\nПараметры рабочего VPN, рекламы и ИИ перенесены на вкладку «Настройка».\n\nОсталось ввести вашу ссылку подписки VPN и логин/пароль рабочего VPN и нажать «Установить и запустить»."
                            )
                        } else {
                            self.showMessage(
                                "Импорт завершён",
                                "Импортировано новых записей в списки: \(res.added_count).\nПараметры без паролей перенесены на вкладку «Настройка» — если меняли их, нажмите «Сохранить и применить»."
                            )
                        }
                    }
                } catch {
                    self.handleUiError(error, title: "Ошибка импорта", logPrefix: "Ошибка импорта")
                }
            }
        }
    }
}
