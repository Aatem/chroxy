import Foundation

public enum ListsAndProfile {
    public static func listPath(for key: String, listsDir: String = MacVPNConst.listsDir) -> String? {
        switch key.lowercased() {
        case "vpn": return "\(listsDir)/vpn-domains.txt"
        case "direct": return "\(listsDir)/direct-domains.txt"
        case "ai": return "\(listsDir)/ai-domains.txt"
        case "work": return "\(listsDir)/work-domains.txt"
        case "apps": return "\(listsDir)/direct-apps.txt"
        default: return nil
        }
    }

    public static func effectiveListPath(for key: String, fallbackListsDir: String = "") -> String {
        let active = listPath(for: key) ?? "\(MacVPNConst.listsDir)/vpn-domains.txt"
        if FileManager.default.fileExists(atPath: active) || fallbackListsDir.isEmpty {
            return active
        }
        return listPath(for: key, listsDir: fallbackListsDir) ?? active
    }

    public static func initializeUserListsDir(fallbackListsDir: String) {
        try? MacVPNHelpers.ensureDir(MacVPNConst.listsDir, posixMode: 0o755)
        guard !fallbackListsDir.isEmpty else { return }
        let fm = FileManager.default
        guard let items = try? fm.contentsOfDirectory(atPath: fallbackListsDir) else { return }
        for item in items where item.hasSuffix(".txt") {
            let src = "\(fallbackListsDir)/\(item)"
            let dst = "\(MacVPNConst.listsDir)/\(item)"
            if !fm.fileExists(atPath: dst) {
                try? fm.copyItem(atPath: src, toPath: dst)
                try? fm.setAttributes([.posixPermissions: 0o644], ofItemAtPath: dst)
            }
        }
    }

    public static func readDomainList(path: String) -> [String] {
        guard let text = try? String(contentsOfFile: path, encoding: .utf8) else { return [] }
        var seen = Set<String>()
        var out: [String] = []
        for rawLine in text.components(separatedBy: .newlines) {
            let noComment = rawLine.components(separatedBy: "#").first ?? ""
            var d = noComment.trimmingCharacters(in: .whitespacesAndNewlines)
            while d.hasPrefix(".") { d.removeFirst() }
            d = MacVPNHelpers.normalizeHost(d)
            if d.isEmpty || !MacVPNHelpers.isValidDomain(d) { continue }
            if !seen.contains(d) {
                seen.insert(d)
                out.append(d)
            }
        }
        return out
    }

    public static func readAppList(path: String) -> [String] {
        guard let text = try? String(contentsOfFile: path, encoding: .utf8) else { return [] }
        var seen = Set<String>()
        var out: [String] = []
        for rawLine in text.components(separatedBy: .newlines) {
            let noComment = rawLine.components(separatedBy: "#").first ?? ""
            let app = MacVPNHelpers.normalizeAppName(noComment)
            if app.isEmpty { continue }
            let low = app.lowercased()
            if !seen.contains(low) {
                seen.insert(low)
                out.append(app)
            }
        }
        return out
    }

    public static func readListItems(key: String, fallbackListsDir: String = "") -> [String] {
        let p = effectiveListPath(for: key, fallbackListsDir: fallbackListsDir)
        if key.lowercased() == "apps" {
            return readAppList(path: p)
        }
        return readDomainList(path: p)
    }

    @discardableResult
    public static func removeDomain(key: String, domain: String, fallbackListsDir: String = "") throws -> Bool {
        guard let path = listPath(for: key) else { return false }
        if !FileManager.default.fileExists(atPath: path) && !fallbackListsDir.isEmpty {
            initializeUserListsDir(fallbackListsDir: fallbackListsDir)
        }
        guard let text = try? String(contentsOfFile: path, encoding: .utf8) else { return false }
        var target = MacVPNHelpers.normalizeHost(domain)
        while target.hasPrefix(".") { target.removeFirst() }
        if target.isEmpty { return false }

        var removed = false
        var outLines: [String] = []
        for rawLine in text.components(separatedBy: .newlines) {
            let clean = (rawLine.components(separatedBy: "#").first ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            var norm = MacVPNHelpers.normalizeHost(clean)
            while norm.hasPrefix(".") { norm.removeFirst() }
            if norm == target {
                removed = true
                continue
            }
            outLines.append(rawLine)
        }
        if removed {
            while outLines.last == "" { outLines.removeLast() }
            let joined = outLines.isEmpty ? "" : (outLines.joined(separator: "\n") + "\n")
            try MacVPNHelpers.writeUtf8Atomic(path, content: joined, posixMode: 0o644)
        }
        return removed
    }

    @discardableResult
    public static func addDomain(key: String, rawInput: String, fallbackListsDir: String = "") throws -> (domain: String, added: Bool) {
        var d = MacVPNHelpers.normalizeHost(rawInput)
        while d.hasPrefix(".") { d.removeFirst() }
        if MacVPNHelpers.isValidIPv4(d) || !MacVPNHelpers.isValidDomain(d) {
            throw NSError(
                domain: "Chroxy", code: 10, userInfo: [NSLocalizedDescriptionKey: "Введите корректный домен (например, example.com), а не '\(rawInput)'."])
        }
        initializeUserListsDir(fallbackListsDir: fallbackListsDir)
        guard let path = listPath(for: key) else {
            throw NSError(domain: "Chroxy", code: 11, userInfo: [NSLocalizedDescriptionKey: "Неизвестный список: \(key)"])
        }
        if ["vpn", "ai", "work"].contains(key.lowercased()) {
            _ = try? removeDomain(key: "direct", domain: d)
        } else if key.lowercased() == "direct" {
            _ = try? removeDomain(key: "vpn", domain: d)
        }
        let existing = readDomainList(path: path)
        if existing.contains(d) {
            return (d, false)
        }
        var rawText = (try? String(contentsOfFile: path, encoding: .utf8)) ?? ""
        if !rawText.isEmpty && !rawText.hasSuffix("\n") { rawText += "\n" }
        rawText += "\(d)\n"
        try MacVPNHelpers.writeUtf8Atomic(path, content: rawText, posixMode: 0o644)
        return (d, true)
    }

    @discardableResult
    public static func removeApp(appName: String, fallbackListsDir: String = "") throws -> Bool {
        guard let path = listPath(for: "apps") else { return false }
        if !FileManager.default.fileExists(atPath: path) && !fallbackListsDir.isEmpty {
            initializeUserListsDir(fallbackListsDir: fallbackListsDir)
        }
        guard let text = try? String(contentsOfFile: path, encoding: .utf8) else { return false }
        let target = MacVPNHelpers.normalizeAppName(appName).lowercased()
        if target.isEmpty { return false }

        var removed = false
        var outLines: [String] = []
        for rawLine in text.components(separatedBy: .newlines) {
            let clean = (rawLine.components(separatedBy: "#").first ?? "")
            let app = MacVPNHelpers.normalizeAppName(clean).lowercased()
            if app == target {
                removed = true
                continue
            }
            outLines.append(rawLine)
        }
        if removed {
            while outLines.last == "" { outLines.removeLast() }
            let joined = outLines.isEmpty ? "" : (outLines.joined(separator: "\n") + "\n")
            try MacVPNHelpers.writeUtf8Atomic(path, content: joined, posixMode: 0o644)
        }
        return removed
    }

    @discardableResult
    public static func addApp(rawInput: String, fallbackListsDir: String = "") throws -> (app: String, added: Bool) {
        let app = MacVPNHelpers.normalizeAppName(rawInput)
        if app.isEmpty || app.contains("/") || app.contains("\n") {
            throw NSError(domain: "Chroxy", code: 12, userInfo: [NSLocalizedDescriptionKey: "Введите корректное имя программы, а не '\(rawInput)'."])
        }
        initializeUserListsDir(fallbackListsDir: fallbackListsDir)
        guard let path = listPath(for: "apps") else {
            throw NSError(domain: "Chroxy", code: 13, userInfo: [NSLocalizedDescriptionKey: "Неизвестный список программ"])
        }
        let existing = readAppList(path: path).map { $0.lowercased() }
        if existing.contains(app.lowercased()) {
            return (app, false)
        }
        var rawText = (try? String(contentsOfFile: path, encoding: .utf8)) ?? ""
        if !rawText.isEmpty && !rawText.hasSuffix("\n") { rawText += "\n" }
        rawText += "\(app)\n"
        try MacVPNHelpers.writeUtf8Atomic(path, content: rawText, posixMode: 0o644)
        return (app, true)
    }

    public static func testDomainRoute(rawInput: String, singBoxBin: String, rulesDir: String, fallbackListsDir: String = "") throws -> DomainRouteResult {
        let settings = MacVPNHelpers.readSettings()
        let directList = readListItems(key: "direct", fallbackListsDir: fallbackListsDir)
        let aiList = readListItems(key: "ai", fallbackListsDir: fallbackListsDir)
        let workList = readListItems(key: "work", fallbackListsDir: fallbackListsDir)
        let vpnList = readListItems(key: "vpn", fallbackListsDir: fallbackListsDir)
        return try testDomainRoute(
            rawInput: rawInput,
            settings: settings,
            directList: directList,
            aiList: aiList,
            workList: workList,
            vpnList: vpnList,
            singBoxBin: singBoxBin,
            rulesDir: rulesDir,
            resolveDns: true
        )
    }

    public static func testDomainRoute(
        rawInput: String,
        settings: AppSettings?,
        directList: [String],
        aiList: [String],
        workList: [String],
        vpnList: [String],
        singBoxBin: String = "",
        rulesDir: String = "",
        resolveDns: Bool = true
    ) throws -> DomainRouteResult {
        var domain = MacVPNHelpers.normalizeHost(rawInput)
        while domain.hasPrefix(".") { domain.removeFirst() }
        if MacVPNHelpers.isValidIPv4(domain) || !MacVPNHelpers.isValidDomain(domain) {
            throw NSError(
                domain: "Chroxy", code: 14, userInfo: [NSLocalizedDescriptionKey: "Введите корректный домен (например, example.com), а не '\(rawInput)'."])
        }

        let tmpDir = NSTemporaryDirectory() + "chroxy-rt-\(UUID().uuidString)"
        try MacVPNHelpers.ensureDir(tmpDir, posixMode: 0o700)
        defer { try? FileManager.default.removeItem(atPath: tmpDir) }

        var settingsPath: String?
        if let s = settings {
            let p = "\(tmpDir)/settings.json"
            try MacVPNHelpers.writeJsonAtomic(p, value: s, posixMode: 0o600)
            settingsPath = p
        }
        let listsPayload = ProfileLists(direct: directList, vpn: vpnList, work: workList, ai: aiList, apps: [])
        let listsPath = "\(tmpDir)/lists.json"
        try MacVPNHelpers.writeJsonAtomic(listsPath, value: listsPayload, posixMode: 0o600)

        let coreRes = try CoreBridge.routeTestStrict(
            domain: rawInput,
            settingsPath: settingsPath,
            listsPath: listsPath,
            rulesDir: rulesDir.isEmpty ? nil : rulesDir,
            singBoxBin: singBoxBin.isEmpty ? nil : singBoxBin,
            resolveDns: resolveDns
        )
        return DomainRouteResult(
            domain: coreRes.domain,
            kind: coreRes.kind,
            title: coreRes.title,
            rule: coreRes.rule,
            dns: coreRes.dns ?? "",
            service: coreRes.service,
            outbound: coreRes.outbound
        )
    }

    public static func getDnsAndIpv6Audit(consoleUserHome: String = NSHomeDirectory()) -> DnsAuditResult {
        var issues: [String] = []
        var hints: [String] = []
        var actionTags: [String] = []

        func addActionTag(_ tag: String) {
            if !actionTags.contains(tag) {
                actionTags.append(tag)
            }
        }

        // 1. Check global IPv6 on physical en* interfaces via ifconfig
        let ifc = MacVPNHelpers.runCommand("/sbin/ifconfig", args: ["-a"], timeoutSec: 4)
        var currentIf = ""
        var hasGlobalV6 = false
        for line in ifc.stdout.components(separatedBy: .newlines) {
            if !line.hasPrefix("\t") && !line.hasPrefix(" "), let colon = line.firstIndex(of: ":") {
                currentIf = String(line[..<colon])
            } else if currentIf.hasPrefix("en") && line.contains("inet6 ") {
                let parts = line.trimmingCharacters(in: .whitespaces).components(separatedBy: .whitespaces)
                if parts.count >= 2 {
                    let ip6 = parts[1].lowercased()
                    if !ip6.hasPrefix("fe80:") && ip6 != "::1" && !ip6.hasPrefix("fc") && !ip6.hasPrefix("fd") {
                        hasGlobalV6 = true
                        break
                    }
                }
            }
        }
        if hasGlobalV6 {
            issues.append("включён внешний IPv6 (может обходить правила)")
            hints.append("IPv6: Системные настройки -> Сеть -> Wi-Fi / Ethernet -> Подробнее -> TCP/IP -> Настройка IPv6 -> «Только локальная ссылка».")
            addActionTag("network")
        }

        // 2. Check system Encrypted DNS profile (DoH/DoT)
        let privDns = MacVPNHelpers.runCommand("/usr/sbin/scutil", stdinData: "show State:/Network/PrivateDNS\n".data(using: .utf8), timeoutSec: 3)
        if privDns.stdout.contains("ServerAddresses") || privDns.stdout.contains("ServerURL") || privDns.stdout.contains("DNSProxy") {
            issues.append("активен системный профиль шифрованного DNS (DoH/DoT)")
            hints.append(
                "Системный DNS-профиль: Системные настройки -> Сеть / Общие -> отключите сторонний профиль шифрованного DNS (NextDNS, AdGuard и т.п.).")
            addActionTag("network")
        }

        // 3. Check iCloud Private Relay
        var safariPrefs: [String: Any]?
        let safariPlistPath = "\(consoleUserHome)/Library/Containers/com.apple.Safari/Data/Library/Preferences/com.apple.Safari.plist"
        if let data = FileManager.default.contents(atPath: safariPlistPath),
            let plist = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any]
        {
            safariPrefs = plist
        }
        var serviceStatus: Int? = (safariPrefs?["WBSPrivacyProxyAvailabilityServiceStatus"] as? NSNumber)?.intValue
        if serviceStatus == nil && geteuid() != 0 {
            let defRes = MacVPNHelpers.runCommand(
                "/usr/bin/defaults", args: ["read", "com.apple.Safari", "WBSPrivacyProxyAvailabilityServiceStatus"], timeoutSec: 3)
            if defRes.code == 0 {
                serviceStatus = Int(defRes.stdout.trimmingCharacters(in: .whitespacesAndNewlines))
            }
        }
        let activeOnDefault: Bool = (safariPrefs?["WBSPrivacyProxyAvailabilityActiveOnDefaultNetwork"] as? Bool) ?? true
        if serviceStatus == 1 && activeOnDefault {
            issues.append("включён iCloud Private Relay (в Safari обходит VPN)")
            hints.append(
                "iCloud Private Relay: Системные настройки -> Аккаунт Apple -> iCloud -> Частный узел -> выключить (или отключить для текущей Wi-Fi сети в настройках Сети)."
            )
            addActionTag("icloud")
        }

        // 4. Check Browser DoH (Chrome / Edge Local State & Firefox prefs.js)
        var dohBrowsers: [String] = []
        let localStates: [(name: String, path: String)] = [
            ("Chrome", "\(consoleUserHome)/Library/Application Support/Google/Chrome/Local State"),
            ("Edge", "\(consoleUserHome)/Library/Application Support/Microsoft Edge/Local State"),
        ]
        for item in localStates {
            if let data = FileManager.default.contents(atPath: item.path),
                let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                let doh = obj["dns_over_https"] as? [String: Any],
                let mode = (doh["mode"] as? String)?.lowercased(),
                mode == "secure"
            {
                dohBrowsers.append(item.name)
            }
        }

        let ffDir = "\(consoleUserHome)/Library/Application Support/Firefox/Profiles"
        if let profiles = try? FileManager.default.contentsOfDirectory(atPath: ffDir) {
            for prof in profiles {
                let prefs = "\(ffDir)/\(prof)/prefs.js"
                if let txt = try? String(contentsOfFile: prefs, encoding: .utf8),
                    txt.range(of: "user_pref\\(\"network\\.trr\\.mode\",\\s*[23]\\)", options: .regularExpression) != nil
                {
                    dohBrowsers.append("Firefox")
                    break
                }
            }
        }

        if !dohBrowsers.isEmpty {
            issues.append("включён DoH в браузере (\(dohBrowsers.joined(separator: ", ")))")
            if dohBrowsers.contains("Chrome") {
                hints.append("Chrome: Настройки -> Конфиденциальность и безопасность -> Безопасность -> отключить «Использовать безопасный DNS».")
            }
            if dohBrowsers.contains("Edge") {
                hints.append("Edge: Настройки -> Конфиденциальность, поиск и службы -> Безопасность -> отключить «Использовать безопасный DNS».")
            }
            if dohBrowsers.contains("Firefox") {
                hints.append("Firefox: Настройки -> Приватность и защита -> DNS через HTTPS -> Отключено.")
            }
        }

        // 5. Check /etc/pf.conf for conflicting foreign PF anchors blocking Chroxy FakeIP (198.19.0.0/16)
        if let pfConfTxt = try? String(contentsOfFile: MacVPNConst.pfConfPath, encoding: .utf8),
            let loadRe = try? NSRegularExpression(pattern: #"^load\s+anchor\s+"([^"]+)"\s+from\s+"([^"]+)""#, options: [])
        {
            var conflictingAnchors: [String] = []
            for rawLine in pfConfTxt.components(separatedBy: .newlines) {
                let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
                if line.isEmpty || line.hasPrefix("#") { continue }
                let nsRange = NSRange(line.startIndex..., in: line)
                guard let m = loadRe.firstMatch(in: line, options: [], range: nsRange),
                    m.numberOfRanges >= 3,
                    let rName = Range(m.range(at: 1), in: line),
                    let rPath = Range(m.range(at: 2), in: line)
                else { continue }
                let anchorName = String(line[rName])
                let anchorPath = String(line[rPath])
                if anchorName == "com.apple" || anchorName.hasPrefix("com.apple/") || anchorName == MacVPNConst.pfAnchorName {
                    continue
                }
                if let anchorTxt = try? String(contentsOfFile: anchorPath, encoding: .utf8),
                    (anchorTxt.contains("198.19.0.0/16") || anchorTxt.contains("198.19.")),
                    anchorTxt.contains("block"),
                    !anchorTxt.contains("on \(MacVPNConst.tunInterfaceName)")
                {
                    if !conflictingAnchors.contains(anchorName) {
                        conflictingAnchors.append(anchorName)
                    }
                }
            }
            if !conflictingAnchors.isEmpty {
                let listStr = conflictingAnchors.joined(separator: ", ")
                issues.append("сторонний фаервол PF (\(listStr)) блокирует подсеть Chroxy 198.19.0.0/16")
                hints.append(
                    "Фаервол PF: в /etc/pf.conf найден сторонний якорь (\(listStr)), который режет FakeIP-трафик Chroxy (198.19.0.0/16) на \(MacVPNConst.tunInterfaceName). Отключите старый VPN-скрипт или уберите его якорь из /etc/pf.conf и перезагрузите правила (sudo pfctl -f /etc/pf.conf)."
                )
            }
        }

        if issues.isEmpty {
            return DnsAuditResult(state: "ok", text: "OK (без стороннего DoH, Private Relay и внешнего IPv6)", hint: "", action_tags: nil)
        }
        return DnsAuditResult(
            state: "warn", text: issues.joined(separator: " · "), hint: hints.joined(separator: "\n"), action_tags: actionTags.isEmpty ? nil : actionTags)
    }

    public static func safeProfileSettings(from settings: AppSettings?) -> SafeProfileSettings {
        var safeAiNode = ""
        if let rawAi = settings?.ai_node.trimmingCharacters(in: .whitespacesAndNewlines), !rawAi.isEmpty, !rawAi.contains("://") {
            safeAiNode = rawAi
        }
        var safeAiServices: [String: AiServiceConfig]?
        if let rawMap = settings?.ai_services {
            var outMap: [String: AiServiceConfig] = [:]
            for (k, cfg) in rawMap {
                let rawNode = cfg.node.trimmingCharacters(in: .whitespacesAndNewlines)
                let isUri = rawNode.contains("://")
                outMap[k] = AiServiceConfig(
                    auto: cfg.auto,
                    node: isUri ? "" : rawNode,
                    has_saved_link: isUri || (cfg.has_saved_link == true),
                    killswitch: cfg.killswitch
                )
            }
            safeAiServices = outMap
        }
        let workPool = MacVPNHelpers.normalizeHostPool(settings?.work_vpn_pool)
        let workSubnet = MacVPNHelpers.effectiveWorkSubnet(settings)
        let workCheckHost = MacVPNHelpers.effectiveWorkCheckHost(settings)
        return SafeProfileSettings(
            sub_url: nil,
            work_vpn_enabled: settings?.work_vpn_enabled ?? false,
            work_vpn_auto_host: settings?.work_vpn_auto_host ?? (workPool.count > 1),
            work_vpn_host: MacVPNHelpers.effectiveWorkHost(settings),
            work_vpn_pool: workPool,
            work_vpn_subnet: workSubnet,
            work_vpn_check_host: workCheckHost,
            ai_dedicated_enabled: settings?.ai_dedicated_enabled ?? false,
            ai_node: safeAiNode,
            ai_services: safeAiServices,
            ai_killswitch_enabled: settings?.ai_killswitch_enabled ?? false,
            tray_enabled: settings?.tray_enabled ?? true,
            ads_block_enabled: settings?.ads_block_enabled ?? false,
            strict_route: settings?.strict_route ?? true,
            include_node_regex: settings?.include_node_regex ?? "",
            exclude_node_regex: settings?.exclude_node_regex ?? "",
            global_vpn_mode: settings?.global_vpn_mode ?? false
        )
    }

    public static func templateProfileSettings(from settings: AppSettings?, overrides: SafeProfileSettings? = nil) -> SafeProfileSettings {
        var safe = overrides ?? safeProfileSettings(from: settings)
        safe.ai_node = ""
        var outMap: [String: AiServiceConfig] = [:]
        for svc in MacVPNConst.aiServices {
            let ks = safe.ai_services?[svc.id]?.killswitch ?? safe.ai_killswitch_enabled
            outMap[svc.id] = AiServiceConfig(
                auto: true,
                node: "",
                has_saved_link: false,
                killswitch: ks
            )
        }
        safe.ai_services = outMap
        return safe
    }

    public static func exportProfile(
        to destinationPath: String,
        fallbackListsDir: String = "",
        asTemplate: Bool = false,
        settingsOverride: SafeProfileSettings? = nil
    ) throws {
        let settings = MacVPNHelpers.readSettings()
        let safeSettings: SafeProfileSettings
        if asTemplate {
            safeSettings = templateProfileSettings(from: settings, overrides: settingsOverride)
        } else {
            safeSettings = settingsOverride ?? safeProfileSettings(from: settings)
        }
        let lists = ProfileLists(
            direct: readListItems(key: "direct", fallbackListsDir: fallbackListsDir),
            vpn: readListItems(key: "vpn", fallbackListsDir: fallbackListsDir),
            work: readListItems(key: "work", fallbackListsDir: fallbackListsDir),
            ai: readListItems(key: "ai", fallbackListsDir: fallbackListsDir),
            apps: readListItems(key: "apps", fallbackListsDir: fallbackListsDir)
        )
        let rawProfile = ExportProfile(
            format_version: 1,
            app_version: MacVPNConst.appVersion,
            exported_at: MacVPNHelpers.isoNow(),
            is_template: asTemplate ? true : nil,
            settings: safeSettings,
            lists: lists
        )
        let rawData = try JSONEncoder().encode(rawProfile)
        let finalProfile = try CoreBridge.profileNormalizeStrict(profileJSON: rawData, asTemplate: asTemplate)
        try MacVPNHelpers.writeJsonAtomic(destinationPath, value: finalProfile, posixMode: 0o644)
    }

    public static func importProfile(from sourcePath: String, fallbackListsDir: String = "") throws -> ImportProfileResult {
        guard let rawData = FileManager.default.contents(atPath: sourcePath) else {
            throw NSError(domain: "Chroxy", code: 15, userInfo: [NSLocalizedDescriptionKey: "Файл не похож на профиль Chroxy."])
        }
        let profile = try CoreBridge.profileNormalizeStrict(profileJSON: rawData, asTemplate: false)
        var added = 0
        for (key, items) in [("direct", profile.lists.direct), ("vpn", profile.lists.vpn), ("work", profile.lists.work), ("ai", profile.lists.ai)] {
            for item in items {
                if let r = try? addDomain(key: key, rawInput: item, fallbackListsDir: fallbackListsDir), r.added {
                    added += 1
                }
            }
        }
        for app in profile.lists.apps {
            if let r = try? addApp(rawInput: app, fallbackListsDir: fallbackListsDir), r.added {
                added += 1
            }
        }
        return ImportProfileResult(added_count: added, is_template: profile.is_template, settings: profile.settings)
    }
}
