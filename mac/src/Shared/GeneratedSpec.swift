// Автогенерация из shared/spec.json (python3 build/gen-spec.py).
// Не редактируйте этот файл вручную.
import Foundation

enum ChroxySpec {
    static let appName = "Chroxy"
    static let appVersion = "1.3"
    static let singBoxVersion = "1.14.12"
    static let githubRepo = "Aatem/chroxy"
    static let subscriptionReferralUrl = "https://telegram.me/bulba_vpn_bot/app?startapp=ref_jqgu3vr4"
    static let workVpnHostDefault = ""
    static let workVpnSubnet = ""
    static let workVpnCheckHostDefault = ""
    static let workVpnPool: [String] = []
    static let aiBlockedCidrsV4: [String] = [
        "153.61.224.0/22",
        "160.79.104.0/21",
        "172.217.115.4/32",
        "34.143.75.2/32",
    ]
    static let aiBlockedCidrsV6: [String] = [
        "2607:6bc0::/48",
        "2600:1900:4245:200::/128",
        "2600:1900:4240:200::/128",
    ]
    static let ruleSetOrder: [String] = [
        "ru-only",
        "ai",
        "ru-blocked-all",
        "youtube",
        "telegram",
        "meta",
        "discord",
        "x",
        "tiktok",
        "spotify",
        "ads",
    ]
    static let ruleSetSources: [String: String] = [
        "ru-only": "https://github.com/ushan0v/forkop-lists/releases/latest/download/ru-only.srs",
        "ai": "https://github.com/ushan0v/forkop-lists/releases/latest/download/ai.srs",
        "ru-blocked-all": "https://github.com/ushan0v/forkop-lists/releases/latest/download/ru-blocked-all.srs",
        "youtube": "https://github.com/ushan0v/forkop-lists/releases/latest/download/youtube.srs",
        "telegram": "https://github.com/ushan0v/forkop-lists/releases/latest/download/telegram.srs",
        "meta": "https://github.com/itdoginfo/allow-domains/releases/latest/download/meta.srs",
        "discord": "https://github.com/ushan0v/forkop-lists/releases/latest/download/discord.srs",
        "x": "https://github.com/ushan0v/forkop-lists/releases/latest/download/x.srs",
        "tiktok": "https://github.com/ushan0v/forkop-lists/releases/latest/download/tiktok.srs",
        "spotify": "https://github.com/ushan0v/forkop-lists/releases/latest/download/spotify.srs",
        "ads": "https://github.com/ushan0v/forkop-lists/releases/latest/download/ads.srs",
    ]

    static let aiServices: [MacVPNConst.AiServiceDef] = [
        MacVPNConst.AiServiceDef(
            id: "claude",
            label: "Claude",
            selectorTag: "AI-CLAUDE",
            domains: ["claude.ai", "claude.com", "claude.app", "claude.site", "claudeusercontent.com", "claudemcpcontent.com", "anthropic.com", "anthropic.qualtrics.com", "claude.googleapis.com"],
            cidrsV4: ["153.61.224.0/22", "160.79.104.0/21"],
            cidrsV6: ["2607:6bc0::/48"]
        ),
        MacVPNConst.AiServiceDef(
            id: "chatgpt",
            label: "ChatGPT",
            selectorTag: "AI-CHATGPT",
            domains: ["openai.com", "chatgpt.com", "oaistatic.com", "oaiusercontent.com", "chat.com", "sora.com", "auth0.openai.com"],
            cidrsV4: [],
            cidrsV6: []
        ),
        MacVPNConst.AiServiceDef(
            id: "gemini",
            label: "Gemini / Antigravity",
            selectorTag: "AI-GEMINI",
            domains: ["antigravity.google", "antigravity.google.com", "antigravity-unleash.goog", "daily-cloudcode-pa.googleapis.com", "cloudcode-pa.googleapis.com", "aicode.googleapis.com", "agentaicode.googleapis.com", "businessaicode.googleapis.com", "clientaicode.googleapis.com", "aiplatform.googleapis.com", "us-central1-aiplatform.googleapis.com", "codeassistclient.google", "antigravity-pa.googleapis.com", "antigravity.googleapis.com", "generativelanguage.googleapis.com", "aisandbox-pa.googleapis.com", "aida.googleapis.com", "cloudaicompanion.googleapis.com", "cloudaudit.googleapis.com", "appsgenaiserver-pa.clients.google.com", "appsgenaiserver-pa.googleapis.com", "geminiweb-pa.clients.google.com", "geller-pa.googleapis.com", "proactivebackend-pa.googleapis.com", "robinfrontend-pa.googleapis.com", "speechs3proto2-pa.googleapis.com", "labstailwind.pa.googleapis.com", "notebooklm-pa.googleapis.com", "notebooklm.googleapis.com", "antigravity-hub-auto-updater-974169037036.us-central1.run.app", "antigravity-ide-auto-updater-974169037036.us-central1.run.app", "accounts.google.com", "oauth2.googleapis.com", "oauth2.mtls.googleapis.com", "www.googleapis.com", "play.googleapis.com", "clients6.google.com", "lh3.googleusercontent.com", "gemini.google", "gemini.google.com", "gemini.gstatic.com", "aistudio.google.com", "ai.google.dev", "ai.studio", "aitestkitchen.withgoogle.com", "bard.google.com", "deepmind.com", "deepmind.google", "flow.google", "flow.google.com", "gemma.ai", "generativeai.google", "jules.google", "jules.google.com", "labs.google", "labs.google.com", "makersuite.google.com", "notebook.google", "notebook.google.com", "notebooklm.google", "notebooklm.google.com", "opal.google", "opal.google.com", "stitch.withgoogle.com"],
            cidrsV4: ["172.217.115.4/32", "34.143.75.2/32"],
            cidrsV6: ["2600:1900:4245:200::/128", "2600:1900:4240:200::/128"]
        ),
        MacVPNConst.AiServiceDef(
            id: "cursor",
            label: "Cursor",
            selectorTag: "AI-CURSOR",
            domains: ["cursor.sh", "cursor.com"],
            cidrsV4: [],
            cidrsV6: []
        ),
        MacVPNConst.AiServiceDef(
            id: "perplexity",
            label: "Perplexity",
            selectorTag: "AI-PERPLEXITY",
            domains: ["perplexity.ai"],
            cidrsV4: [],
            cidrsV6: []
        ),
    ]

    static let uiHints: [String: MacVPNConst.UiHintDef] = [
        "header_controls": MacVPNConst.UiHintDef(title: "Быстрое управление", body: "Весь трафик — пускает через VPN вообще всё (кроме локалки и рабочего VPN).\nПауза — временно останавливает туннели без удаления настроек.\nОбновить — загружает свежие узлы из подписки и списки сайтов."),
        "subscription": MacVPNConst.UiHintDef(title: "Подписка VPN", body: "Ссылка от вашего VPN-провайдера со списком серверов. Chroxy сам выбирает самый быстрый рабочий узел и обновляет список в фоне."),
        "work_vpn": MacVPNConst.UiHintDef(title: "Дополнительный IKEv2 VPN", body: "Подключает дополнительную подсеть (например, 10.10.0.0/16) отдельным IKEv2-туннелем в режиме split-tunneling. Обычный интернет и основной VPN работают как обычно."),
        "work_auto_host": MacVPNConst.UiHintDef(title: "Автоподбор сервера из пула", body: "Автоматически выбирает ближайший живой сервер из указанного пула IKEv2-шлюзов с минимальной задержкой и переключается на резервный при сбое."),
        "ai_dedicated": MacVPNConst.UiHintDef(title: "Отдельные узлы для ИИ", body: "Позволяет закрепить стабильный узел или свою ссылку (VLESS, Trojan и др.) отдельно для каждого ИИ-сервиса, чтобы они не отваливались при смене основного VPN."),
        "ai_auto": MacVPNConst.UiHintDef(title: "Автоузел для ИИ", body: "Chroxy сам подбирает рабочий зарубежный узел для ИИ из вашей подписки. Снимите галочку, чтобы выбрать конкретный сервер или вставить личную ссылку."),
        "ai_killswitch": MacVPNConst.UiHintDef(title: "Защита ИИ (Kill-Switch)", body: "Жёстко блокирует выбранные ИИ-сервисы, если VPN на паузе или оборвался. Не даёт случайно открыть ИИ с обычного российского IP."),
        "tray_icon": MacVPNConst.UiHintDef(title: "Значок состояния", body: "Показывает компактный индикатор рядом с часами: видно, работает ли VPN и какой узел активен, плюс быстрое переключение без открытия окна."),
        "ads_block": MacVPNConst.UiHintDef(title: "Блокировка рекламы", body: "Блокирует рекламные и трекинговые домены на уровне сети сразу во всех браузерах и приложениях по обновляемому списку ads.srs."),
        "global_vpn": MacVPNConst.UiHintDef(title: "Весь трафик через VPN", body: "В обычном режиме через VPN идут только заблокированные сайты и ИИ, а российские сервисы и банки — напрямую. Включите, чтобы пустить через VPN весь трафик (кроме локалки и рабочего VPN)."),
        "lists_routing": MacVPNConst.UiHintDef(title: "Пользовательские списки", body: "Позволяют добавить исключения: пустить сайт через VPN, открыть напрямую без VPN, отнести к ИИ, отправить в рабочий VPN или вывести программу мимо туннеля."),
        "route_test": MacVPNConst.UiHintDef(title: "Проверка маршрута", body: "Показывает, через какой канал пойдёт указанный домен (напрямую, через VPN, ИИ-узел или рабочий VPN) и какое именно правило сработало."),
        "profile_template": MacVPNConst.UiHintDef(title: "Шаблон коллеге", body: "Сохраняет ваши списки сайтов, параметры дополнительного IKEv2 VPN и настройки ИИ в файл (.json) для передачи коллеге — без ссылки подписки, паролей и личных VPN-ссылок."),
        "check_all": MacVPNConst.UiHintDef(title: "Проверка всех каналов", body: "Проверяет работу туннеля, прямой российский IP, зарубежный IP через VPN, рабочий VPN, доступность ИИ-сервисов и отсутствие утечек DNS/IPv6."),
        "restart_all": MacVPNConst.UiHintDef(title: "Перезапуск туннелей", body: "Перезапускает VPN-движок, рабочий туннель и очищает кэш DNS. Помогает, если сайты перестали открываться после смены сети или выхода из сна."),
        "node_switch": MacVPNConst.UiHintDef(title: "Переключение и пинг узлов", body: "Позволяет замерить задержку всех серверов подписки («Пинг») и вручную переключиться на другой узел без переустановки Chroxy."),
        "ai_clean_pick": MacVPNConst.UiHintDef(title: "Подбор чистого узла для ИИ", body: "Автоматически проверяет серверы подписки и выбирает узел, с которого выбранный ИИ-сервис открывается без региональной блокировки."),
        "diag_report": MacVPNConst.UiHintDef(title: "Отчёт для помощи", body: "Собирает файл с логами и состоянием сети для разбора неполадок. Пароли, ключи и ссылки подписки автоматически вырезаются."),
    ]
}
