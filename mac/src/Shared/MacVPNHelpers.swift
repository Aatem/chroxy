import Foundation
import Security
import Darwin

public enum MacVPNHelpers {
    public static func isoNow() -> String {
        let fmt = ISO8601DateFormatter()
        fmt.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return fmt.string(from: Date())
    }

    public static func shortTime(_ date: Date = Date()) -> String {
        let fmt = DateFormatter()
        fmt.dateFormat = "HH:mm:ss"
        return fmt.string(from: date)
    }

    public static func logTimestamp(_ date: Date = Date()) -> String {
        let fmt = DateFormatter()
        fmt.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return fmt.string(from: date)
    }

    public static func fileStamp(_ date: Date = Date()) -> String {
        let fmt = DateFormatter()
        fmt.dateFormat = "yyyyMMdd-HHmmss"
        return fmt.string(from: date)
    }

    public static func randomHex(bytes: Int = 16) -> String {
        var arr = [UInt8](repeating: 0, count: bytes)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes, &arr)
        return arr.map { String(format: "%02x", $0) }.joined()
    }

    public static func normalizeHost(_ raw: String) -> String {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if s.hasPrefix("https://") {
            s = String(s.dropFirst(8))
        } else if s.hasPrefix("http://") {
            s = String(s.dropFirst(7))
        }
        if let slash = s.firstIndex(of: "/") {
            s = String(s[..<slash])
        }
        if let colon = s.firstIndex(of: ":") {
            s = String(s[..<colon])
        }
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public static func isValidIPv4(_ raw: String) -> Bool {
        var addr = in_addr()
        return raw.withCString { inet_pton(AF_INET, $0, &addr) == 1 }
    }

    public static func isValidDomain(_ raw: String) -> Bool {
        let pattern = "^[a-z0-9]([a-z0-9-]*[a-z0-9])?(\\.[a-z0-9]([a-z0-9-]*[a-z0-9])?)+$"
        return raw.range(of: pattern, options: .regularExpression) != nil
    }

    public static func isValidHostOrIP(_ raw: String) -> Bool {
        let h = normalizeHost(raw)
        if h.isEmpty { return false }
        return isValidIPv4(h) || isValidDomain(h)
    }

    public static func normalizeAppName(_ raw: String) -> String {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        s = s.trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
        if s.contains("/") {
            s = URL(fileURLWithPath: s).lastPathComponent
        }
        if s.lowercased().hasSuffix(".app") {
            s = String(s.dropLast(4))
        }
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public static func ensureDir(_ path: String, posixMode: Int16 = 0o755) throws {
        let fm = FileManager.default
        if !fm.fileExists(atPath: path) {
            try fm.createDirectory(atPath: path, withIntermediateDirectories: true, attributes: [.posixPermissions: posixMode])
        }
    }

    public static func writeUtf8Atomic(_ path: String, content: String, posixMode: Int16 = 0o644) throws {
        let parent = (path as NSString).deletingLastPathComponent
        if !parent.isEmpty {
            try ensureDir(parent)
        }
        let tmp = "\(path).tmp.\(UUID().uuidString)"
        guard let data = content.data(using: .utf8) else {
            throw NSError(domain: "Chroxy", code: 1, userInfo: [NSLocalizedDescriptionKey: "UTF-8 encode failed"])
        }
        try data.write(to: URL(fileURLWithPath: tmp), options: .atomic)
        let fm = FileManager.default
        try? fm.setAttributes([.posixPermissions: posixMode], ofItemAtPath: tmp)
        if fm.fileExists(atPath: path) {
            try? fm.removeItem(atPath: path)
        }
        try fm.moveItem(atPath: tmp, toPath: path)
        try? fm.setAttributes([.posixPermissions: posixMode], ofItemAtPath: path)
    }

    public static func writeJsonAtomic<T: Encodable>(_ path: String, value: T, posixMode: Int16 = 0o644) throws {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try enc.encode(value)
        guard let txt = String(data: data, encoding: .utf8) else {
            throw NSError(domain: "Chroxy", code: 2, userInfo: [NSLocalizedDescriptionKey: "JSON encode failed"])
        }
        try writeUtf8Atomic(path, content: txt + "\n", posixMode: posixMode)
    }

    public static func readJson<T: Decodable>(_ path: String, as type: T.Type) -> T? {
        guard let data = FileManager.default.contents(atPath: path) else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }

    public static func appendLog(_ message: String, fileName: String = "chroxy.log") {
        let path = "\(MacVPNConst.logsDir)/\(fileName)"
        do {
            try ensureDir(MacVPNConst.logsDir, posixMode: 0o755)
            let fm = FileManager.default
            if let attrs = try? fm.attributesOfItem(atPath: path),
                let size = attrs[.size] as? NSNumber,
                size.int64Value > 2 * 1024 * 1024
            {
                let old = "\(path).old"
                try? fm.removeItem(atPath: old)
                try? fm.moveItem(atPath: path, toPath: old)
            }
            let line = "[\(logTimestamp())] \(message)\n"
            guard let data = line.data(using: .utf8) else { return }
            if !fm.fileExists(atPath: path) {
                fm.createFile(atPath: path, contents: data, attributes: [.posixPermissions: 0o644])
            } else if let handle = FileHandle(forWritingAtPath: path) {
                defer { try? handle.close() }
                _ = try? handle.seekToEnd()
                handle.write(data)
            }
        } catch {
        }
    }

    public static func httpRequestSync(url: String, method: String = "GET", headers: [String: String] = [:], body: Data? = nil, timeoutSec: TimeInterval = 20)
        -> (status: Int, data: Data?, error: String?)
    {
        guard let u = URL(string: url) else {
            return (0, nil, "Некорректный адрес сайта.")
        }
        var req = URLRequest(url: u, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: timeoutSec)
        req.httpMethod = method
        req.httpBody = body
        for (k, v) in headers {
            req.setValue(v, forHTTPHeaderField: k)
        }
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = timeoutSec
        config.timeoutIntervalForResource = timeoutSec + 10
        config.connectionProxyDictionary = [:]
        let session = URLSession(configuration: config)
        defer { session.invalidateAndCancel() }

        let sem = DispatchSemaphore(value: 0)
        var outStatus = 0
        var outData: Data?
        var outErr: String?
        let task = session.dataTask(with: req) { data, resp, err in
            if let http = resp as? HTTPURLResponse {
                outStatus = http.statusCode
            }
            outData = data
            if let e = err {
                outErr = humanizeError(e)
            }
            sem.signal()
        }
        task.resume()
        if sem.wait(timeout: .now() + timeoutSec + 12) == .timedOut {
            task.cancel()
            return (0, nil, "Превышено время ожидания ответа (сервер не отвечает).")
        }
        return (outStatus, outData, outErr)
    }

    /// Runs a child process with parallel stdout/stderr pipe draining and async stdin writing
    /// so outputs >64 KB never deadlock the kernel pipe buffer.
    @discardableResult
    public static func runCommand(
        _ launchPath: String,
        args: [String] = [],
        stdinData: Data? = nil,
        environment: [String: String]? = nil,
        timeoutSec: TimeInterval = 30
    ) -> (code: Int32, stdout: String, stderr: String) {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: launchPath)
        proc.arguments = args
        if let env = environment {
            proc.environment = env
        }
        let outPipe = Pipe()
        let errPipe = Pipe()
        proc.standardOutput = outPipe
        proc.standardError = errPipe

        var inPipe: Pipe?
        if stdinData != nil {
            let p = Pipe()
            proc.standardInput = p
            inPipe = p
        }

        let termSem = DispatchSemaphore(value: 0)
        proc.terminationHandler = { _ in termSem.signal() }

        do {
            try proc.run()
        } catch {
            return (-1, "", error.localizedDescription)
        }

        let outRead = outPipe.fileHandleForReading
        let errRead = errPipe.fileHandleForReading
        let dataLock = NSLock()
        var outData = Data()
        var errData = Data()
        let ioGroup = DispatchGroup()

        ioGroup.enter()
        DispatchQueue.global(qos: .userInitiated).async {
            let d = (try? outRead.readToEnd()) ?? Data()
            dataLock.lock()
            outData = d
            dataLock.unlock()
            ioGroup.leave()
        }

        ioGroup.enter()
        DispatchQueue.global(qos: .userInitiated).async {
            let d = (try? errRead.readToEnd()) ?? Data()
            dataLock.lock()
            errData = d
            dataLock.unlock()
            ioGroup.leave()
        }

        if let input = stdinData, let p = inPipe {
            DispatchQueue.global(qos: .userInitiated).async {
                let writer = p.fileHandleForWriting
                _ = Darwin.fcntl(writer.fileDescriptor, F_SETNOSIGPIPE, 1)
                try? writer.write(contentsOf: input)
                try? writer.close()
            }
        }

        var didTimeout = false
        if termSem.wait(timeout: .now() + timeoutSec) == .timedOut {
            didTimeout = true
            proc.terminate()
            if termSem.wait(timeout: .now() + 2) == .timedOut {
                if proc.processIdentifier > 0 {
                    _ = Darwin.kill(proc.processIdentifier, SIGKILL)
                }
                _ = termSem.wait(timeout: .now() + 1)
            }
        }

        let drainTimeout: TimeInterval = didTimeout ? 1.5 : 5.0
        if ioGroup.wait(timeout: .now() + drainTimeout) == .timedOut {
            try? outRead.close()
            try? errRead.close()
            _ = ioGroup.wait(timeout: .now() + 0.3)
        }

        dataLock.lock()
        let finalOut = outData
        let finalErr = errData
        dataLock.unlock()

        let outStr = String(data: finalOut, encoding: .utf8) ?? ""
        let errStr = String(data: finalErr, encoding: .utf8) ?? ""
        if didTimeout {
            return (
                -15, outStr,
                errStr.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Операция заняла слишком много времени и была остановлена." : errStr
            )
        }
        return (proc.terminationStatus, outStr, errStr)
    }

    public static func formatHttpStatus(_ status: Int) -> String {
        switch status {
        case 0:
            return "Нет ответа от сервера (таймаут или обрыв соединения)."
        case 401, 403:
            return "Доступ отклонён сервером (HTTP \(status))."
        case 404:
            return "Проверочный адрес недоступен (HTTP 404)."
        case 429:
            return "Слишком много запросов (HTTP 429)."
        case 500...599:
            return "Временный сбой сервера (HTTP \(status))."
        default:
            return "Сервер вернул код HTTP \(status)."
        }
    }

    public static func humanizeError(_ error: Error) -> String {
        let ns = error as NSError
        if ns.domain == NSURLErrorDomain {
            switch ns.code {
            case NSURLErrorTimedOut:
                return "Превышено время ожидания ответа (сервер не отвечает)."
            case NSURLErrorNotConnectedToInternet, NSURLErrorDataNotAllowed:
                return "Нет подключения к интернету."
            case NSURLErrorCannotFindHost, NSURLErrorDNSLookupFailed:
                return "Не удалось найти адрес сервера (проверьте интернет или DNS)."
            case NSURLErrorCannotConnectToHost:
                return "Не удалось подключиться к серверу."
            case NSURLErrorNetworkConnectionLost:
                return "Соединение было прервано."
            case NSURLErrorSecureConnectionFailed, NSURLErrorServerCertificateHasBadDate, NSURLErrorServerCertificateUntrusted,
                NSURLErrorServerCertificateHasUnknownRoot, NSURLErrorServerCertificateNotYetValid:
                return "Ошибка защищённого соединения (TLS/SSL)."
            case NSURLErrorCancelled:
                return "Запрос был отменён."
            default:
                break
            }
        }
        return humanizeError(error.localizedDescription)
    }

    public static func humanizeError(_ raw: String, httpStatus: Int = 0) -> String {
        if let coreRes = CoreBridge.humanizeError(text: raw, httpStatus: httpStatus), !coreRes.message.isEmpty {
            return coreRes.message
        }
        let cleaned =
            raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .first { !$0.isEmpty } ?? ""
        if !cleaned.isEmpty {
            return cleaned.count > 240 ? String(cleaned.prefix(239)) + "…" : cleaned
        }
        if httpStatus > 0 {
            return formatHttpStatus(httpStatus)
        }
        return "Не удалось выполнить операцию. Попробуйте ещё раз или сохраните отчёт для помощи."
    }

    public static func humanizeHttpFailure(status: Int, error: String?) -> String {
        if let err = error, !err.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return humanizeError(err)
        }
        return formatHttpStatus(status)
    }

    public static func readSettings() -> AppSettings? {
        return readJson(MacVPNConst.settingsPath, as: AppSettings.self)
    }

    public static func saveSettings(_ s: AppSettings) throws {
        try ensureDir(MacVPNConst.dataRoot, posixMode: 0o755)
        try writeJsonAtomic(MacVPNConst.settingsPath, value: s, posixMode: 0o600)
    }

    public static func readWorkCredentials() -> WorkCredentials? {
        return readJson(MacVPNConst.workCredPath, as: WorkCredentials.self)
    }

    public static func saveWorkCredentials(_ creds: WorkCredentials) throws {
        try ensureDir(MacVPNConst.dataRoot, posixMode: 0o755)
        try writeJsonAtomic(MacVPNConst.workCredPath, value: creds, posixMode: 0o600)
    }

    public static func effectiveWorkHost(_ settings: AppSettings?) -> String {
        if let s = settings {
            let h = normalizeHost(s.work_vpn_host)
            if !h.isEmpty { return h }
            if let first = effectiveWorkPool(s).first { return first }
        }
        return MacVPNConst.workVpnHostDefault
    }

    public static func parseHostPool(_ raw: String) -> [String] {
        let seps = CharacterSet(charactersIn: ",;\n\r\t ")
        var seen = Set<String>()
        var out: [String] = []
        for token in raw.components(separatedBy: seps) {
            let h = normalizeHost(token)
            guard !h.isEmpty, isValidHostOrIP(h) else { continue }
            if seen.insert(h).inserted {
                out.append(h)
            }
        }
        return out
    }

    public static func normalizeHostPool(_ items: [String]?) -> [String] {
        guard let items else { return [] }
        return parseHostPool(items.joined(separator: ","))
    }

    public static func isValidIPv4CIDR(_ raw: String) -> Bool {
        return firstHostIPv4(inCIDR: raw) != nil
    }

    public static func normalizeIPv4CIDR(_ raw: String) -> String {
        let parts = raw.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: "/", omittingEmptySubsequences: false)
        guard parts.count == 2,
            let prefix = Int(parts[1]),
            prefix >= 0, prefix <= 32
        else { return "" }
        let ipStr = String(parts[0]).trimmingCharacters(in: .whitespacesAndNewlines)
        var addr = in_addr()
        guard ipStr.withCString({ inet_pton(AF_INET, $0, &addr) == 1 }) else { return "" }
        let ipHost = UInt32(bigEndian: addr.s_addr)
        let mask: UInt32 = prefix == 0 ? 0 : (~UInt32(0) << (32 - prefix))
        var netAddr = in_addr(s_addr: (ipHost & mask).bigEndian)
        var buf = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
        guard inet_ntop(AF_INET, &netAddr, &buf, socklen_t(INET_ADDRSTRLEN)) != nil else { return "" }
        return "\(String(cString: buf))/\(prefix)"
    }

    public static func firstHostIPv4(inCIDR raw: String) -> String? {
        let parts = raw.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: "/", omittingEmptySubsequences: false)
        guard parts.count == 2,
            let prefix = Int(parts[1]),
            prefix >= 0, prefix <= 32
        else { return nil }
        let ipStr = String(parts[0]).trimmingCharacters(in: .whitespacesAndNewlines)
        var addr = in_addr()
        guard ipStr.withCString({ inet_pton(AF_INET, $0, &addr) == 1 }) else { return nil }
        let ipHost = UInt32(bigEndian: addr.s_addr)
        let mask: UInt32 = prefix == 0 ? 0 : (~UInt32(0) << (32 - prefix))
        let netHost = ipHost & mask
        let probeHost = (prefix <= 30) ? (netHost | 1) : netHost
        var probeAddr = in_addr(s_addr: probeHost.bigEndian)
        var buf = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
        guard inet_ntop(AF_INET, &probeAddr, &buf, socklen_t(INET_ADDRSTRLEN)) != nil else { return nil }
        return String(cString: buf)
    }

    public static func effectiveWorkPool(_ settings: AppSettings?) -> [String] {
        let pool = normalizeHostPool(settings?.work_vpn_pool)
        if !pool.isEmpty { return pool }
        if !MacVPNConst.workVpnPool.isEmpty { return MacVPNConst.workVpnPool }
        if let s = settings {
            let h = normalizeHost(s.work_vpn_host)
            if !h.isEmpty && isValidHostOrIP(h) { return [h] }
        }
        return []
    }

    public static func effectiveWorkSubnet(_ settings: AppSettings?) -> String {
        if let raw = settings?.work_vpn_subnet {
            let norm = normalizeIPv4CIDR(raw)
            if !norm.isEmpty { return norm }
        }
        return normalizeIPv4CIDR(MacVPNConst.workVpnSubnet)
    }

    public static func effectiveWorkCheckHost(_ settings: AppSettings?) -> String {
        if let raw = settings?.work_vpn_check_host {
            let h = normalizeHost(raw)
            if !h.isEmpty && isValidHostOrIP(h) { return h }
        }
        return normalizeHost(MacVPNConst.workVpnCheckHostDefault)
    }

    public static func isPidAlive(_ pid: Int32) -> Bool {
        guard pid > 1 else { return false }
        if Darwin.kill(pid, 0) == 0 { return true }
        return Darwin.errno == EPERM
    }

    public static func isSingBoxPidAlive() -> Bool {
        guard let pidStr = try? String(contentsOfFile: MacVPNConst.singBoxPidPath, encoding: .utf8),
            let pid = Int32(pidStr.trimmingCharacters(in: .whitespacesAndNewlines))
        else { return false }
        return isPidAlive(pid)
    }

    public static func saveUiSnapshot(settings: AppSettings, workUser: String, hasPass: Bool) {
        let snap = UiSnapshot(
            installed: !settings.sub_url.isEmpty,
            has_saved_sub: !settings.sub_url.isEmpty,
            has_saved_pass: hasPass,
            work_user: workUser,
            clash_secret: settings.clash_secret,
            settings: ListsAndProfile.safeProfileSettings(from: settings)
        )
        try? writeJsonAtomic(MacVPNConst.uiSnapshotPath, value: snap, posixMode: 0o644)
    }

    public static func readUiSnapshot() -> UiSnapshot? {
        return readJson(MacVPNConst.uiSnapshotPath, as: UiSnapshot.self)
    }
}
