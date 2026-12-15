import Foundation

public enum MacVPNConst {
    public static let appVersion = ChroxySpec.appVersion
    public static let appName = ChroxySpec.appName
    public static let singBoxVersion = ChroxySpec.singBoxVersion
    public static let githubRepo = ChroxySpec.githubRepo
    public static let subscriptionReferralUrl = ChroxySpec.subscriptionReferralUrl

    public static let dataRoot = "/Library/Application Support/Chroxy"
    public static let binDir = "\(dataRoot)/bin"
    public static let listsDir = "\(dataRoot)/lists"
    public static let rulesDir = "\(dataRoot)/rules"
    public static let certsDir = "\(dataRoot)/certs"
    public static let dnsSavedDir = "\(dataRoot)/dns-saved"
    public static let swanDir = "\(dataRoot)/swanctl"
    public static let swanConfD = "\(swanDir)/conf.d"
    public static let swanCaDir = "\(swanDir)/x509ca"
    public static let logsDir = "/Library/Logs/Chroxy"

    public static let settingsPath = "\(dataRoot)/settings.json"
    public static let uiSnapshotPath = "\(dataRoot)/ui-snapshot.json"
    public static let workCredPath = "\(dataRoot)/work-cred.json"
    public static let singBoxConfigPath = "\(dataRoot)/sing-box.json"
    public static let subCachePath = "\(dataRoot)/sub-cache.txt"
    public static let strongSwanConfPath = "\(dataRoot)/strongswan.conf"
    public static let swanCtlConfPath = "\(swanDir)/swanctl.conf"
    public static let workSecretConfPath = "\(swanConfD)/work-secret.conf"
    public static let cacheDbPath = "\(dataRoot)/cache.db"
    public static let pfConfBackupPath = "\(dataRoot)/pf.conf.bak"

    public static let pausedFlagPath = "\(dataRoot)/paused"
    public static let reloadFlagPath = "\(dataRoot)/reload"
    public static let conflictFlagPath = "\(dataRoot)/conflict"
    public static let publicStatusPath = "\(dataRoot)/status-public.json"
    public static let publicNotifyPath = "\(dataRoot)/notify-public.json"

    public static let ctlInstalledPath = "\(binDir)/chroxy-ctl"
    public static let coreInstalledPath = "\(binDir)/chroxy-core"
    public static let singBoxInstalledPath = "\(binDir)/sing-box"
    public static let charonInstalledPath = "\(binDir)/charon"
    public static let swanctlInstalledPath = "\(binDir)/swanctl"

    public static let viciSocketPath = "/var/run/chroxy-app.vici"
    public static let lockFilePath = "/var/run/chroxy-app.lock"
    public static let charonPidPath = "/var/run/chroxy-app.charon.pid"
    public static let singBoxPidPath = "/var/run/chroxy-app.singbox.pid"

    public static let pfAnchorName = "com.chroxy.app.ai"
    public static let pfAnchorPath = "/etc/pf.anchors/\(pfAnchorName)"
    public static let pfConfPath = "/etc/pf.conf"
    public static let pfTokenPath = "/var/run/chroxy-app.pf-token"

    public static let watchdogLabel = "com.chroxy.app.watchdog"
    public static let updateLabel = "com.chroxy.app.update"
    public static let aiLockLabel = "com.chroxy.app.ailock"
    public static let menuBarLabel = "com.chroxy.app.menubar"

    public static let watchdogPlistPath = "/Library/LaunchDaemons/\(watchdogLabel).plist"
    public static let updatePlistPath = "/Library/LaunchDaemons/\(updateLabel).plist"
    public static let aiLockPlistPath = "/Library/LaunchDaemons/\(aiLockLabel).plist"

    public static let workVpnHostDefault = ChroxySpec.workVpnHostDefault
    public static let workVpnPool: [String] = ChroxySpec.workVpnPool
    public static let workVpnSubnet = ChroxySpec.workVpnSubnet
    public static let workVpnCheckHostDefault = ChroxySpec.workVpnCheckHostDefault

    public static let tunInterfaceName = "utun198"
    public static let clashListen = "127.0.0.1:19090"
    public static let aiDnsListenHost = "127.0.0.1"
    public static let aiDnsListenPort: UInt16 = 16153
    public static let aiDnsUpstreamHost = "127.0.0.1"
    public static let aiDnsUpstreamPort: UInt16 = 16154
    public static let dnsRedirectIP = "77.88.8.8"

    public static let aiBlockedCidrsV4: [String] = ChroxySpec.aiBlockedCidrsV4
    public static let aiBlockedCidrsV6: [String] = ChroxySpec.aiBlockedCidrsV6

    public struct AiServiceDef: Sendable {
        public let id: String
        public let label: String
        public let selectorTag: String
        public let domains: [String]
        public let cidrsV4: [String]
        public let cidrsV6: [String]

        public init(
            id: String,
            label: String,
            selectorTag: String,
            domains: [String],
            cidrsV4: [String],
            cidrsV6: [String]
        ) {
            self.id = id
            self.label = label
            self.selectorTag = selectorTag
            self.domains = domains
            self.cidrsV4 = cidrsV4
            self.cidrsV6 = cidrsV6
        }
    }

    public static let aiServices: [AiServiceDef] = ChroxySpec.aiServices

    public struct UiHintDef: Sendable {
        public let title: String
        public let body: String

        public init(title: String, body: String) {
            self.title = title
            self.body = body
        }
    }

    public static let uiHints: [String: UiHintDef] = ChroxySpec.uiHints

    public static let ruleSetOrder: [String] = ChroxySpec.ruleSetOrder
    public static let ruleSetSources: [String: String] = ChroxySpec.ruleSetSources
}
