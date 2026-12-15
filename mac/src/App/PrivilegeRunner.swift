import Foundation
import ChroxyShared

enum PrivilegeRunner {
    static var resourcesDir: String {
        Bundle.main.resourcePath ?? "\(MacVPNConst.dataRoot)"
    }

    static var bundledListsDir: String {
        "\(resourcesDir)/lists"
    }

    static var ctlPath: String {
        let bundled = "\(resourcesDir)/bin/chroxy-ctl"
        if FileManager.default.isExecutableFile(atPath: bundled) {
            return bundled
        }
        return MacVPNConst.ctlInstalledPath
    }

    static func shellQuote(_ s: String) -> String {
        return "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    static func appleScriptString(_ s: String) -> String {
        return
            s
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "\r", with: "\\r")
            .replacingOccurrences(of: "\n", with: "\\n")
    }

    static func appleScriptNotificationString(_ s: String) -> String {
        let singleLine =
            s
            .replacingOccurrences(of: "\r\n", with: " ")
            .replacingOccurrences(of: "\r", with: " ")
            .replacingOccurrences(of: "\n", with: " ")
        return
            singleLine
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
    }

    static func runCtl(_ args: [String], timeoutSec: TimeInterval = 45) throws -> String {
        let bin = ctlPath
        guard FileManager.default.isExecutableFile(atPath: bin) else {
            throw NSError(domain: "Chroxy", code: 200, userInfo: [NSLocalizedDescriptionKey: "Не найден chroxy-ctl по пути \(bin)"])
        }
        let res = MacVPNHelpers.runCommand(bin, args: args, timeoutSec: timeoutSec)
        if res.code != 0 {
            let msg = res.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
            let fallback = res.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
            let rawErr = msg.isEmpty ? fallback : msg
            let human: String
            if rawErr.isEmpty && (res.code == -15 || res.code == 15) {
                human = "Операция заняла слишком много времени и была остановлена."
            } else if rawErr.isEmpty {
                human = "Ошибка выполнения (код \(res.code))."
            } else {
                human = MacVPNHelpers.humanizeError(rawErr)
            }
            throw NSError(domain: "Chroxy", code: Int(res.code), userInfo: [NSLocalizedDescriptionKey: human])
        }
        return res.stdout
    }

    static func runAdminShell(_ shellCmd: String, timeoutSec: TimeInterval = 180, emptyErrorMessage: String? = nil) throws -> String {
        let asCmd = "do shell script \"\(appleScriptString(shellCmd))\" with administrator privileges"
        let res = MacVPNHelpers.runCommand("/usr/bin/osascript", args: ["-e", asCmd], timeoutSec: timeoutSec)
        if res.code != 0 {
            let err = res.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
            if err.contains("-128") || err.lowercased().contains("canceled") || err.lowercased().contains("отменен") {
                throw NSError(domain: "Chroxy", code: 128, userInfo: [NSLocalizedDescriptionKey: "Действие отменено пользователем."])
            }
            let human: String
            if err.isEmpty && (res.code == -15 || res.code == 15) {
                human = "Операция заняла слишком много времени и была остановлена."
            } else if err.isEmpty {
                human = emptyErrorMessage ?? "Ошибка администратора (код \(res.code))."
            } else {
                human = MacVPNHelpers.humanizeError(err)
            }
            throw NSError(domain: "Chroxy", code: Int(res.code), userInfo: [NSLocalizedDescriptionKey: human])
        }
        return res.stdout
    }

    static func runCtlAsAdmin(_ args: [String], timeoutSec: TimeInterval = 180) throws -> String {
        let bin = ctlPath
        guard FileManager.default.isExecutableFile(atPath: bin) else {
            throw NSError(
                domain: "Chroxy", code: 200, userInfo: [NSLocalizedDescriptionKey: "Не найден компонент службы Chroxy. Перенесите приложение в «Программы»."])
        }
        let cmdLine = ([shellQuote(bin)] + args.map { shellQuote($0) }).joined(separator: " ")
        return try runAdminShell(cmdLine, timeoutSec: timeoutSec)
    }

    static func runInstallAsAdmin(_ req: InstallRequest) throws {
        let tmpPath = NSTemporaryDirectory() + "chroxy-req-\(UUID().uuidString).json"
        try MacVPNHelpers.writeJsonAtomic(tmpPath, value: req, posixMode: 0o600)
        defer { try? FileManager.default.removeItem(atPath: tmpPath) }
        _ = try runCtlAsAdmin(["install", tmpPath], timeoutSec: 180)
    }

    static func runPickWorkLiveAsAdmin(_ req: PickWorkAuthRequest) throws -> PickWorkLiveResult {
        let tmpPath = NSTemporaryDirectory() + "chroxy-pick-\(UUID().uuidString).json"
        try MacVPNHelpers.writeJsonAtomic(tmpPath, value: req, posixMode: 0o600)
        defer { try? FileManager.default.removeItem(atPath: tmpPath) }
        let out = try runCtlAsAdmin(["pick-work-live", tmpPath], timeoutSec: 120)
        guard let data = out.data(using: .utf8),
            let decoded = try? JSONDecoder().decode(PickWorkLiveResult.self, from: data)
        else {
            throw NSError(domain: "Chroxy", code: 2, userInfo: [NSLocalizedDescriptionKey: "Неверный ответ от chroxy-ctl при подборе сервера."])
        }
        return decoded
    }
}
