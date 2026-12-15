import Cocoa
import Foundation
import ChroxyShared

final class MenuBarController: NSObject, NSMenuDelegate {
    private var statusItem: NSStatusItem!
    private var menuNodeInfo: NSMenuItem!
    private var menuWorkInfo: NSMenuItem!
    private var menuNodesRoot: NSMenuItem!
    private var menuNodesSub: NSMenu!
    private var menuCheckAi: NSMenuItem!
    private var menuToggle: NSMenuItem!
    private var menuGlobal: NSMenuItem!
    private var timer: Timer?
    private var lastNotifyId = ""
    private var lastState = ""
    private var lastPaused = false
    private var currentActiveNode = ""
    private var currentTopNodes: [ProxyNodeItem] = []

    func start() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        let menu = NSMenu()
        menu.delegate = self

        menuNodeInfo = NSMenuItem(title: "Узел: проверка...", action: nil, keyEquivalent: "")
        menuNodeInfo.isEnabled = false
        menu.addItem(menuNodeInfo)

        menuWorkInfo = NSMenuItem(title: "Рабочий VPN: —", action: nil, keyEquivalent: "")
        menuWorkInfo.isEnabled = false
        menuWorkInfo.isHidden = true
        menu.addItem(menuWorkInfo)
        menu.addItem(NSMenuItem.separator())

        let openItem = NSMenuItem(title: "Открыть Chroxy", action: #selector(onOpen), keyEquivalent: "")
        openItem.target = self
        menu.addItem(openItem)

        menuNodesRoot = NSMenuItem(title: "Быстрый выбор узла (топ-5)", action: nil, keyEquivalent: "")
        menuNodesSub = NSMenu()
        menuNodesRoot.submenu = menuNodesSub
        menu.addItem(menuNodesRoot)

        menuCheckAi = NSMenuItem(title: "Проверить и подобрать ИИ", action: #selector(onCheckAi), keyEquivalent: "")
        menuCheckAi.target = self
        menu.addItem(menuCheckAi)

        menu.addItem(NSMenuItem.separator())

        menuToggle = NSMenuItem(title: "Пауза Chroxy", action: #selector(onToggle), keyEquivalent: "")
        menuToggle.target = self
        menu.addItem(menuToggle)

        menuGlobal = NSMenuItem(title: "Весь трафик через VPN", action: #selector(onToggleGlobal), keyEquivalent: "")
        menuGlobal.target = self
        menu.addItem(menuGlobal)

        let updItem = NSMenuItem(title: "Обновить подписку", action: #selector(onUpdate), keyEquivalent: "")
        updItem.target = self
        menu.addItem(updItem)

        let repItem = NSMenuItem(title: "Собрать отчёт для помощи", action: #selector(onReport), keyEquivalent: "")
        repItem.target = self
        menu.addItem(repItem)

        menu.addItem(NSMenuItem.separator())
        let quitItem = NSMenuItem(title: "Скрыть значок", action: #selector(onQuit), keyEquivalent: "")
        quitItem.target = self
        menu.addItem(quitItem)

        statusItem.menu = menu

        // Skip stale notifications older than 60s at startup
        if let initN = MacVPNHelpers.readJson(MacVPNConst.publicNotifyPath, as: PublicNotification.self) {
            let iso = ISO8601DateFormatter()
            iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            let parsed = iso.date(from: initN.ts) ?? ISO8601DateFormatter().date(from: initN.ts)
            if let dt = parsed, Date().timeIntervalSince(dt) > 60 {
                lastNotifyId = initN.id
            }
        }

        refreshStatus()
        timer = Timer.scheduledTimer(withTimeInterval: 5.0, repeats: true) { [weak self] _ in
            self?.refreshStatus()
        }
    }

    func menuWillOpen(_ menu: NSMenu) {
        refreshStatus()
        refreshLiveClashForMenu()
    }

    private func rebuildTopNodesSubmenu() {
        menuNodesSub.removeAllItems()
        let isRunning = (lastState == "ok" && !lastPaused)
        menuNodesRoot.isEnabled = isRunning
        menuCheckAi.isEnabled = isRunning

        if !isRunning {
            currentActiveNode = ""
            currentTopNodes = []
            let empty = NSMenuItem(title: "Туннель не запущен", action: nil, keyEquivalent: "")
            empty.isEnabled = false
            menuNodesSub.addItem(empty)
            return
        }

        let autoItem = NSMenuItem(title: "Автовыбор (быстрый)", action: #selector(onSwitchNode(_:)), keyEquivalent: "")
        autoItem.target = self
        autoItem.representedObject = "VPN-auto"
        autoItem.state = (currentActiveNode == "VPN-auto") ? .on : .off
        menuNodesSub.addItem(autoItem)

        if !currentTopNodes.isEmpty {
            menuNodesSub.addItem(NSMenuItem.separator())
            for node in currentTopNodes.prefix(5) {
                let it = NSMenuItem(title: node.label, action: #selector(onSwitchNode(_:)), keyEquivalent: "")
                it.target = self
                it.representedObject = node.tag
                it.state = (currentActiveNode == node.tag) ? .on : .off
                menuNodesSub.addItem(it)
            }
        }
    }

    private func refreshLiveClashForMenu() {
        guard let secret = MacVPNHelpers.readUiSnapshot()?.clash_secret, !secret.isEmpty else { return }
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let res = MacVPNHelpers.httpRequestSync(
                url: "http://\(MacVPNConst.clashListen)/proxies",
                headers: ["Authorization": "Bearer \(secret)"],
                timeoutSec: 1.5
            )
            guard res.status >= 200 && res.status < 300,
                let data = res.data,
                let summary = CoreBridge.extractLiveVpnSummary(fromClashProxiesData: data, group: "VPN", limit: 5)
            else { return }

            let nowTag = summary.rawNowTag
            let displayNow = summary.displayNowTag
            let top5 = summary.topNodes

            DispatchQueue.main.async {
                guard let self = self else { return }
                if !displayNow.isEmpty {
                    self.currentActiveNode = (nowTag == "VPN-auto") ? "VPN-auto" : displayNow
                    self.menuNodeInfo.title = "Узел: \(displayNow)"
                }
                if !top5.isEmpty {
                    self.currentTopNodes = top5
                }
                self.rebuildTopNodesSubmenu()
            }
        }
    }

    private func makeDotImage(hex: String) -> NSImage {
        let size = NSSize(width: 16, height: 16)
        let img = NSImage(size: size)
        img.lockFocus()
        let color = colorFromHex(hex)
        NSColor.white.setStroke()
        color.setFill()
        let path = NSBezierPath(ovalIn: NSRect(x: 2.5, y: 2.5, width: 11, height: 11))
        path.lineWidth = 1.5
        path.fill()
        path.stroke()
        img.unlockFocus()
        img.isTemplate = false
        return img
    }

    private func colorFromHex(_ hex: String) -> NSColor {
        switch hex {
        case "#16A34A": return NSColor(srgbRed: 0.086, green: 0.639, blue: 0.290, alpha: 1.0)
        case "#D97706": return NSColor(srgbRed: 0.851, green: 0.467, blue: 0.024, alpha: 1.0)
        case "#DC2626": return NSColor(srgbRed: 0.863, green: 0.149, blue: 0.149, alpha: 1.0)
        default: return NSColor(srgbRed: 0.580, green: 0.639, blue: 0.722, alpha: 1.0)
        }
    }

    private func refreshStatus() {
        var state = "muted"
        var title = "Не настроен"
        var paused = false
        var globalVpn = MacVPNHelpers.readUiSnapshot()?.settings.global_vpn_mode ?? false
        var activeNode: String? = nil
        var topNodes: [ProxyNodeItem]? = nil
        var workStatus: String? = nil

        if let st = MacVPNHelpers.readJson(MacVPNConst.publicStatusPath, as: PublicStatus.self) {
            state = st.state
            title = st.title
            paused = st.paused
            if let g = st.global_vpn { globalVpn = g }
            activeNode = st.active_node
            topNodes = st.top_nodes
            workStatus = st.work_status
        } else if MacVPNHelpers.isSingBoxPidAlive() {
            state = "ok"
            title = "Работает в фоне"
        }

        if state != lastState {
            lastState = state
            let hex: String
            switch state {
            case "ok": hex = "#16A34A"
            case "warn": hex = "#D97706"
            case "err": hex = "#DC2626"
            default: hex = "#94A3B8"
            }
            statusItem.button?.image = makeDotImage(hex: hex)
        }
        lastPaused = paused
        if let an = activeNode, !an.isEmpty {
            currentActiveNode = an
            menuNodeInfo.title = "Узел: \(an)"
        } else {
            menuNodeInfo.title = "Статус: \(title)"
        }
        if let ws = workStatus, !ws.isEmpty {
            menuWorkInfo.title = "Рабочий VPN: \(ws)"
            menuWorkInfo.isHidden = false
        } else {
            menuWorkInfo.isHidden = true
        }
        if let tn = topNodes, !tn.isEmpty {
            currentTopNodes = tn
        }
        rebuildTopNodesSubmenu()

        menuToggle.title = paused ? "Включить Chroxy" : "Пауза Chroxy"
        menuGlobal.state = globalVpn ? .on : .off
        let nodeTip = (activeNode?.isEmpty == false) ? " · \(activeNode!)" : ""
        statusItem.button?.toolTip = "Chroxy: \(title)\(nodeTip)\(globalVpn ? " · весь трафик" : "")"

        if let n = MacVPNHelpers.readJson(MacVPNConst.publicNotifyPath, as: PublicNotification.self),
            !n.id.isEmpty && n.id != lastNotifyId
        {
            lastNotifyId = n.id
            showNotification(title: n.title.isEmpty ? "Chroxy" : n.title, text: n.text)
        }
    }

    private func showNotification(title: String, text: String) {
        guard !text.isEmpty else { return }
        let t = PrivilegeRunner.appleScriptNotificationString(title)
        let m = PrivilegeRunner.appleScriptNotificationString(text)
        DispatchQueue.global(qos: .utility).async {
            _ = MacVPNHelpers.runCommand("/usr/bin/osascript", args: ["-e", "display notification \"\(m)\" with title \"\(t)\""], timeoutSec: 4)
        }
    }

    @objc private func onOpen() {
        let myPid = ProcessInfo.processInfo.processIdentifier
        if let bid = Bundle.main.bundleIdentifier {
            for app in NSRunningApplication.runningApplications(withBundleIdentifier: bid) where app.processIdentifier != myPid {
                if app.activationPolicy == .regular {
                    app.activate(options: .activateIgnoringOtherApps)
                    return
                }
            }
        }
        let path = Bundle.main.bundlePath
        if path.hasSuffix(".app") {
            _ = MacVPNHelpers.runCommand("/usr/bin/open", args: ["-n", path], timeoutSec: 5)
        } else {
            _ = MacVPNHelpers.runCommand("/usr/bin/open", args: ["-n", "-a", "Chroxy"], timeoutSec: 5)
        }
    }

    @objc private func onSwitchNode(_ sender: NSMenuItem) {
        guard let tag = sender.representedObject as? String, !tag.isEmpty else { return }
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            do {
                _ = try PrivilegeRunner.runCtl(["switch-node", tag], timeoutSec: 10)
                let label = (tag == "VPN-auto") ? "Автовыбор (быстрый)" : tag
                self?.showNotification(title: "Chroxy — смена узла", text: "Выбран узел: \(label)")
            } catch {
                self?.showNotification(title: "Chroxy — ошибка смены узла", text: MacVPNHelpers.humanizeError(error))
            }
            DispatchQueue.main.async {
                self?.refreshStatus()
                self?.refreshLiveClashForMenu()
            }
        }
    }

    @objc private func onCheckAi() {
        showNotification(title: "Chroxy", text: "Проверяем доступность ИИ-сервисов...")
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            do {
                let out = try PrivilegeRunner.runCtl(["auto-pick-all-ai", "35"], timeoutSec: 50)
                if let res = try? JSONDecoder().decode(AutoPickAllAiResult.self, from: Data(out.utf8)) {
                    self?.showNotification(title: "Chroxy — проверка ИИ", text: res.summary)
                } else {
                    self?.showNotification(title: "Chroxy — проверка ИИ", text: "Проверка ИИ завершена.")
                }
            } catch {
                self?.showNotification(title: "Chroxy — ошибка проверки ИИ", text: MacVPNHelpers.humanizeError(error))
            }
        }
    }

    @objc private func onToggle() {
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            _ = try? PrivilegeRunner.runCtlAsAdmin(["toggle"], timeoutSec: 60)
            DispatchQueue.main.async { self?.refreshStatus() }
        }
    }

    @objc private func onToggleGlobal() {
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            _ = try? PrivilegeRunner.runCtlAsAdmin(["toggle-global"], timeoutSec: 60)
            DispatchQueue.main.async { self?.refreshStatus() }
        }
    }

    @objc private func onUpdate() {
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            _ = try? PrivilegeRunner.runCtlAsAdmin(["update"], timeoutSec: 120)
            DispatchQueue.main.async { self?.refreshStatus() }
        }
    }

    @objc private func onReport() {
        DispatchQueue.global(qos: .userInitiated).async {
            let desktop = "\(NSHomeDirectory())/Desktop"
            if let path = try? PrivilegeRunner.runCtl(["diag", desktop, NSHomeDirectory()], timeoutSec: 30) {
                let p = path.trimmingCharacters(in: .whitespacesAndNewlines)
                if !p.isEmpty {
                    _ = MacVPNHelpers.runCommand("/usr/bin/open", args: ["-R", p], timeoutSec: 4)
                }
            }
        }
    }

    @objc private func onQuit() {
        timer?.invalidate()
        NSApplication.shared.terminate(nil)
    }
}
