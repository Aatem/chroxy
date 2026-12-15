import Foundation
import ChroxyShared

enum ConfigBuilder {
    struct BuildResult {
        var changed: Bool
        var totalNodes: Int
        var autoNodes: Int
        var vpnDomains: Int
        var directCount: Int
        var aiDomains: Int
        var aiTarget: String
        var aiNodeName: String
        var aiKillSwitch: Bool
        var directApps: Int
        var adsBlock: Bool
    }

    static func downloadFile(_ url: String, to destination: String, timeoutSec: TimeInterval = 60, userAgent: String = "sing-box/\(MacVPNConst.singBoxVersion)")
        throws
    {
        let res = MacVPNHelpers.httpRequestSync(url: url, headers: ["User-Agent": userAgent], timeoutSec: timeoutSec)
        guard res.status >= 200 && res.status < 300, let data = res.data, !data.isEmpty else {
            let reason = res.error ?? "HTTP \(res.status)"
            throw NSError(domain: "Chroxy", code: 20, userInfo: [NSLocalizedDescriptionKey: "Не удалось скачать \(url): \(reason)"])
        }
        let parent = (destination as NSString).deletingLastPathComponent
        try MacVPNHelpers.ensureDir(parent, posixMode: 0o755)
        let tmp = "\(destination).tmp.\(UUID().uuidString)"
        try data.write(to: URL(fileURLWithPath: tmp), options: .atomic)
        let fm = FileManager.default
        if fm.fileExists(atPath: destination) { try? fm.removeItem(atPath: destination) }
        try fm.moveItem(atPath: tmp, toPath: destination)
        try? fm.setAttributes([.posixPermissions: 0o644], ofItemAtPath: destination)
    }

    static func buildAndValidate(skipRulesDownload: Bool = false) throws -> BuildResult {
        guard let settings = MacVPNHelpers.readSettings(), !settings.sub_url.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw NSError(domain: "Chroxy", code: 21, userInfo: [NSLocalizedDescriptionKey: "Настройки не найдены. Сначала выполните установку."])
        }
        try MacVPNHelpers.ensureDir(MacVPNConst.dataRoot, posixMode: 0o755)
        try MacVPNHelpers.ensureDir(MacVPNConst.rulesDir, posixMode: 0o755)

        // 1. Download/update 11 .srs rule sets
        if !skipRulesDownload {
            for tag in MacVPNConst.ruleSetOrder {
                guard let url = MacVPNConst.ruleSetSources[tag] else { continue }
                let dest = "\(MacVPNConst.rulesDir)/\(tag).srs"
                let exists = FileManager.default.fileExists(atPath: dest)
                do {
                    try downloadFile(url, to: dest, timeoutSec: exists ? 15 : 60)
                } catch {
                    MacVPNHelpers.appendLog("Предупреждение: не удалось обновить \(tag): \(error.localizedDescription)")
                    if tag == "ru-blocked-all" && !exists {
                        throw error
                    }
                }
            }
        }

        var availSet = Set<String>()
        for tag in MacVPNConst.ruleSetOrder {
            let p = "\(MacVPNConst.rulesDir)/\(tag).srs"
            if let attrs = try? FileManager.default.attributesOfItem(atPath: p),
                let sz = attrs[.size] as? NSNumber, sz.int64Value > 0
            {
                availSet.insert(tag)
            }
        }

        // 2. Download or load cached subscription via chroxy-core load-sub
        let loadedSub = try CoreBridge.loadSubStrict(
            url: settings.sub_url,
            cacheFile: MacVPNConst.subCachePath,
            includeRaw: true,
            httpTimeoutSec: 30
        )
        if loadedSub.from_cache {
            MacVPNHelpers.appendLog("Используется кэш подписки sub-cache.txt.")
        }
        guard let rawSub = loadedSub.raw_subscription, !rawSub.isEmpty else {
            throw NSError(domain: "Chroxy", code: 22, userInfo: [NSLocalizedDescriptionKey: "Не удалось скачать подписку, а кэша ещё нет."])
        }

        // 3. Build sing-box.json via unified Go core `chroxy-core build-config` (fail-fast)
        struct CoreBuildMeta: Decodable {
            struct Summary: Decodable {
                let total_nodes: Int
                let auto_nodes: Int
                let vpn_domains: Int
                let direct_count: Int
                let ai_domains: Int
                let ai_target: String
                let ai_node_name: String
                let ai_kill_switch: Bool
                let direct_apps: Int
                let ads_block: Bool
            }
            let summary: Summary
        }
        struct CoreBuildRequest: Encodable {
            let platform: String
            let raw_subscription: String
            let settings: AppSettings
            let lists: ProfileLists
            let rules_dir: String
            let available_rules: [String]
            let cache_db_path: String
            let log_path: String
        }
        let listsPayload = ProfileLists(
            direct: ListsAndProfile.readListItems(key: "direct"),
            vpn: ListsAndProfile.readListItems(key: "vpn"),
            work: ListsAndProfile.readListItems(key: "work"),
            ai: ListsAndProfile.readListItems(key: "ai"),
            apps: ListsAndProfile.readListItems(key: "apps")
        )
        var coreSettings = settings
        coreSettings.resolve_work_hosts = true
        let reqPayload = CoreBuildRequest(
            platform: "macos",
            raw_subscription: rawSub,
            settings: coreSettings,
            lists: listsPayload,
            rules_dir: MacVPNConst.rulesDir,
            available_rules: Array(availSet).sorted(),
            cache_db_path: MacVPNConst.cacheDbPath,
            log_path: "\(MacVPNConst.logsDir)/sing-box.log"
        )
        let reqData = try JSONEncoder().encode(reqPayload)
        let coreOut = try CoreBridge.buildConfigStrict(requestJSON: reqData, withMeta: true)
        let meta = try JSONDecoder().decode(CoreBuildMeta.self, from: coreOut)
        guard let rootObj = try JSONSerialization.jsonObject(with: coreOut) as? [String: Any],
            let cfgObj = rootObj["config"] as? [String: Any],
            let jsonText = String(data: try JSONSerialization.data(withJSONObject: cfgObj, options: [.prettyPrinted, .sortedKeys]), encoding: .utf8)
        else {
            throw NSError(domain: "Chroxy", code: 28, userInfo: [NSLocalizedDescriptionKey: "Некорректный JSON конфигурации от chroxy-core."])
        }

        let tmpCfg = "\(MacVPNConst.singBoxConfigPath).tmp.\(UUID().uuidString)"
        try MacVPNHelpers.writeUtf8Atomic(tmpCfg, content: jsonText + "\n", posixMode: 0o600)
        defer { try? FileManager.default.removeItem(atPath: tmpCfg) }

        let sbBin = MacVPNConst.singBoxInstalledPath
        guard FileManager.default.isExecutableFile(atPath: sbBin) else {
            throw NSError(domain: "Chroxy", code: 29, userInfo: [NSLocalizedDescriptionKey: "Не найден sing-box по пути \(sbBin)"])
        }
        let chk = MacVPNHelpers.runCommand(sbBin, args: ["check", "-c", tmpCfg], timeoutSec: 15)
        guard chk.code == 0 else {
            throw NSError(
                domain: "Chroxy", code: 30, userInfo: [NSLocalizedDescriptionKey: "Проверка конфига sing-box завершилась ошибкой: \(chk.stderr) \(chk.stdout)"])
        }

        let oldText = try? String(contentsOfFile: MacVPNConst.singBoxConfigPath, encoding: .utf8)
        let changed = (oldText != (jsonText + "\n"))
        if changed {
            try MacVPNHelpers.writeUtf8Atomic(MacVPNConst.singBoxConfigPath, content: jsonText + "\n", posixMode: 0o600)
        }
        let sm = meta.summary
        MacVPNHelpers.appendLog(
            "Конфиг обновлён (chroxy-core): узлов=\(sm.total_nodes), авто=\(sm.auto_nodes), ИИ=\(sm.ai_target), Kill-Switch=\(sm.ai_kill_switch), реклама=\(sm.ads_block), глобальный=\(settings.global_vpn_mode ?? false), изменился=\(changed)"
        )
        return BuildResult(
            changed: changed,
            totalNodes: sm.total_nodes,
            autoNodes: sm.auto_nodes,
            vpnDomains: sm.vpn_domains,
            directCount: sm.direct_count,
            aiDomains: sm.ai_domains,
            aiTarget: sm.ai_target,
            aiNodeName: sm.ai_node_name,
            aiKillSwitch: sm.ai_kill_switch,
            directApps: sm.direct_apps,
            adsBlock: sm.ads_block
        )
    }
}
