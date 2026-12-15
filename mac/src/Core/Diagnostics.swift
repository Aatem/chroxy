import Foundation
import Darwin
import ChroxyShared


extension MacVPNCtlMain {
    static func runDiagnostics(consoleUserHome: String) -> DiagnosticsReport {
        let settings = MacVPNHelpers.readSettings()
        let snap = MacVPNHelpers.readUiSnapshot()
        let rootCred = MacVPNHelpers.readWorkCredentials()

        let installed = (settings != nil && !(settings?.sub_url.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)) || (snap?.installed == true)
        let hasCred = (rootCred?.password.isEmpty == false) || (snap?.has_saved_pass == true)
        let hasSub = (settings?.sub_url.isEmpty == false) || (snap?.has_saved_sub == true)
        let workUser = rootCred?.username ?? snap?.work_user ?? ""
        let safeSummary = settings.map { ListsAndProfile.safeProfileSettings(from: $0) } ?? snap?.settings

        guard installed, let sum = safeSummary else {
            let muted = [
                CheckItem(state: "muted", text: "Не установлено", hint: nil, action_tags: nil),
                CheckItem(state: "muted", text: "Ожидает настройки", hint: nil, action_tags: nil),
                CheckItem(state: "muted", text: "Ожидает настройки", hint: nil, action_tags: nil),
                CheckItem(state: "muted", text: "Ожидает настройки", hint: nil, action_tags: nil),
                CheckItem(state: "muted", text: "Ожидает настройки", hint: nil, action_tags: nil),
                CheckItem(state: "muted", text: "Ожидает настройки", hint: nil, action_tags: nil),
                CheckItem(state: "muted", text: "Ожидает настройки", hint: nil, action_tags: nil),
            ]
            return DiagnosticsReport(
                installed: false, paused: false,
                overall_state: "muted", overall_title: "Не настроено",
                overall_sub: "Введите ссылку подписки и данные рабочего VPN, затем нажмите «Установить и запустить»",
                checks: muted, vpn_nodes: [], active_vpn_tag: "", ai_nodes: [], active_ai_tag: "", ai_groups: [],
                settings_summary: safeSummary, has_saved_sub: hasSub, has_saved_pass: hasCred, work_user: workUser,
                global_vpn: false
            )
        }

        let fm = FileManager.default
        let globalVpn = sum.global_vpn_mode ?? false
        let paused = fm.fileExists(atPath: MacVPNConst.pausedFlagPath)
        let conflict = (try? String(contentsOfFile: MacVPNConst.conflictFlagPath, encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let sbUp = MacVPNHelpers.isSingBoxPidAlive()
        let tunUp = Watchdog.hasTunInterface()
        let ldUp = MacVPNHelpers.runCommand("/bin/launchctl", args: ["print", "system/\(MacVPNConst.watchdogLabel)"], timeoutSec: 3).code == 0
        let daemonState = ldUp ? "активен" : "не запущен"
        let clashSecret = settings?.clash_secret ?? snap?.clash_secret ?? ""

        var nodeDesc = ""
        var vpnNodes: [ProxyNodeItem] = []
        var activeVpnTag = ""
        var aiNodes: [ProxyNodeItem] = []
        var activeAiTag = ""
        var aiGroups: [AiSelectorGroup] = []
        var customAiActiveParts: [String] = []

        if sbUp && !clashSecret.isEmpty {
            let pRes = MacVPNHelpers.httpRequestSync(
                url: "http://\(MacVPNConst.clashListen)/proxies",
                headers: ["Authorization": "Bearer \(clashSecret)"],
                timeoutSec: 3
            )
            if pRes.status >= 200 && pRes.status < 300,
                let data = pRes.data,
                let groups = try? CoreBridge.clashGroupsStrict(clashProxiesJSON: data)
            {
                nodeDesc = groups.node_desc
                activeVpnTag = groups.active_vpn_tag
                vpnNodes = groups.vpn_nodes
                activeAiTag = groups.active_ai_tag
                aiNodes = groups.ai_nodes
                aiGroups = groups.ai_groups
                customAiActiveParts = groups.custom_ai_active_parts
            } else {
                nodeDesc = "Туннель не отвечает"
            }
        }

        let c1: CheckItem
        if sbUp && tunUp {
            c1 = CheckItem(state: "ok", text: "\(nodeDesc) (\(MacVPNConst.tunInterfaceName) Up)", hint: nil, action_tags: nil)
        } else if paused || !conflict.isEmpty {
            c1 = CheckItem(state: "warn", text: "Пауза (демон \(daemonState))", hint: nil, action_tags: nil)
        } else {
            c1 = CheckItem(state: "err", text: "Не запущен (демон \(daemonState))", hint: nil, action_tags: nil)
        }

        // 2. Direct RU channel
        let t0 = DispatchTime.now().uptimeNanoseconds
        var rDirect = MacVPNHelpers.httpRequestSync(url: "https://ya.ru/robots.txt", timeoutSec: 6)
        if !(rDirect.status >= 200 && rDirect.status < 400) {
            rDirect = MacVPNHelpers.httpRequestSync(url: "https://yandex.ru/robots.txt", timeoutSec: 6)
        }
        let dtDirect = max(1, Int((DispatchTime.now().uptimeNanoseconds - t0) / 1_000_000))
        let c2: CheckItem
        if rDirect.status >= 200 && rDirect.status < 400 {
            let tr = cfTrace(url: "https://www.cloudflare.com/cdn-cgi/trace", timeoutSec: 4)
            let suf = tr.map { $0.loc.isEmpty ? " · \($0.ip)" : " · \($0.ip) (\($0.loc))" } ?? ""
            let gNote = globalVpn ? " (через VPN)" : ""
            c2 = CheckItem(state: "ok", text: "OK\(gNote) · \(dtDirect) мс\(suf)", hint: nil, action_tags: nil)
        } else {
            c2 = CheckItem(state: "err", text: MacVPNHelpers.humanizeHttpFailure(status: rDirect.status, error: rDirect.error), hint: nil, action_tags: nil)
        }

        // 3. VPN channel
        let c3: CheckItem
        if paused || !conflict.isEmpty {
            c3 = CheckItem(state: "warn", text: "На паузе", hint: nil, action_tags: nil)
        } else {
            let tv0 = DispatchTime.now().uptimeNanoseconds
            let rVpn = MacVPNHelpers.httpRequestSync(url: "https://www.youtube.com/generate_204", timeoutSec: 8)
            let dtVpn = max(1, Int((DispatchTime.now().uptimeNanoseconds - tv0) / 1_000_000))
            if rVpn.status >= 200 && rVpn.status < 400 {
                let trVpn =
                    cfTrace(url: "https://medium.com/cdn-cgi/trace", timeoutSec: 5) ?? cfTrace(url: "https://rutracker.org/cdn-cgi/trace", timeoutSec: 5)
                let suf = trVpn.map { $0.loc.isEmpty ? " · \($0.ip)" : " · \($0.ip) (\($0.loc))" } ?? ""
                c3 = CheckItem(state: "ok", text: "OK · \(dtVpn) мс\(suf)", hint: nil, action_tags: nil)
            } else {
                c3 = CheckItem(state: "err", text: MacVPNHelpers.humanizeHttpFailure(status: rVpn.status, error: rVpn.error), hint: nil, action_tags: nil)
            }
        }

        // 4 & 5. Work VPN + internal host
        let c4: CheckItem
        let c5: CheckItem
        if sum.work_vpn_enabled {
            let wh = sum.work_vpn_host.isEmpty ? MacVPNHelpers.effectiveWorkHost(settings) : sum.work_vpn_host
            let ws = (sum.work_vpn_subnet ?? "").isEmpty ? MacVPNHelpers.effectiveWorkSubnet(settings) : (sum.work_vpn_subnet ?? "")
            let wch = (sum.work_vpn_check_host ?? "").isEmpty ? MacVPNHelpers.effectiveWorkCheckHost(settings) : (sum.work_vpn_check_host ?? "")
            let autoNote = sum.work_vpn_auto_host ? "авто, " : ""
            let subnetNote = ws.isEmpty ? "IKEv2" : ws
            if !wh.isEmpty && StrongSwan.isConnectedWithRoute(subnet: ws) {
                c4 = CheckItem(state: "ok", text: "Подключён к \(wh) (\(autoNote)\(subnetNote))", hint: nil, action_tags: nil)
            } else if paused || !conflict.isEmpty {
                c4 = CheckItem(state: "warn", text: "Отключён (на паузе)", hint: nil, action_tags: nil)
            } else {
                c4 = CheckItem(state: "err", text: wh.isEmpty ? "Сервер не задан" : "Не подключён к \(wh)", hint: nil, action_tags: nil)
            }

            if (paused || !conflict.isEmpty) && c4.state != "ok" {
                let pauseText = paused ? "На паузе" : "На паузе (\(conflict))"
                c5 = CheckItem(state: "warn", text: pauseText, hint: nil, action_tags: nil)
            } else if wch.isEmpty {
                c5 = CheckItem(state: "muted", text: "Проверочный хост не задан", hint: nil, action_tags: nil)
            } else {
                let tcp = IkeProbe.testTcpConnect(host: wch, port: 443, timeoutMs: 4000)
                if tcp.ok {
                    c5 = CheckItem(state: "ok", text: "OK (\(wch) · \(tcp.ip):443)", hint: nil, action_tags: nil)
                } else if !tcp.ip.isEmpty {
                    c5 = CheckItem(state: "warn", text: tcp.err ?? "Нет ответа", hint: nil, action_tags: nil)
                } else {
                    c5 = CheckItem(state: "err", text: tcp.err ?? "DNS не разрешился", hint: nil, action_tags: nil)
                }
            }
        } else {
            c4 = CheckItem(state: "muted", text: "Отключён в настройках", hint: nil, action_tags: nil)
            c5 = CheckItem(state: "muted", text: "Отключён в настройках", hint: nil, action_tags: nil)
        }

        // 6. AI traffic & Kill-Switch
        let ksActive = AiKillSwitch.isActive()
        let aiRouteLbl: String
        if !customAiActiveParts.isEmpty {
            aiRouteLbl = customAiActiveParts.joined(separator: ", ")
        } else if !aiGroups.isEmpty {
            aiRouteLbl = "Автоподбор (все ИИ)"
        } else if sum.ai_dedicated_enabled {
            if let map = sum.ai_services {
                let manualParts = MacVPNConst.aiServices.compactMap { svc -> String? in
                    guard let cfg = map[svc.id], !cfg.auto else { return nil }
                    let lbl = cfg.node.isEmpty ? "своя ссылка" : cfg.node
                    return "\(svc.label): \(lbl)"
                }
                aiRouteLbl = manualParts.isEmpty ? "Автоподбор (все ИИ)" : manualParts.joined(separator: ", ")
            } else {
                aiRouteLbl = activeAiTag.isEmpty ? "Отдельный узел" : "Узел: \(activeAiTag)"
            }
        } else {
            aiRouteLbl = "Общий VPN"
        }
        let ksWanted: Bool
        let ksScope: String
        if sum.ai_killswitch_enabled {
            ksWanted = true
            ksScope = ""
        } else if sum.ai_dedicated_enabled {
            let ksServices = MacVPNConst.aiServices.filter { sum.ai_services?[$0.id]?.killswitch == true }
            if !ksServices.isEmpty {
                ksWanted = true
                ksScope = " (" + ksServices.map(\.label).joined(separator: ", ") + ")"
            } else {
                ksWanted = false
                ksScope = ""
            }
        } else {
            ksWanted = false
            ksScope = ""
        }
        let ksLbl = ksWanted ? (ksActive ? "Kill-Switch активен\(ksScope)" : "Kill-Switch: правила не найдены\(ksScope)") : "Kill-Switch выключен"
        let c6: CheckItem
        if paused || !conflict.isEmpty {
            if ksWanted && ksActive {
                c6 = CheckItem(state: "ok", text: "Заблокирован (\(ksLbl))", hint: nil, action_tags: nil)
            } else {
                c6 = CheckItem(state: "warn", text: "На паузе · \(ksLbl)", hint: nil, action_tags: nil)
            }
        } else if sbUp && tunUp {
            if ksWanted && !ksActive {
                c6 = CheckItem(state: "warn", text: "\(aiRouteLbl) · \(ksLbl)", hint: nil, action_tags: nil)
            } else {
                let clashApiUrl = clashSecret.isEmpty ? "" : "http://\(MacVPNConst.clashListen)"
                var trAi: (ip: String, loc: String)?
                var probeResp: CoreAiProbeResponse?
                let grp6 = DispatchGroup()
                grp6.enter()
                DispatchQueue.global(qos: .userInitiated).async {
                    trAi = cfTrace(url: "https://chatgpt.com/cdn-cgi/trace", timeoutSec: 4) ?? cfTrace(url: "https://claude.ai/cdn-cgi/trace", timeoutSec: 4)
                    grp6.leave()
                }
                grp6.enter()
                DispatchQueue.global(qos: .userInitiated).async {
                    probeResp = try? CoreBridge.probeAiStrict(
                        service: "all", clashApi: clashApiUrl, secret: clashSecret, timeoutMs: 4000)
                    grp6.leave()
                }
                _ = grp6.wait(timeout: .now() + 8)
                let probeSample = probeResp?.results.first { !($0.ip ?? "").isEmpty }
                let suf: String
                if let sampleIp = probeSample?.ip, !sampleIp.isEmpty {
                    let cc = probeSample?.country ?? ""
                    suf = cc.isEmpty ? " · \(sampleIp)" : " · \(sampleIp) (\(cc))"
                } else {
                    suf = trAi.map { $0.loc.isEmpty ? " · \($0.ip)" : " · \($0.ip) (\($0.loc))" } ?? ""
                }
                var failedTags: [String] = []
                var failedDetails: [String] = []
                if let resp = probeResp {
                    for item in resp.results where !item.ok {
                        failedTags.append(item.service)
                        failedDetails.append(item.detail)
                    }
                } else {
                    failedTags.append("ai")
                    failedDetails.append("chroxy-core probe-ai не ответил")
                }
                if !failedTags.isEmpty {
                    c6 = CheckItem(
                        state: "warn",
                        text: "\(aiRouteLbl)\(suf) · \(failedDetails.joined(separator: "; ")) · \(ksLbl)",
                        hint: "Для части ИИ текущий узел отклонён по региону/IP. Нажмите «Подобрать для всех ИИ» или выберите узел вручную.",
                        action_tags: failedTags
                    )
                } else {
                    c6 = CheckItem(
                        state: "ok", text: "\(aiRouteLbl)\(suf) · Все ИИ: OK (Google, Claude, ChatGPT, Cursor, Perplexity) · \(ksLbl)", hint: nil,
                        action_tags: nil)
                }
            }
        } else {
            c6 = CheckItem(state: "err", text: "sing-box не запущен · \(ksLbl)", hint: nil, action_tags: nil)
        }

        // 7. DNS & IPv6 audit
        let dnsAudit = ListsAndProfile.getDnsAndIpv6Audit(consoleUserHome: consoleUserHome)
        let c7 = CheckItem(state: dnsAudit.state, text: dnsAudit.text, hint: dnsAudit.hint.isEmpty ? nil : dnsAudit.hint, action_tags: dnsAudit.action_tags)

        let checks = [c1, c2, c3, c4, c5, c6, c7]
        let rulePath = "\(MacVPNConst.rulesDir)/ru-blocked-all.srs"
        var updDate = "нет"
        if let mdate = try? fm.attributesOfItem(atPath: rulePath)[.modificationDate] as? Date {
            let df = DateFormatter()
            df.dateFormat = "dd.MM HH:mm"
            updDate = df.string(from: mdate)
        }

        let oState: String
        let oTitle: String
        let oSub: String
        if paused {
            oState = "warn"
            oTitle = "На паузе"
            oSub = "Туннели остановлены · нажмите «Включить», чтобы продолжить"
        } else if !conflict.isEmpty {
            oState = "warn"
            oTitle = "Другой VPN"
            oSub = "Пауза из-за \(conflict) · включится сам после закрытия"
        } else {
            let allOk =
                c1.state == "ok" && c2.state == "ok" && c3.state == "ok"
                && ["ok", "muted"].contains(c4.state) && ["ok", "muted"].contains(c5.state)
                && ["ok", "muted"].contains(c6.state) && ["ok", "muted"].contains(c7.state)
            oState = allOk ? "ok" : "warn"
            oTitle = allOk ? "Работает в фоне" : "Есть замечания"
            let gPrefix = globalVpn ? "весь трафик через VPN · " : ""
            oSub = "\(gPrefix)\(nodeDesc) · списки от \(updDate) · окно можно закрыть"
        }

        return DiagnosticsReport(
            installed: true, paused: paused,
            overall_state: oState, overall_title: oTitle, overall_sub: oSub,
            checks: checks, vpn_nodes: vpnNodes, active_vpn_tag: activeVpnTag,
            ai_nodes: aiNodes, active_ai_tag: activeAiTag, ai_groups: aiGroups,
            settings_summary: safeSummary, has_saved_sub: hasSub, has_saved_pass: hasCred, work_user: workUser,
            global_vpn: globalVpn
        )
    }

    static func exportDiagnosticsReport(destDir: String, consoleUserHome: String) throws -> String {
        let fm = FileManager.default
        let targetDir = fm.fileExists(atPath: destDir) ? destDir : MacVPNConst.logsDir
        try MacVPNHelpers.ensureDir(targetDir, posixMode: 0o755)
        let reportPath = "\(targetDir)/Chroxy-Report-\(MacVPNHelpers.fileStamp()).txt"

        var out: [String] = []
        out.append("=== Chroxy Диагностический отчёт (обезличенный) ===")
        out.append("Версия Chroxy: \(MacVPNConst.appVersion)")
        out.append("Дата: \(MacVPNHelpers.logTimestamp())")
        out.append("macOS: \(ProcessInfo.processInfo.operatingSystemVersionString)")
        let sbVer =
            FileManager.default.isExecutableFile(atPath: MacVPNConst.singBoxInstalledPath)
            ? (MacVPNHelpers.runCommand(MacVPNConst.singBoxInstalledPath, args: ["version"], timeoutSec: 3).stdout.components(separatedBy: .newlines).first
                ?? "")
            : "не установлен"
        out.append("sing-box: \(sbVer)")
        out.append("")

        out.append("--- Настройки (секреты скрыты) ---")
        if let s = MacVPNHelpers.readSettings() {
            let aiShown = s.ai_node.isEmpty ? "<не задан>" : (s.ai_node.contains("://") ? "<прямая ссылка узла скрыта>" : s.ai_node)
            out.append("sub_url: <скрыта>")
            out.append(
                "work_vpn_enabled: \(s.work_vpn_enabled) | work_vpn_auto_host: \(s.work_vpn_auto_host) | work_vpn_host: \(MacVPNHelpers.effectiveWorkHost(s)) | work_vpn_subnet: \(MacVPNHelpers.effectiveWorkSubnet(s)) | work_vpn_pool: \(MacVPNHelpers.effectiveWorkPool(s).count) | work_vpn_check_host: \(MacVPNHelpers.effectiveWorkCheckHost(s))"
            )
            out.append("ai_dedicated_enabled: \(s.ai_dedicated_enabled) | ai_node: \(aiShown)")
            if let svcs = s.ai_services {
                let summary = MacVPNConst.aiServices.map { svc -> String in
                    let c = svcs[svc.id]
                    let ks = (c?.killswitch == true) ? "[KS]" : ""
                    guard let c, !c.auto else { return "\(svc.id)=auto\(ks)" }
                    let n = c.node.contains("://") ? "<ссылка скрыта>" : (c.node.isEmpty ? "<сохранённая ссылка>" : c.node)
                    return "\(svc.id)=\(n)\(ks)"
                }.joined(separator: ", ")
                out.append("ai_services: \(summary)")
            }
            out.append(
                "ai_killswitch_enabled: \(s.ai_killswitch_enabled) | tray_enabled: \(s.tray_enabled) | ads_block_enabled: \(s.ads_block_enabled) | global_vpn_mode: \(s.global_vpn_mode ?? false) | strict_route: \(s.strict_route)"
            )
        } else if let snap = MacVPNHelpers.readUiSnapshot() {
            let s = snap.settings
            let aiShown = s.ai_node.isEmpty ? "<не задан>" : (s.ai_node.contains("://") ? "<прямая ссылка узла скрыта>" : s.ai_node)
            out.append("sub_url: <скрыта>")
            out.append(
                "work_vpn_enabled: \(s.work_vpn_enabled) | work_vpn_auto_host: \(s.work_vpn_auto_host) | work_vpn_host: \(s.work_vpn_host) | work_vpn_subnet: \(s.work_vpn_subnet ?? "") | work_vpn_pool: \(s.work_vpn_pool?.count ?? 0) | work_vpn_check_host: \(s.work_vpn_check_host ?? "")"
            )
            out.append("ai_dedicated_enabled: \(s.ai_dedicated_enabled) | ai_node: \(aiShown)")
            if let svcs = s.ai_services {
                let summary = MacVPNConst.aiServices.map { svc -> String in
                    let c = svcs[svc.id]
                    let ks = (c?.killswitch == true) ? "[KS]" : ""
                    guard let c, !c.auto else { return "\(svc.id)=auto\(ks)" }
                    let n = c.has_saved_link == true ? "<ссылка скрыта>" : (c.node.isEmpty ? "<сохранённая ссылка>" : c.node)
                    return "\(svc.id)=\(n)\(ks)"
                }.joined(separator: ", ")
                out.append("ai_services: \(summary)")
            }
            out.append(
                "ai_killswitch_enabled: \(s.ai_killswitch_enabled) | tray_enabled: \(s.tray_enabled) | ads_block_enabled: \(s.ads_block_enabled) | global_vpn_mode: \(s.global_vpn_mode ?? false) | strict_route: \(s.strict_route)"
            )
        } else {
            out.append("settings: отсутствует")
        }
        out.append("")

        out.append("--- Службы, процессы и сеть ---")
        let diag = runDiagnostics(consoleUserHome: consoleUserHome)
        out.append("Состояние: \(diag.overall_title) (\(diag.overall_sub))")
        for (idx, c) in diag.checks.enumerated() {
            out.append("  [\(idx + 1)] \(c.state): \(c.text)")
        }
        out.append("Физический шлюз: \(Watchdog.activePhysicalGateway() ?? "нет")")
        out.append("Конфликтующий VPN: \(Watchdog.conflictingVpnName() ?? "нет")")
        out.append("Kill-Switch PF/DNS активен: \(AiKillSwitch.isActive())")
        out.append("")

        out.append("--- Файлы правил (.srs) и списков ---")
        if let files = try? fm.contentsOfDirectory(atPath: MacVPNConst.rulesDir).sorted() {
            for f in files where f.hasSuffix(".srs") {
                let sz = (try? fm.attributesOfItem(atPath: "\(MacVPNConst.rulesDir)/\(f)")[.size] as? NSNumber)?.intValue ?? 0
                out.append("  \(f): \(sz) B")
            }
        }
        for k in ["direct", "ai", "vpn", "work", "apps"] {
            out.append("  Список \(k): \(ListsAndProfile.readListItems(key: k).count)")
        }
        out.append("")

        for logName in ["chroxy.log", "sing-box.log", "sing-box-boot.err", "charon.log", "ai-dns.log"] {
            out.append("--- Хвост \(logName) (до 60 строк) ---")
            let p = "\(MacVPNConst.logsDir)/\(logName)"
            if let txt = try? String(contentsOfFile: p, encoding: .utf8) {
                let tailLines = txt.components(separatedBy: .newlines).suffix(60).filter { !$0.isEmpty }
                if !tailLines.isEmpty {
                    out.append(CoreBridge.sanitizeDiag(text: tailLines.joined(separator: "\n")))
                }
            } else {
                out.append("(файл отсутствует)")
            }
            out.append("")
        }

        try MacVPNHelpers.writeUtf8Atomic(reportPath, content: out.joined(separator: "\n") + "\n", posixMode: 0o644)
        return reportPath
    }
}
