import Foundation

public struct AiServiceConfig: Codable, Equatable {
    public var auto: Bool
    public var node: String
    public var has_saved_link: Bool?
    public var killswitch: Bool?

    public init(auto: Bool, node: String, has_saved_link: Bool? = nil, killswitch: Bool? = nil) {
        self.auto = auto
        self.node = node
        self.has_saved_link = has_saved_link
        self.killswitch = killswitch
    }
}

public struct AppSettings: Codable {
    public var sub_url: String
    public var work_vpn_enabled: Bool
    public var work_vpn_auto_host: Bool
    public var work_vpn_host: String
    public var work_vpn_pool: [String]?
    public var work_vpn_subnet: String?
    public var work_vpn_check_host: String?
    public var ai_dedicated_enabled: Bool
    public var ai_node: String
    public var ai_services: [String: AiServiceConfig]?
    public var ai_killswitch_enabled: Bool
    public var tray_enabled: Bool
    public var ads_block_enabled: Bool
    public var clash_secret: String
    public var strict_route: Bool
    public var include_node_regex: String
    public var exclude_node_regex: String
    public var global_vpn_mode: Bool?
    public var resolve_work_hosts: Bool?

    public init(
        sub_url: String,
        work_vpn_enabled: Bool,
        work_vpn_auto_host: Bool,
        work_vpn_host: String,
        work_vpn_pool: [String]? = nil,
        work_vpn_subnet: String? = nil,
        work_vpn_check_host: String? = nil,
        ai_dedicated_enabled: Bool,
        ai_node: String,
        ai_services: [String: AiServiceConfig]? = nil,
        ai_killswitch_enabled: Bool,
        tray_enabled: Bool,
        ads_block_enabled: Bool,
        clash_secret: String,
        strict_route: Bool,
        include_node_regex: String,
        exclude_node_regex: String,
        global_vpn_mode: Bool? = nil,
        resolve_work_hosts: Bool? = nil
    ) {
        self.sub_url = sub_url
        self.work_vpn_enabled = work_vpn_enabled
        self.work_vpn_auto_host = work_vpn_auto_host
        self.work_vpn_host = work_vpn_host
        self.work_vpn_pool = work_vpn_pool
        self.work_vpn_subnet = work_vpn_subnet
        self.work_vpn_check_host = work_vpn_check_host
        self.ai_dedicated_enabled = ai_dedicated_enabled
        self.ai_node = ai_node
        self.ai_services = ai_services
        self.ai_killswitch_enabled = ai_killswitch_enabled
        self.tray_enabled = tray_enabled
        self.ads_block_enabled = ads_block_enabled
        self.clash_secret = clash_secret
        self.strict_route = strict_route
        self.include_node_regex = include_node_regex
        self.exclude_node_regex = exclude_node_regex
        self.global_vpn_mode = global_vpn_mode
        self.resolve_work_hosts = resolve_work_hosts
    }
}

public struct WorkCredentials: Codable {
    public var username: String
    public var password: String

    public init(username: String, password: String) {
        self.username = username
        self.password = password
    }
}

public struct InstallRequest: Codable {
    public var sub_url: String
    public var keep_saved_sub: Bool
    public var work_vpn_enabled: Bool
    public var work_vpn_auto_host: Bool
    public var work_vpn_host: String
    public var work_vpn_pool: [String]?
    public var work_vpn_subnet: String?
    public var work_vpn_check_host: String?
    public var work_user: String
    public var work_pass: String
    public var keep_saved_pass: Bool
    public var ai_dedicated_enabled: Bool
    public var ai_node: String
    public var ai_services: [String: AiServiceConfig]?
    public var ai_killswitch_enabled: Bool
    public var tray_enabled: Bool
    public var ads_block_enabled: Bool
    public var console_user: String
    public var bundle_resources_dir: String
    public var global_vpn_mode: Bool?

    public init(
        sub_url: String,
        keep_saved_sub: Bool,
        work_vpn_enabled: Bool,
        work_vpn_auto_host: Bool,
        work_vpn_host: String,
        work_vpn_pool: [String]? = nil,
        work_vpn_subnet: String? = nil,
        work_vpn_check_host: String? = nil,
        work_user: String,
        work_pass: String,
        keep_saved_pass: Bool,
        ai_dedicated_enabled: Bool,
        ai_node: String,
        ai_services: [String: AiServiceConfig]? = nil,
        ai_killswitch_enabled: Bool,
        tray_enabled: Bool,
        ads_block_enabled: Bool,
        console_user: String,
        bundle_resources_dir: String,
        global_vpn_mode: Bool? = nil
    ) {
        self.sub_url = sub_url
        self.keep_saved_sub = keep_saved_sub
        self.work_vpn_enabled = work_vpn_enabled
        self.work_vpn_auto_host = work_vpn_auto_host
        self.work_vpn_host = work_vpn_host
        self.work_vpn_pool = work_vpn_pool
        self.work_vpn_subnet = work_vpn_subnet
        self.work_vpn_check_host = work_vpn_check_host
        self.work_user = work_user
        self.work_pass = work_pass
        self.keep_saved_pass = keep_saved_pass
        self.ai_dedicated_enabled = ai_dedicated_enabled
        self.ai_node = ai_node
        self.ai_services = ai_services
        self.ai_killswitch_enabled = ai_killswitch_enabled
        self.tray_enabled = tray_enabled
        self.ads_block_enabled = ads_block_enabled
        self.console_user = console_user
        self.bundle_resources_dir = bundle_resources_dir
        self.global_vpn_mode = global_vpn_mode
    }
}

public struct UiSnapshot: Codable {
    public var installed: Bool
    public var has_saved_sub: Bool
    public var has_saved_pass: Bool
    public var work_user: String
    public var clash_secret: String
    public var settings: SafeProfileSettings

    public init(
        installed: Bool,
        has_saved_sub: Bool,
        has_saved_pass: Bool,
        work_user: String,
        clash_secret: String,
        settings: SafeProfileSettings
    ) {
        self.installed = installed
        self.has_saved_sub = has_saved_sub
        self.has_saved_pass = has_saved_pass
        self.work_user = work_user
        self.clash_secret = clash_secret
        self.settings = settings
    }
}

public struct PublicStatus: Codable {
    public var state: String
    public var title: String
    public var sub: String
    public var paused: Bool
    public var updated: String
    public var global_vpn: Bool?
    public var ai_ks_active: Bool?
    public var active_node: String?
    public var top_nodes: [ProxyNodeItem]?
    public var work_status: String?

    public init(
        state: String,
        title: String,
        sub: String,
        paused: Bool,
        updated: String,
        global_vpn: Bool? = nil,
        ai_ks_active: Bool? = nil,
        active_node: String? = nil,
        top_nodes: [ProxyNodeItem]? = nil,
        work_status: String? = nil
    ) {
        self.state = state
        self.title = title
        self.sub = sub
        self.paused = paused
        self.updated = updated
        self.global_vpn = global_vpn
        self.ai_ks_active = ai_ks_active
        self.active_node = active_node
        self.top_nodes = top_nodes
        self.work_status = work_status
    }
}

public struct PublicNotification: Codable {
    public var id: String
    public var title: String
    public var text: String
    public var level: String
    public var event: String
    public var ts: String

    public init(id: String, title: String, text: String, level: String, event: String, ts: String) {
        self.id = id
        self.title = title
        self.text = text
        self.level = level
        self.event = event
        self.ts = ts
    }
}

public struct WorkProbeEntry: Codable {
    public var host: String
    public var ip: String
    public var alive: Bool
    public var rtt_ms: Int

    public init(host: String, ip: String, alive: Bool, rtt_ms: Int) {
        self.host = host
        self.ip = ip
        self.alive = alive
        self.rtt_ms = rtt_ms
    }
}

public struct WorkPickResult: Codable {
    public var results: [WorkProbeEntry]
    public var ranked_hosts: [String]
    public var best_host: String?
    public var best_rtt_ms: Int
    public var alive_count: Int
    public var total_count: Int

    public init(
        results: [WorkProbeEntry],
        ranked_hosts: [String],
        best_host: String? = nil,
        best_rtt_ms: Int,
        alive_count: Int,
        total_count: Int
    ) {
        self.results = results
        self.ranked_hosts = ranked_hosts
        self.best_host = best_host
        self.best_rtt_ms = best_rtt_ms
        self.alive_count = alive_count
        self.total_count = total_count
    }
}

public struct DomainRouteResult: Codable {
    public var domain: String
    public var kind: String
    public var title: String
    public var rule: String
    public var dns: String
    public var service: String?
    public var outbound: String?

    public init(
        domain: String,
        kind: String,
        title: String,
        rule: String,
        dns: String,
        service: String? = nil,
        outbound: String? = nil
    ) {
        self.domain = domain
        self.kind = kind
        self.title = title
        self.rule = rule
        self.dns = dns
        self.service = service
        self.outbound = outbound
    }
}

public struct DnsAuditResult: Codable {
    public var state: String
    public var text: String
    public var hint: String
    public var action_tags: [String]?

    public init(state: String, text: String, hint: String, action_tags: [String]? = nil) {
        self.state = state
        self.text = text
        self.hint = hint
        self.action_tags = action_tags
    }
}

public struct CheckItem: Codable {
    public var state: String
    public var text: String
    public var hint: String?
    public var action_tags: [String]?

    public init(state: String, text: String, hint: String? = nil, action_tags: [String]? = nil) {
        self.state = state
        self.text = text
        self.hint = hint
        self.action_tags = action_tags
    }
}

public struct ProxyNodeItem: Codable, Equatable {
    public var tag: String
    public var label: String

    public init(tag: String, label: String) {
        self.tag = tag
        self.label = label
    }
}

public struct AiSelectorGroup: Codable {
    public var id: String
    public var label: String
    public var group_tag: String
    public var active_tag: String
    public var nodes: [ProxyNodeItem]

    public init(id: String, label: String, group_tag: String, active_tag: String, nodes: [ProxyNodeItem]) {
        self.id = id
        self.label = label
        self.group_tag = group_tag
        self.active_tag = active_tag
        self.nodes = nodes
    }
}

public struct CleanGooglePickResult: Codable {
    public var found: Bool
    public var selected_tag: String?
    public var target_group: String
    public var tested_count: Int
    public var detail: String
    public var service: String?

    public init(
        found: Bool,
        selected_tag: String? = nil,
        target_group: String,
        tested_count: Int,
        detail: String,
        service: String? = nil
    ) {
        self.found = found
        self.selected_tag = selected_tag
        self.target_group = target_group
        self.tested_count = tested_count
        self.detail = detail
        self.service = service
    }
}

public struct AutoPickAiItem: Codable {
    public var service: String
    public var label: String
    public var status: String
    public var node: String?
    public var detail: String

    public init(service: String, label: String, status: String, node: String? = nil, detail: String) {
        self.service = service
        self.label = label
        self.status = status
        self.node = node
        self.detail = detail
    }
}

public struct AutoPickAllAiResult: Codable {
    public var items: [AutoPickAiItem]
    public var summary: String

    public init(items: [AutoPickAiItem], summary: String) {
        self.items = items
        self.summary = summary
    }
}

public struct DiagnosticsReport: Codable {
    public var installed: Bool
    public var paused: Bool
    public var overall_state: String
    public var overall_title: String
    public var overall_sub: String
    public var checks: [CheckItem]
    public var vpn_nodes: [ProxyNodeItem]
    public var active_vpn_tag: String
    public var ai_nodes: [ProxyNodeItem]
    public var active_ai_tag: String
    public var ai_groups: [AiSelectorGroup]?
    public var settings_summary: SafeProfileSettings?
    public var has_saved_sub: Bool
    public var has_saved_pass: Bool
    public var work_user: String
    public var global_vpn: Bool?

    public init(
        installed: Bool,
        paused: Bool,
        overall_state: String,
        overall_title: String,
        overall_sub: String,
        checks: [CheckItem],
        vpn_nodes: [ProxyNodeItem],
        active_vpn_tag: String,
        ai_nodes: [ProxyNodeItem],
        active_ai_tag: String,
        ai_groups: [AiSelectorGroup]? = nil,
        settings_summary: SafeProfileSettings? = nil,
        has_saved_sub: Bool,
        has_saved_pass: Bool,
        work_user: String,
        global_vpn: Bool? = nil
    ) {
        self.installed = installed
        self.paused = paused
        self.overall_state = overall_state
        self.overall_title = overall_title
        self.overall_sub = overall_sub
        self.checks = checks
        self.vpn_nodes = vpn_nodes
        self.active_vpn_tag = active_vpn_tag
        self.ai_nodes = ai_nodes
        self.active_ai_tag = active_ai_tag
        self.ai_groups = ai_groups
        self.settings_summary = settings_summary
        self.has_saved_sub = has_saved_sub
        self.has_saved_pass = has_saved_pass
        self.work_user = work_user
        self.global_vpn = global_vpn
    }
}

public struct SafeProfileSettings: Codable {
    public var sub_url: String?
    public var work_vpn_enabled: Bool
    public var work_vpn_auto_host: Bool
    public var work_vpn_host: String
    public var work_vpn_pool: [String]?
    public var work_vpn_subnet: String?
    public var work_vpn_check_host: String?
    public var ai_dedicated_enabled: Bool
    public var ai_node: String
    public var ai_services: [String: AiServiceConfig]?
    public var ai_killswitch_enabled: Bool
    public var tray_enabled: Bool
    public var ads_block_enabled: Bool
    public var strict_route: Bool
    public var include_node_regex: String
    public var exclude_node_regex: String
    public var global_vpn_mode: Bool?

    public init(
        sub_url: String? = nil,
        work_vpn_enabled: Bool,
        work_vpn_auto_host: Bool,
        work_vpn_host: String,
        work_vpn_pool: [String]? = nil,
        work_vpn_subnet: String? = nil,
        work_vpn_check_host: String? = nil,
        ai_dedicated_enabled: Bool,
        ai_node: String,
        ai_services: [String: AiServiceConfig]? = nil,
        ai_killswitch_enabled: Bool,
        tray_enabled: Bool,
        ads_block_enabled: Bool,
        strict_route: Bool,
        include_node_regex: String,
        exclude_node_regex: String,
        global_vpn_mode: Bool? = nil
    ) {
        self.sub_url = sub_url
        self.work_vpn_enabled = work_vpn_enabled
        self.work_vpn_auto_host = work_vpn_auto_host
        self.work_vpn_host = work_vpn_host
        self.work_vpn_pool = work_vpn_pool
        self.work_vpn_subnet = work_vpn_subnet
        self.work_vpn_check_host = work_vpn_check_host
        self.ai_dedicated_enabled = ai_dedicated_enabled
        self.ai_node = ai_node
        self.ai_services = ai_services
        self.ai_killswitch_enabled = ai_killswitch_enabled
        self.tray_enabled = tray_enabled
        self.ads_block_enabled = ads_block_enabled
        self.strict_route = strict_route
        self.include_node_regex = include_node_regex
        self.exclude_node_regex = exclude_node_regex
        self.global_vpn_mode = global_vpn_mode
    }
}

public struct ProfileLists: Codable {
    public var direct: [String]
    public var vpn: [String]
    public var work: [String]
    public var ai: [String]
    public var apps: [String]

    public init(direct: [String], vpn: [String], work: [String], ai: [String], apps: [String]) {
        self.direct = direct
        self.vpn = vpn
        self.work = work
        self.ai = ai
        self.apps = apps
    }
}

public struct ExportProfile: Codable {
    public var format_version: Int
    public var app_version: String
    public var exported_at: String
    public var is_template: Bool?
    public var settings: SafeProfileSettings
    public var lists: ProfileLists

    public init(
        format_version: Int,
        app_version: String,
        exported_at: String,
        is_template: Bool? = nil,
        settings: SafeProfileSettings,
        lists: ProfileLists
    ) {
        self.format_version = format_version
        self.app_version = app_version
        self.exported_at = exported_at
        self.is_template = is_template
        self.settings = settings
        self.lists = lists
    }
}

public struct ImportProfileResult: Codable {
    public var added_count: Int
    public var is_template: Bool?
    public var settings: SafeProfileSettings?

    public init(added_count: Int, is_template: Bool? = nil, settings: SafeProfileSettings? = nil) {
        self.added_count = added_count
        self.is_template = is_template
        self.settings = settings
    }
}

public struct SubNodeEntry: Codable, Equatable {
    public var tag: String
    public var delay_ms: Int?

    public init(tag: String, delay_ms: Int? = nil) {
        self.tag = tag
        self.delay_ms = delay_ms
    }
}

public struct SubNodesResponse: Codable {
    public var tags: [String]
    public var nodes: [SubNodeEntry]?

    public init(tags: [String], nodes: [SubNodeEntry]? = nil) {
        self.tags = tags
        self.nodes = nodes
    }
}

public struct PickWorkAuthRequest: Codable {
    public var username: String
    public var password: String
    public var bundle_resources_dir: String
    public var work_vpn_host: String?
    public var work_vpn_pool: [String]?
    public var work_vpn_subnet: String?

    public init(
        username: String,
        password: String,
        bundle_resources_dir: String,
        work_vpn_host: String? = nil,
        work_vpn_pool: [String]? = nil,
        work_vpn_subnet: String? = nil
    ) {
        self.username = username
        self.password = password
        self.bundle_resources_dir = bundle_resources_dir
        self.work_vpn_host = work_vpn_host
        self.work_vpn_pool = work_vpn_pool
        self.work_vpn_subnet = work_vpn_subnet
    }
}

public struct UpdateCheckResult: Codable, Equatable {
    public var current_version: String
    public var latest_version: String
    public var update_available: Bool
    public var release_url: String
    public var download_url: String
    public var release_name: String?
    public var published_at: String?
    public var checked_at: String?

    public init(
        current_version: String,
        latest_version: String,
        update_available: Bool,
        release_url: String,
        download_url: String,
        release_name: String? = nil,
        published_at: String? = nil,
        checked_at: String? = nil
    ) {
        self.current_version = current_version
        self.latest_version = latest_version
        self.update_available = update_available
        self.release_url = release_url
        self.download_url = download_url
        self.release_name = release_name
        self.published_at = published_at
        self.checked_at = checked_at
    }
}

public struct PickWorkLiveResult: Codable {
    public var best_host: String?
    public var best_rtt_ms: Int
    public var ranked_hosts: [String]
    public var tried_hosts: [String]
    public var error: String?

    public init(
        best_host: String? = nil,
        best_rtt_ms: Int,
        ranked_hosts: [String],
        tried_hosts: [String],
        error: String? = nil
    ) {
        self.best_host = best_host
        self.best_rtt_ms = best_rtt_ms
        self.ranked_hosts = ranked_hosts
        self.tried_hosts = tried_hosts
        self.error = error
    }
}
