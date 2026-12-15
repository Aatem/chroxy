import Foundation
import Darwin
import ChroxyShared


extension MacVPNCtlMain {
    private static func xmlEscape(_ s: String) -> String {
        s
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
    }

    static func renderLaunchdPlist(
        label: String,
        programArguments: [String],
        runAtLoad: Bool = false,
        keepAlive: Bool = false,
        calendarHour: Int? = nil,
        calendarMinute: Int? = nil,
        logPath: String? = nil
    ) -> String {
        let argsXml = programArguments.map { "        <string>\(xmlEscape($0))</string>" }.joined(separator: "\n")
        var entries: [String] = [
            "    <key>Label</key><string>\(xmlEscape(label))</string>",
            "    <key>ProgramArguments</key>",
            "    <array>",
            argsXml,
            "    </array>",
        ]
        if runAtLoad { entries.append("    <key>RunAtLoad</key><true/>") }
        if keepAlive { entries.append("    <key>KeepAlive</key><true/>") }
        if let hour = calendarHour, let minute = calendarMinute {
            entries.append("    <key>StartCalendarInterval</key>")
            entries.append("    <dict>")
            entries.append("        <key>Hour</key><integer>\(hour)</integer>")
            entries.append("        <key>Minute</key><integer>\(minute)</integer>")
            entries.append("    </dict>")
        }
        if let logPath, !logPath.isEmpty {
            let esc = xmlEscape(logPath)
            entries.append("    <key>StandardOutPath</key><string>\(esc)</string>")
            entries.append("    <key>StandardErrorPath</key><string>\(esc)</string>")
        }
        return """
            <?xml version="1.0" encoding="UTF-8"?>
            <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
            <plist version="1.0">
            <dict>
            \(entries.joined(separator: "\n"))
            </dict>
            </plist>
            """
    }

    private static func installFile(from src: String, to dst: String, mode: Int = 0o755) throws {
        let fm = FileManager.default
        guard src != dst, fm.fileExists(atPath: src) else { return }
        if fm.fileExists(atPath: dst) { try? fm.removeItem(atPath: dst) }
        try fm.copyItem(atPath: src, toPath: dst)
        try fm.setAttributes([.posixPermissions: mode], ofItemAtPath: dst)
    }

    private static func stopServicesAndTunnels(bootoutWatchdog: Bool = true) {
        if bootoutWatchdog {
            _ = MacVPNHelpers.runCommand("/bin/launchctl", args: ["bootout", "system/\(MacVPNConst.watchdogLabel)"], timeoutSec: 5)
        }
        Watchdog.restoreSystemDnsUnconditionally()
        Watchdog.stopSingBox()
        StrongSwan.stopCharon()
    }

    static func installCharonAndCerts(from resDir: String) throws {
        let fm = FileManager.default
        try MacVPNHelpers.ensureDir(MacVPNConst.dataRoot, posixMode: 0o755)
        try MacVPNHelpers.ensureDir(MacVPNConst.binDir, posixMode: 0o755)
        try MacVPNHelpers.ensureDir(MacVPNConst.certsDir, posixMode: 0o755)
        try MacVPNHelpers.ensureDir(MacVPNConst.logsDir, posixMode: 0o755)

        guard !resDir.isEmpty else { return }
        for (srcRel, dst) in [
            ("bin/charon", MacVPNConst.charonInstalledPath),
            ("bin/swanctl", MacVPNConst.swanctlInstalledPath),
        ] {
            try installFile(from: "\(resDir)/\(srcRel)", to: dst)
        }

        let bundleCerts = "\(resDir)/certs"
        if let certs = try? fm.contentsOfDirectory(atPath: bundleCerts) {
            for c in certs where c.hasSuffix(".pem") {
                try? installFile(from: "\(bundleCerts)/\(c)", to: "\(MacVPNConst.certsDir)/\(c)", mode: 0o644)
            }
        }
    }

    static func tryWorkHosts(
        _ candidates: [String],
        subnet: String,
        username: String,
        password: String,
        timeoutSec: Int,
        saveCredentials: Bool
    ) -> (connectedHost: String?, triedHosts: [String], lastError: Error?, authError691: Error?) {
        var tried: [String] = []
        var lastError: Error?
        for cand in candidates {
            tried.append(cand)
            do {
                try StrongSwan.setupAndTest(
                    serverAddress: cand,
                    subnet: subnet,
                    username: username,
                    password: password,
                    timeoutSec: timeoutSec,
                    saveCredentials: saveCredentials
                )
                return (cand, tried, nil, nil)
            } catch let e as NSError {
                if e.code == 691 {
                    return (nil, tried, e, e)
                }
                lastError = e
            }
        }
        return (nil, tried, lastError, nil)
    }

    static func runPickWorkLive(requestPath: String) throws -> PickWorkLiveResult {
        guard geteuid() == 0 else { throw err("Требуются права администратора.") }
        guard let req = MacVPNHelpers.readJson(requestPath, as: PickWorkAuthRequest.self) else {
            throw err("Не удалось прочитать параметры подбора сервера.")
        }
        let user = req.username.trimmingCharacters(in: .whitespacesAndNewlines)
        let pass = !req.password.isEmpty ? req.password : (MacVPNHelpers.readWorkCredentials()?.password ?? "")
        guard !user.isEmpty && !pass.isEmpty else {
            throw err("Введите логин и пароль рабочего VPN перед подбором рабочего сервера.")
        }

        try installCharonAndCerts(from: req.bundle_resources_dir)
        let fm = FileManager.default
        let watchdogWasRunning = MacVPNHelpers.runCommand("/bin/launchctl", args: ["print", "system/\(MacVPNConst.watchdogLabel)"], timeoutSec: 3).code == 0
        if watchdogWasRunning {
            _ = MacVPNHelpers.runCommand("/bin/launchctl", args: ["bootout", "system/\(MacVPNConst.watchdogLabel)"], timeoutSec: 8)
            Watchdog.restoreSystemDnsUnconditionally()
        }
        StrongSwan.stopCharon()

        let prevSwanctl = try? String(contentsOfFile: MacVPNConst.swanCtlConfPath, encoding: .utf8)
        let prevSecret = try? String(contentsOfFile: MacVPNConst.workSecretConfPath, encoding: .utf8)
        defer {
            StrongSwan.stopCharon()
            // Restore previous strongSwan config if MacVPN was already installed so Settings remain consistent until user clicks Сохранить
            if fm.fileExists(atPath: MacVPNConst.settingsPath) {
                if let prevSwanctl { try? MacVPNHelpers.writeUtf8Atomic(MacVPNConst.swanCtlConfPath, content: prevSwanctl, posixMode: 0o600) }
                if let prevSecret { try? MacVPNHelpers.writeUtf8Atomic(MacVPNConst.workSecretConfPath, content: prevSecret, posixMode: 0o600) }
            } else {
                try? fm.removeItem(atPath: MacVPNConst.swanCtlConfPath)
                try? fm.removeItem(atPath: MacVPNConst.workSecretConfPath)
            }
            if watchdogWasRunning && fm.fileExists(atPath: MacVPNConst.watchdogPlistPath) {
                _ = MacVPNHelpers.runCommand("/bin/launchctl", args: ["bootstrap", "system", MacVPNConst.watchdogPlistPath], timeoutSec: 6)
                sleep(2)
            }
        }

        let prevSettings = MacVPNHelpers.readSettings()
        var pool = MacVPNHelpers.normalizeHostPool(req.work_vpn_pool)
        if pool.isEmpty {
            let single = MacVPNHelpers.normalizeHost(req.work_vpn_host ?? "")
            if !single.isEmpty && MacVPNHelpers.isValidHostOrIP(single) {
                pool = [single]
            } else {
                pool = MacVPNHelpers.effectiveWorkPool(prevSettings)
            }
        }
        guard !pool.isEmpty else {
            throw err("Укажите адрес сервера или пул серверов IKEv2 перед подбором.")
        }
        let subnet = MacVPNHelpers.normalizeIPv4CIDR(req.work_vpn_subnet ?? "")
        let effSubnet = subnet.isEmpty ? MacVPNHelpers.effectiveWorkSubnet(prevSettings) : subnet
        guard !effSubnet.isEmpty else {
            throw err("Укажите подсеть CIDR (например, 10.10.0.0/16) перед подбором.")
        }

        let pick = IkeProbe.selectBestWorkVpnHost(candidates: pool)
        let rttMap = Dictionary(uniqueKeysWithValues: pick.results.map { ($0.host, $0.rtt_ms) })
        var candidates = Array(pick.ranked_hosts.prefix(6))
        if candidates.isEmpty {
            candidates = Array(pool.prefix(6))
        }

        let res = tryWorkHosts(candidates, subnet: effSubnet, username: user, password: pass, timeoutSec: 12, saveCredentials: false)
        if let host = res.connectedHost {
            return PickWorkLiveResult(
                best_host: host,
                best_rtt_ms: rttMap[host] ?? -1,
                ranked_hosts: pick.ranked_hosts,
                tried_hosts: res.triedHosts,
                error: nil
            )
        }
        let errText =
            (res.authError691 ?? res.lastError).map { MacVPNHelpers.humanizeError($0) }
            ?? "Ни один сервер не принял IKEv2-подключение."
        return PickWorkLiveResult(
            best_host: nil,
            best_rtt_ms: -1,
            ranked_hosts: pick.ranked_hosts,
            tried_hosts: res.triedHosts,
            error: errText
        )
    }

    static func runInstall(requestPath: String) throws {
        guard geteuid() == 0 else { throw err("Требуются права администратора.") }
        guard let req = MacVPNHelpers.readJson(requestPath, as: InstallRequest.self) else {
            throw err("Не удалось прочитать параметры установки.")
        }

        let prevSettingsRaw = try? String(contentsOfFile: MacVPNConst.settingsPath, encoding: .utf8)
        let prevSettings = MacVPNHelpers.readSettings()
        let prevCred = MacVPNHelpers.readWorkCredentials()

        // Stop watchdog only if updating binaries or already running
        stopServicesAndTunnels()

        let resDir = req.bundle_resources_dir
        let fm = FileManager.default
        try installCharonAndCerts(from: resDir)
        try MacVPNHelpers.ensureDir(MacVPNConst.listsDir, posixMode: 0o755)
        try MacVPNHelpers.ensureDir(MacVPNConst.rulesDir, posixMode: 0o755)
        try MacVPNHelpers.ensureDir(MacVPNConst.dnsSavedDir, posixMode: 0o755)

        // Install binaries from Chroxy.app bundle
        for (src, dst) in [
            (CommandLine.arguments[0], MacVPNConst.ctlInstalledPath),
            ("\(resDir)/bin/sing-box", MacVPNConst.singBoxInstalledPath),
            ("\(resDir)/bin/chroxy-core", MacVPNConst.coreInstalledPath),
        ] {
            try installFile(from: src, to: dst)
        }

        // Copy initial lists if missing
        ListsAndProfile.initializeUserListsDir(fallbackListsDir: "\(resDir)/lists")

        // Copy bundled rules if newer or missing
        let bundleRules = "\(resDir)/rules"
        var hasBundledRules = false
        if let srsFiles = try? fm.contentsOfDirectory(atPath: bundleRules) {
            for f in srsFiles where f.hasSuffix(".srs") {
                hasBundledRules = true
                let src = "\(bundleRules)/\(f)"
                let dst = "\(MacVPNConst.rulesDir)/\(f)"
                var shouldCopy = !fm.fileExists(atPath: dst)
                if !shouldCopy,
                    let a1 = try? fm.attributesOfItem(atPath: src)[.modificationDate] as? Date,
                    let a2 = try? fm.attributesOfItem(atPath: dst)[.modificationDate] as? Date,
                    a1 > a2
                {
                    shouldCopy = true
                }
                if shouldCopy {
                    if fm.fileExists(atPath: dst) { try? fm.removeItem(atPath: dst) }
                    try? fm.copyItem(atPath: src, toPath: dst)
                    try? fm.setAttributes([.posixPermissions: 0o644], ofItemAtPath: dst)
                }
            }
        }

        var subUrl = req.sub_url.trimmingCharacters(in: .whitespacesAndNewlines)
        if subUrl.isEmpty && req.keep_saved_sub, let savedSub = prevSettings?.sub_url, !savedSub.isEmpty {
            subUrl = savedSub
        }
        guard subUrl.hasPrefix("http://") || subUrl.hasPrefix("https://"), !subUrl.contains(" ") else {
            throw err("Ссылка подписки должна начинаться с http:// или https:// и не содержать пробелов.")
        }

        var finalWorkPool = MacVPNHelpers.normalizeHostPool(req.work_vpn_pool)
        if finalWorkPool.isEmpty, let prevPool = prevSettings?.work_vpn_pool {
            finalWorkPool = MacVPNHelpers.normalizeHostPool(prevPool)
        }
        var finalWorkHost = MacVPNHelpers.normalizeHost(req.work_vpn_host)
        if finalWorkHost.isEmpty {
            finalWorkHost = finalWorkPool.first ?? MacVPNHelpers.effectiveWorkHost(prevSettings)
        }
        let finalWorkSubnet = MacVPNHelpers.normalizeIPv4CIDR(req.work_vpn_subnet ?? prevSettings?.work_vpn_subnet ?? "")
        let finalWorkCheckHost = MacVPNHelpers.normalizeHost(req.work_vpn_check_host ?? prevSettings?.work_vpn_check_host ?? "")
        var workPass = req.work_pass
        if req.work_vpn_enabled {
            if !MacVPNHelpers.isValidIPv4CIDR(finalWorkSubnet) {
                throw err("Укажите корректную подсеть IKEv2 VPN в формате CIDR (например, 10.10.0.0/16).")
            }
            if req.work_vpn_auto_host {
                if finalWorkPool.isEmpty && MacVPNHelpers.isValidHostOrIP(finalWorkHost) {
                    finalWorkPool = [finalWorkHost]
                }
                if finalWorkPool.isEmpty {
                    throw err("Укажите хотя бы один сервер в пуле серверов IKEv2.")
                }
            } else if !MacVPNHelpers.isValidHostOrIP(finalWorkHost) {
                throw err("Укажите корректный адрес сервера дополнительного VPN.")
            }
            if !finalWorkCheckHost.isEmpty && !MacVPNHelpers.isValidHostOrIP(finalWorkCheckHost) {
                throw err("Укажите корректный проверочный хост (домен или IPv4) либо оставьте поле пустым.")
            }
            let user = req.work_user.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !user.isEmpty else {
                throw err("Укажите логин дополнительного VPN или снимите галочку.")
            }
            if workPass.isEmpty {
                if req.keep_saved_pass, let saved = prevCred?.password, !saved.isEmpty {
                    workPass = saved
                } else {
                    throw err("Укажите пароль дополнительного VPN.")
                }
            }
        }

        var finalAiServices: [String: AiServiceConfig]?
        if let reqServices = req.ai_services {
            var built: [String: AiServiceConfig] = [:]
            for svc in MacVPNConst.aiServices {
                let rawCfg = reqServices[svc.id] ?? AiServiceConfig(auto: true, node: "", has_saved_link: nil)
                var nodeVal = rawCfg.node.trimmingCharacters(in: .whitespacesAndNewlines)
                if !rawCfg.auto && nodeVal.isEmpty {
                    nodeVal = prevSettings?.ai_services?[svc.id]?.node.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                }
                if req.ai_dedicated_enabled && !rawCfg.auto && nodeVal.isEmpty {
                    throw err("Для \(svc.label) снят автовыбор, но не указан узел.")
                }
                built[svc.id] = AiServiceConfig(auto: rawCfg.auto, node: nodeVal, has_saved_link: nil, killswitch: rawCfg.killswitch)
            }
            finalAiServices = built
        } else if req.ai_dedicated_enabled && req.ai_node.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            throw err("Укажите ссылку или название отдельного узла для ИИ.")
        }

        let clashSecret = (prevSettings?.clash_secret.isEmpty == false) ? prevSettings!.clash_secret : MacVPNHelpers.randomHex(bytes: 16)
        var settingsObj = AppSettings(
            sub_url: subUrl,
            work_vpn_enabled: req.work_vpn_enabled,
            work_vpn_auto_host: req.work_vpn_auto_host,
            work_vpn_host: finalWorkHost,
            work_vpn_pool: finalWorkPool.isEmpty ? nil : finalWorkPool,
            work_vpn_subnet: finalWorkSubnet.isEmpty ? nil : finalWorkSubnet,
            work_vpn_check_host: finalWorkCheckHost.isEmpty ? nil : finalWorkCheckHost,
            ai_dedicated_enabled: req.ai_dedicated_enabled,
            ai_node: req.ai_node.trimmingCharacters(in: .whitespacesAndNewlines),
            ai_services: finalAiServices,
            ai_killswitch_enabled: req.ai_killswitch_enabled,
            tray_enabled: req.tray_enabled,
            ads_block_enabled: req.ads_block_enabled,
            clash_secret: clashSecret,
            strict_route: prevSettings?.strict_route ?? false,
            include_node_regex: prevSettings?.include_node_regex ?? "",
            exclude_node_regex: prevSettings?.exclude_node_regex ?? "",
            global_vpn_mode: req.global_vpn_mode ?? prevSettings?.global_vpn_mode ?? false
        )

        do {
            try MacVPNHelpers.saveSettings(settingsObj)

            if req.work_vpn_enabled {
                let user = req.work_user.trimmingCharacters(in: .whitespacesAndNewlines)
                if req.work_vpn_auto_host {
                    let pick = IkeProbe.selectBestWorkVpnHost(candidates: finalWorkPool)
                    var tryHosts = Array(pick.ranked_hosts.prefix(6))
                    if tryHosts.isEmpty {
                        tryHosts = Array(finalWorkPool.prefix(6))
                    }
                    let attempt = tryWorkHosts(tryHosts, subnet: finalWorkSubnet, username: user, password: workPass, timeoutSec: 14, saveCredentials: true)
                    if let authErr = attempt.authError691 {
                        throw authErr
                    }
                    guard let winHost = attempt.connectedHost else {
                        let listStr = attempt.triedHosts.joined(separator: ", ")
                        let detail = attempt.lastError.map { MacVPNHelpers.humanizeError($0) } ?? "Проверьте сеть и логин/пароль."
                        throw err("Не удалось подключиться к дополнительному VPN (пробовали: \(listStr)). \(detail)")
                    }
                    settingsObj.work_vpn_host = winHost
                    try MacVPNHelpers.saveSettings(settingsObj)
                } else {
                    try StrongSwan.setupAndTest(serverAddress: finalWorkHost, subnet: finalWorkSubnet, username: user, password: workPass)
                }
            } else {
                try? fm.removeItem(atPath: MacVPNConst.workCredPath)
                try? fm.removeItem(atPath: MacVPNConst.workSecretConfPath)
            }

            _ = try ConfigBuilder.buildAndValidate(skipRulesDownload: hasBundledRules)

            if AiKillSwitch.effectiveProtectedTargets(settings: settingsObj).enabled {
                try AiKillSwitch.enable()
            } else {
                AiKillSwitch.disable()
            }

            let savedUser = req.work_vpn_enabled ? req.work_user.trimmingCharacters(in: .whitespacesAndNewlines) : ""
            let hasSavedPass = req.work_vpn_enabled && !workPass.isEmpty
            MacVPNHelpers.saveUiSnapshot(settings: settingsObj, workUser: savedUser, hasPass: hasSavedPass)
        } catch {
            if let prevRaw = prevSettingsRaw {
                try? MacVPNHelpers.writeUtf8Atomic(MacVPNConst.settingsPath, content: prevRaw, posixMode: 0o600)
                if AiKillSwitch.effectiveProtectedTargets(settings: prevSettings).enabled {
                    try? AiKillSwitch.enable()
                } else {
                    AiKillSwitch.disable()
                }
            }
            throw error
        }

        try? fm.removeItem(atPath: MacVPNConst.pausedFlagPath)

        // Register LaunchDaemons
        let wdPlist = renderLaunchdPlist(
            label: MacVPNConst.watchdogLabel,
            programArguments: [MacVPNConst.ctlInstalledPath, "daemon"],
            runAtLoad: true,
            keepAlive: true,
            logPath: "\(MacVPNConst.logsDir)/watchdog-out.log"
        )
        try MacVPNHelpers.writeUtf8Atomic(MacVPNConst.watchdogPlistPath, content: wdPlist, posixMode: 0o644)

        let updPlist = renderLaunchdPlist(
            label: MacVPNConst.updateLabel,
            programArguments: [MacVPNConst.ctlInstalledPath, "update"],
            calendarHour: 4,
            calendarMinute: 0,
            logPath: "\(MacVPNConst.logsDir)/update.log"
        )
        try MacVPNHelpers.writeUtf8Atomic(MacVPNConst.updatePlistPath, content: updPlist, posixMode: 0o644)

        _ = MacVPNHelpers.runCommand("/bin/launchctl", args: ["bootout", "system/\(MacVPNConst.updateLabel)"], timeoutSec: 4)
        _ = MacVPNHelpers.runCommand("/bin/launchctl", args: ["bootstrap", "system", MacVPNConst.updatePlistPath], timeoutSec: 5)
        _ = MacVPNHelpers.runCommand("/bin/launchctl", args: ["bootstrap", "system", MacVPNConst.watchdogPlistPath], timeoutSec: 6)

        // Setup MenuBar LaunchAgent for console user
        configureMenuBarAgent(enabled: req.tray_enabled, consoleUser: req.console_user, bundleResourcesDir: resDir)

        AiKillSwitch.flushDns()
        sleep(6)
    }

    static func configureMenuBarAgent(enabled: Bool, consoleUser: String, bundleResourcesDir: String) {
        let user = consoleUser.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !user.isEmpty && user != "root" else { return }
        let uidRes = MacVPNHelpers.runCommand("/usr/bin/id", args: ["-u", user], timeoutSec: 3)
        guard uidRes.code == 0, let uid = Int(uidRes.stdout.trimmingCharacters(in: .whitespacesAndNewlines)) else { return }
        let homeRes = MacVPNHelpers.runCommand("/usr/bin/dscl", args: [".", "-read", "/Users/\(user)", "NFSHomeDirectory"], timeoutSec: 3)
        let userHome = homeRes.stdout.components(separatedBy: ":").last?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "/Users/\(user)"
        let agentDir = "\(userHome)/Library/LaunchAgents"
        let plistPath = "\(agentDir)/\(MacVPNConst.menuBarLabel).plist"

        _ = MacVPNHelpers.runCommand("/bin/launchctl", args: ["bootout", "gui/\(uid)/\(MacVPNConst.menuBarLabel)"], timeoutSec: 4)
        if !enabled {
            try? FileManager.default.removeItem(atPath: plistPath)
            return
        }

        // Locate Chroxy.app executable (either /Applications/Chroxy.app or parent of bundleResourcesDir)
        let macOsDir = URL(fileURLWithPath: bundleResourcesDir).deletingLastPathComponent().appendingPathComponent("MacOS/\(MacVPNConst.appName)").path
        let appExe =
            FileManager.default.isExecutableFile(atPath: "/Applications/Chroxy.app/Contents/MacOS/\(MacVPNConst.appName)")
            ? "/Applications/Chroxy.app/Contents/MacOS/\(MacVPNConst.appName)"
            : macOsDir

        guard FileManager.default.isExecutableFile(atPath: appExe) else { return }
        try? MacVPNHelpers.ensureDir(agentDir, posixMode: 0o755)
        let plist = renderLaunchdPlist(
            label: MacVPNConst.menuBarLabel,
            programArguments: [appExe, "--menubar"],
            runAtLoad: true,
            keepAlive: true
        )
        try? MacVPNHelpers.writeUtf8Atomic(plistPath, content: plist, posixMode: 0o644)
        _ = MacVPNHelpers.runCommand("/usr/sbin/chown", args: ["\(user):staff", plistPath], timeoutSec: 3)
        _ = MacVPNHelpers.runCommand("/bin/launchctl", args: ["bootstrap", "gui/\(uid)", plistPath], timeoutSec: 5)
    }

    static func runUpdate() throws {
        guard geteuid() == 0 else { throw err("Требуются права администратора.") }
        let res: ConfigBuilder.BuildResult
        do {
            res = try ConfigBuilder.buildAndValidate(skipRulesDownload: false)
        } catch {
            Watchdog.writeNotification(
                title: "Chroxy — сбой обновления", text: "Не удалось обновить подписку или списки. Работа продолжается по кэшу.", level: "warn",
                event: "update-fail")
            throw error
        }
        if AiKillSwitch.effectiveProtectedTargets(settings: MacVPNHelpers.readSettings()).enabled {
            try AiKillSwitch.enable()
        } else {
            AiKillSwitch.disable()
        }
        if res.changed {
            AiKillSwitch.flushDns()
            if !FileManager.default.fileExists(atPath: MacVPNConst.pausedFlagPath) {
                try MacVPNHelpers.writeUtf8Atomic(MacVPNConst.reloadFlagPath, content: MacVPNHelpers.isoNow() + "\n", posixMode: 0o644)
                sleep(3)
            }
        }
    }

    static func runToggle() throws {
        guard geteuid() == 0 else { throw err("Требуются права администратора.") }
        let fm = FileManager.default
        if fm.fileExists(atPath: MacVPNConst.pausedFlagPath) {
            try? fm.removeItem(atPath: MacVPNConst.pausedFlagPath)
            MacVPNHelpers.appendLog("Пауза снята вручную.")
            let chk = MacVPNHelpers.runCommand("/bin/launchctl", args: ["print", "system/\(MacVPNConst.watchdogLabel)"], timeoutSec: 3)
            if chk.code != 0 && fm.fileExists(atPath: MacVPNConst.watchdogPlistPath) {
                _ = MacVPNHelpers.runCommand("/bin/launchctl", args: ["bootstrap", "system", MacVPNConst.watchdogPlistPath], timeoutSec: 5)
            }
            sleep(5)
            AiKillSwitch.flushDns()
        } else {
            try MacVPNHelpers.writeUtf8Atomic(MacVPNConst.pausedFlagPath, content: MacVPNHelpers.isoNow() + "\n", posixMode: 0o644)
            MacVPNHelpers.appendLog("Включена пауза вручную.")
            Watchdog.applySystemDns(enabled: false)
            Watchdog.stopSingBox()
            StrongSwan.stopCharon()
            AiKillSwitch.flushDns()
        }
    }

    static func runToggleGlobal() throws {
        guard geteuid() == 0 else { throw err("Требуются права администратора.") }
        guard var settings = MacVPNHelpers.readSettings() else {
            throw err("Настройки не найдены. Сначала выполните установку.")
        }
        let newMode = !(settings.global_vpn_mode ?? false)
        settings.global_vpn_mode = newMode
        try MacVPNHelpers.saveSettings(settings)
        let creds = MacVPNHelpers.readWorkCredentials()
        MacVPNHelpers.saveUiSnapshot(settings: settings, workUser: creds?.username ?? "", hasPass: creds?.password.isEmpty == false)

        _ = try ConfigBuilder.buildAndValidate(skipRulesDownload: true)
        AiKillSwitch.flushDns()
        if !FileManager.default.fileExists(atPath: MacVPNConst.pausedFlagPath) {
            try MacVPNHelpers.writeUtf8Atomic(MacVPNConst.reloadFlagPath, content: MacVPNHelpers.isoNow() + "\n", posixMode: 0o644)
            for _ in 0..<28 {
                if !FileManager.default.fileExists(atPath: MacVPNConst.reloadFlagPath) { break }
                usleep(250_000)
            }
            sleep(1)
            AiKillSwitch.flushDns()
        }
        let title = newMode ? "Режим: весь трафик через VPN" : "Режим: умные списки"
        let desc = newMode ? "Весь трафик идёт через VPN (кроме локальной сети и рабочего VPN)." : "Российские сервисы и банки снова идут напрямую."
        MacVPNHelpers.appendLog("Переключён режим маршрутизации: \(title).")
        Watchdog.writeNotification(title: "Chroxy — \(title)", text: desc, level: "info", event: "global-mode")
    }

    static func runRestart() throws {
        guard geteuid() == 0 else { throw err("Требуются права администратора.") }
        let fm = FileManager.default
        try? fm.removeItem(atPath: MacVPNConst.pausedFlagPath)
        stopServicesAndTunnels()

        AiKillSwitch.flushDns()
        if fm.fileExists(atPath: MacVPNConst.watchdogPlistPath) {
            _ = MacVPNHelpers.runCommand("/bin/launchctl", args: ["bootstrap", "system", MacVPNConst.watchdogPlistPath], timeoutSec: 5)
        }
        sleep(6)
        AiKillSwitch.flushDns()
    }

    static func runUninstall(consoleUserHome: String) throws {
        guard geteuid() == 0 else { throw err("Требуются права администратора.") }
        let fm = FileManager.default
        _ = MacVPNHelpers.runCommand("/bin/launchctl", args: ["bootout", "system/\(MacVPNConst.watchdogLabel)"], timeoutSec: 5)
        for step in 0..<15 {
            let alive = MacVPNHelpers.runCommand("/usr/bin/pgrep", args: ["-f", "chroxy-ctl daemon"], timeoutSec: 2)
            if alive.code != 0 { break }
            if step == 9 {
                _ = MacVPNHelpers.runCommand("/usr/bin/pkill", args: ["-TERM", "-f", "chroxy-ctl daemon"], timeoutSec: 2)
            }
            usleep(200_000)
        }
        _ = MacVPNHelpers.runCommand("/bin/launchctl", args: ["bootout", "system/\(MacVPNConst.updateLabel)"], timeoutSec: 5)
        _ = MacVPNHelpers.runCommand("/bin/launchctl", args: ["bootout", "system/\(MacVPNConst.aiLockLabel)"], timeoutSec: 5)
        try? fm.removeItem(atPath: MacVPNConst.watchdogPlistPath)
        try? fm.removeItem(atPath: MacVPNConst.updatePlistPath)
        try? fm.removeItem(atPath: MacVPNConst.aiLockPlistPath)

        if !consoleUserHome.isEmpty {
            let user = URL(fileURLWithPath: consoleUserHome).lastPathComponent
            let uidRes = MacVPNHelpers.runCommand("/usr/bin/id", args: ["-u", user], timeoutSec: 3)
            if let uid = Int(uidRes.stdout.trimmingCharacters(in: .whitespacesAndNewlines)) {
                _ = MacVPNHelpers.runCommand("/bin/launchctl", args: ["bootout", "gui/\(uid)/\(MacVPNConst.menuBarLabel)"], timeoutSec: 4)
            }
            try? fm.removeItem(atPath: "\(consoleUserHome)/Library/LaunchAgents/\(MacVPNConst.menuBarLabel).plist")
        }

        stopServicesAndTunnels(bootoutWatchdog: false)
        AiKillSwitch.disable()

        for p in [
            MacVPNConst.coreInstalledPath,
            MacVPNConst.lockFilePath,
            MacVPNConst.viciSocketPath,
            MacVPNConst.charonPidPath,
            MacVPNConst.singBoxPidPath,
            MacVPNConst.pfTokenPath,
            MacVPNConst.dataRoot,
            MacVPNConst.logsDir,
        ] {
            try? fm.removeItem(atPath: p)
        }
        AiKillSwitch.flushDns()
    }
}
