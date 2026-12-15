import Foundation
import Darwin
import ChroxyShared

extension MacVPNCtlMain {
    static func cfTraceEx(url: String, timeoutSec: TimeInterval = 5) -> (ip: String, loc: String, status: Int) {
        let res = MacVPNHelpers.httpRequestSync(url: url, headers: ["User-Agent": "curl/8.7.1"], timeoutSec: timeoutSec)
        guard res.status >= 200 && res.status < 300, let data = res.data, let body = String(data: data, encoding: .utf8) else {
            return ("", "", res.status)
        }
        var ip = ""
        var loc = ""
        for line in body.components(separatedBy: .newlines) {
            if line.hasPrefix("ip=") {
                ip = String(line.dropFirst(3)).trimmingCharacters(in: .whitespacesAndNewlines)
            } else if line.hasPrefix("loc=") {
                loc = String(line.dropFirst(4)).trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
        return (ip, loc, res.status)
    }

    static func cfTrace(url: String, timeoutSec: TimeInterval = 5) -> (ip: String, loc: String)? {
        let r = cfTraceEx(url: url, timeoutSec: timeoutSec)
        return r.ip.isEmpty ? nil : (r.ip, r.loc)
    }

    static func runLoadSub(subUrl: String) throws {
        let secret = MacVPNHelpers.readSettings()?.clash_secret ?? MacVPNHelpers.readUiSnapshot()?.clash_secret ?? ""
        let loaded = try CoreBridge.loadSubStrict(
            url: subUrl,
            clashApi: secret.isEmpty ? "" : "http://\(MacVPNConst.clashListen)",
            secret: secret,
            ping: true,
            timeoutMs: 1400,
            httpTimeoutSec: 20
        )
        let nodeItems = loaded.nodes.map { SubNodeEntry(tag: $0.tag, delay_ms: $0.delay_ms) }
        printJson(SubNodesResponse(tags: loaded.tags, nodes: nodeItems))
    }

    static func switchClashNode(group: String, tag: String) throws {
        let secret = MacVPNHelpers.readSettings()?.clash_secret ?? MacVPNHelpers.readUiSnapshot()?.clash_secret ?? ""
        guard !secret.isEmpty else {
            throw err("Clash API не настроен.")
        }
        let body = try JSONSerialization.data(withJSONObject: ["name": tag])
        let res = MacVPNHelpers.httpRequestSync(
            url: "http://\(MacVPNConst.clashListen)/proxies/\(group)",
            method: "PUT",
            headers: ["Authorization": "Bearer \(secret)", "Content-Type": "application/json"],
            body: body,
            timeoutSec: 4
        )
        guard res.status >= 200 && res.status < 300 else {
            throw err(res.error ?? "Clash API вернул код \(res.status)")
        }
        if geteuid() == 0 {
            AiKillSwitch.flushDns()
        } else {
            _ = MacVPNHelpers.runCommand("/usr/bin/dscacheutil", args: ["-flushcache"], timeoutSec: 3)
        }
    }

    static func pingClashGroup(group: String) throws {
        let secret = MacVPNHelpers.readSettings()?.clash_secret ?? MacVPNHelpers.readUiSnapshot()?.clash_secret ?? ""
        guard !secret.isEmpty else {
            throw err("Clash API не настроен.")
        }
        let hdr = ["Authorization": "Bearer \(secret)"]
        let urlEnc = "https://www.gstatic.com/generate_204".addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
        let res = MacVPNHelpers.httpRequestSync(
            url: "http://\(MacVPNConst.clashListen)/group/\(group)/delay?url=\(urlEnc)&timeout=4000",
            headers: hdr,
            timeoutSec: 12
        )
        if res.status < 200 || res.status >= 300 {
            let pRes = MacVPNHelpers.httpRequestSync(url: "http://\(MacVPNConst.clashListen)/proxies", headers: hdr, timeoutSec: 4)
            if let data = pRes.data,
                let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                let proxies = json["proxies"] as? [String: Any],
                let grp = proxies[group] as? [String: Any],
                let all = grp["all"] as? [String]
            {
                for tag in all where tag != "VPN-auto" && tag != "AI-GEMINI-auto" {
                    let esc = tag.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? tag
                    _ = MacVPNHelpers.httpRequestSync(
                        url: "http://\(MacVPNConst.clashListen)/proxies/\(esc)/delay?url=\(urlEnc)&timeout=3500",
                        headers: hdr,
                        timeoutSec: 5
                    )
                }
            }
        }
    }

    static func runPickCleanAi(
        service rawSvc: String,
        preferFirstTags: [String] = [],
        maxCandidates: Int = 20,
        deadline: Date? = nil
    ) throws -> CleanGooglePickResult {
        let secret = MacVPNHelpers.readSettings()?.clash_secret ?? MacVPNHelpers.readUiSnapshot()?.clash_secret ?? ""
        guard !secret.isEmpty else {
            throw err("Clash API не настроен.")
        }
        let remBudget = deadline.map { max(5, Int($0.timeIntervalSinceNow)) } ?? 45
        let corePick = try CoreBridge.autoPickAiStrict(
            service: rawSvc,
            clashApi: "http://\(MacVPNConst.clashListen)",
            secret: secret,
            timeoutMs: 4000,
            budgetSec: remBudget,
            maxCandidates: maxCandidates,
            preferTags: preferFirstTags
        )
        if corePick.found {
            _ = MacVPNHelpers.runCommand("/usr/bin/dscacheutil", args: ["-flushcache"], timeoutSec: 3)
        }
        return corePick
    }

    static func runAutoPickAllAi(budgetSec: TimeInterval = 25) throws -> AutoPickAllAiResult {
        let settings = MacVPNHelpers.readSettings()
        let snap = MacVPNHelpers.readUiSnapshot()
        let secret = settings?.clash_secret ?? snap?.clash_secret ?? ""
        guard !secret.isEmpty else {
            throw err("Clash API не настроен.")
        }
        let hdr = ["Authorization": "Bearer \(secret)"]

        var clashReady = false
        for _ in 0..<8 {
            let r = MacVPNHelpers.httpRequestSync(url: "http://\(MacVPNConst.clashListen)/proxies", headers: hdr, timeoutSec: 1)
            if r.status >= 200 && r.status < 300 {
                clashReady = true
                break
            }
            usleep(500_000)
        }
        guard clashReady else {
            throw err("Clash API не отвечает — не удалось выполнить автоподбор для ИИ.")
        }

        let aiDed = settings?.ai_dedicated_enabled ?? snap?.settings.ai_dedicated_enabled ?? false
        let svcMap = settings?.ai_services ?? snap?.settings.ai_services ?? [:]
        var manualIds: [String] = []
        if aiDed {
            for svc in MacVPNConst.aiServices {
                if let cfg = svcMap[svc.id], !cfg.auto {
                    manualIds.append(svc.id)
                }
            }
        }
        let coreAll = try CoreBridge.autoPickAllAiStrict(
            clashApi: "http://\(MacVPNConst.clashListen)",
            secret: secret,
            timeoutMs: 4000,
            budgetSec: Int(max(10, budgetSec)),
            manualServices: manualIds
        )
        _ = MacVPNHelpers.runCommand("/usr/bin/dscacheutil", args: ["-flushcache"], timeoutSec: 3)
        return coreAll
    }
}
