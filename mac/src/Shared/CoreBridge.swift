import Foundation

public enum CoreBridgeError: LocalizedError {
    case binaryNotFound
    case commandFailed(subcommand: String, code: Int32, stderr: String)
    case invalidOutput(subcommand: String, detail: String)

    public var errorDescription: String? {
        switch self {
        case .binaryNotFound:
            return "Не найден обязательный компонент chroxy-core (проверьте установку Chroxy или переменную CHROXY_CORE_BIN)."
        case .commandFailed(let subcommand, let code, let stderr):
            let msg = stderr.trimmingCharacters(in: .whitespacesAndNewlines)
            if !msg.isEmpty {
                return msg
            }
            return "chroxy-core \(subcommand) завершился с кодом \(code)."
        case .invalidOutput(let subcommand, let detail):
            return "Некорректный ответ chroxy-core \(subcommand): \(detail)"
        }
    }
}

public struct CoreParseSubStats: Codable, Equatable {
    public var total_input: Int
    public var parsed: Int
    public var filtered: Int
    public var excluded_by_regex: Int
    public var skipped: Int
    public var duplicates: Int

    public init(
        total_input: Int,
        parsed: Int,
        filtered: Int,
        excluded_by_regex: Int,
        skipped: Int,
        duplicates: Int
    ) {
        self.total_input = total_input
        self.parsed = parsed
        self.filtered = filtered
        self.excluded_by_regex = excluded_by_regex
        self.skipped = skipped
        self.duplicates = duplicates
    }
}

public struct CoreParseSubResult {
    public var format: String
    public var outbounds: [[String: Any]]
    public var filteredOutbounds: [[String: Any]]
    public var tags: [String]
    public var filteredTags: [String]
    public var warnings: [String]
    public var stats: CoreParseSubStats

    public init(
        format: String,
        outbounds: [[String: Any]],
        filteredOutbounds: [[String: Any]],
        tags: [String],
        filteredTags: [String],
        warnings: [String],
        stats: CoreParseSubStats
    ) {
        self.format = format
        self.outbounds = outbounds
        self.filteredOutbounds = filteredOutbounds
        self.tags = tags
        self.filteredTags = filteredTags
        self.warnings = warnings
        self.stats = stats
    }
}

public struct CoreAiServiceProbeResult: Codable {
    public var service: String
    public var label: String
    public var selector_tag: String
    public var ok: Bool
    public var detail: String
    public var country: String?
    public var ip: String?
    public var http_status: Int?
    public var duration_ms: Int64
    public var network_error: Bool
    public var group: String?
    public var active_node: String?
}

public struct CoreAiProbeResponse: Codable {
    public var service: String
    public var ok: Bool
    public var detail: String?
    public var all_ok: Bool
    public var results: [CoreAiServiceProbeResult]
}

public struct CoreRouteTestResult: Codable {
    public var domain: String
    public var kind: String
    public var service: String?
    public var service_label: String?
    public var outbound: String
    public var title: String
    public var rule: String
    public var matched: String?
    public var dns: String?
}

public struct CoreTopNode: Codable, Equatable {
    public var tag: String
    public var delay_ms: Int?
    public var label: String
}

public struct CoreFilterTopNodesResult: Codable {
    public var nodes: [CoreTopNode]
    public var total_candidates: Int
    public var excluded_count: Int
    public var active_tag: String?
    public var active_label: String?
}

public struct CoreHumanizeErrorResult: Codable, Equatable {
    public var message: String
    public var matched_rule: String
}

public struct CoreLoadSubNode: Codable, Equatable {
    public var tag: String
    public var delay_ms: Int?
    public var label: String
}

public struct CoreLoadSubResult: Codable {
    public var tags: [String]
    public var nodes: [CoreLoadSubNode]
    public var pinged_count: Int
    public var from_cache: Bool
    public var raw_subscription: String?
}

public struct CoreClashGroupsResult: Codable {
    public var node_desc: String
    public var active_vpn_tag: String
    public var vpn_auto_now: String
    public var vpn_nodes: [ProxyNodeItem]
    public var active_ai_tag: String
    public var ai_nodes: [ProxyNodeItem]
    public var ai_groups: [AiSelectorGroup]
    public var custom_ai_active_parts: [String]
    public var ai_status_summary: [String]
}

public struct LiveVpnSummary {
    public var rawNowTag: String
    public var displayNowTag: String
    public var topNodes: [ProxyNodeItem]

    public init(rawNowTag: String, displayNowTag: String, topNodes: [ProxyNodeItem]) {
        self.rawNowTag = rawNowTag
        self.displayNowTag = displayNowTag
        self.topNodes = topNodes
    }
}

/// Тонкая обёртка над единым Go-ядром `chroxy-core parse-sub`.
public enum SubParser {
    public static func parseSubscriptionTextStrict(
        _ rawText: String,
        includeRegex: String? = nil,
        excludeRegex: String? = nil
    ) throws -> CoreParseSubResult {
        try CoreBridge.parseSubStrict(raw: rawText, includeRegex: includeRegex, excludeRegex: excludeRegex)
    }

    public static func parseSubscriptionText(_ rawText: String) -> (outbounds: [[String: Any]], skipped: Int) {
        do {
            let coreRes = try CoreBridge.parseSubStrict(raw: rawText)
            return (coreRes.outbounds, coreRes.stats.skipped)
        } catch {
            MacVPNHelpers.appendLog("SubParser error (chroxy-core): \(error.localizedDescription)")
            return ([], 0)
        }
    }
}

public enum CoreBridge {
    private static func isExecutableRegularFile(_ path: String) -> Bool {
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: path, isDirectory: &isDir), !isDir.boolValue else {
            return false
        }
        return FileManager.default.isExecutableFile(atPath: path)
    }

    /// Searches for `chroxy-core` in priority order:
    /// 1. `CHROXY_CORE_BIN` environment variable
    /// 2. Next to current executable (`<exeDir>/chroxy-core`)
    /// 3. `Bundle.main.resourcePath + "/bin/chroxy-core"` (and `<exeDir>/../Resources/bin/chroxy-core`)
    /// 4. `MacVPNConst.coreInstalledPath` (`/Library/Application Support/Chroxy/bin/chroxy-core`)
    public static func findCoreBinary() -> String? {
        if let envPath = ProcessInfo.processInfo.environment["CHROXY_CORE_BIN"]?.trimmingCharacters(in: .whitespacesAndNewlines),
            !envPath.isEmpty
        {
            if isExecutableRegularFile(envPath) {
                return envPath
            }
        }

        var candidates: [String] = []
        if let arg0 = CommandLine.arguments.first, !arg0.isEmpty {
            let exeDir = URL(fileURLWithPath: arg0).resolvingSymlinksInPath().deletingLastPathComponent()
            candidates.append(exeDir.appendingPathComponent("chroxy-core").path)
            candidates.append(exeDir.deletingLastPathComponent().appendingPathComponent("Resources/bin/chroxy-core").path)
        }
        if let bundleExe = Bundle.main.executableURL {
            let exeDir = bundleExe.resolvingSymlinksInPath().deletingLastPathComponent()
            candidates.append(exeDir.appendingPathComponent("chroxy-core").path)
        }
        if let resPath = Bundle.main.resourcePath, !resPath.isEmpty {
            candidates.append("\(resPath)/bin/chroxy-core")
        }
        candidates.append(MacVPNConst.coreInstalledPath)

        var seen = Set<String>()
        for cand in candidates {
            if seen.insert(cand).inserted && isExecutableRegularFile(cand) {
                return cand
            }
        }
        return nil
    }

    private static func runCoreOrThrow(
        args: [String],
        stdinData: Data? = nil,
        timeoutSec: TimeInterval = 30
    ) throws -> Data {
        guard let bin = findCoreBinary() else {
            throw CoreBridgeError.binaryNotFound
        }
        let sub = args.first ?? ""
        let res = MacVPNHelpers.runCommand(bin, args: args, stdinData: stdinData, timeoutSec: timeoutSec)
        guard res.code == 0 else {
            throw CoreBridgeError.commandFailed(subcommand: sub, code: res.code, stderr: res.stderr)
        }
        guard let data = res.stdout.data(using: .utf8), !data.isEmpty else {
            throw CoreBridgeError.invalidOutput(subcommand: sub, detail: "пустой вывод")
        }
        return data
    }

    private static func runCoreJSON<T: Decodable>(
        _ type: T.Type,
        args: [String],
        stdinData: Data? = nil,
        timeoutSec: TimeInterval = 30
    ) throws -> T {
        let data = try runCoreOrThrow(args: args, stdinData: stdinData, timeoutSec: timeoutSec)
        do {
            return try JSONDecoder().decode(T.self, from: data)
        } catch {
            throw CoreBridgeError.invalidOutput(subcommand: args.first ?? "", detail: error.localizedDescription)
        }
    }

    public static func parseSubStrict(
        raw: String,
        includeRegex: String? = nil,
        excludeRegex: String? = nil,
        timeoutSec: TimeInterval = 20
    ) throws -> CoreParseSubResult {
        var args = ["parse-sub"]
        if let inc = includeRegex, !inc.isEmpty {
            args.append(contentsOf: ["--include-regex", inc])
        }
        if let exc = excludeRegex {
            args.append(contentsOf: ["--exclude-regex", exc])
        }
        let data = try runCoreOrThrow(args: args, stdinData: Data(raw.utf8), timeoutSec: timeoutSec)
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw CoreBridgeError.invalidOutput(subcommand: "parse-sub", detail: "невалидный JSON")
        }

        let format = (obj["format"] as? String) ?? "empty"
        let outbounds = (obj["outbounds"] as? [[String: Any]]) ?? []
        let filteredOutbounds = (obj["filtered_outbounds"] as? [[String: Any]]) ?? []
        let tags = (obj["tags"] as? [String]) ?? []
        let filteredTags = (obj["filtered_tags"] as? [String]) ?? []
        let warnings = (obj["warnings"] as? [String]) ?? []
        let statsDict = (obj["stats"] as? [String: Any]) ?? [:]
        let stats = CoreParseSubStats(
            total_input: (statsDict["total_input"] as? Int) ?? 0,
            parsed: (statsDict["parsed"] as? Int) ?? outbounds.count,
            filtered: (statsDict["filtered"] as? Int) ?? filteredOutbounds.count,
            excluded_by_regex: (statsDict["excluded_by_regex"] as? Int) ?? 0,
            skipped: (statsDict["skipped"] as? Int) ?? 0,
            duplicates: (statsDict["duplicates"] as? Int) ?? 0
        )
        return CoreParseSubResult(
            format: format,
            outbounds: outbounds,
            filteredOutbounds: filteredOutbounds,
            tags: tags,
            filteredTags: filteredTags,
            warnings: warnings,
            stats: stats
        )
    }

    public static func loadSubStrict(
        url: String = "",
        filePath: String = "",
        cacheFile: String = "",
        clashApi: String = "",
        secret: String = "",
        ping: Bool = false,
        includeRaw: Bool = false,
        timeoutMs: Int = 1400,
        httpTimeoutSec: Int = 20
    ) throws -> CoreLoadSubResult {
        var args = ["load-sub", "--timeout-ms", "\(max(200, timeoutMs))", "--http-timeout-sec", "\(max(5, httpTimeoutSec))"]
        if !url.isEmpty { args.append(contentsOf: ["--url", url]) }
        if !filePath.isEmpty { args.append(contentsOf: ["--file", filePath]) }
        if !cacheFile.isEmpty { args.append(contentsOf: ["--cache-file", cacheFile]) }
        if !clashApi.isEmpty { args.append(contentsOf: ["--clash-api", clashApi]) }
        if !secret.isEmpty { args.append(contentsOf: ["--secret", secret]) }
        if ping { args.append("--ping") }
        if includeRaw { args.append("--include-raw") }
        let procTimeout = TimeInterval(max(15, httpTimeoutSec * 2 + (ping ? 12 : 4)))
        return try runCoreJSON(CoreLoadSubResult.self, args: args, timeoutSec: procTimeout)
    }

    public static func buildConfigStrict(
        requestJSON: Data,
        outPath: String? = nil,
        withMeta: Bool = true,
        timeoutSec: TimeInterval = 30
    ) throws -> Data {
        var args = ["build-config"]
        if let outPath, !outPath.isEmpty {
            args.append(contentsOf: ["--out", outPath])
        } else if withMeta {
            args.append("--meta")
        }
        return try runCoreOrThrow(args: args, stdinData: requestJSON, timeoutSec: timeoutSec)
    }

    public static func pickWorkStrict(
        timeoutMs: Int = 1500,
        hosts: [String] = [],
        exclude: [String] = []
    ) throws -> WorkPickResult {
        var args = ["pick-work", "--timeout-ms", "\(max(200, timeoutMs))"]
        if !hosts.isEmpty { args.append(contentsOf: ["--hosts", hosts.joined(separator: ",")]) }
        if !exclude.isEmpty { args.append(contentsOf: ["--exclude", exclude.joined(separator: ",")]) }
        let procTimeout = TimeInterval(max(6, (timeoutMs / 1000) + 6))
        return try runCoreJSON(WorkPickResult.self, args: args, timeoutSec: procTimeout)
    }

    public static func probeAiStrict(
        service: String = "all",
        clashApi: String = "",
        secret: String = "",
        proxyUrl: String = "",
        timeoutMs: Int = 7000
    ) throws -> CoreAiProbeResponse {
        var args = ["probe-ai", "--service", service, "--timeout-ms", "\(max(1000, timeoutMs))"]
        if !clashApi.isEmpty { args.append(contentsOf: ["--clash-api", clashApi]) }
        if !secret.isEmpty { args.append(contentsOf: ["--secret", secret]) }
        if !proxyUrl.isEmpty { args.append(contentsOf: ["--proxy", proxyUrl]) }
        let procTimeout = TimeInterval(max(8, (timeoutMs / 1000) + 6))
        return try runCoreJSON(CoreAiProbeResponse.self, args: args, timeoutSec: procTimeout)
    }

    private static func autoPickArgs(
        service: String,
        clashApi: String,
        secret: String,
        proxyUrl: String,
        timeoutMs: Int,
        budgetSec: Int,
        maxCandidates: Int,
        preferTags: [String],
        manualServices: [String] = []
    ) -> [String] {
        var args = [
            "auto-pick-ai",
            "--service", service,
            "--clash-api", clashApi,
            "--timeout-ms", "\(max(1000, timeoutMs))",
            "--budget-sec", "\(max(5, budgetSec))",
        ]
        if !secret.isEmpty { args.append(contentsOf: ["--secret", secret]) }
        if !proxyUrl.isEmpty { args.append(contentsOf: ["--proxy", proxyUrl]) }
        if maxCandidates > 0 { args.append(contentsOf: ["--max-candidates", "\(maxCandidates)"]) }
        if !preferTags.isEmpty { args.append(contentsOf: ["--prefer-tags", preferTags.joined(separator: ",")]) }
        if !manualServices.isEmpty { args.append(contentsOf: ["--manual-services", manualServices.joined(separator: ",")]) }
        return args
    }

    public static func autoPickAiStrict(
        service: String,
        clashApi: String = "http://\(MacVPNConst.clashListen)",
        secret: String = "",
        proxyUrl: String = "",
        timeoutMs: Int = 4000,
        budgetSec: Int = 25,
        maxCandidates: Int = 0,
        preferTags: [String] = []
    ) throws -> CleanGooglePickResult {
        let args = autoPickArgs(
            service: service, clashApi: clashApi, secret: secret, proxyUrl: proxyUrl,
            timeoutMs: timeoutMs, budgetSec: budgetSec, maxCandidates: maxCandidates, preferTags: preferTags
        )
        return try runCoreJSON(CleanGooglePickResult.self, args: args, timeoutSec: TimeInterval(max(15, budgetSec + 15)))
    }

    public static func autoPickAllAiStrict(
        clashApi: String = "http://\(MacVPNConst.clashListen)",
        secret: String = "",
        proxyUrl: String = "",
        timeoutMs: Int = 4000,
        budgetSec: Int = 25,
        maxCandidates: Int = 0,
        preferTags: [String] = [],
        manualServices: [String] = []
    ) throws -> AutoPickAllAiResult {
        let args = autoPickArgs(
            service: "all", clashApi: clashApi, secret: secret, proxyUrl: proxyUrl,
            timeoutMs: timeoutMs, budgetSec: budgetSec, maxCandidates: maxCandidates,
            preferTags: preferTags, manualServices: manualServices
        )
        return try runCoreJSON(AutoPickAllAiResult.self, args: args, timeoutSec: TimeInterval(max(15, budgetSec + 15)))
    }

    public static func routeTestStrict(
        domain: String,
        settingsPath: String? = nil,
        listsPath: String? = nil,
        rulesDir: String? = nil,
        singBoxBin: String? = nil,
        configPath: String? = nil,
        resolveDns: Bool = false
    ) throws -> CoreRouteTestResult {
        var args = ["route-test", "--domain", domain]
        if let p = settingsPath, !p.isEmpty { args.append(contentsOf: ["--settings-json", p]) }
        if let p = listsPath, !p.isEmpty { args.append(contentsOf: ["--lists-json", p]) }
        if let p = rulesDir, !p.isEmpty { args.append(contentsOf: ["--rules-dir", p]) }
        if let p = singBoxBin, !p.isEmpty { args.append(contentsOf: ["--sing-box", p]) }
        if let p = configPath, !p.isEmpty { args.append(contentsOf: ["--config", p]) }
        if resolveDns { args.append("--resolve-dns") }
        return try runCoreJSON(CoreRouteTestResult.self, args: args, timeoutSec: 15)
    }

    public static func filterTopNodesStrict(
        clashProxiesJSON: Data,
        group: String = "VPN",
        limit: Int = 5,
        excludeRegex: String = ""
    ) throws -> CoreFilterTopNodesResult {
        var args = ["filter-top-nodes", "--group", group, "--limit", "\(max(1, limit))"]
        if !excludeRegex.isEmpty { args.append(contentsOf: ["--exclude-regex", excludeRegex]) }
        return try runCoreJSON(CoreFilterTopNodesResult.self, args: args, stdinData: clashProxiesJSON, timeoutSec: 10)
    }

    public static func clashGroupsStrict(clashProxiesJSON: Data) throws -> CoreClashGroupsResult {
        try runCoreJSON(CoreClashGroupsResult.self, args: ["clash-groups"], stdinData: clashProxiesJSON, timeoutSec: 10)
    }

    /// Fail-closed fallback redaction if `chroxy-core sanitize-diag` is unavailable or fails.
    public static func sanitizeDiagFallback(_ text: String) -> String {
        guard !text.isEmpty else { return "" }
        var s = text.replacingOccurrences(
            of: "(?i)(vless|ss|trojan|vmess|hysteria2|hy2)://\\S+", with: "<URI_СКРЫТ>", options: .regularExpression)
        s = s.replacingOccurrences(of: "(?i)(Bearer\\s+)[A-Za-z0-9._-]+", with: "$1<СЕКРЕТ_СКРЫТ>", options: .regularExpression)
        s = s.replacingOccurrences(of: "https?://[^\\s\"'<>]+", with: "<URL_СКРЫТ>", options: .regularExpression)
        return s
    }

    public static func sanitizeDiag(text: String) -> String {
        guard !text.isEmpty else { return "" }
        guard let bin = findCoreBinary() else {
            return sanitizeDiagFallback(text)
        }
        let res = MacVPNHelpers.runCommand(bin, args: ["sanitize-diag"], stdinData: Data(text.utf8), timeoutSec: 10)
        return res.code == 0 ? res.stdout : sanitizeDiagFallback(text)
    }

    public static func humanizeError(text: String, httpStatus: Int = 0) -> CoreHumanizeErrorResult? {
        var args = ["humanize-error"]
        if httpStatus > 0 { args.append(contentsOf: ["--status", "\(httpStatus)"]) }
        return try? runCoreJSON(CoreHumanizeErrorResult.self, args: args, stdinData: Data(text.utf8), timeoutSec: 5)
    }

    public static func profileNormalizeStrict(profileJSON: Data, asTemplate: Bool = false) throws -> ExportProfile {
        var args = ["profile-normalize"]
        if asTemplate { args.append("--template") }
        return try runCoreJSON(ExportProfile.self, args: args, stdinData: profileJSON, timeoutSec: 10)
    }

    public static func checkUpdate(
        platform: String = "macos",
        currentVersion: String? = nil,
        repo: String? = nil,
        timeoutMs: Int = 7000
    ) -> UpdateCheckResult? {
        var args = ["check-update", "--platform", platform, "--timeout-ms", "\(max(1000, timeoutMs))"]
        if let cur = currentVersion, !cur.isEmpty { args.append(contentsOf: ["--current", cur]) }
        if let r = repo, !r.isEmpty { args.append(contentsOf: ["--repo", r]) }
        let procTimeout = TimeInterval(max(6, (timeoutMs / 1000) + 4))
        return try? runCoreJSON(UpdateCheckResult.self, args: args, timeoutSec: procTimeout)
    }

    /// Single shared parser for Clash API `/proxies` payload used by both Watchdog and MenuBarController.
    /// Delegates top-N filtering directly to `chroxy-core filter-top-nodes`.
    public static func extractLiveVpnSummary(
        fromClashProxiesData data: Data,
        group: String = "VPN",
        limit: Int = 5
    ) -> LiveVpnSummary? {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let proxies = json["proxies"] as? [String: Any],
            let vpnGrp = proxies[group] as? [String: Any],
            let coreTop = try? filterTopNodesStrict(clashProxiesJSON: data, group: group, limit: limit)
        else {
            return nil
        }

        let rawNow = (vpnGrp["now"] as? String) ?? ""
        var displayNow = rawNow
        if (rawNow == "VPN-auto" || rawNow == "AI-GEMINI-auto"),
            let autoGrp = proxies[rawNow] as? [String: Any],
            let resolved = autoGrp["now"] as? String, !resolved.isEmpty
        {
            displayNow = resolved
        }

        let items = coreTop.nodes.map { ProxyNodeItem(tag: $0.tag, label: $0.label) }
        return LiveVpnSummary(rawNowTag: rawNow, displayNowTag: displayNow, topNodes: items)
    }
}
