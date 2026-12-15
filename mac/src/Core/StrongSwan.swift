import Foundation
import Darwin
import ChroxyShared

enum StrongSwan {
    private static var activeCharonProc: Process?

    static func writeConfigs(serverAddress: String, subnet: String, username: String, password: String) throws {
        try MacVPNHelpers.ensureDir(MacVPNConst.dataRoot, posixMode: 0o755)
        try MacVPNHelpers.ensureDir(MacVPNConst.swanDir, posixMode: 0o755)
        try MacVPNHelpers.ensureDir(MacVPNConst.swanConfD, posixMode: 0o700)
        try MacVPNHelpers.ensureDir(MacVPNConst.swanCaDir, posixMode: 0o755)
        try MacVPNHelpers.ensureDir(MacVPNConst.logsDir, posixMode: 0o755)

        let strongSwanConf = """
            charon {
                load_modular = no
                retransmit_tries = 3
                retransmit_timeout = 2.0
                retransmit_base = 1.4
                keep_alive = 10s
                port = 0
                port_nat_t = 0
                plugins {
                    osx-attr {
                        load = no
                    }
                    revocation {
                        enable_crl = no
                        enable_ocsp = no
                    }
                    vici {
                        socket = unix://\(MacVPNConst.viciSocketPath)
                    }
                }
                filelog {
                    macvpn {
                        path = \(MacVPNConst.logsDir)/charon.log
                        time_format = %F %T
                        append = yes
                        flush_line = yes
                        default = 1
                        ike = 1
                        knl = 1
                    }
                }
            }
            swanctl {
                socket = unix://\(MacVPNConst.viciSocketPath)
            }
            """
        try MacVPNHelpers.writeUtf8Atomic(MacVPNConst.strongSwanConfPath, content: strongSwanConf + "\n", posixMode: 0o644)

        let isIP = MacVPNHelpers.isValidIPv4(serverAddress)
        let remoteIdLine = isIP ? "id = %any" : "id = \"CN=\(serverAddress)\""
        let escapedUser = username.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        let escapedPass = password.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")

        let swanctlConf = """
            connections {
                workvpn {
                    version = 2
                    remote_addrs = \(serverAddress)
                    vips = 0.0.0.0
                    encap = yes
                    dpd_delay = 10s
                    keyingtries = 0
                    proposals = aes256-sha256-modp2048,aes256gcm16-prfsha256-ecp256,aes256-sha256-ecp256,aes256-sha1-modp2048,aes256-sha256-modp1024,aes256-sha1-modp1024,default

                    local {
                        auth = eap-mschapv2
                        eap_id = "\(escapedUser)"
                    }
                    remote {
                        auth = pubkey
                        \(remoteIdLine)
                    }
                    children {
                        workvpn {
                            remote_ts = \(subnet)
                            esp_proposals = aes256gcm16,aes256-sha256,aes256-sha1,default
                            start_action = start
                            dpd_action = restart
                            close_action = none
                        }
                    }
                }
            }

            include conf.d/*.conf
            """
        try MacVPNHelpers.writeUtf8Atomic(MacVPNConst.swanCtlConfPath, content: swanctlConf + "\n", posixMode: 0o644)

        let secretConf = """
            secrets {
                eap-workvpn {
                    id = "\(escapedUser)"
                    secret = "\(escapedPass)"
                }
            }
            """
        try MacVPNHelpers.writeUtf8Atomic(MacVPNConst.workSecretConfPath, content: secretConf + "\n", posixMode: 0o600)

        let fm = FileManager.default
        if let caFiles = try? fm.contentsOfDirectory(atPath: MacVPNConst.certsDir) {
            for f in caFiles where f.hasSuffix(".pem") {
                let src = "\(MacVPNConst.certsDir)/\(f)"
                let dst = "\(MacVPNConst.swanCaDir)/\(f)"
                if fm.fileExists(atPath: dst) { try? fm.removeItem(atPath: dst) }
                try? fm.copyItem(atPath: src, toPath: dst)
            }
        }
    }

    static func stopCharon() {
        if let pidStr = try? String(contentsOfFile: MacVPNConst.charonPidPath, encoding: .utf8),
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
        _ = MacVPNHelpers.runCommand("/usr/bin/pkill", args: ["-f", MacVPNConst.charonInstalledPath], timeoutSec: 4)
        if let proc = activeCharonProc {
            if proc.isRunning {
                proc.terminate()
            }
            proc.waitUntilExit()
            activeCharonProc = nil
        }
        try? FileManager.default.removeItem(atPath: MacVPNConst.charonPidPath)
        try? FileManager.default.removeItem(atPath: MacVPNConst.viciSocketPath)
    }

    static func isCharonAlive() -> Bool {
        guard let pidStr = try? String(contentsOfFile: MacVPNConst.charonPidPath, encoding: .utf8),
            let pid = Int32(pidStr.trimmingCharacters(in: .whitespacesAndNewlines))
        else { return false }
        return MacVPNHelpers.isPidAlive(pid)
    }

    static func startCharonAndLoad() throws {
        stopCharon()
        guard FileManager.default.isExecutableFile(atPath: MacVPNConst.charonInstalledPath),
            FileManager.default.isExecutableFile(atPath: MacVPNConst.swanctlInstalledPath)
        else {
            throw NSError(domain: "Chroxy", code: 40, userInfo: [NSLocalizedDescriptionKey: "Не найдены бинарники strongSwan (charon/swanctl)."])
        }

        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: MacVPNConst.charonInstalledPath)
        var env = ProcessInfo.processInfo.environment
        env["STRONGSWAN_CONF"] = MacVPNConst.strongSwanConfPath
        env["SWANCTL_DIR"] = MacVPNConst.swanDir
        proc.environment = env

        let logPath = "\(MacVPNConst.logsDir)/charon.log"
        if !FileManager.default.fileExists(atPath: logPath) {
            FileManager.default.createFile(atPath: logPath, contents: nil, attributes: [.posixPermissions: 0o644])
        }
        if let fh = FileHandle(forWritingAtPath: logPath) {
            _ = try? fh.seekToEnd()
            proc.standardOutput = fh
            proc.standardError = fh
        }
        try proc.run()
        activeCharonProc = proc
        try MacVPNHelpers.writeUtf8Atomic(MacVPNConst.charonPidPath, content: "\(proc.processIdentifier)\n", posixMode: 0o644)

        var socketReady = false
        for _ in 0..<80 {
            if !proc.isRunning { break }
            if FileManager.default.fileExists(atPath: MacVPNConst.viciSocketPath) {
                socketReady = true
                break
            }
            usleep(100_000)
        }
        guard socketReady else {
            throw NSError(domain: "Chroxy", code: 41, userInfo: [NSLocalizedDescriptionKey: "charon не поднял VICI сокет."])
        }

        var loaded = false
        for _ in 0..<10 {
            let res = runSwanctl(args: ["--load-all", "--noprompt"])
            if res.code == 0 {
                loaded = true
                break
            }
            usleep(300_000)
        }
        guard loaded else {
            throw NSError(domain: "Chroxy", code: 42, userInfo: [NSLocalizedDescriptionKey: "swanctl --load-all не удался."])
        }
    }

    static func runSwanctl(args: [String], timeoutSec: TimeInterval = 10) -> (code: Int32, stdout: String, stderr: String) {
        var env = ProcessInfo.processInfo.environment
        env["STRONGSWAN_CONF"] = MacVPNConst.strongSwanConfPath
        env["SWANCTL_DIR"] = MacVPNConst.swanDir
        return MacVPNHelpers.runCommand(
            MacVPNConst.swanctlInstalledPath,
            args: args + ["--uri", "unix://\(MacVPNConst.viciSocketPath)"],
            environment: env,
            timeoutSec: timeoutSec
        )
    }

    static func isConnectedWithRoute(expectedHost: String? = nil, subnet: String = "") -> Bool {
        guard isCharonAlive() else { return false }
        if geteuid() == 0 {
            let sas = runSwanctl(args: ["--list-sas"], timeoutSec: 4)
            guard sas.code == 0 && sas.stdout.contains("ESTABLISHED") else { return false }
            if let exp = expectedHost?.trimmingCharacters(in: .whitespacesAndNewlines), !exp.isEmpty {
                if !sas.stdout.lowercased().contains(exp.lowercased()) {
                    return false
                }
            }
        }
        let effSubnet = subnet.isEmpty ? MacVPNHelpers.effectiveWorkSubnet(MacVPNHelpers.readSettings()) : subnet
        return hasWorkRoute(subnet: effSubnet)
    }

    static func hasWorkRoute(subnet: String) -> Bool {
        guard let probeIP = MacVPNHelpers.firstHostIPv4(inCIDR: subnet) else {
            return false
        }
        let rg = MacVPNHelpers.runCommand("/sbin/route", args: ["-n", "get", probeIP], timeoutSec: 3)
        if rg.code == 0 {
            for line in rg.stdout.components(separatedBy: .newlines) {
                let t = line.trimmingCharacters(in: .whitespaces)
                if t.hasPrefix("interface:") && (t.contains("utun") || t.contains("ipsec")) {
                    return true
                }
            }
            return false
        }
        let octets = probeIP.split(separator: ".")
        let netPrefix = octets.count >= 2 ? "\(octets[0]).\(octets[1])" : probeIP
        let rt = MacVPNHelpers.runCommand("/usr/sbin/netstat", args: ["-rn", "-f", "inet"], timeoutSec: 4)
        for line in rt.stdout.components(separatedBy: .newlines) {
            let t = line.trimmingCharacters(in: .whitespaces)
            if t.hasPrefix(netPrefix) && (t.contains("utun") || t.contains("ipsec") || t.contains("link#")) {
                return true
            }
        }
        return false
    }

    private static func currentRunLog() -> String {
        guard let txt = try? String(contentsOfFile: "\(MacVPNConst.logsDir)/charon.log", encoding: .utf8) else { return "" }
        let lines = txt.components(separatedBy: .newlines)
        if let idx = lines.lastIndex(where: { $0.contains("Starting IKE charon daemon") }) {
            return lines[idx...].joined(separator: "\n")
        }
        return lines.suffix(60).joined(separator: "\n")
    }

    static func didAuthFailRecently() -> Bool {
        let cur = currentRunLog()
        if cur.contains("EAP_MSCHAPV2 failed") || cur.contains("EAP-MS-CHAPv2 failed") {
            return true
        }
        // AUTHENTICATION_FAILED only counts as 691 (bad credentials) if EAP already started
        let eapStarted = cur.contains("EAP_MSCHAPV2") || cur.contains("EAP-MS-CHAPv2")
        let eapSucceeded = cur.contains("EAP method EAP_MSCHAPV2 succeeded") || cur.contains("EAP_MSCHAPV2 succeeded")
        return eapStarted && !eapSucceeded && cur.contains("AUTHENTICATION_FAILED")
    }

    static func didServerRejectCurrentRun() -> String? {
        let cur = currentRunLog()
        if cur.contains("parsed IKE_AUTH response") && (cur.contains("N(AUTH_FAILED)") || cur.contains("AUTHENTICATION_FAILED")) {
            return "сервер отклонил IKE_AUTH"
        }
        if cur.contains("NO_PROPOSAL_CHOSEN") {
            return "не совпали криптопараметры IKEv2"
        }
        if cur.contains("constraint check failed") || cur.contains("no trusted RSA public key") || cur.contains("signature validation failed") {
            return "сертификат сервера не прошёл проверку"
        }
        return nil
    }

    static func countRecentServerDeletes(withinSeconds: TimeInterval = 60) -> Int {
        let logPath = "\(MacVPNConst.logsDir)/charon.log"
        guard let fh = FileHandle(forReadingAtPath: logPath) else { return 0 }
        defer { try? fh.close() }
        let fileSize = fh.seekToEndOfFile()
        let readBytes: UInt64 = min(fileSize, 65_536)
        fh.seek(toFileOffset: fileSize - readBytes)
        let data = fh.readDataToEndOfFile()
        guard let txt = String(data: data, encoding: .utf8), !txt.isEmpty else { return 0 }

        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.dateFormat = "yyyy-MM-dd HH:mm:ss"
        let cutoff = Date().addingTimeInterval(-withinSeconds)
        var count = 0
        for line in txt.components(separatedBy: .newlines).suffix(400) {
            guard line.contains("received DELETE for IKE_SA") else { continue }
            guard line.count >= 19 else { continue }
            let tsStr = String(line.prefix(19))
            if let dt = df.date(from: tsStr), dt >= cutoff {
                count += 1
            }
        }
        return count
    }

    /// Test connection during setup/install up to timeoutSec (~14s).
    static func setupAndTest(serverAddress: String, subnet: String, username: String, password: String, timeoutSec: Int = 14, saveCredentials: Bool = true)
        throws
    {
        stopCharon()
        try writeConfigs(serverAddress: serverAddress, subnet: subnet, username: username, password: password)
        try startCharonAndLoad()
        usleep(700_000)
        let sasPre = runSwanctl(args: ["--list-sas"], timeoutSec: 3)
        if !sasPre.stdout.contains("workvpn") {
            _ = runSwanctl(args: ["--initiate", "--child", "workvpn"], timeoutSec: 12)
        }

        for _ in 0..<(timeoutSec * 2) {
            if isConnectedWithRoute(expectedHost: serverAddress, subnet: subnet) {
                if saveCredentials {
                    try MacVPNHelpers.saveWorkCredentials(WorkCredentials(username: username, password: password))
                }
                MacVPNHelpers.appendLog("Рабочий IKEv2 успешно подключён к \(serverAddress).")
                return
            }
            if didAuthFailRecently() {
                stopCharon()
                throw NSError(
                    domain: "Chroxy", code: 691, userInfo: [NSLocalizedDescriptionKey: "Ошибка авторизации рабочего VPN (неверный логин или пароль, код 691)."])
            }
            if let rejectReason = didServerRejectCurrentRun() {
                stopCharon()
                throw NSError(
                    domain: "Chroxy", code: 44, userInfo: [NSLocalizedDescriptionKey: "Сервер \(serverAddress) недоступен для подключения (\(rejectReason))."])
            }
            usleep(500_000)
        }
        stopCharon()
        throw NSError(
            domain: "Chroxy", code: 43,
            userInfo: [NSLocalizedDescriptionKey: "Не удалось подключиться к \(serverAddress) по IKEv2 (проверьте доступность сервера и логин/пароль)."])
    }
}
