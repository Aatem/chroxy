import SwiftUI
import AppKit
import ChroxyShared

enum UserListKey: String, CaseIterable, Identifiable {
    case vpn = "vpn"
    case direct = "direct"
    case ai = "ai"
    case work = "work"
    case apps = "apps"

    var id: String { rawValue }
    var title: String {
        switch self {
        case .vpn: return "Через VPN"
        case .direct: return "Напрямую"
        case .ai: return "ИИ-сервисы"
        case .work: return "Рабочие (VPN)"
        case .apps: return "Программы (напрямую)"
        }
    }
}

final class AppViewModel: ObservableObject {
    @Published var activeTab: MainTab = .setup
    @Published var isBusy = false
    @Published var progressLabel = "Готово"
    @Published var logExpanded = false
    @Published var logText = ""

    @Published var isInstalled = false
    @Published var isPaused = false
    @Published var activeGlobalVpn = false
    @Published var hasSavedSub = false
    @Published var hasSavedPass = false
    @Published var overallState = "muted"
    @Published var overallTitle = "Проверка..."
    @Published var overallSub = "Работает в фоне сам — после настройки окно можно закрыть"

    // Tab 1: Setup
    @Published var subUrl = ""
    @Published var workEnabled = false
    @Published var workAutoHost = false
    @Published var workHost = MacVPNConst.workVpnHostDefault
    @Published var workPoolText = MacVPNConst.workVpnPool.joined(separator: ", ")
    @Published var workSubnet = MacVPNConst.workVpnSubnet
    @Published var workCheckHost = MacVPNConst.workVpnCheckHostDefault
    @Published var workHostInfo = ""
    @Published var workHostInfoIsOk = true
    @Published var workUser = ""
    @Published var workPass = ""
    @Published var showWorkPass = false
    @Published var pasteRev = 0
    @Published var aiDedicated = false
    @Published var aiNode = ""
    @Published var aiServiceAuto: [String: Bool] = Dictionary(uniqueKeysWithValues: MacVPNConst.aiServices.map { ($0.id, true) })
    @Published var aiServiceNode: [String: String] = Dictionary(uniqueKeysWithValues: MacVPNConst.aiServices.map { ($0.id, "") })
    @Published var aiServiceSavedLink: [String: Bool] = Dictionary(uniqueKeysWithValues: MacVPNConst.aiServices.map { ($0.id, false) })
    @Published var aiServiceKillSwitch: [String: Bool] = Dictionary(uniqueKeysWithValues: MacVPNConst.aiServices.map { ($0.id, false) })
    @Published var loadedSubNodes: [String] = []
    @Published var loadedSubNodeEntries: [SubNodeEntry] = []
    @Published var isLoadingSubNodes = false
    var lastLoadedSubUrl = ""
    @Published var aiKillSwitch = false
    @Published var trayEnabled = true
    @Published var adsBlock = false
    @Published var globalVpnMode = false

    // Tab 2: Lists
    @Published var customDomainInput = ""
    @Published var selectedListKey: UserListKey = .vpn
    @Published var listItems: [String] = []
    @Published var selectedListItem: String?
    @Published var routeResult: DomainRouteResult?

    // Tab 3: Check
    @Published var checks: [CheckItem] = Array(repeating: CheckItem(state: "muted", text: "Ожидание...", hint: nil, action_tags: nil), count: 7)
    @Published var vpnNodes: [ProxyNodeItem] = []
    @Published var selectedVpnTag = ""
    @Published var aiNodes: [ProxyNodeItem] = []
    @Published var selectedAiTag = ""
    @Published var aiGroups: [AiSelectorGroup] = []
    @Published var selectedAiGroupTag: [String: String] = [:]
    @Published var selectedAiGroupKey = "AI-GEMINI"

    @Published var showMoveToAppsBanner = false
    @Published var availableUpdate: UpdateCheckResult? = nil
    @Published var dismissedUpdateBanner = false
    @Published var isCheckingUpdate = false
    @Published var alertTitle = ""
    @Published var alertMessage = ""
    @Published var showAlert = false
    @Published var showUninstallConfirm = false
    @Published var activeHintKey: String? = nil

    static func stripNewlines(_ raw: String) -> String {
        return
            raw
            .replacingOccurrences(of: "\r\n", with: "")
            .replacingOccurrences(of: "\r", with: "")
            .replacingOccurrences(of: "\n", with: "")
    }

    static func cleanSingleLine(_ raw: String) -> String {
        return stripNewlines(raw).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func pasteClipboard(into keyPath: ReferenceWritableKeyPath<AppViewModel, String>) {
        guard let s = NSPasteboard.general.string(forType: .string) else { return }
        let cleaned = Self.cleanSingleLine(s)
        DispatchQueue.main.async {
            NSApp.keyWindow?.makeFirstResponder(nil)
            self[keyPath: keyPath] = cleaned
            self.pasteRev &+= 1
            if keyPath == \.subUrl, self.aiDedicated {
                self.loadSubNodes(silent: true)
            }
        }
    }

    func resetAiServicesState() {
        for svc in MacVPNConst.aiServices {
            aiServiceAuto[svc.id] = true
            aiServiceNode[svc.id] = ""
            aiServiceSavedLink[svc.id] = false
            aiServiceKillSwitch[svc.id] = false
        }
    }

    func bindingAiKillSwitch(_ id: String) -> Binding<Bool> {
        Binding(
            get: { self.aiServiceKillSwitch[id] ?? false },
            set: { newVal in
                self.aiServiceKillSwitch[id] = newVal
                if !newVal {
                    self.aiKillSwitch = false
                } else if MacVPNConst.aiServices.allSatisfy({ self.aiServiceKillSwitch[$0.id] == true }) {
                    self.aiKillSwitch = true
                }
            }
        )
    }

    func bindingGlobalAiKillSwitch() -> Binding<Bool> {
        Binding(
            get: { self.aiKillSwitch },
            set: { newVal in
                self.aiKillSwitch = newVal
                for svc in MacVPNConst.aiServices {
                    self.aiServiceKillSwitch[svc.id] = newVal
                }
            }
        )
    }

    func bindingAllAiAuto() -> Binding<Bool> {
        Binding(
            get: { MacVPNConst.aiServices.allSatisfy { self.aiServiceAuto[$0.id] ?? true } },
            set: { newVal in
                for svc in MacVPNConst.aiServices {
                    self.aiServiceAuto[svc.id] = newVal
                }
            }
        )
    }

    func bindingAiAuto(_ id: String) -> Binding<Bool> {
        Binding(
            get: { self.aiServiceAuto[id] ?? true },
            set: { self.aiServiceAuto[id] = $0 }
        )
    }

    func bindingAiNode(_ id: String) -> Binding<String> {
        Binding(
            get: { self.aiServiceNode[id] ?? "" },
            set: { self.aiServiceNode[id] = AppViewModel.stripNewlines($0) }
        )
    }

    func bindingAiGroupSelection(_ groupTag: String) -> Binding<String> {
        Binding(
            get: { self.selectedAiGroupTag[groupTag] ?? "" },
            set: { self.selectedAiGroupTag[groupTag] = $0 }
        )
    }

    func pasteClipboardForAi(_ id: String) {
        guard let s = NSPasteboard.general.string(forType: .string) else { return }
        let cleaned = Self.cleanSingleLine(s)
        DispatchQueue.main.async {
            NSApp.keyWindow?.makeFirstResponder(nil)
            self.aiServiceNode[id] = cleaned
            self.pasteRev &+= 1
        }
    }

    func selectAiNode(_ id: String, tag: String) {
        DispatchQueue.main.async {
            NSApp.keyWindow?.makeFirstResponder(nil)
            self.aiServiceNode[id] = tag
            self.pasteRev &+= 1
        }
    }

    func resetSetupFormFields() {
        subUrl = ""
        workEnabled = false
        workAutoHost = false
        workHost = MacVPNConst.workVpnHostDefault
        workPoolText = MacVPNConst.workVpnPool.joined(separator: ", ")
        workSubnet = MacVPNConst.workVpnSubnet
        workCheckHost = MacVPNConst.workVpnCheckHostDefault
        workHostInfo = ""
        workUser = ""
        workPass = ""
        showWorkPass = false
        aiDedicated = false
        aiNode = ""
        resetAiServicesState()
        loadedSubNodes = []
        loadedSubNodeEntries = []
        isLoadingSubNodes = false
        lastLoadedSubUrl = ""
        aiKillSwitch = false
        trayEnabled = true
        adsBlock = false
        globalVpnMode = false
    }

    func resetAllLocalState() {
        resetSetupFormFields()
        workHostInfoIsOk = true
        activeGlobalVpn = false
        customDomainInput = ""
        selectedListItem = nil
        routeResult = nil
        listItems = []
        aiGroups = []
        selectedAiGroupTag = [:]
        selectedAiGroupKey = "AI-GEMINI"
        logText = ""
        pasteRev &+= 1
    }

    func applySafeSettings(
        _ s: SafeProfileSettings,
        workUser: String? = nil,
        fallbackDefaultWorkHost: Bool = false,
        globalOverride: Bool? = nil
    ) {
        if let importedSub = s.sub_url?.trimmingCharacters(in: .whitespacesAndNewlines),
            !importedSub.isEmpty,
            self.subUrl.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
            !self.hasSavedSub
        {
            self.subUrl = importedSub
        }
        workEnabled = s.work_vpn_enabled
        workAutoHost = s.work_vpn_auto_host
        if !s.work_vpn_host.isEmpty {
            workHost = s.work_vpn_host
        } else if fallbackDefaultWorkHost {
            workHost = MacVPNConst.workVpnHostDefault
        }
        if let pool = s.work_vpn_pool {
            workPoolText = MacVPNHelpers.normalizeHostPool(pool).joined(separator: ", ")
        } else {
            workPoolText = ""
        }
        workSubnet = s.work_vpn_subnet ?? MacVPNConst.workVpnSubnet
        workCheckHost = s.work_vpn_check_host ?? MacVPNConst.workVpnCheckHostDefault
        if let workUser {
            self.workUser = workUser
        }
        aiDedicated = s.ai_dedicated_enabled
        if !s.ai_node.isEmpty { aiNode = s.ai_node }
        resetAiServicesState()
        for svc in MacVPNConst.aiServices {
            if let c = s.ai_services?[svc.id] {
                aiServiceAuto[svc.id] = c.auto
                aiServiceNode[svc.id] = c.node
                aiServiceSavedLink[svc.id] = (c.has_saved_link == true)
                aiServiceKillSwitch[svc.id] = (c.killswitch == true) || s.ai_killswitch_enabled
            } else {
                aiServiceKillSwitch[svc.id] = s.ai_killswitch_enabled
            }
        }
        aiKillSwitch = s.ai_killswitch_enabled
        trayEnabled = s.tray_enabled
        adsBlock = s.ads_block_enabled
        globalVpnMode = globalOverride ?? (s.global_vpn_mode ?? false)
    }

    @discardableResult
    func loadCachedSubNodes() -> Int {
        guard let rawSub = try? String(contentsOfFile: MacVPNConst.subCachePath, encoding: .utf8) else {
            return 0
        }
        let parsed = SubParser.parseSubscriptionText(rawSub)
        let cachedTags = parsed.outbounds.compactMap { $0["tag"] as? String }
        guard !cachedTags.isEmpty else { return 0 }
        loadedSubNodes = cachedTags
        loadedSubNodeEntries = cachedTags.map { SubNodeEntry(tag: $0, delay_ms: nil) }
        return cachedTags.count
    }

    func appendLog(_ line: String) {
        DispatchQueue.main.async {
            self.logText += "[\(MacVPNHelpers.shortTime())] \(line)\n"
        }
    }

    func showMessage(_ title: String, _ message: String, openCheckAndLog: Bool = false) {
        DispatchQueue.main.async {
            self.alertTitle = title
            self.alertMessage = message
            self.showAlert = true
            if openCheckAndLog {
                self.logExpanded = true
                self.activeTab = .check
            }
        }
    }

    func handleUiError(
        _ error: Error,
        title: String = "Chroxy — Ошибка",
        logPrefix: String? = "Ошибка",
        openCheckAndLog: Bool = false
    ) {
        let msg = MacVPNHelpers.humanizeError(error)
        DispatchQueue.main.async {
            if msg == "Действие отменено пользователем." {
                self.appendLog("Отменено пользователем.")
                self.isBusy = false
                self.progressLabel = "Готово"
                return
            }
            if let logPrefix, !logPrefix.isEmpty {
                self.appendLog("\(logPrefix): \(msg)")
            }
            self.isBusy = false
            self.progressLabel = "Готово"
            self.showMessage(title, msg, openCheckAndLog: openCheckAndLog)
        }
    }

    func refreshListItems() {
        let items = ListsAndProfile.readListItems(key: selectedListKey.rawValue, fallbackListsDir: PrivilegeRunner.bundledListsDir)
        DispatchQueue.main.async {
            self.listItems = items
            if let sel = self.selectedListItem, !items.contains(sel) {
                self.selectedListItem = nil
            }
        }
    }

    func startup() {
        let bp = Bundle.main.bundlePath
        showMoveToAppsBanner = bp.hasSuffix(".app") && !bp.hasPrefix("/Applications/")
        refreshListItems()
        runCheck(label: "Проверяем состояние...")
        checkForUpdates(silent: true)
    }

    func moveToApplications() {
        guard !isBusy else { return }
        let src = Bundle.main.bundlePath
        let dst = "/Applications/Chroxy.app"
        guard src.hasSuffix(".app"), src != dst else {
            showMoveToAppsBanner = false
            return
        }
        isBusy = true
        progressLabel = "Переносим Chroxy в папку «Программы»..."
        appendLog("Копируем Chroxy.app в /Applications...")

        DispatchQueue.global(qos: .userInitiated).async {
            do {
                let fm = FileManager.default
                var copiedWithoutAdmin = false
                do {
                    if fm.fileExists(atPath: dst) {
                        try fm.removeItem(atPath: dst)
                    }
                    let cp = MacVPNHelpers.runCommand("/usr/bin/ditto", args: [src, dst], timeoutSec: 30)
                    if cp.code == 0 {
                        _ = MacVPNHelpers.runCommand("/usr/bin/xattr", args: ["-dr", "com.apple.quarantine", dst], timeoutSec: 5)
                        copiedWithoutAdmin = true
                    }
                } catch {
                    copiedWithoutAdmin = false
                }

                if !copiedWithoutAdmin {
                    let qSrc = PrivilegeRunner.shellQuote(src)
                    let qDst = PrivilegeRunner.shellQuote(dst)
                    let sh = "rm -rf \(qDst) && /usr/bin/ditto \(qSrc) \(qDst) && (/usr/bin/xattr -dr com.apple.quarantine \(qDst) || true)"
                    _ = try PrivilegeRunner.runAdminShell(
                        sh, timeoutSec: 60, emptyErrorMessage: "Не удалось перенести Chroxy.app в «Программы».")
                }

                guard fm.isExecutableFile(atPath: "\(dst)/Contents/MacOS/Chroxy") else {
                    throw NSError(domain: "Chroxy", code: 201, userInfo: [NSLocalizedDescriptionKey: "Копия в /Applications/Chroxy.app неполная."])
                }

                _ = MacVPNHelpers.runCommand("/usr/bin/open", args: ["-n", dst], timeoutSec: 5)
                DispatchQueue.main.async {
                    NSApp.terminate(nil)
                }
            } catch {
                self.handleUiError(error, title: "Перенос в «Программы»", logPrefix: "Ошибка переноса")
            }
        }
    }

    func openSystemSettings(_ kind: String) {
        let candidates: [String]
        if kind == "icloud" {
            candidates = [
                "x-apple.systempreferences:com.apple.preferences.AppleIDPrefPane",
                "x-apple.systempreferences:com.apple.AppleIDSettings",
            ]
        } else {
            candidates = [
                "x-apple.systempreferences:com.apple.Network-Settings.extension",
                "x-apple.systempreferences:com.apple.preference.network",
            ]
        }
        for raw in candidates {
            if let url = URL(string: raw), NSWorkspace.shared.open(url) {
                return
            }
        }
    }

    func applyDiagnostics(_ d: DiagnosticsReport, syncSettingsForm: Bool) {
        isInstalled = d.installed
        isPaused = d.paused
        activeGlobalVpn = d.global_vpn ?? d.settings_summary?.global_vpn_mode ?? false
        hasSavedSub = d.has_saved_sub
        hasSavedPass = d.has_saved_pass
        overallState = d.overall_state
        overallTitle = d.overall_title
        overallSub = d.overall_sub
        checks = d.checks
        vpnNodes = d.vpn_nodes
        selectedVpnTag = d.active_vpn_tag.isEmpty ? (d.vpn_nodes.first?.tag ?? "") : d.active_vpn_tag
        aiNodes = d.ai_nodes
        selectedAiTag = d.active_ai_tag.isEmpty ? (d.ai_nodes.first?.tag ?? "") : d.active_ai_tag
        aiGroups = d.ai_groups ?? []
        var nextGrpSel: [String: String] = [:]
        for g in aiGroups {
            let cur = g.active_tag.isEmpty ? (g.nodes.first?.tag ?? "") : g.active_tag
            nextGrpSel[g.group_tag] = cur
        }
        selectedAiGroupTag = nextGrpSel
        if !aiGroups.contains(where: { $0.group_tag == selectedAiGroupKey }) {
            if aiGroups.contains(where: { $0.group_tag == "AI-GEMINI" }) {
                selectedAiGroupKey = "AI-GEMINI"
            } else if let firstKey = aiGroups.first?.group_tag {
                selectedAiGroupKey = firstKey
            }
        }

        if syncSettingsForm {
            workHostInfo = ""
            if let s = d.settings_summary, d.installed {
                applySafeSettings(s, workUser: d.work_user, fallbackDefaultWorkHost: true, globalOverride: activeGlobalVpn)
            } else if !d.installed {
                resetSetupFormFields()
            }
            // Populate dropdown from cache if present
            if loadedSubNodes.isEmpty {
                loadCachedSubNodes()
            }
        }
    }
}
