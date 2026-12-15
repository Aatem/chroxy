import Foundation
import Darwin
import ChroxyShared

enum AiKillSwitch {
    static func effectiveProtectedTargets(settings: AppSettings?) -> (
        enabled: Bool, domains: [String], cidrsV4: [String], cidrsV6: [String], serviceLabels: [String]
    ) {
        guard let s = settings else { return (false, [], [], [], []) }
        if s.ai_killswitch_enabled {
            var seen = Set<String>()
            var allDomains: [String] = []
            for d in ListsAndProfile.readListItems(key: "ai") + MacVPNConst.aiServices.flatMap(\.domains) {
                let low = d.lowercased()
                if !low.isEmpty && seen.insert(low).inserted { allDomains.append(low) }
            }
            return (true, allDomains, MacVPNConst.aiBlockedCidrsV4, MacVPNConst.aiBlockedCidrsV6, [])
        }
        if s.ai_dedicated_enabled, let svcMap = s.ai_services {
            var seenDom = Set<String>()
            var seenV4 = Set<String>()
            var seenV6 = Set<String>()
            var doms: [String] = []
            var v4: [String] = []
            var v6: [String] = []
            var labels: [String] = []
            for svc in MacVPNConst.aiServices {
                guard svcMap[svc.id]?.killswitch == true else { continue }
                labels.append(svc.label)
                for d in svc.domains {
                    let low = d.lowercased()
                    if seenDom.insert(low).inserted { doms.append(low) }
                }
                for c in svc.cidrsV4 where seenV4.insert(c).inserted { v4.append(c) }
                for c in svc.cidrsV6 where seenV6.insert(c).inserted { v6.append(c) }
            }
            if !labels.isEmpty {
                return (true, doms, v4, v6, labels)
            }
        }
        return (false, [], [], [], [])
    }

    static func isActive() -> Bool {
        let fm = FileManager.default
        guard fm.fileExists(atPath: MacVPNConst.pfAnchorPath) else { return false }
        let dnsRes = MacVPNHelpers.runCommand("/bin/launchctl", args: ["print", "system/\(MacVPNConst.aiLockLabel)"], timeoutSec: 4)
        guard dnsRes.code == 0 else { return false }

        if geteuid() == 0 {
            let pf = MacVPNHelpers.runCommand("/sbin/pfctl", args: ["-a", MacVPNConst.pfAnchorName, "-s", "rules"], timeoutSec: 4)
            return pf.stdout.contains("block drop out")
        }

        // GUI runs without root; pfctl cannot read rules without root, so use watchdog's public status + readable files.
        if let st = MacVPNHelpers.readJson(MacVPNConst.publicStatusPath, as: PublicStatus.self),
            let ks = st.ai_ks_active
        {
            return ks
        }
        let anchorTxt = (try? String(contentsOfFile: MacVPNConst.pfAnchorPath, encoding: .utf8)) ?? ""
        let pfConfTxt = (try? String(contentsOfFile: MacVPNConst.pfConfPath, encoding: .utf8)) ?? ""
        return anchorTxt.contains("block drop out") && pfConfTxt.contains("anchor \"\(MacVPNConst.pfAnchorName)\"")
    }

    static func enable() throws {
        let targets = effectiveProtectedTargets(settings: MacVPNHelpers.readSettings())
        guard targets.enabled else {
            disable()
            return
        }

        try MacVPNHelpers.ensureDir(MacVPNConst.dataRoot, posixMode: 0o755)
        try MacVPNHelpers.ensureDir("/etc/pf.anchors", posixMode: 0o755)
        try MacVPNHelpers.ensureDir("/etc/resolver", posixMode: 0o755)
        try MacVPNHelpers.ensureDir(MacVPNConst.logsDir, posixMode: 0o755)

        let lockedItems = targets.cidrsV4 + targets.cidrsV6 + ["198.19.0.0/16"]
        let anchorText = """
            table <chroxy_ai_locked> const { \(lockedItems.joined(separator: ", ")) }
            pass out quick on \(MacVPNConst.tunInterfaceName) to <chroxy_ai_locked> no state
            block drop out quick to <chroxy_ai_locked>
            """
        let tmpAnchor = "\(MacVPNConst.dataRoot)/pf.anchor.tmp"
        try MacVPNHelpers.writeUtf8Atomic(tmpAnchor, content: anchorText + "\n", posixMode: 0o644)
        let valAnchor = MacVPNHelpers.runCommand("/sbin/pfctl", args: ["-n", "-a", MacVPNConst.pfAnchorName, "-f", tmpAnchor], timeoutSec: 5)
        guard valAnchor.code == 0 else {
            throw NSError(domain: "Chroxy", code: 50, userInfo: [NSLocalizedDescriptionKey: "Ошибка проверки PF anchor: \(valAnchor.stderr)"])
        }
        try MacVPNHelpers.writeUtf8Atomic(MacVPNConst.pfAnchorPath, content: anchorText + "\n", posixMode: 0o644)
        try? FileManager.default.removeItem(atPath: tmpAnchor)

        // Safely update /etc/pf.conf
        let pfConfOrig = (try? String(contentsOfFile: MacVPNConst.pfConfPath, encoding: .utf8)) ?? ""
        if !FileManager.default.fileExists(atPath: MacVPNConst.pfConfBackupPath) && !pfConfOrig.isEmpty {
            try? MacVPNHelpers.writeUtf8Atomic(MacVPNConst.pfConfBackupPath, content: pfConfOrig, posixMode: 0o644)
        }
        let anchorLine = "anchor \"\(MacVPNConst.pfAnchorName)\" quick"
        let loadLine = "load anchor \"\(MacVPNConst.pfAnchorName)\" from \"\(MacVPNConst.pfAnchorPath)\""

        if !pfConfOrig.contains(anchorLine) || !pfConfOrig.contains(loadLine) {
            var newLines: [String] = []
            var insertedAnchor = false
            for raw in pfConfOrig.components(separatedBy: .newlines) {
                let t = raw.trimmingCharacters(in: .whitespaces)
                if t == anchorLine || t == loadLine { continue }
                if !insertedAnchor && t.hasPrefix("anchor ") {
                    newLines.append(anchorLine)
                    insertedAnchor = true
                }
                newLines.append(raw)
            }
            if !insertedAnchor { newLines.append(anchorLine) }
            newLines.append(loadLine)
            while newLines.last == "" { newLines.removeLast() }
            let newPf = newLines.joined(separator: "\n") + "\n"
            let tmpPf = "\(MacVPNConst.dataRoot)/pf.conf.tmp"
            try MacVPNHelpers.writeUtf8Atomic(tmpPf, content: newPf, posixMode: 0o644)
            let valPf = MacVPNHelpers.runCommand("/sbin/pfctl", args: ["-n", "-f", tmpPf], timeoutSec: 5)
            guard valPf.code == 0 else {
                try? FileManager.default.removeItem(atPath: tmpPf)
                throw NSError(domain: "Chroxy", code: 51, userInfo: [NSLocalizedDescriptionKey: "Ошибка проверки /etc/pf.conf: \(valPf.stderr)"])
            }
            try MacVPNHelpers.writeUtf8Atomic(MacVPNConst.pfConfPath, content: newPf, posixMode: 0o644)
            try? FileManager.default.removeItem(atPath: tmpPf)
        }

        _ = MacVPNHelpers.runCommand("/sbin/pfctl", args: ["-f", MacVPNConst.pfConfPath], timeoutSec: 5)
        let info = MacVPNHelpers.runCommand("/sbin/pfctl", args: ["-s", "info"], timeoutSec: 4)
        if !info.stdout.contains("Status: Enabled") {
            let en = MacVPNHelpers.runCommand("/sbin/pfctl", args: ["-E"], timeoutSec: 4)
            for line in (en.stdout + "\n" + en.stderr).components(separatedBy: .newlines) {
                if line.contains("Token"), let tok = line.split(separator: ":").last {
                    try? MacVPNHelpers.writeUtf8Atomic(MacVPNConst.pfTokenPath, content: tok.trimmingCharacters(in: .whitespaces) + "\n", posixMode: 0o600)
                }
            }
        }

        for cidr in targets.cidrsV4 + ["198.19.0.0/16"] {
            _ = MacVPNHelpers.runCommand("/sbin/pfctl", args: ["-k", "0.0.0.0/0", "-k", cidr], timeoutSec: 3)
        }
        for cidr in targets.cidrsV6 {
            _ = MacVPNHelpers.runCommand("/sbin/pfctl", args: ["-k", "::/0", "-k", cidr], timeoutSec: 3)
        }

        // Write launchd for local AI DNS lock server (port 16153 -> upstream 16154)
        let plist = MacVPNCtlMain.renderLaunchdPlist(
            label: MacVPNConst.aiLockLabel,
            programArguments: [MacVPNConst.ctlInstalledPath, "ai-dns"],
            runAtLoad: true,
            keepAlive: true,
            logPath: "\(MacVPNConst.logsDir)/ai-dns.log"
        )
        try MacVPNHelpers.writeUtf8Atomic(MacVPNConst.aiLockPlistPath, content: plist, posixMode: 0o644)
        _ = MacVPNHelpers.runCommand("/bin/launchctl", args: ["bootout", "system/\(MacVPNConst.aiLockLabel)"], timeoutSec: 5)
        usleep(200_000)
        _ = MacVPNHelpers.runCommand("/bin/launchctl", args: ["bootstrap", "system", MacVPNConst.aiLockPlistPath], timeoutSec: 6)

        // Write /etc/resolver/<domain> for protected AI domains
        syncResolvers(domains: targets.domains)
        let scopeNote = targets.serviceLabels.isEmpty ? "все ИИ" : targets.serviceLabels.joined(separator: ", ")
        MacVPNHelpers.appendLog("Kill-Switch ИИ включён (\(scopeNote); PF \(MacVPNConst.pfAnchorName) + DNS 127.0.0.1:\(MacVPNConst.aiDnsListenPort)).")
    }

    static func syncResolvers(domains customDomains: [String]? = nil) {
        let fm = FileManager.default
        let targetList = customDomains ?? effectiveProtectedTargets(settings: MacVPNHelpers.readSettings()).domains
        let domains = Set(targetList.map { $0.lowercased() })
        let header = "# managed by Chroxy\nnameserver \(MacVPNConst.aiDnsListenHost)\nport \(MacVPNConst.aiDnsListenPort)\n"

        if let existing = try? fm.contentsOfDirectory(atPath: "/etc/resolver") {
            for f in existing {
                let full = "/etc/resolver/\(f)"
                if let txt = try? String(contentsOfFile: full, encoding: .utf8),
                    txt.hasPrefix("# managed by Chroxy") || txt.hasPrefix("# managed by MacVPN")
                {
                    if !domains.contains(f.lowercased()) {
                        try? fm.removeItem(atPath: full)
                    }
                }
            }
        }
        for d in domains where !d.isEmpty {
            try? MacVPNHelpers.writeUtf8Atomic("/etc/resolver/\(d)", content: header, posixMode: 0o644)
        }
        flushDns()
    }

    static func disable() {
        let fm = FileManager.default
        _ = MacVPNHelpers.runCommand("/bin/launchctl", args: ["bootout", "system/\(MacVPNConst.aiLockLabel)"], timeoutSec: 5)
        try? fm.removeItem(atPath: MacVPNConst.aiLockPlistPath)

        if let existing = try? fm.contentsOfDirectory(atPath: "/etc/resolver") {
            for f in existing {
                let full = "/etc/resolver/\(f)"
                if let txt = try? String(contentsOfFile: full, encoding: .utf8),
                    txt.hasPrefix("# managed by Chroxy") || txt.hasPrefix("# managed by MacVPN")
                {
                    try? fm.removeItem(atPath: full)
                }
            }
        }

        _ = MacVPNHelpers.runCommand("/sbin/pfctl", args: ["-a", MacVPNConst.pfAnchorName, "-F", "all"], timeoutSec: 4)
        if let pfOrig = try? String(contentsOfFile: MacVPNConst.pfConfPath, encoding: .utf8) {
            let anchorLine = "anchor \"\(MacVPNConst.pfAnchorName)\" quick"
            let loadLine = "load anchor \"\(MacVPNConst.pfAnchorName)\" from \"\(MacVPNConst.pfAnchorPath)\""
            if pfOrig.contains(anchorLine) || pfOrig.contains(loadLine) {
                let filtered = pfOrig.components(separatedBy: .newlines).filter {
                    let t = $0.trimmingCharacters(in: .whitespaces)
                    return t != anchorLine && t != loadLine
                }
                let cleaned = filtered.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines) + "\n"
                try? MacVPNHelpers.writeUtf8Atomic(MacVPNConst.pfConfPath, content: cleaned, posixMode: 0o644)
                _ = MacVPNHelpers.runCommand("/sbin/pfctl", args: ["-f", MacVPNConst.pfConfPath], timeoutSec: 5)
            }
        }
        if let tok = try? String(contentsOfFile: MacVPNConst.pfTokenPath, encoding: .utf8) {
            let t = tok.trimmingCharacters(in: .whitespacesAndNewlines)
            if !t.isEmpty {
                _ = MacVPNHelpers.runCommand("/sbin/pfctl", args: ["-X", t], timeoutSec: 3)
            }
            try? fm.removeItem(atPath: MacVPNConst.pfTokenPath)
        }
        try? fm.removeItem(atPath: MacVPNConst.pfAnchorPath)
        flushDns()
        MacVPNHelpers.appendLog("Kill-Switch ИИ отключён.")
    }

    static func flushDns() {
        _ = MacVPNHelpers.runCommand("/usr/bin/dscacheutil", args: ["-flushcache"], timeoutSec: 4)
        _ = MacVPNHelpers.runCommand("/usr/bin/killall", args: ["-HUP", "mDNSResponder"], timeoutSec: 4)
    }

    /// Delegates local UDP/TCP DNS proxy for AI Kill-Switch (port 16153 -> sing-box 16154; NXDOMAIN when down)
    /// to `chroxy-core ai-dns` via execv so launchd continues tracking the same PID.
    static func serveAiDnsLoop() {
        guard let coreBin = CoreBridge.findCoreBinary() else {
            fputs("Ошибка: не найден chroxy-core для ai-dns.\n", stderr)
            exit(1)
        }
        let listenAddr = "\(MacVPNConst.aiDnsListenHost):\(MacVPNConst.aiDnsListenPort)"
        let upstreamAddr = "\(MacVPNConst.aiDnsUpstreamHost):\(MacVPNConst.aiDnsUpstreamPort)"
        let argv = [coreBin, "ai-dns", "--listen", listenAddr, "--upstream", upstreamAddr]
        var cArgs: [UnsafeMutablePointer<CChar>?] = argv.map { strdup($0) }
        cArgs.append(nil)
        Darwin.execv(coreBin, &cArgs)
        let errCode = Darwin.errno
        for p in cArgs { free(p) }
        fputs("Ошибка execv(\(coreBin) ai-dns): errno=\(errCode)\n", stderr)
        exit(1)
    }
}
