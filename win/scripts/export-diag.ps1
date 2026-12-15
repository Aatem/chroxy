# Сбор обезличенного диагностического отчёта (без паролей, токенов и ссылки подписки)
param(
    [switch]$OpenExplorer
)

$ErrorActionPreference = 'Continue'
. (Join-Path $PSScriptRoot 'common.ps1')

$desktopDir = [Environment]::GetFolderPath('Desktop')
if ([string]::IsNullOrWhiteSpace($desktopDir) -or -not (Test-Path -LiteralPath $desktopDir)) {
    $desktopDir = $script:WinVpnLogs
}
if (-not (Test-Path -LiteralPath $desktopDir)) {
    New-Item -ItemType Directory -Path $desktopDir -Force | Out-Null
}

$stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
$reportPath = Join-Path $desktopDir "Chroxy-Report-$stamp.txt"
$sb = New-Object 'System.Text.StringBuilder'

function Add-Line([string]$Text = '') {
    [void]$sb.AppendLine($Text)
}

Add-Line '=== Chroxy Диагностический отчёт (обезличенный) ==='
Add-Line "Версия Chroxy: $($script:WinVpnVersion)"
Add-Line "Дата: $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')"
Add-Line "ОС: $([System.Environment]::OSVersion.VersionString) | Архитектура: $(Get-ArchName)"
if (Test-Path -LiteralPath $script:SingBoxExe) {
    $sbVer = (& $script:SingBoxExe version 2>&1 | Select-Object -First 1)
    Add-Line "sing-box: $sbVer"
} else {
    Add-Line 'sing-box: не установлен'
}
Add-Line ("wintun.dll: {0}" -f (Test-Path -LiteralPath $script:WintunDll))
Add-Line ''

Add-Line '--- Настройки (секреты скрыты) ---'
$settings = Read-Settings
if ($null -eq $settings) {
    Add-Line 'settings.json: отсутствует'
} else {
    $aiNodeShown = if ($settings.PSObject.Properties['ai_node'] -and -not [string]::IsNullOrWhiteSpace($settings.ai_node)) {
        if ($settings.ai_node -match '://') { '<прямая ссылка узла скрыта>' } else { [string]$settings.ai_node }
    } else {
        '<не задан>'
    }
    Add-Line "sub_url: <скрыта>"
    Add-Line ("work_vpn_enabled: {0} | work_vpn_auto_host: {1} | work_vpn_host: {2}" -f $settings.work_vpn_enabled, (Get-WorkVpnAutoHost -Settings $settings), (Get-WorkVpnHost -Settings $settings))
    Add-Line ("ai_dedicated_enabled: {0} | ai_node: {1}" -f ([bool]$settings.ai_dedicated_enabled), $aiNodeShown)
    $globalModeOn = ($settings.PSObject.Properties['global_vpn_mode'] -and [bool]$settings.global_vpn_mode)
    Add-Line ("ai_killswitch_enabled: {0} | tray_enabled: {1} | ads_block_enabled: {2} | global_vpn_mode: {3} | strict_route: {4}" -f ([bool]$settings.ai_killswitch_enabled), ([bool]$settings.tray_enabled), ([bool]$settings.ads_block_enabled), $globalModeOn, ([bool]$settings.strict_route))
    if ($settings.PSObject.Properties['ai_services'] -and $null -ne $settings.ai_services) {
        $svcSummary = @($script:AiServices | ForEach-Object {
            $p = $settings.ai_services.PSObject.Properties[$_.Id]
            if ($null -eq $p -or $null -eq $p.Value) { "$($_.Id)=auto" }
            else {
                $ksTag = if ($p.Value.PSObject.Properties['killswitch'] -and [bool]$p.Value.killswitch) { '[KS]' } else { '' }
                if ([bool]$p.Value.auto) { "$($_.Id)=auto$ksTag" }
                elseif ([string]$p.Value.node -match '://') { "$($_.Id)=<uri>$ksTag" }
                else { "$($_.Id)=$($p.Value.node)$ksTag" }
            }
        }) -join ', '
        Add-Line "ai_services: $svcSummary"
    }
}
Add-Line ''

Add-Line '--- Службы, процессы и сеть ---'
foreach ($tName in @($script:WatchdogTaskName, $script:UpdateTaskName)) {
    $t = Get-ScheduledTask -TaskName $tName -ErrorAction SilentlyContinue
    $tState = if ($t) { [string]$t.State } else { 'не найдена' }
    Add-Line "Задача ${tName}: $tState"
}
$sbProcs = Get-SingBoxProcesses
Add-Line ("Процессы sing-box: {0}" -f ($(if ($sbProcs.Count -gt 0) { ($sbProcs | ForEach-Object { $_.Id }) -join ', ' } else { 'нет' })))
$tun = Get-NetAdapter -Name $script:TunInterfaceName -ErrorAction SilentlyContinue
Add-Line ("Адаптер $($script:TunInterfaceName): {0}" -f ($(if ($tun) { "$($tun.Status) ($($tun.InterfaceDescription))" } else { 'не найден' })))
Add-Line ("Физический шлюз: {0}" -f ($(if ($gw = Get-ActivePhysicalDefaultGateway) { $gw } else { 'нет' })))
Add-Line ("Конфликтующий VPN: {0}" -f ($(if ($cf = Get-ConflictingVpnName) { $cf } else { 'нет' })))
Add-Line ("Флаг паузы: {0} | Kill-Switch активен: {1}" -f (Test-Path -LiteralPath $script:PausedFlagPath), (Test-AiLockActive -Settings $settings))
$dnsAudit = Get-DnsAndIpv6Audit
Add-Line ("Сеть и DNS (DoH/IPv6): {0}" -f $dnsAudit.Text)

if ($sbProcs.Count -gt 0 -and $settings -and $settings.clash_secret) {
    try {
        $allPx = Get-ClashProxies -Settings $settings -TimeoutSec 3
        $groups = if ($null -ne $allPx) { Invoke-CoreClashGroups -Payload $allPx } else { $null }
        if ($null -ne $groups) {
            Add-Line ("Clash VPN.now: {0} | VPN-auto.now: {1}" -f ([string]$groups.active_vpn_tag), ([string]$groups.vpn_auto_now))
            $aiSum = if ($groups.PSObject.Properties['ai_status_summary'] -and $null -ne $groups.ai_status_summary) { @($groups.ai_status_summary) } else { @() }
            if ($aiSum.Count -gt 0) {
                Add-Line ("Clash AI селекторы: {0}" -f ($aiSum -join ', '))
            } elseif ($settings.ai_dedicated_enabled -and -not [string]::IsNullOrWhiteSpace([string]$groups.active_ai_tag)) {
                Add-Line ("Clash AI.now: {0}" -f ([string]$groups.active_ai_tag))
            }
        }
    } catch {
        Add-Line "Clash API: ошибка ($($_.Exception.Message))"
    }
}

$workSubDiag = Get-WorkVpnSubnet -Settings $settings
$conn = Get-VpnConnection -Name $script:WorkVpnName -AllUserConnection -ErrorAction SilentlyContinue
$routeSubDiag = if (-not [string]::IsNullOrWhiteSpace($workSubDiag)) { Get-NetRoute -AddressFamily IPv4 -DestinationPrefix $workSubDiag -ErrorAction SilentlyContinue } else { $null }
$subLabel = if ([string]::IsNullOrWhiteSpace($workSubDiag)) { '<не задана>' } else { $workSubDiag }
Add-Line ("Дополнительный VPN ($($script:WorkVpnName)): {0} | маршрут {1}: {2}" -f ($(if ($conn) { $conn.ConnectionStatus } else { 'нет' })), $subLabel, ($(if ($routeSubDiag) { 'есть' } else { 'нет' })))
Add-Line ''

Add-Line '--- Файлы правил (.srs) и списков ---'
if (Test-Path -LiteralPath $script:WinVpnRules) {
    Get-ChildItem -Path $script:WinVpnRules -Filter '*.srs' | Sort-Object Name | ForEach-Object {
        Add-Line ("  {0,-22} {1,9} B   {2}" -f $_.Name, $_.Length, $_.LastWriteTime.ToString('yyyy-MM-dd HH:mm'))
    }
}
foreach ($k in @('direct', 'ai', 'vpn', 'work')) {
    $lp = Get-ListPathByKey -ListKey $k
    $cnt = @(Read-DomainList -Path $lp).Count
    Add-Line ("  Список {0}: {1} доменов" -f $k, $cnt)
}
$appsCnt = @(Read-AppList -Path (Get-ListPathByKey -ListKey 'apps')).Count
Add-Line "  Программы напрямую: $appsCnt"
Add-Line ''

foreach ($logFile in @('chroxy.log', 'sing-box.log', 'sing-box-boot.err')) {
    $lp = Join-Path $script:WinVpnLogs $logFile
    Add-Line "--- Хвост $logFile (до 60 строк) ---"
    if (Test-Path -LiteralPath $lp) {
        $tail = @(Get-Content -LiteralPath $lp -Tail 60 -Encoding UTF8 -ErrorAction SilentlyContinue)
        if ($tail.Count -gt 0) {
            $sanitized = Invoke-CoreSanitizeDiag -Text ($tail -join "`n")
            foreach ($sLine in ($sanitized -split "`r?`n")) {
                Add-Line $sLine
            }
        }
    } else {
        Add-Line '(файл отсутствует)'
    }
    Add-Line ''
}

Write-Utf8NoBom -Path $reportPath -Content ($sb.ToString())
Write-UiMessage "Отчёт сохранён: $reportPath" 'Green'

if ($OpenExplorer) {
    Start-Process explorer.exe -ArgumentList "/select,`"$reportPath`""
}

return $reportPath
