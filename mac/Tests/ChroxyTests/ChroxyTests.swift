import Testing
import Foundation
@testable import ChroxyShared

@Suite("ChroxyShared Tests")
struct ChroxyTests {
    private var sharedTestsDir: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()  // ChroxyTests
            .deletingLastPathComponent()  // Tests
            .deletingLastPathComponent()  // mac
            .deletingLastPathComponent()  // chroxy
            .appendingPathComponent("shared/tests")
    }

    private func loadFixtureText(_ name: String) throws -> String {
        try String(contentsOf: sharedTestsDir.appendingPathComponent(name), encoding: .utf8)
    }

    private func loadFixtureData(_ name: String) throws -> Data {
        try Data(contentsOf: sharedTestsDir.appendingPathComponent(name))
    }

    private func canonicalJson(_ obj: Any) throws -> String {
        let data = try JSONSerialization.data(withJSONObject: obj, options: [.sortedKeys])
        return String(data: data, encoding: .utf8) ?? ""
    }

    // MARK: - 1. SSOT Constants Tests

    private func loadSharedSpec() throws -> [String: Any] {
        let specUrl = sharedTestsDir.deletingLastPathComponent().appendingPathComponent("spec.json")
        let data = try Data(contentsOf: specUrl)
        return try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    @Test("SSOT Constants wired from ChroxySpec (incl. clean Claude IPv6)")
    func ssotConstantsWiring() throws {
        let spec = try loadSharedSpec()
        #expect(!MacVPNConst.appVersion.isEmpty)
        #expect(MacVPNConst.appName == "Chroxy")
        #expect((spec["bundle_id"] as? String) == "com.chroxy.app")
        #expect(!MacVPNConst.singBoxVersion.isEmpty)
        #expect(MacVPNConst.aiServices.count == 5)
        #expect(MacVPNConst.ruleSetOrder.count == 11)
        let reservedTags = Set((spec["reserved_outbound_tags"] as? [String]) ?? [])
        #expect(reservedTags.count == 10)
        #expect(reservedTags.contains("AI-GEMINI"))
        #expect(reservedTags.contains("AI-CLAUDE"))
        #expect(reservedTags.contains("AI-CHATGPT"))
        #expect(reservedTags.contains("AI-GEMINI-auto"))
        #expect(reservedTags.contains("AI-CURSOR"))
        #expect(reservedTags.contains("AI-PERPLEXITY"))
        let blockedCC = Set((spec["blocked_ai_country_codes"] as? [String]) ?? [])
        #expect(blockedCC.contains("RU"))
        #expect(MacVPNConst.coreInstalledPath == "\(MacVPNConst.binDir)/chroxy-core")

        // Verify Claude IPv6 CIDRs do NOT contain Google/Antigravity /128 addresses
        let claude = MacVPNConst.aiServices.first { $0.id == "claude" }
        #expect(claude?.cidrsV6 == ["2607:6bc0::/48"])
    }

    // MARK: - 2. Pipe Deadlock Regression Test (>128 KB stdout + >128 KB stderr + >128 KB stdin)

    @Test("MacVPNHelpers.runCommand drains >128 KB stdout and stderr without deadlock")
    func runCommandLargeStdoutAndStderrNoDeadlock() {
        let script = """
            import sys
            chunk_out = "O" * 1024
            chunk_err = "E" * 1024
            for _ in range(192):
                sys.stdout.write(chunk_out)
                sys.stderr.write(chunk_err)
            sys.stdout.flush()
            sys.stderr.flush()
            """
        let t0 = Date()
        let res = MacVPNHelpers.runCommand("/usr/bin/python3", args: ["-c", script], timeoutSec: 10)
        let elapsed = Date().timeIntervalSince(t0)

        #expect(res.code == 0)
        #expect(res.stdout.utf8.count == 192 * 1024)
        #expect(res.stderr.utf8.count == 192 * 1024)
        #expect(elapsed < 8.0)
    }

    @Test("MacVPNHelpers.runCommand handles >128 KB stdin without deadlock")
    func runCommandLargeStdinNoDeadlock() {
        let payload = String(repeating: "A", count: 160 * 1024)
        let res = MacVPNHelpers.runCommand("/bin/cat", stdinData: Data(payload.utf8), timeoutSec: 10)
        #expect(res.code == 0)
        #expect(res.stdout.utf8.count == 160 * 1024)
    }

    // MARK: - 3. SubParser & CoreBridge Golden Fixture Tests

    @Test("SubParser delegates to chroxy-core and matches expected-sub-mixed.json")
    func subParserMixedGoldenFixture() throws {
        let raw = try loadFixtureText("sub-mixed.txt")
        let expData = try loadFixtureData("expected-sub-mixed.json")
        let expObj = try #require(JSONSerialization.jsonObject(with: expData) as? [String: Any])
        let expTags = try #require(expObj["tags"] as? [String])
        let expFilteredTags = try #require(expObj["filtered_tags"] as? [String])
        let expOutbounds = try #require(expObj["outbounds"] as? [[String: Any]])
        let expStats = try #require(expObj["stats"] as? [String: Any])
        let expSkipped = try #require(expStats["skipped"] as? Int)

        let parsed = try SubParser.parseSubscriptionTextStrict(raw)
        #expect(parsed.stats.skipped == expSkipped)
        #expect(parsed.outbounds.count == expOutbounds.count)
        #expect(parsed.tags == expTags)
        #expect(parsed.filteredTags == expFilteredTags)

        for i in 0..<expOutbounds.count {
            let gotJson = try canonicalJson(parsed.outbounds[i])
            let expJson = try canonicalJson(expOutbounds[i])
            #expect(gotJson == expJson, "Outbound[\(i)] mismatch")
        }
    }

    @Test("SubParser delegates to chroxy-core and matches expected-sub-clash.json")
    func subParserClashYamlGoldenFixture() throws {
        let raw = try loadFixtureText("sub-clash.yaml")
        let expData = try loadFixtureData("expected-sub-clash.json")
        let expObj = try #require(JSONSerialization.jsonObject(with: expData) as? [String: Any])
        let expTags = try #require(expObj["tags"] as? [String])
        let expFilteredTags = try #require(expObj["filtered_tags"] as? [String])
        let expOutbounds = try #require(expObj["outbounds"] as? [[String: Any]])
        let expStats = try #require(expObj["stats"] as? [String: Any])
        let expSkipped = try #require(expStats["skipped"] as? Int)

        let parsed = try SubParser.parseSubscriptionTextStrict(raw)
        #expect(parsed.stats.skipped == expSkipped)
        #expect(parsed.outbounds.count == expOutbounds.count)
        #expect(parsed.tags == expTags)
        #expect(parsed.filteredTags == expFilteredTags)

        for i in 0..<expOutbounds.count {
            let gotJson = try canonicalJson(parsed.outbounds[i])
            let expJson = try canonicalJson(expOutbounds[i])
            #expect(gotJson == expJson, "Clash outbound[\(i)] mismatch")
        }
    }

    @Test("SubParser decodes URL-safe base64 subscription without padding via chroxy-core")
    func subParserBase64GoldenFixture() throws {
        let raw = try loadFixtureText("sub-base64.txt")
        let parsed = try SubParser.parseSubscriptionTextStrict(raw)
        #expect(parsed.stats.skipped == 0)
        #expect(parsed.outbounds.count == 4)
        let types = parsed.outbounds.compactMap { $0["type"] as? String }
        #expect(types == ["vless", "trojan", "shadowsocks", "hysteria2"])
        let hy2Obfs = try #require(parsed.outbounds[3]["obfs"] as? [String: Any])
        #expect(hy2Obfs["password"] as? String == "obfs+b64")
    }

    @Test("SubParser reserves all 10 reserved outbound tags via chroxy-core")
    func subParserReservesAllTenTags() throws {
        let spec = try loadSharedSpec()
        let reservedTags = (spec["reserved_outbound_tags"] as? [String]) ?? []
        let lines = reservedTags.sorted().enumerated().map { idx, tag in
            "vless://11111111-1111-1111-1111-1111111111\(String(format: "%02d", idx))@203.0.113.\(30 + idx):443?security=tls#\(tag)"
        }.joined(separator: "\n")
        let parsed = try SubParser.parseSubscriptionTextStrict(lines)
        #expect(parsed.outbounds.count == reservedTags.count)
        let reservedLower = Set(reservedTags.map { $0.lowercased() })
        for tag in parsed.tags {
            #expect(!reservedLower.contains(tag.lowercased()), "Reserved tag '\(tag)' was not renamed")
            #expect(tag.hasSuffix(" (2)"), "Expected renamed suffix '(2)' for '\(tag)'")
        }
    }

    // MARK: - 4. Route Test & HumanizeError via CoreBridge

    private struct RouteTestFixture: Decodable {
        struct FixtureSettings: Decodable {
            let work_vpn_enabled: Bool?
            let work_vpn_auto_host: Bool?
            let work_vpn_host: String?
            let work_vpn_pool: [String]?
            let work_vpn_subnet: String?
            let work_vpn_check_host: String?
        }
        struct Lists: Decodable {
            let direct_domains: [String]
            let work_domains: [String]
            let vpn_domains: [String]
            let ai_domains: [String]
        }
        struct CaseItem: Decodable {
            let name: String
            let domain: String
            let mode: String
            let expected_domain: String?
            let expected_kind: String
            let expected_service: String?
            let expected_outbound: String
            let expected_title_contains: String?
        }
        let settings: FixtureSettings?
        let lists: Lists
        let cases: [CaseItem]
    }

    private func makeSettings(globalMode: Bool, fixture: RouteTestFixture.FixtureSettings? = nil) -> AppSettings {
        AppSettings(
            sub_url: "https://example.invalid/sub",
            work_vpn_enabled: fixture?.work_vpn_enabled ?? true,
            work_vpn_auto_host: fixture?.work_vpn_auto_host ?? true,
            work_vpn_host: fixture?.work_vpn_host ?? "vpn1.example.com",
            work_vpn_pool: fixture?.work_vpn_pool ?? ["vpn1.example.com", "vpn2.example.com"],
            work_vpn_subnet: fixture?.work_vpn_subnet ?? "10.10.0.0/16",
            work_vpn_check_host: fixture?.work_vpn_check_host ?? "intranet.example.com",
            ai_dedicated_enabled: false,
            ai_node: "",
            ai_services: nil,
            ai_killswitch_enabled: false,
            tray_enabled: true,
            ads_block_enabled: false,
            clash_secret: "secret",
            strict_route: false,
            include_node_regex: "",
            exclude_node_regex: "",
            global_vpn_mode: globalMode
        )
    }

    @Test("ListsAndProfile.testDomainRoute passes all route-test-cases.json via chroxy-core")
    func domainRouteGoldenCases() throws {
        let data = try loadFixtureData("route-test-cases.json")
        let fixture = try JSONDecoder().decode(RouteTestFixture.self, from: data)
        #expect(!fixture.cases.isEmpty)

        for tc in fixture.cases {
            let settings = makeSettings(globalMode: tc.mode == "global", fixture: fixture.settings)
            let res = try ListsAndProfile.testDomainRoute(
                rawInput: tc.domain,
                settings: settings,
                directList: fixture.lists.direct_domains,
                aiList: fixture.lists.ai_domains,
                workList: fixture.lists.work_domains,
                vpnList: fixture.lists.vpn_domains,
                singBoxBin: "",
                rulesDir: "",
                resolveDns: false
            )
            if let expDom = tc.expected_domain {
                #expect(res.domain == expDom, "[\(tc.name)] domain mismatch")
            }
            #expect(res.kind == tc.expected_kind, "[\(tc.name)] kind mismatch")
            if let expSvc = tc.expected_service {
                #expect(res.service == expSvc, "[\(tc.name)] service mismatch")
            }
            #expect(res.outbound == tc.expected_outbound, "[\(tc.name)] outbound mismatch")
            if let sub = tc.expected_title_contains {
                #expect(res.title.contains(sub), "[\(tc.name)] expected title '\(res.title)' to contain '\(sub)'")
            }
        }
    }

    private struct HumanizeCase: Decodable {
        let name: String
        let input: String
        let expected_rule: String
        let expected_message: String
    }

    @Test("MacVPNHelpers.humanizeError passes all humanize-error-cases.json via chroxy-core")
    func humanizeErrorGoldenCases() throws {
        let data = try loadFixtureData("humanize-error-cases.json")
        let cases = try JSONDecoder().decode([HumanizeCase].self, from: data)
        #expect(!cases.isEmpty)

        for tc in cases {
            let got = MacVPNHelpers.humanizeError(tc.input)
            #expect(got == tc.expected_message, "[\(tc.name)] humanizeError mismatch")
            let raw = try #require(CoreBridge.humanizeError(text: tc.input))
            #expect(raw.matched_rule == tc.expected_rule, "[\(tc.name)] matched_rule mismatch")
        }
    }

    // MARK: - 5. Shared Top-5 Node Filtering & Profile Normalization & Fail-Fast Errors

    @Test("CoreBridge.extractLiveVpnSummary filters reserved/excluded nodes and sorts top-5 via chroxy-core")
    func extractLiveVpnSummaryFiltersReservedAndExcluded() throws {
        let clashPayload: [String: Any] = [
            "proxies": [
                "VPN": [
                    "now": "VPN-auto",
                    "all": [
                        "VPN-auto", "AI-GEMINI", "🇷🇺 RU Москва", "Info: traffic", "YouTube Only", "🇩🇪 DE-1", "🇳🇱 NL-1", "🇺🇸 US-1", "🇫🇮 FI-1", "🇬🇧 UK-1", "🇯🇵 JP-1",
                    ],
                ],
                "VPN-auto": ["now": "🇩🇪 DE-1"],
                "🇩🇪 DE-1": ["history": [["delay": 45]]],
                "🇳🇱 NL-1": ["history": [["delay": 32]]],
                "🇺🇸 US-1": ["history": [["delay": 110]]],
                "🇫🇮 FI-1": ["history": [["delay": 28]]],
                "🇬🇧 UK-1": ["history": [["delay": 55]]],
                "🇯🇵 JP-1": ["history": [["delay": 180]]],
                "🇷🇺 RU Москва": ["history": [["delay": 10]]],
            ]
        ]
        let data = try JSONSerialization.data(withJSONObject: clashPayload)
        let summary = try #require(CoreBridge.extractLiveVpnSummary(fromClashProxiesData: data, group: "VPN", limit: 5))
        #expect(summary.rawNowTag == "VPN-auto")
        #expect(summary.displayNowTag == "🇩🇪 DE-1")
        #expect(summary.topNodes.count == 5)
        #expect(summary.topNodes.map(\.tag) == ["🇫🇮 FI-1", "🇳🇱 NL-1", "🇩🇪 DE-1", "🇬🇧 UK-1", "🇺🇸 US-1"])
        #expect(summary.topNodes.first?.label == "🇫🇮 FI-1 · 28 мс")
    }

    @Test("CoreBridge profile-normalize strips secrets and fail-fast propagates stderr")
    func coreBridgeProfileNormalizeAndFailFast() throws {
        let rawProf: [String: Any] = [
            "format_version": 1,
            "settings": [
                "work_vpn_enabled": true,
                "ai_dedicated_enabled": true,
                "ai_node": "vless://secret@example.net:443#secret",
                "ai_services": [
                    "claude": ["auto": false, "node": "vless://secret@example.net:443#c", "killswitch": true]
                ],
            ],
            "lists": [
                "direct": ["Sberbank.RU", "https://gosuslugi.ru/path"],
                "vpn": ["custom.example.org"],
                "work": [],
                "ai": [],
                "apps": ["Transmission.app"],
            ],
        ]
        let rawProfData = try JSONSerialization.data(withJSONObject: rawProf)
        let norm = try CoreBridge.profileNormalizeStrict(profileJSON: rawProfData, asTemplate: true)
        #expect(norm.is_template == true)
        #expect(norm.settings.ai_node == "")
        #expect(norm.settings.ai_services?["claude"]?.auto == true)
        #expect(norm.settings.ai_services?["claude"]?.node == "")
        #expect(norm.lists.direct == ["sberbank.ru", "gosuslugi.ru"])

        // Fail-fast: invalid build-config request must throw CoreBridgeError.commandFailed with non-empty stderr
        var caughtError: Error?
        do {
            _ = try CoreBridge.buildConfigStrict(requestJSON: Data("{}".utf8))
        } catch {
            caughtError = error
        }
        let err = try #require(caughtError)
        #expect(!err.localizedDescription.isEmpty)
    }

    @Test("CoreBridge clash-groups, sanitize-diag, and load-sub integrate cleanly with chroxy-core")
    func coreBridgeNewSubcommandsIntegration() throws {
        // 1. clash-groups
        let clashPayload: [String: Any] = [
            "proxies": [
                "VPN": ["now": "VPN-auto", "all": ["VPN-auto", "DE-1", "NL-1"]],
                "VPN-auto": ["now": "NL-1", "history": [["delay": 34]]],
                "DE-1": ["history": [["delay": 80]]],
                "NL-1": ["history": [["delay": 34]]],
                "AI-GEMINI": ["now": "AI-GEMINI-auto", "all": ["AI-GEMINI-auto", "US-1"]],
                "AI-GEMINI-auto": ["now": "US-1"],
                "AI-CLAUDE": ["now": "AI Claude Custom", "all": ["VPN-auto", "AI Claude Custom", "DE-1"]],
                "US-1": ["history": [["delay": 95]]],
            ]
        ]
        let clashData = try JSONSerialization.data(withJSONObject: clashPayload)
        let groups = try CoreBridge.clashGroupsStrict(clashProxiesJSON: clashData)
        #expect(groups.node_desc == "NL-1 · 34 мс")
        #expect(groups.active_vpn_tag == "VPN-auto")
        #expect(groups.vpn_nodes.map(\.tag) == ["VPN-auto", "NL-1", "DE-1"])
        #expect(groups.ai_groups.count == 2)
        #expect(groups.custom_ai_active_parts == ["Claude: AI Claude Custom"])

        // 2. sanitize-diag
        let rawLog = "vless://uuid@1.2.3.4:443#x Bearer secret123 https://sub.private.invalid/tok https://github.com/org/repo"
        let cleanLog = CoreBridge.sanitizeDiag(text: rawLog)
        #expect(!cleanLog.contains("uuid@1.2.3.4"))
        #expect(!cleanLog.contains("secret123"))
        #expect(!cleanLog.contains("sub.private.invalid"))
        #expect(cleanLog.contains("<URI_СКРЫТ>"))
        #expect(cleanLog.contains("Bearer <СЕКРЕТ_СКРЫТ>"))
        #expect(cleanLog.contains("<URL_СКРЫТ>"))
        #expect(cleanLog.contains("https://github.com/org/repo"))

        // 2b. Fail-closed fallback redaction and clash-groups error handling
        let fallbackLog = CoreBridge.sanitizeDiagFallback(rawLog)
        #expect(!fallbackLog.contains("uuid@1.2.3.4"))
        #expect(!fallbackLog.contains("secret123"))
        #expect(!fallbackLog.contains("sub.private.invalid"))
        #expect(fallbackLog.contains("<URI_СКРЫТ>"))
        #expect(fallbackLog.contains("Bearer <СЕКРЕТ_СКРЫТ>"))
        #expect(fallbackLog.contains("<URL_СКРЫТ>"))

        #expect(throws: Error.self) {
            _ = try CoreBridge.clashGroupsStrict(clashProxiesJSON: Data(#"{"message":"unauthorized"}"#.utf8))
        }

        // 3. load-sub --file --include-raw
        let fixturePath = sharedTestsDir.appendingPathComponent("sub-mixed.txt").path
        let loaded = try CoreBridge.loadSubStrict(filePath: fixturePath, ping: false, includeRaw: true)
        #expect(!loaded.from_cache)
        #expect(loaded.tags.count >= 4)
        #expect(loaded.nodes.count == loaded.tags.count)
        #expect(!(loaded.raw_subscription ?? "").isEmpty)
    }

    @Test("ListsAndProfile removeDomain/removeApp accept fallbackListsDir safely without throwing when listsDir absent")
    func listsAndProfileRemoveWithFallback() throws {
        let fbDir = sharedTestsDir.deletingLastPathComponent().appendingPathComponent("lists").path
        let removedDom = try ListsAndProfile.removeDomain(key: "work", domain: "nonexistent-test-domain-xyz.invalid", fallbackListsDir: fbDir)
        #expect(!removedDom)
        let removedApp = try ListsAndProfile.removeApp(appName: "nonexistent-test-app-xyz.app", fallbackListsDir: fbDir)
        #expect(!removedApp)
    }

    @Test("AppSettings decodes without resolve_work_hosts and encodes it when set for ConfigBuilder")
    func appSettingsResolveWorkHostsCoding() throws {
        let jsonWithout = """
            {
                "sub_url": "https://example.invalid/sub",
                "work_vpn_enabled": true,
                "work_vpn_auto_host": true,
                "work_vpn_host": "vpn1.example.com",
                "work_vpn_pool": ["vpn1.example.com", "vpn2.example.com"],
                "work_vpn_subnet": "10.10.0.0/16",
                "work_vpn_check_host": "intranet.example.com",
                "ai_dedicated_enabled": false,
                "ai_node": "",
                "ai_killswitch_enabled": false,
                "tray_enabled": true,
                "ads_block_enabled": false,
                "clash_secret": "abc",
                "strict_route": false,
                "include_node_regex": "",
                "exclude_node_regex": ""
            }
            """.data(using: .utf8)!
        var decoded = try JSONDecoder().decode(AppSettings.self, from: jsonWithout)
        #expect(decoded.resolve_work_hosts == nil)

        decoded.resolve_work_hosts = true
        let encoded = try JSONEncoder().encode(decoded)
        let obj = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        #expect(obj["resolve_work_hosts"] as? Bool == true)
    }

    @Test("MacVPNConst.uiHints covers all 18 hints and matches InfoHintButton keys in App sources")
    func uiHintsCoverageMatchesAppViews() throws {
        #expect(MacVPNConst.uiHints.count >= 18)
        for (key, hint) in MacVPNConst.uiHints {
            #expect(!hint.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, "Empty title for \(key)")
            #expect(!hint.body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, "Empty body for \(key)")
        }

        let appDir = sharedTestsDir.deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("mac/src/App")
        let files = try FileManager.default.contentsOfDirectory(at: appDir, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "swift" }
        let regex = try NSRegularExpression(pattern: #"InfoHintButton\(\s*key:\s*"([^"]+)""#)
        var usedKeys = Set<String>()
        for file in files {
            let text = try String(contentsOf: file, encoding: .utf8)
            let range = NSRange(text.startIndex..<text.endIndex, in: text)
            for match in regex.matches(in: text, range: range) {
                if let r = Range(match.range(at: 1), in: text) {
                    let key = String(text[r])
                    #expect(MacVPNConst.uiHints[key] != nil, "Missing uiHints key '\(key)' used in \(file.lastPathComponent)")
                    usedKeys.insert(key)
                }
            }
        }
        #expect(usedKeys == Set(MacVPNConst.uiHints.keys))
    }

    @Test("MacVPNHelpers parses IKEv2 host pool and validates IPv4 CIDR")
    func workVpnPoolAndCidrHelpers() {
        let pool = MacVPNHelpers.parseHostPool(" https://VPN1.example.com/a, vpn2.example.com; vpn1.example.com\n198.51.100.10 bad_host ")
        #expect(pool == ["vpn1.example.com", "vpn2.example.com", "198.51.100.10"])
        #expect(MacVPNHelpers.isValidIPv4CIDR("10.10.0.0/16"))
        #expect(!MacVPNHelpers.isValidIPv4CIDR("not-cidr"))
        #expect(MacVPNHelpers.normalizeIPv4CIDR("10.10.5.7/16") == "10.10.0.0/16")
        #expect(MacVPNHelpers.firstHostIPv4(inCIDR: "10.10.0.0/16") == "10.10.0.1")
        #expect(MacVPNHelpers.firstHostIPv4(inCIDR: "172.20.4.0/24") == "172.20.4.1")
        #expect(MacVPNConst.githubRepo == "Aatem/chroxy")
    }
}
