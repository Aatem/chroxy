import Foundation
import Darwin
import ChroxyShared

@main
struct MacVPNCtlMain {
    static func main() {
        let args = Array(CommandLine.arguments.dropFirst())
        guard let cmd = args.first else {
            fputs("Usage: chroxy-ctl <command> [args]\n", stderr)
            exit(1)
        }

        do {
            switch cmd {
            case "--version":
                print("Chroxy v\(MacVPNConst.appVersion)")
            case "daemon":
                Watchdog.runDaemonLoop()
            case "ai-dns":
                AiKillSwitch.serveAiDnsLoop()
            case "pick-work":
                let hosts = args.count > 1 ? MacVPNHelpers.parseHostPool(args[1]) : MacVPNHelpers.effectiveWorkPool(MacVPNHelpers.readSettings())
                let pick = IkeProbe.selectBestWorkVpnHost(candidates: hosts)
                printJson(pick)
            case "pick-work-live":
                guard args.count >= 2 else { throw err("Укажите путь к JSON-запросу подбора сервера") }
                printJson(try runPickWorkLive(requestPath: args[1]))
            case "dns-audit":
                let home = args.count > 1 ? args[1] : NSHomeDirectory()
                printJson(ListsAndProfile.getDnsAndIpv6Audit(consoleUserHome: home))
            case "route-test":
                guard args.count >= 2 else { throw err("Укажите домен") }
                let fallback = args.count >= 3 ? args[2] : ""
                let sbBin =
                    FileManager.default.isExecutableFile(atPath: MacVPNConst.singBoxInstalledPath)
                    ? MacVPNConst.singBoxInstalledPath
                    : "\(fallback)/../bin/sing-box"
                let rDir =
                    FileManager.default.fileExists(atPath: "\(MacVPNConst.rulesDir)/ru-blocked-all.srs")
                    ? MacVPNConst.rulesDir
                    : "\(fallback)/../rules"
                printJson(try ListsAndProfile.testDomainRoute(rawInput: args[1], singBoxBin: sbBin, rulesDir: rDir, fallbackListsDir: fallback))
            case "load-sub":
                guard args.count >= 2 else { throw err("Укажите URL подписки") }
                try runLoadSub(subUrl: args[1])
            case "check":
                let userHome = args.count > 1 ? args[1] : NSHomeDirectory()
                printJson(runDiagnostics(consoleUserHome: userHome))
            case "install":
                guard args.count >= 2 else { throw err("Укажите путь к JSON-запросу установки") }
                try runInstall(requestPath: args[1])
            case "update":
                try runUpdate()
            case "toggle":
                try runToggle()
            case "toggle-global":
                try runToggleGlobal()
            case "restart":
                try runRestart()
            case "uninstall":
                let userHome = args.count > 1 ? args[1] : ""
                try runUninstall(consoleUserHome: userHome)
            case "switch-node":
                guard args.count >= 2 else { throw err("Укажите узел") }
                try switchClashNode(group: "VPN", tag: args[1])
            case "ping-nodes":
                try pingClashGroup(group: "VPN")
            case "switch-ai-node":
                if args.count >= 3 {
                    let grp = args[1]
                    let tag = args[2]
                    try switchClashNode(group: grp, tag: tag)
                    if grp == "AI" && geteuid() == 0 && !tag.hasPrefix("AI: "), var s = MacVPNHelpers.readSettings() {
                        s.ai_node = tag
                        try MacVPNHelpers.saveSettings(s)
                        let creds = MacVPNHelpers.readWorkCredentials()
                        MacVPNHelpers.saveUiSnapshot(settings: s, workUser: creds?.username ?? "", hasPass: creds?.password.isEmpty == false)
                    }
                } else {
                    guard args.count >= 2 else { throw err("Укажите ИИ-узел") }
                    try switchClashNode(group: "AI", tag: args[1])
                    if geteuid() == 0 && !args[1].hasPrefix("AI: "), var s = MacVPNHelpers.readSettings() {
                        s.ai_node = args[1]
                        try MacVPNHelpers.saveSettings(s)
                        let creds = MacVPNHelpers.readWorkCredentials()
                        MacVPNHelpers.saveUiSnapshot(settings: s, workUser: creds?.username ?? "", hasPass: creds?.password.isEmpty == false)
                    }
                }
            case "ping-ai-nodes":
                let grp = (args.count >= 2 && !args[1].isEmpty) ? args[1] : "AI"
                try pingClashGroup(group: grp)
            case "pick-clean-ai":
                let svc = (args.count >= 2 && !args[1].isEmpty) ? args[1] : "gemini"
                printJson(try runPickCleanAi(service: svc))
            case "auto-pick-all-ai":
                let budget = min(90, max(10, (args.count >= 2 ? Double(args[1]) : nil) ?? 25))
                printJson(try runAutoPickAllAi(budgetSec: budget))
            case "add-list":
                let apply = args.contains("--apply")
                let pos = args.filter { $0 != "--apply" }
                guard pos.count >= 3 else { throw err("Укажите список и значение") }
                let fallback = pos.count >= 4 ? pos[3] : ""
                let addedItem: String
                if pos[1].lowercased() == "apps" {
                    let r = try ListsAndProfile.addApp(rawInput: pos[2], fallbackListsDir: fallback)
                    addedItem = r.app
                } else {
                    let r = try ListsAndProfile.addDomain(key: pos[1], rawInput: pos[2], fallbackListsDir: fallback)
                    addedItem = r.domain
                }
                if apply {
                    try runUpdate()
                }
                print(addedItem)
            case "remove-list":
                let apply = args.contains("--apply")
                let pos = args.filter { $0 != "--apply" }
                guard pos.count >= 3 else { throw err("Укажите список и значение") }
                let fallback = pos.count >= 4 ? pos[3] : ""
                let wasRemoved: Bool
                if pos[1].lowercased() == "apps" {
                    wasRemoved = try ListsAndProfile.removeApp(appName: pos[2], fallbackListsDir: fallback)
                } else {
                    wasRemoved = try ListsAndProfile.removeDomain(key: pos[1], domain: pos[2], fallbackListsDir: fallback)
                }
                if apply && wasRemoved {
                    try runUpdate()
                }
                if wasRemoved {
                    print("removed")
                }
            case "export-profile":
                guard args.count >= 2 else { throw err("Укажите путь назначения") }
                let fallback = args.count >= 3 ? args[2] : ""
                try ListsAndProfile.exportProfile(to: args[1], fallbackListsDir: fallback)
            case "import-profile":
                let apply = args.contains("--apply")
                let pos = args.filter { $0 != "--apply" }
                guard pos.count >= 2 else { throw err("Укажите путь к файлу профиля") }
                let fallback = pos.count >= 3 ? pos[2] : ""
                let res = try ListsAndProfile.importProfile(from: pos[1], fallbackListsDir: fallback)
                if apply && res.added_count > 0 {
                    try runUpdate()
                }
                printJson(res)
            case "diag":
                let destDir = args.count > 1 ? args[1] : "\(NSHomeDirectory())/Desktop"
                let userHome = args.count > 2 ? args[2] : NSHomeDirectory()
                print(try exportDiagnosticsReport(destDir: destDir, consoleUserHome: userHome))
            case "status":
                printCliStatus()
            default:
                throw err("Неизвестная команда: \(cmd)")
            }
        } catch {
            fputs("\(MacVPNHelpers.humanizeError(error))\n", stderr)
            exit(1)
        }
    }

    static func err(_ msg: String) -> NSError {
        NSError(domain: "Chroxy", code: 100, userInfo: [NSLocalizedDescriptionKey: msg])
    }

    static func printJson<T: Encodable>(_ val: T) {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted]
        if let d = try? enc.encode(val), let s = String(data: d, encoding: .utf8) {
            print(s)
        }
    }


    private static func printCliStatus() {
        let diag = runDiagnostics(consoleUserHome: NSHomeDirectory())
        print("=== Состояние Chroxy v\(MacVPNConst.appVersion) ===")
        print("\(diag.overall_title) — \(diag.overall_sub)")
        let titles = ["Служба и узел", "Прямой канал (РФ)", "Через VPN", "Рабочий VPN", "Внутренний сайт", "ИИ-трафик и защита", "Сеть и DNS"]
        for (i, c) in diag.checks.enumerated() {
            let t = i < titles.count ? titles[i] : "Пункт \(i + 1)"
            print("  [\(c.state)] \(t): \(c.text)")
        }
    }
}
