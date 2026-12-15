# Включение / временная пауза и переключение режима Chroxy
param(
    [switch]$GlobalMode,
    [string]$SwitchNodeB64 = '',
    [switch]$CheckAi,
    [switch]$NoStatus
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'common.ps1')

if (-not (Test-IsAdministrator)) {
    throw 'Запустите переключение от имени администратора (через Toggle.bat).'
}

Ensure-WinVpnDirectories

if (-not [string]::IsNullOrWhiteSpace($SwitchNodeB64)) {
    $settings = Read-Settings
    if ($null -eq $settings -or -not $settings.PSObject.Properties['clash_secret'] -or [string]::IsNullOrWhiteSpace([string]$settings.clash_secret)) {
        throw 'Chroxy ещё не настроен или Clash API недоступен.'
    }
    $tagBytes = [System.Convert]::FromBase64String($SwitchNodeB64)
    $tag = [System.Text.Encoding]::UTF8.GetString($tagBytes)
    if ([string]::IsNullOrWhiteSpace($tag)) {
        throw 'Пустое имя узла для переключения.'
    }
    $hdr = @{ 'Authorization' = "Bearer $($settings.clash_secret)" }
    $bodyJson = (@{ name = $tag } | ConvertTo-Json -Compress)
    $bodyBytes = [System.Text.Encoding]::UTF8.GetBytes($bodyJson)
    Invoke-RestMethod -Method Put -Uri "http://$($script:ClashListen)/proxies/VPN" -Headers $hdr -ContentType 'application/json; charset=utf-8' -Body $bodyBytes -TimeoutSec 4 | Out-Null
    Clear-WinDnsCache
    $dispName = if ($tag -eq 'VPN-auto') { 'Автовыбор (быстрый)' } else { $tag }
    Write-WinVpnLog -Message "Узел VPN переключён из трея: $dispName"
    Write-PublicNotification -Title 'Chroxy — узел переключён' -Text "Выбран узел: $dispName" -Level 'info' -EventKey 'tray-switch-node'
    try {
        $sum = Get-ClashVpnSummary -Settings $settings
        Publish-ActiveVpnStatus -Settings $settings -ActiveNode ([string]$sum.ActiveLabel) -ActiveTag ([string]$sum.ActiveTag) -TopNodes @($sum.TopNodes)
    } catch { $null = $_ }
    exit 0
}

if ($CheckAi) {
    $null = Invoke-BackgroundAiHeal -BudgetSec 35 -ForceNotify -Interactive
    exit 0
}

if ($GlobalMode) {
    $settings = Read-Settings
    if ($null -eq $settings -or [string]::IsNullOrWhiteSpace($settings.sub_url)) {
        throw 'Chroxy ещё не настроен. Сначала выполните установку.'
    }
    $curGlobal = ($settings.PSObject.Properties['global_vpn_mode'] -and [bool]$settings.global_vpn_mode)
    $newGlobal = -not $curGlobal
    Set-SettingProperty -SettingsObject $settings -Name 'global_vpn_mode' -Value $newGlobal
    Save-Settings -SettingsObject $settings

    & (Join-Path $PSScriptRoot 'build-config.ps1') -SkipRulesDownload
    Clear-WinDnsCache
    if (-not (Test-Path -LiteralPath $script:PausedFlagPath)) {
        Write-Utf8NoBom -Path $script:ReloadFlagPath -Content (Get-Date -Format 'o')
        for ($w = 0; $w -lt 16; $w++) {
            if (-not (Test-Path -LiteralPath $script:ReloadFlagPath)) {
                break
            }
            Start-Sleep -Milliseconds 500
        }
        Start-Sleep -Seconds 2
        Clear-WinDnsCache
    }
    $title = if ($newGlobal) { 'Режим: весь трафик через VPN' } else { 'Режим: умные списки' }
    $desc = if ($newGlobal) { 'Весь трафик идёт через VPN (кроме локальной сети и рабочего VPN).' } else { 'Российские сервисы и банки снова идут напрямую.' }
    Write-WinVpnLog -Message "Переключён режим маршрутизации: $title."
    Write-PublicNotification -Title "Chroxy — $title" -Text $desc -Level 'info' -EventKey 'global-mode'
    Write-UiMessage $title 'Cyan'
    if (-not $NoStatus) {
        & (Join-Path $PSScriptRoot 'status.ps1')
    }
    exit 0
}

if (Test-Path -LiteralPath $script:PausedFlagPath) {
    Remove-Item -LiteralPath $script:PausedFlagPath -Force -ErrorAction SilentlyContinue
    Write-WinVpnLog -Message 'Пауза снята вручную.'
    $task = Get-ScheduledTask -TaskName $script:WatchdogTaskName -ErrorAction SilentlyContinue
    if ($task -and $task.State -ne 'Running') {
        Start-ScheduledTask -TaskName $script:WatchdogTaskName
    }
    Write-UiMessage 'Chroxy включён. Ждём поднятия туннелей (5 секунд)...' 'Green'
    Start-Sleep -Seconds 5
    Clear-WinDnsCache
    if (-not $NoStatus) {
        & (Join-Path $PSScriptRoot 'status.ps1')
    }
} else {
    Write-Utf8NoBom -Path $script:PausedFlagPath -Content (Get-Date -Format 'o')
    Write-WinVpnLog -Message 'Включена пауза вручную.'
    Stop-SingBoxProcess
    Disconnect-WorkVpn
    Clear-WinDnsCache
    Write-UiMessage 'Chroxy поставлен на паузу (туннели остановлены).' 'Yellow'
}
