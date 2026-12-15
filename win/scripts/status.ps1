# Проверка состояния Chroxy, выбранного узла и маршрутов
$ErrorActionPreference = 'Continue'
. (Join-Path $PSScriptRoot 'common.ps1')

Enable-TlsModern

Write-Host "=== Состояние Chroxy v$($script:WinVpnVersion) ===" -ForegroundColor Cyan

$settings = Read-Settings
if ($null -eq $settings) {
    Write-Host 'Chroxy ещё не установлен (нет settings.json).' -ForegroundColor Yellow
    exit 0
}

$paused = Test-Path -LiteralPath $script:PausedFlagPath
$conflict = $null
if (Test-Path -LiteralPath $script:ConflictFlagPath) {
    $conflict = ([System.IO.File]::ReadAllText($script:ConflictFlagPath, [System.Text.Encoding]::UTF8)).Trim()
}

if ($paused) {
    Write-Host 'Режим: ПАУЗА (включена вручную через Toggle.bat)' -ForegroundColor Yellow
} elseif (-not [string]::IsNullOrWhiteSpace($conflict)) {
    Write-Host "Режим: ПАУЗА (обнаружен другой VPN: $conflict)" -ForegroundColor Yellow
} else {
    Write-Host 'Режим: АВТОМАТИЧЕСКИЙ (активен)' -ForegroundColor Green
}

$task = Get-ScheduledTask -TaskName $script:WatchdogTaskName -ErrorAction SilentlyContinue
$taskState = if ($task) { [string]$task.State } else { 'не создана' }
$sbProcs = Get-SingBoxProcesses
if ($sbProcs.Count -gt 0) {
    Write-Host ("sing-box: работает (PID: {0}, задача: {1})" -f ($sbProcs[0].Id), $taskState) -ForegroundColor Green
} else {
    Write-Host ("sing-box: не запущен (задача: {0})" -f $taskState) -ForegroundColor Yellow
}

$tunAdapter = Get-NetAdapter -Name $script:TunInterfaceName -ErrorAction SilentlyContinue
if ($tunAdapter -and $tunAdapter.Status -eq 'Up') {
    Write-Host "Интерфейс $($script:TunInterfaceName): Up" -ForegroundColor Green
} else {
    Write-Host "Интерфейс $($script:TunInterfaceName): не активен" -ForegroundColor Yellow
}

# Текущий узел и ИИ-группы через Clash API (один запрос)
$clashGroups = $null
if ($sbProcs.Count -gt 0 -and $settings.clash_secret) {
    try {
        $allPx = Get-ClashProxies -Settings $settings -TimeoutSec 3
        if ($null -ne $allPx) {
            $clashGroups = Invoke-CoreClashGroups -Payload $allPx
            $vpnNow = [string]$clashGroups.active_vpn_tag
            $autoNow = [string]$clashGroups.vpn_auto_now
            $current = if ($vpnNow -eq 'VPN-auto' -and -not [string]::IsNullOrWhiteSpace($autoNow)) {
                "VPN-auto -> $autoNow"
            } else {
                $vpnNow
            }
            Write-Host "Выбранный узел VPN: $current" -ForegroundColor Cyan
        }
    } catch {
        Write-Host 'Выбранный узел VPN: Clash API пока не отвечает.' -ForegroundColor Yellow
    }
}

# Статус дополнительного VPN
if ($settings.work_vpn_enabled) {
    $workHost = Get-WorkVpnHost -Settings $settings
    $workSubnet = Get-WorkVpnSubnet -Settings $settings
    $workMode = if (Get-WorkVpnAutoHost -Settings $settings) { 'авто' } else { 'вручную' }
    $conn = Get-VpnConnection -Name $script:WorkVpnName -AllUserConnection -ErrorAction SilentlyContinue
    $routeSub = if (-not [string]::IsNullOrWhiteSpace($workSubnet)) { Get-NetRoute -AddressFamily IPv4 -DestinationPrefix $workSubnet -ErrorAction SilentlyContinue } else { $null }
    $connStatus = if ($conn) { [string]$conn.ConnectionStatus } else { 'не найдено' }
    $routeStatus = if ([string]::IsNullOrWhiteSpace($workSubnet)) { 'подсеть не задана' } elseif ($routeSub) { "маршрут $workSubnet есть" } else { "маршрута $workSubnet нет" }
    $color = if ($connStatus -eq 'Connected' -and $routeSub) { 'Green' } else { 'Yellow' }
    Write-Host ("Дополнительный VPN ($($script:WorkVpnName) · $workHost, $workMode): $connStatus ($routeStatus)") -ForegroundColor $color
} else {
    Write-Host 'Дополнительный VPN: отключён в настройках' -ForegroundColor Gray
}

# Статус ИИ-трафика и Kill-Switch
$aiDed = ($settings.PSObject.Properties['ai_dedicated_enabled'] -and [bool]$settings.ai_dedicated_enabled)
$ksTargets = Get-EffectiveAiKillSwitchTargets -Settings $settings
$aiKs = [bool]$ksTargets.Enabled
$aiParts = if ($null -ne $clashGroups -and $clashGroups.PSObject.Properties['ai_status_summary'] -and $null -ne $clashGroups.ai_status_summary) {
    @($clashGroups.ai_status_summary)
} else {
    @()
}
if ($aiParts.Count -eq 0 -and $aiDed -and $null -ne $clashGroups -and $clashGroups.PSObject.Properties['active_ai_tag'] -and -not [string]::IsNullOrWhiteSpace([string]$clashGroups.active_ai_tag)) {
    $aiParts = @("Узел: $($clashGroups.active_ai_tag)")
}
$aiRouteText = if ($aiParts.Count -gt 0) {
    $aiParts -join ', '
} elseif ($aiDed) {
    'отдельные узлы'
} else {
    'через общий VPN'
}
$ksActive = Test-AiLockActive -Settings $settings
$ksText = if ($aiKs) {
    if ($ksActive) { 'Kill-Switch: активен (DNS+Firewall)' } else { 'Kill-Switch: включён в настройках, но правила не найдены!' }
} else {
    'Kill-Switch: выключен'
}
Write-Host "ИИ-трафик: $aiRouteText | $ksText" -ForegroundColor Cyan
$adsOn = ($settings.PSObject.Properties['ads_block_enabled'] -and [bool]$settings.ads_block_enabled)
$globalOn = ($settings.PSObject.Properties['global_vpn_mode'] -and [bool]$settings.global_vpn_mode)
$appsCnt = @(Read-AppList -Path (Get-ListPathByKey -ListKey 'apps')).Count
Write-Host ("Маршрутизация: {0} | Блокировка рекламы: {1} | Программ напрямую: {2}" -f ($(if ($globalOn) { 'весь трафик через VPN' } else { 'умные списки' }), $(if ($adsOn) { 'вкл' } else { 'выкл' }), $appsCnt)) -ForegroundColor Gray

# Дата последнего обновления списков
$mainRule = Join-Path $script:WinVpnRules 'ru-blocked-all.srs'
if (Test-Path -LiteralPath $mainRule) {
    $dt = (Get-Item -LiteralPath $mainRule).LastWriteTime.ToString('yyyy-MM-dd HH:mm')
    Write-Host "Последнее обновление списков: $dt"
}

Write-Host ''
Write-Host 'Быстрая проверка доступа:' -ForegroundColor Cyan

# 1. Прямой сайт РФ
try {
    $rDirect = Invoke-WebRequest -Uri 'https://ya.ru/robots.txt' -UseBasicParsing -TimeoutSec 6
    Write-Host "  [OK] Прямой канал (ya.ru): код $($rDirect.StatusCode)" -ForegroundColor Green
} catch {
    Write-Host "  [!] Прямой канал (ya.ru): $($_.Exception.Message)" -ForegroundColor Yellow
}

# 2. Зарубежный сервис / YouTube через VPN
try {
    $rVpn = Invoke-WebRequest -Uri 'https://www.youtube.com/generate_204' -UseBasicParsing -TimeoutSec 8
    Write-Host "  [OK] Через VPN (youtube.com): код $($rVpn.StatusCode)" -ForegroundColor Green
} catch {
    Write-Host "  [!] Через VPN (youtube.com): $($_.Exception.Message)" -ForegroundColor Yellow
}

# 3. Разрешение внутреннего проверочного домена (если задан)
if ($settings.work_vpn_enabled) {
    $workCheckHost = Get-WorkVpnCheckHost -Settings $settings
    if ([string]::IsNullOrWhiteSpace($workCheckHost)) {
        Write-Host '  [-] Проверочный хост дополнительного VPN не задан' -ForegroundColor Gray
    } else {
        try {
            $ips = [System.Net.Dns]::GetHostAddresses($workCheckHost) | ForEach-Object { $_.IPAddressToString }
            Write-Host ("  [OK] $workCheckHost -> {0}" -f ($ips -join ', ')) -ForegroundColor Green
        } catch {
            Write-Host "  [!] $workCheckHost не разрешился по DNS: $($_.Exception.Message)" -ForegroundColor Yellow
        }
    }
}
