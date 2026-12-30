# Автогенерация из shared/spec.json (python3 build/gen-spec.py).
# Не редактируйте этот файл вручную.

$script:WinVpnVersion = '1.3'
$script:SingBoxVersion = '1.14.12'
$script:GithubRepo = 'Aatem/chroxy'
$script:SubscriptionReferralUrl = 'https://telegram.me/bulba_vpn_bot/app?startapp=ref_jqgu3vr4'
$script:WorkVpnHost = ''
$script:WorkVpnSubnet = ''
$script:WorkVpnCheckHost = ''
$script:WorkVpnPool = @()
$script:AiBlockedCidrsV4 = @('153.61.224.0/22', '160.79.104.0/21', '172.217.115.4/32', '34.143.75.2/32')
$script:AiBlockedCidrsV6 = @('2607:6bc0::/48', '2600:1900:4245:200::/128', '2600:1900:4240:200::/128')
$script:SingBoxDownloads = @{
    'amd64' = @{
        Url    = 'https://github.com/SagerNet/sing-box/releases/download/v1.14.12/sing-box-1.14.12-windows-amd64.zip'
        Sha256 = '9ac21f14aa2b5e7c9f93109959403fcdbce16932af774e134c34f0ee0da89a47'
    }
    'arm64' = @{
        Url    = 'https://github.com/SagerNet/sing-box/releases/download/v1.14.12/sing-box-1.14.12-windows-arm64.zip'
        Sha256 = '06d435793cb06700ce52d8bcc09afbe8107265fc7e7ff733d612bc20720273ee'
    }
}
$script:WintunUrl = 'https://www.wintun.net/builds/wintun-0.14.1.zip'
$script:WintunZipSha256 = '07c256185d6ee3652e09fa55c0b673e2624b565e02c4b9091c79ca7d2f24ef51'
$script:AiServices = @(
    @{
        Id          = 'claude'
        Label       = 'Claude'
        SelectorTag = 'AI-CLAUDE'
        Domains     = @('claude.ai', 'claude.com', 'claude.app', 'claude.site', 'claudeusercontent.com', 'claudemcpcontent.com', 'anthropic.com', 'anthropic.qualtrics.com', 'claude.googleapis.com')
        CidrsV4     = @('153.61.224.0/22', '160.79.104.0/21')
        CidrsV6     = @('2607:6bc0::/48')
    },
    @{
        Id          = 'chatgpt'
        Label       = 'ChatGPT'
        SelectorTag = 'AI-CHATGPT'
        Domains     = @('openai.com', 'chatgpt.com', 'oaistatic.com', 'oaiusercontent.com', 'chat.com', 'sora.com', 'auth0.openai.com')
        CidrsV4     = @()
        CidrsV6     = @()
    },
    @{
        Id          = 'gemini'
        Label       = 'Gemini / Antigravity'
        SelectorTag = 'AI-GEMINI'
        Domains     = @('antigravity.google', 'antigravity.google.com', 'antigravity-unleash.goog', 'daily-cloudcode-pa.googleapis.com', 'cloudcode-pa.googleapis.com', 'aicode.googleapis.com', 'agentaicode.googleapis.com', 'businessaicode.googleapis.com', 'clientaicode.googleapis.com', 'aiplatform.googleapis.com', 'us-central1-aiplatform.googleapis.com', 'codeassistclient.google', 'antigravity-pa.googleapis.com', 'antigravity.googleapis.com', 'generativelanguage.googleapis.com', 'aisandbox-pa.googleapis.com', 'aida.googleapis.com', 'cloudaicompanion.googleapis.com', 'cloudaudit.googleapis.com', 'appsgenaiserver-pa.clients.google.com', 'appsgenaiserver-pa.googleapis.com', 'geminiweb-pa.clients.google.com', 'geller-pa.googleapis.com', 'proactivebackend-pa.googleapis.com', 'robinfrontend-pa.googleapis.com', 'speechs3proto2-pa.googleapis.com', 'labstailwind.pa.googleapis.com', 'notebooklm-pa.googleapis.com', 'notebooklm.googleapis.com', 'antigravity-hub-auto-updater-974169037036.us-central1.run.app', 'antigravity-ide-auto-updater-974169037036.us-central1.run.app', 'accounts.google.com', 'oauth2.googleapis.com', 'oauth2.mtls.googleapis.com', 'www.googleapis.com', 'play.googleapis.com', 'clients6.google.com', 'lh3.googleusercontent.com', 'gemini.google', 'gemini.google.com', 'gemini.gstatic.com', 'aistudio.google.com', 'ai.google.dev', 'ai.studio', 'aitestkitchen.withgoogle.com', 'bard.google.com', 'deepmind.com', 'deepmind.google', 'flow.google', 'flow.google.com', 'gemma.ai', 'generativeai.google', 'jules.google', 'jules.google.com', 'labs.google', 'labs.google.com', 'makersuite.google.com', 'notebook.google', 'notebook.google.com', 'notebooklm.google', 'notebooklm.google.com', 'opal.google', 'opal.google.com', 'stitch.withgoogle.com')
        CidrsV4     = @('172.217.115.4/32', '34.143.75.2/32')
        CidrsV6     = @('2600:1900:4245:200::/128', '2600:1900:4240:200::/128')
    },
    @{
        Id          = 'cursor'
        Label       = 'Cursor'
        SelectorTag = 'AI-CURSOR'
        Domains     = @('cursor.sh', 'cursor.com')
        CidrsV4     = @()
        CidrsV6     = @()
    },
    @{
        Id          = 'perplexity'
        Label       = 'Perplexity'
        SelectorTag = 'AI-PERPLEXITY'
        Domains     = @('perplexity.ai')
        CidrsV4     = @()
        CidrsV6     = @()
    }
)
$script:RuleSetSources = [ordered]@{
    'ru-only'        = 'https://github.com/ushan0v/forkop-lists/releases/latest/download/ru-only.srs'
    'ai'             = 'https://github.com/ushan0v/forkop-lists/releases/latest/download/ai.srs'
    'ru-blocked-all' = 'https://github.com/ushan0v/forkop-lists/releases/latest/download/ru-blocked-all.srs'
    'youtube'        = 'https://github.com/ushan0v/forkop-lists/releases/latest/download/youtube.srs'
    'telegram'       = 'https://github.com/ushan0v/forkop-lists/releases/latest/download/telegram.srs'
    'meta'           = 'https://github.com/itdoginfo/allow-domains/releases/latest/download/meta.srs'
    'discord'        = 'https://github.com/ushan0v/forkop-lists/releases/latest/download/discord.srs'
    'x'              = 'https://github.com/ushan0v/forkop-lists/releases/latest/download/x.srs'
    'tiktok'         = 'https://github.com/ushan0v/forkop-lists/releases/latest/download/tiktok.srs'
    'spotify'        = 'https://github.com/ushan0v/forkop-lists/releases/latest/download/spotify.srs'
    'ads'            = 'https://github.com/ushan0v/forkop-lists/releases/latest/download/ads.srs'
}
$script:UiHints = [ordered]@{
    'header_controls' = @{ Title = 'Быстрое управление'; Body = ('Весь трафик — пускает через VPN вообще всё (кроме локалки и рабочего VPN).' + "`n" + 'Пауза — временно останавливает туннели без удаления настроек.' + "`n" + 'Обновить — загружает свежие узлы из подписки и списки сайтов.') }
    'subscription' = @{ Title = 'Подписка VPN'; Body = 'Ссылка от вашего VPN-провайдера со списком серверов. Chroxy сам выбирает самый быстрый рабочий узел и обновляет список в фоне.' }
    'work_vpn' = @{ Title = 'Дополнительный IKEv2 VPN'; Body = 'Подключает дополнительную подсеть (например, 10.10.0.0/16) отдельным IKEv2-туннелем в режиме split-tunneling. Обычный интернет и основной VPN работают как обычно.' }
    'work_auto_host' = @{ Title = 'Автоподбор сервера из пула'; Body = 'Автоматически выбирает ближайший живой сервер из указанного пула IKEv2-шлюзов с минимальной задержкой и переключается на резервный при сбое.' }
    'ai_dedicated' = @{ Title = 'Отдельные узлы для ИИ'; Body = 'Позволяет закрепить стабильный узел или свою ссылку (VLESS, Trojan и др.) отдельно для каждого ИИ-сервиса, чтобы они не отваливались при смене основного VPN.' }
    'ai_auto' = @{ Title = 'Автоузел для ИИ'; Body = 'Chroxy сам подбирает рабочий зарубежный узел для ИИ из вашей подписки. Снимите галочку, чтобы выбрать конкретный сервер или вставить личную ссылку.' }
    'ai_killswitch' = @{ Title = 'Защита ИИ (Kill-Switch)'; Body = 'Жёстко блокирует выбранные ИИ-сервисы, если VPN на паузе или оборвался. Не даёт случайно открыть ИИ с обычного российского IP.' }
    'tray_icon' = @{ Title = 'Значок состояния'; Body = 'Показывает компактный индикатор рядом с часами: видно, работает ли VPN и какой узел активен, плюс быстрое переключение без открытия окна.' }
    'ads_block' = @{ Title = 'Блокировка рекламы'; Body = 'Блокирует рекламные и трекинговые домены на уровне сети сразу во всех браузерах и приложениях по обновляемому списку ads.srs.' }
    'global_vpn' = @{ Title = 'Весь трафик через VPN'; Body = 'В обычном режиме через VPN идут только заблокированные сайты и ИИ, а российские сервисы и банки — напрямую. Включите, чтобы пустить через VPN весь трафик (кроме локалки и рабочего VPN).' }
    'lists_routing' = @{ Title = 'Пользовательские списки'; Body = 'Позволяют добавить исключения: пустить сайт через VPN, открыть напрямую без VPN, отнести к ИИ, отправить в рабочий VPN или вывести программу мимо туннеля.' }
    'route_test' = @{ Title = 'Проверка маршрута'; Body = 'Показывает, через какой канал пойдёт указанный домен (напрямую, через VPN, ИИ-узел или рабочий VPN) и какое именно правило сработало.' }
    'profile_template' = @{ Title = 'Шаблон коллеге'; Body = 'Сохраняет ваши списки сайтов, параметры дополнительного IKEv2 VPN и настройки ИИ в файл (.json) для передачи коллеге — без ссылки подписки, паролей и личных VPN-ссылок.' }
    'check_all' = @{ Title = 'Проверка всех каналов'; Body = 'Проверяет работу туннеля, прямой российский IP, зарубежный IP через VPN, рабочий VPN, доступность ИИ-сервисов и отсутствие утечек DNS/IPv6.' }
    'restart_all' = @{ Title = 'Перезапуск туннелей'; Body = 'Перезапускает VPN-движок, рабочий туннель и очищает кэш DNS. Помогает, если сайты перестали открываться после смены сети или выхода из сна.' }
    'node_switch' = @{ Title = 'Переключение и пинг узлов'; Body = 'Позволяет замерить задержку всех серверов подписки («Пинг») и вручную переключиться на другой узел без переустановки Chroxy.' }
    'ai_clean_pick' = @{ Title = 'Подбор чистого узла для ИИ'; Body = 'Автоматически проверяет серверы подписки и выбирает узел, с которого выбранный ИИ-сервис открывается без региональной блокировки.' }
    'diag_report' = @{ Title = 'Отчёт для помощи'; Body = 'Собирает файл с логами и состоянием сети для разбора неполадок. Пароли, ключи и ссылки подписки автоматически вырезаются.' }
}
