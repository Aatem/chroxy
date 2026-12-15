import Foundation
import Darwin
import SystemConfiguration
import IOKit
import IOKit.pwr_mgt
import ChroxyShared

enum Watchdog {
    private static var lastPublicStatusKey = ""
    private static let aiHealLock = NSLock()
    private static var aiHealInFlight = false

    static func writePublicStatus(
        state: String,
        title: String,
        sub: String,
        paused: Bool,
        globalVpn: Bool = false,
        activeNode: String? = nil,
        topNodes: [ProxyNodeItem]? = nil,
        workStatus: String? = nil
    ) {
        guard !shouldExit, FileManager.default.fileExists(atPath: MacVPNConst.dataRoot) else { return }
        let ksActive = AiKillSwitch.isActive()
        let topSig = (topNodes ?? []).map { "\($0.tag)=\($0.label)" }.joined(separator: ",")
        let key = "\(state)|\(title)|\(sub)|\(paused)|\(globalVpn)|\(ksActive)|\(activeNode ?? "")|\(topSig)|\(workStatus ?? "")"
        if key == lastPublicStatusKey && FileManager.default.fileExists(atPath: MacVPNConst.publicStatusPath) {
            return
        }
        let obj = PublicStatus(
            state: state,
            title: title,
            sub: sub,
            paused: paused,
            updated: MacVPNHelpers.isoNow(),
            global_vpn: globalVpn,
            ai_ks_active: ksActive,
            active_node: activeNode,
            top_nodes: topNodes,
            work_status: workStatus
        )
        if (try? MacVPNHelpers.writeJsonAtomic(MacVPNConst.publicStatusPath, value: obj, posixMode: 0o644)) != nil {
            lastPublicStatusKey = key
        }
    }

    private static func rotateLogsIfNeeded() {
        let fm = FileManager.default
        let maxBytes: UInt64 = 2 * 1024 * 1024
        let keepTail: UInt64 = 200 * 1024
        let logNames = ["chroxy.log", "charon.log", "sing-box.log", "ai-dns.log"]
        for name in logNames {
            let p = "\(MacVPNConst.logsDir)/\(name)"
            guard let attrs = try? fm.attributesOfItem(atPath: p),
                let sz = (attrs[.size] as? NSNumber)?.uint64Value,
                sz > maxBytes
            else { continue }
            let oldPath = "\(p).old"
            if name == "chroxy.log" {
                try? fm.removeItem(atPath: oldPath)
                try? fm.moveItem(atPath: p, toPath: oldPath)
            } else {
                // Save tail to .old and truncate in place so active daemon file descriptors keep logging
                if let fh = FileHandle(forReadingAtPath: p) {
                    let tailOff = sz > keepTail ? (sz - keepTail) : 0
                    fh.seek(toFileOffset: tailOff)
                    let tailData = fh.readDataToEndOfFile()
                    try? fh.close()
                    try? fm.removeItem(atPath: oldPath)
                    fm.createFile(atPath: oldPath, contents: tailData, attributes: [.posixPermissions: 0o644])
                }
                _ = Darwin.truncate(p, 0)
            }
        }
    }

    private static func fetchLiveVpnSummary(settings: AppSettings?) -> (activeNode: String?, topNodes: [ProxyNodeItem]?) {
        guard let secret = settings?.clash_secret, !secret.isEmpty else { return (nil, nil) }
        let res = MacVPNHelpers.httpRequestSync(
            url: "http://\(MacVPNConst.clashListen)/proxies",
            headers: ["Authorization": "Bearer \(secret)"],
            timeoutSec: 1.5
        )
        guard res.status >= 200 && res.status < 300,
            let data = res.data,
            let summary = CoreBridge.extractLiveVpnSummary(fromClashProxiesData: data, group: "VPN", limit: 5)
        else {
            return (nil, nil)
        }
        return (
            summary.displayNowTag.isEmpty ? nil : summary.displayNowTag,
            summary.topNodes.isEmpty ? nil : summary.topNodes
        )
    }

    private static func triggerBackgroundAiHeal() {
        aiHealLock.lock()
        if aiHealInFlight {
            aiHealLock.unlock()
            return
        }
        aiHealInFlight = true
        aiHealLock.unlock()

        DispatchQueue.global(qos: .utility).async {
            defer {
                aiHealLock.lock()
                aiHealInFlight = false
                aiHealLock.unlock()
            }
            let ctl = MacVPNConst.ctlInstalledPath
            guard FileManager.default.isExecutableFile(atPath: ctl) else { return }
            let res = MacVPNHelpers.runCommand(ctl, args: ["auto-pick-all-ai", "25"], timeoutSec: 40)
            guard res.code == 0,
                let data = res.stdout.data(using: .utf8),
                let parsed = try? JSONDecoder().decode(AutoPickAllAiResult.self, from: data)
            else {
                return
            }
            if parsed.items.contains(where: { $0.status == "picked" }) {
                MacVPNHelpers.appendLog("Автовосстановление ИИ: \(parsed.summary)")
                writeNotification(title: "Chroxy — обновлён ИИ-узел", text: parsed.summary, level: "info", event: "ai-auto-heal")
            }
        }
    }

    static func writeNotification(title: String, text: String, level: String = "info", event: String = "") {
        let obj = PublicNotification(
            id: UUID().uuidString.replacingOccurrences(of: "-", with: ""),
            title: title,
            text: text,
            level: level,
            event: event,
            ts: MacVPNHelpers.isoNow()
        )
        try? MacVPNHelpers.writeJsonAtomic(MacVPNConst.publicNotifyPath, value: obj, posixMode: 0o644)
    }

    private static func readGlobalIPv4() -> (router: String?, primaryInterface: String?) {
        let res = MacVPNHelpers.runCommand("/usr/sbin/scutil", stdinData: "show State:/Network/Global/IPv4\n".data(using: .utf8), timeoutSec: 4)
        var router: String?
        var pif: String?
        for line in res.stdout.components(separatedBy: .newlines) {
            let t = line.trimmingCharacters(in: .whitespaces)
            if t.hasPrefix("Router :") {
                router = t.components(separatedBy: ":").last?.trimmingCharacters(in: .whitespaces)
            } else if t.hasPrefix("PrimaryInterface :") {
                pif = t.components(separatedBy: ":").last?.trimmingCharacters(in: .whitespaces)
            }
        }
        return (router, pif)
    }

    private static func formatPhysicalGateway(router: String?, primaryInterface: String?) -> String? {
        guard let r = router, !r.isEmpty else { return nil }
        if r.hasPrefix("198.18.") || r.hasPrefix("198.19.") { return nil }
        return "\(primaryInterface ?? "?"):\(r)"
    }

    static func activePhysicalGateway() -> String? {
        let g = readGlobalIPv4()
        return formatPhysicalGateway(router: g.router, primaryInterface: g.primaryInterface)
    }

    static func conflictingVpnName(primaryInterface: String? = nil) -> String? {
        // 1. Primary interface is another utun/ipsec/ppp (excluding our utun198 and corporate 10.x)
        let pif = primaryInterface ?? readGlobalIPv4().primaryInterface
        if let pif, pif != MacVPNConst.tunInterfaceName,
            pif.hasPrefix("utun") || pif.hasPrefix("ipsec") || pif.hasPrefix("ppp") || pif.hasPrefix("tun")
        {
            let ifc = MacVPNHelpers.runCommand("/sbin/ifconfig", args: [pif], timeoutSec: 3)
            if !ifc.stdout.contains("inet 10.") {
                return "интерфейс \(pif)"
            }
        }
        // 2. macOS System Settings VPN connection active
        let nc = MacVPNHelpers.runCommand("/usr/sbin/scutil", args: ["--nc", "list"], timeoutSec: 4)
        for line in nc.stdout.components(separatedBy: .newlines) {
            if line.contains("(Connected)") || line.contains("(Connecting)") || line.contains("(Disconnecting)") {
                if let q1 = line.firstIndex(of: "\""), let q2 = line[line.index(after: q1)...].firstIndex(of: "\"") {
                    return "VPN «\(String(line[line.index(after: q1)..<q2]))»"
                }
                return "системный VPN"
            }
        }
        return nil
    }

    private static func listNetworkServices(includeDisabled: Bool) -> [String] {
        let res = MacVPNHelpers.runCommand("/usr/sbin/networksetup", args: ["-listallnetworkservices"], timeoutSec: 5)
        var out: [String] = []
        for (idx, line) in res.stdout.components(separatedBy: .newlines).enumerated() {
            if idx == 0 { continue }
            var t = line.trimmingCharacters(in: .whitespacesAndNewlines)
            if t.hasPrefix("*") {
                if !includeDisabled { continue }
                t.removeFirst()
            }
            if t.isEmpty || (!includeDisabled && t == "Happ") { continue }
            out.append(t)
        }
        return out
    }

    static func activeNetworkServices() -> [String] {
        listNetworkServices(includeDisabled: false)
    }

    private static func savedDnsPath(for svc: String) -> String {
        let safe = svc.replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: " ", with: "_")
        return "\(MacVPNConst.dnsSavedDir)/\(safe)"
    }

    private static func restoreServiceDns(svc: String) {
        let savedRaw = (try? String(contentsOfFile: savedDnsPath(for: svc), encoding: .utf8)) ?? "Empty"
        var args = ["-setdnsservers", svc]
        let prev = savedRaw.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        args.append(contentsOf: prev.isEmpty ? ["Empty"] : prev)
        _ = MacVPNHelpers.runCommand("/usr/sbin/networksetup", args: args, timeoutSec: 5)
    }

    static func applySystemDns(enabled: Bool) {
        if enabled {
            try? MacVPNHelpers.ensureDir(MacVPNConst.dnsSavedDir, posixMode: 0o755)
        }
        let target = MacVPNConst.dnsRedirectIP
        for svc in activeNetworkServices() {
            let curRes = MacVPNHelpers.runCommand("/usr/sbin/networksetup", args: ["-getdnsservers", svc], timeoutSec: 4)
            let curServers = curRes.stdout.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            let isRedirected = (curServers == [target])

            if enabled {
                if isRedirected { continue }
                let toSave = (curServers.first?.hasPrefix("There aren't") == true || curServers.isEmpty) ? ["Empty"] : curServers
                try? MacVPNHelpers.writeUtf8Atomic(savedDnsPath(for: svc), content: toSave.joined(separator: "\n") + "\n", posixMode: 0o644)
                _ = MacVPNHelpers.runCommand("/usr/sbin/networksetup", args: ["-setdnsservers", svc, target], timeoutSec: 5)
            } else if isRedirected {
                restoreServiceDns(svc: svc)
            }
        }
        AiKillSwitch.flushDns()
    }

    static func restoreSystemDnsUnconditionally() {
        let target = MacVPNConst.dnsRedirectIP
        for svc in listNetworkServices(includeDisabled: true) {
            let curRes = MacVPNHelpers.runCommand("/usr/sbin/networksetup", args: ["-getdnsservers", svc], timeoutSec: 4)
            let cur = curRes.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
            guard cur == target || cur == "172.19.0.2" else { continue }
            restoreServiceDns(svc: svc)
        }
        AiKillSwitch.flushDns()
    }

    static func hasTunInterface() -> Bool {
        let res = MacVPNHelpers.runCommand("/sbin/ifconfig", args: [MacVPNConst.tunInterfaceName], timeoutSec: 3)
        return res.code == 0 && res.stdout.contains("inet ")
    }

    static func stopSingBox() {
        if let pidStr = try? String(contentsOfFile: MacVPNConst.singBoxPidPath, encoding: .utf8),
            let pid = Int32(pidStr.trimmingCharacters(in: .whitespacesAndNewlines)), pid > 1
        {
            _ = Darwin.kill(pid, SIGTERM)
            for _ in 0..<25 {
                if Darwin.kill(pid, 0) != 0 { break }
                usleep(100_000)
            }
            if Darwin.kill(pid, 0) == 0 {
                _ = Darwin.kill(pid, SIGKILL)
            }
        }
        _ = MacVPNHelpers.runCommand("/usr/bin/pkill", args: ["-f", MacVPNConst.singBoxConfigPath], timeoutSec: 4)
        try? FileManager.default.removeItem(atPath: MacVPNConst.singBoxPidPath)
    }

    static func startSingBox() throws {
        stopSingBox()
        let sbBin = MacVPNConst.singBoxInstalledPath
        guard FileManager.default.isExecutableFile(atPath: sbBin),
            FileManager.default.fileExists(atPath: MacVPNConst.singBoxConfigPath)
        else {
            throw NSError(domain: "Chroxy", code: 60, userInfo: [NSLocalizedDescriptionKey: "Нет sing-box или конфига."])
        }
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: sbBin)
        proc.arguments = ["run", "-c", MacVPNConst.singBoxConfigPath]
        let bootErr = "\(MacVPNConst.logsDir)/sing-box-boot.err"
        FileManager.default.createFile(atPath: bootErr, contents: nil, attributes: [.posixPermissions: 0o644])
        if let fh = FileHandle(forWritingAtPath: bootErr) {
            proc.standardOutput = fh
            proc.standardError = fh
        }
        try proc.run()
        try MacVPNHelpers.writeUtf8Atomic(MacVPNConst.singBoxPidPath, content: "\(proc.processIdentifier)\n", posixMode: 0o644)
    }

    private static var shouldExit = false

    static func runDaemonLoop() {
        try? MacVPNHelpers.ensureDir(MacVPNConst.dataRoot, posixMode: 0o755)
        try? MacVPNHelpers.ensureDir(MacVPNConst.logsDir, posixMode: 0o755)

        let lockFd = Darwin.open(MacVPNConst.lockFilePath, O_CREAT | O_RDWR | O_EXLOCK | O_NONBLOCK, 0o644)
        guard lockFd >= 0 else {
            return
        }
        defer {
            Darwin.close(lockFd)
        }

        let eventMonitor = SystemEventMonitor()
        eventMonitor.start()
        defer { eventMonitor.stop() }

        let termSrc = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .global())
        signal(SIGTERM, SIG_IGN)
        termSrc.setEventHandler {
            shouldExit = true
            eventMonitor.signalExit()
        }
        termSrc.resume()

        let intSrc = DispatchSource.makeSignalSource(signal: SIGINT, queue: .global())
        signal(SIGINT, SIG_IGN)
        intSrc.setEventHandler {
            shouldExit = true
            eventMonitor.signalExit()
        }
        intSrc.resume()

        MacVPNHelpers.appendLog("Сторож Chroxy запущен.")

        var lastGateway: String?
        var lastConflict: String?
        var sbFailures = 0
        var sbNextTry = Date.distantPast
        var ikeFailures = 0
        var ikeNextTry = Date.distantPast
        var ikeLastFailover = Date.distantPast
        var ikeLastHealthCheck = Date.distantPast
        var ikeHealthFails = 0
        var lastAuthFail = false
        var lastLoopTime = Date()
        var lastNetEventLog = Date.distantPast
        var failedWorkHosts: [String] = []
        var ikeRouteLostSince: Date? = nil
        var ikePingPongCount = 0
        var ikeConnectedSince: Date? = nil
        var notifiedDupSession = false
        var lastLogRotate = Date.distantPast
        var lastAiHealCheck = Date()
        var pendingAiHealAt: Date? = nil
        var lastVpnSummaryAt = Date.distantPast
        var cachedActiveNode: String? = nil
        var cachedTopNodes: [ProxyNodeItem]? = nil

        while !shouldExit {
            var loopSleepSec: TimeInterval = 6
            autoreleasepool {
                let fm = FileManager.default
                let now = Date()
                if now.timeIntervalSince(lastLogRotate) >= 300 {
                    lastLogRotate = now
                    rotateLogsIfNeeded()
                }
                let jump = now.timeIntervalSince(lastLoopTime)
                lastLoopTime = now
                let ev = eventMonitor.consumeEvents()
                if ev.woke || jump > 45 {
                    let msg =
                        ev.woke
                        ? "Система вышла из сна (IOKit) — сразу проверяем сеть, DNS и рабочий VPN."
                        : "Обнаружен выход системы из сна (\(Int(jump)) с) — сбрасываем таймеры и DNS."
                    MacVPNHelpers.appendLog(msg)
                    ikeNextTry = Date.distantPast
                    ikeLastFailover = Date.distantPast
                    ikeLastHealthCheck = now.addingTimeInterval(-125)
                    ikeHealthFails = 0
                    failedWorkHosts = []
                    ikeRouteLostSince = nil
                    sbNextTry = Date.distantPast
                    AiKillSwitch.flushDns()
                    if ev.woke { usleep(800_000) }
                } else if ev.netChanged {
                    usleep(700_000)
                    if now.timeIntervalSince(lastNetEventLog) >= 4 {
                        lastNetEventLog = now
                        MacVPNHelpers.appendLog("Событие изменения сети (SCDynamicStore) — проверяем шлюз и туннели.")
                        if activePhysicalGateway() != lastGateway
                            || !StrongSwan.isConnectedWithRoute(subnet: MacVPNHelpers.effectiveWorkSubnet(MacVPNHelpers.readSettings()))
                        {
                            ikeLastHealthCheck = now.addingTimeInterval(-125)
                            ikeNextTry = Date.distantPast
                        }
                        sbNextTry = Date.distantPast
                        AiKillSwitch.flushDns()
                    }
                }

                var settings = MacVPNHelpers.readSettings()
                let globalVpn = settings?.global_vpn_mode ?? false

                // 1. Manual pause
                if fm.fileExists(atPath: MacVPNConst.pausedFlagPath) {
                    applySystemDns(enabled: false)
                    if MacVPNHelpers.isSingBoxPidAlive() {
                        MacVPNHelpers.appendLog("Пауза — останавливаем sing-box.")
                        stopSingBox()
                    }
                    if StrongSwan.isCharonAlive() { StrongSwan.stopCharon() }
                    writePublicStatus(state: "warn", title: "На паузе", sub: "Туннели остановлены вручную", paused: true, globalVpn: globalVpn)
                    loopSleepSec = 5
                    return
                }

                // 2. Physical gateway check (single scutil call shared with conflict check)
                let globalV4 = readGlobalIPv4()
                guard let gw = formatPhysicalGateway(router: globalV4.router, primaryInterface: globalV4.primaryInterface) else {
                    if lastGateway != nil {
                        MacVPNHelpers.appendLog("Физическая сеть потеряна, ждём восстановления.")
                        lastGateway = nil
                    }
                    applySystemDns(enabled: false)
                    writePublicStatus(state: "muted", title: "Нет сети", sub: "Ожидание подключения к интернету", paused: false, globalVpn: globalVpn)
                    loopSleepSec = 5
                    return
                }

                if gw != lastGateway {
                    if lastGateway != nil {
                        MacVPNHelpers.appendLog("Сменился шлюз сети (\(lastGateway ?? "") -> \(gw)) — переподключаем рабочий VPN.")
                        if StrongSwan.isCharonAlive() { StrongSwan.stopCharon() }
                        pendingAiHealAt = now.addingTimeInterval(20)
                    }
                    lastGateway = gw
                    ikeNextTry = Date.distantPast
                    ikeFailures = 0
                    ikeLastFailover = Date.distantPast
                    ikeLastHealthCheck = now.addingTimeInterval(-125)
                    ikeHealthFails = 0
                    failedWorkHosts = []
                    ikeRouteLostSince = nil
                    ikePingPongCount = 0
                    ikeConnectedSince = nil
                    notifiedDupSession = false
                    lastAuthFail = false
                }

                // 3. Conflicting VPN check
                if let conflict = conflictingVpnName(primaryInterface: globalV4.primaryInterface) {
                    if conflict != lastConflict {
                        MacVPNHelpers.appendLog("Обнаружен другой VPN (\(conflict)) — ставим Chroxy на паузу.")
                        try? MacVPNHelpers.writeUtf8Atomic(MacVPNConst.conflictFlagPath, content: conflict, posixMode: 0o644)
                        writeNotification(
                            title: "Chroxy на паузе", text: "Обнаружен \(conflict). Работа возобновится после его закрытия.", level: "warn", event: "conflict")
                        lastConflict = conflict
                    }
                    applySystemDns(enabled: false)
                    if MacVPNHelpers.isSingBoxPidAlive() { stopSingBox() }
                    if StrongSwan.isCharonAlive() { StrongSwan.stopCharon() }
                    writePublicStatus(state: "warn", title: "Пауза (другой VPN)", sub: "Обнаружен \(conflict)", paused: false, globalVpn: globalVpn)
                    loopSleepSec = 8
                    return
                } else if lastConflict != nil {
                    MacVPNHelpers.appendLog("Конфликтный VPN (\(lastConflict ?? "")) закрыт — возобновляем работу.")
                    lastConflict = nil
                    try? fm.removeItem(atPath: MacVPNConst.conflictFlagPath)
                } else if fm.fileExists(atPath: MacVPNConst.conflictFlagPath) {
                    try? fm.removeItem(atPath: MacVPNConst.conflictFlagPath)
                }

                // 4. Reload flag
                if fm.fileExists(atPath: MacVPNConst.reloadFlagPath) {
                    MacVPNHelpers.appendLog("Получен флаг reload — перезапускаем sing-box.")
                    applySystemDns(enabled: false)
                    stopSingBox()
                    AiKillSwitch.flushDns()
                    try? fm.removeItem(atPath: MacVPNConst.reloadFlagPath)
                    sbNextTry = Date.distantPast
                    sbFailures = 0
                }

                // 5. Sing-box control
                if !MacVPNHelpers.isSingBoxPidAlive() {
                    applySystemDns(enabled: false)
                    if fm.isExecutableFile(atPath: MacVPNConst.singBoxInstalledPath),
                        fm.fileExists(atPath: MacVPNConst.singBoxConfigPath),
                        now >= sbNextTry
                    {
                        do {
                            try startSingBox()
                            var tunUp = false
                            for _ in 0..<25 {
                                if hasTunInterface() { tunUp = true; break }
                                usleep(200_000)
                            }
                            if MacVPNHelpers.isSingBoxPidAlive() && tunUp {
                                MacVPNHelpers.appendLog("sing-box запущен (\(MacVPNConst.tunInterfaceName) активен).")
                                sbFailures = 0
                                sbNextTry = Date.distantPast
                            } else {
                                sbFailures += 1
                                let delays = [5, 15, 60]
                                let d = delays[min(sbFailures - 1, delays.count - 1)]
                                sbNextTry = now.addingTimeInterval(TimeInterval(d))
                                MacVPNHelpers.appendLog("sing-box не поднял TUN (повтор через \(d) с).")
                            }
                        } catch {
                            sbFailures += 1
                            sbNextTry = now.addingTimeInterval(15)
                            MacVPNHelpers.appendLog("Ошибка запуска sing-box: \(error.localizedDescription)")
                        }
                    }
                } else if hasTunInterface() {
                    applySystemDns(enabled: true)
                }

                // 6. Secondary IKEv2 control
                let workEnabled = settings?.work_vpn_enabled ?? false
                let workAuto = settings?.work_vpn_auto_host ?? false
                let workPool = MacVPNHelpers.effectiveWorkPool(settings)
                let workSubnet = MacVPNHelpers.effectiveWorkSubnet(settings)
                let workCheckHost = MacVPNHelpers.effectiveWorkCheckHost(settings)
                var currentHost = MacVPNHelpers.effectiveWorkHost(settings)

                if workEnabled, !currentHost.isEmpty, !workSubnet.isEmpty, let creds = MacVPNHelpers.readWorkCredentials(), !creds.username.isEmpty {
                    let recentDeletes = StrongSwan.countRecentServerDeletes(withinSeconds: 60)
                    var connected = StrongSwan.isConnectedWithRoute(subnet: workSubnet)
                    if recentDeletes >= 3 && now >= ikeNextTry {
                        StrongSwan.stopCharon()
                        ikePingPongCount += 1
                        let pauseSec = min(300, 60 * ikePingPongCount)
                        ikeNextTry = now.addingTimeInterval(TimeInterval(pauseSec))
                        ikeRouteLostSince = nil
                        ikeConnectedSince = nil
                        connected = false
                        MacVPNHelpers.appendLog(
                            "Рабочий VPN (\(currentHost)) многократно отключён сервером — пауза \(pauseSec) с (возможно, логин уже используется на другом устройстве)."
                        )
                        if !notifiedDupSession {
                            notifiedDupSession = true
                            writeNotification(
                                title: "Chroxy — рабочий VPN отключён сервером",
                                text: "Возможно, этот логин уже активен на другом устройстве. Повтор через \(pauseSec) с.",
                                level: "warn",
                                event: "work-dup-session"
                            )
                        }
                    }

                    if connected {
                        ikeRouteLostSince = nil
                        if ikeConnectedSince == nil {
                            ikeConnectedSince = now
                        } else if now.timeIntervalSince(ikeConnectedSince!) >= 60 {
                            ikePingPongCount = 0
                            notifiedDupSession = false
                        }
                        let hcInterval: TimeInterval = (ikeHealthFails > 0) ? 15 : 120
                        if !workCheckHost.isEmpty && now.timeIntervalSince(ikeLastHealthCheck) >= hcInterval {
                            ikeLastHealthCheck = now
                            if IkeProbe.testTcpConnect(host: workCheckHost, port: 443, timeoutMs: 3000).ok {
                                ikeHealthFails = 0
                            } else {
                                ikeHealthFails += 1
                                MacVPNHelpers.appendLog("Проверка доп. VPN (\(currentHost) -> \(workCheckHost)) не ответила (\(ikeHealthFails)/3).")
                                if ikeHealthFails >= 3 {
                                    ikeHealthFails = 0
                                    MacVPNHelpers.appendLog("Дополнительный VPN (\(currentHost)) не отвечает — переподключаем.")
                                    StrongSwan.stopCharon()
                                    if workAuto && workPool.count > 1 && now.timeIntervalSince(ikeLastFailover) >= 120 {
                                        ikeLastFailover = now
                                        let pick = IkeProbe.selectBestWorkVpnHost(candidates: workPool, preferExcludeHosts: [currentHost])
                                        if let best = pick.best_host, best.lowercased() != currentHost.lowercased(), var upd = settings {
                                            upd.work_vpn_host = best
                                            settings = upd
                                            try? MacVPNHelpers.saveSettings(upd)
                                            MacVPNHelpers.appendLog("Автопереключение доп. VPN: \(currentHost) -> \(best) (\(pick.best_rtt_ms) мс)")
                                            writeNotification(
                                                title: "Chroxy — смена IKEv2 сервера", text: "\(currentHost) -> \(best) (\(pick.best_rtt_ms) мс)",
                                                level: "info", event: "work-failover")
                                            currentHost = best
                                        }
                                    }
                                    ikeFailures += 1
                                    ikeNextTry = Date.distantPast
                                    connected = false
                                }
                            }
                        }
                    }

                    if !connected && now >= ikeNextTry {
                        var shouldRestartCharon = true
                        if StrongSwan.isCharonAlive() && !StrongSwan.didAuthFailRecently() && StrongSwan.didServerRejectCurrentRun() == nil {
                            if ikeRouteLostSince == nil {
                                ikeRouteLostSince = now
                                shouldRestartCharon = false
                            } else if now.timeIntervalSince(ikeRouteLostSince!) < 20 {
                                shouldRestartCharon = false
                            } else {
                                MacVPNHelpers.appendLog(
                                    "20 с нет маршрута \(workSubnet) через туннель — перезапускаем IKEv2 VPN (\(currentHost)).")
                                ikeRouteLostSince = nil
                            }
                        } else {
                            ikeRouteLostSince = nil
                        }
                        if shouldRestartCharon {
                            do {
                                try StrongSwan.writeConfigs(serverAddress: currentHost, subnet: workSubnet, username: creds.username, password: creds.password)
                                try StrongSwan.startCharonAndLoad()
                                usleep(700_000)
                                let sasPre = StrongSwan.runSwanctl(args: ["--list-sas"], timeoutSec: 3)
                                if !sasPre.stdout.contains("workvpn") {
                                    _ = StrongSwan.runSwanctl(args: ["--initiate", "--child", "workvpn"], timeoutSec: 12)
                                }
                                var ok = false
                                for _ in 0..<24 {
                                    if StrongSwan.isConnectedWithRoute(expectedHost: currentHost, subnet: workSubnet) { ok = true; break }
                                    if StrongSwan.didAuthFailRecently() { break }
                                    if StrongSwan.didServerRejectCurrentRun() != nil { break }
                                    usleep(500_000)
                                }
                                if ok {
                                    MacVPNHelpers.appendLog("Рабочий VPN подключён (\(currentHost)).")
                                    ikeFailures = 0
                                    ikeHealthFails = 0
                                    failedWorkHosts = []
                                    ikeRouteLostSince = nil
                                    ikeConnectedSince = Date()
                                    ikeLastHealthCheck = Date()
                                    lastAuthFail = false
                                    ikeNextTry = Date.distantPast
                                } else if StrongSwan.didAuthFailRecently() {
                                    StrongSwan.stopCharon()
                                    if !lastAuthFail {
                                        writeNotification(
                                            title: "Chroxy — ошибка рабочего VPN (691)", text: "Проверьте логин и пароль в приложении Chroxy.", level: "err",
                                            event: "work-auth-691")
                                    }
                                    lastAuthFail = true
                                    ikeFailures += 1
                                    ikeNextTry = now.addingTimeInterval(600)
                                    MacVPNHelpers.appendLog("Ошибка авторизации рабочего VPN (код 691). Обновите пароль в Chroxy.")
                                } else {
                                    let rejected = StrongSwan.didServerRejectCurrentRun() != nil
                                    StrongSwan.stopCharon()
                                    ikeFailures += 1
                                    var switched = false
                                    if workAuto && workPool.count > 1 && (rejected || ikeFailures >= 2)
                                        && (rejected || now.timeIntervalSince(ikeLastFailover) >= 120)
                                    {
                                        let lowCur = currentHost.lowercased()
                                        if !failedWorkHosts.contains(lowCur) { failedWorkHosts.append(lowCur) }
                                        let pick = IkeProbe.selectBestWorkVpnHost(candidates: workPool, preferExcludeHosts: failedWorkHosts)
                                        if let cand = pick.ranked_hosts.first(where: { !failedWorkHosts.contains($0.lowercased()) }), var upd = settings {
                                            ikeLastFailover = now
                                            upd.work_vpn_host = cand
                                            settings = upd
                                            try? MacVPNHelpers.saveSettings(upd)
                                            MacVPNHelpers.saveUiSnapshot(settings: upd, workUser: creds.username, hasPass: !creds.password.isEmpty)
                                            MacVPNHelpers.appendLog("Автопереключение рабочего VPN: \(currentHost) -> \(cand)")
                                            writeNotification(
                                                title: "Chroxy — смена рабочего сервера", text: "\(currentHost) -> \(cand)", level: "info",
                                                event: "work-failover")
                                            ikeFailures = 0
                                            ikeHealthFails = 0
                                            ikeNextTry = Date.distantPast
                                            switched = true
                                        } else {
                                            failedWorkHosts = []
                                            ikeLastFailover = now
                                        }
                                    }
                                    if !switched {
                                        let delays = [15, 30, 60, 180]
                                        let d = delays[min(ikeFailures - 1, delays.count - 1)]
                                        ikeNextTry = now.addingTimeInterval(TimeInterval(d))
                                        MacVPNHelpers.appendLog("Не удалось подключить рабочий VPN к \(currentHost), повтор через \(d) с.")
                                    }
                                }
                            } catch {
                                ikeFailures += 1
                                ikeNextTry = now.addingTimeInterval(30)
                                MacVPNHelpers.appendLog("Исключение при запуске рабочего VPN: \(error.localizedDescription)")
                            }
                        }
                    }
                } else if StrongSwan.isCharonAlive() {
                    StrongSwan.stopCharon()
                }

                // 6b. Background self-healing for AI nodes (hourly or 20s after network change)
                if MacVPNHelpers.isSingBoxPidAlive() && hasTunInterface() {
                    let duePeriodic = now.timeIntervalSince(lastAiHealCheck) >= 3600
                    let dueNetChange = (pendingAiHealAt != nil && now >= pendingAiHealAt!)
                    if duePeriodic || dueNetChange {
                        lastAiHealCheck = now
                        pendingAiHealAt = nil
                        triggerBackgroundAiHeal()
                    }
                }

                // 7. Public status
                if MacVPNHelpers.isSingBoxPidAlive() {
                    if now.timeIntervalSince(lastVpnSummaryAt) >= 30 || cachedActiveNode == nil {
                        lastVpnSummaryAt = now
                        let summary = fetchLiveVpnSummary(settings: settings)
                        cachedActiveNode = summary.activeNode
                        cachedTopNodes = summary.topNodes
                    }
                    let prefix = globalVpn ? "весь трафик · " : ""
                    let workConnected = workEnabled && StrongSwan.isConnectedWithRoute(subnet: workSubnet)
                    let workStatusStr: String? =
                        workEnabled ? (workConnected ? currentHost : (now < ikeNextTry ? "пауза (конфликт сессии)" : "подключается")) : nil
                    let workNote =
                        workEnabled
                        ? (workConnected
                            ? "рабочий VPN (\(currentHost))" : (now < ikeNextTry && notifiedDupSession ? "рабочий VPN на паузе" : "рабочий VPN подключается"))
                        : "без рабочего VPN"
                    writePublicStatus(
                        state: "ok",
                        title: "Работает в фоне",
                        sub: "\(prefix)\(workNote)",
                        paused: false,
                        globalVpn: globalVpn,
                        activeNode: cachedActiveNode,
                        topNodes: cachedTopNodes,
                        workStatus: workStatusStr
                    )
                } else {
                    cachedActiveNode = nil
                    cachedTopNodes = nil
                    writePublicStatus(state: "err", title: "sing-box не запущен", sub: "Ожидание перезапуска", paused: false, globalVpn: globalVpn)
                }
            }
            if !shouldExit {
                eventMonitor.wait(seconds: loopSleepSec)
            }
        }

        // Shutdown cleanup
        applySystemDns(enabled: false)
        stopSingBox()
        StrongSwan.stopCharon()
        if FileManager.default.fileExists(atPath: MacVPNConst.logsDir) {
            MacVPNHelpers.appendLog("Сторож Chroxy остановлен.")
        }
    }
}
