# Обновление подписки, списков правил и перезагрузка sing-box при изменениях
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'common.ps1')

if (-not (Test-IsAdministrator)) {
    throw 'Запустите обновление от имени администратора (через Update.bat).'
}

Enable-TlsModern
Write-UiMessage 'Обновляем списки доменов и подписку...' 'Cyan'

try {
    $res = & (Join-Path $PSScriptRoot 'build-config.ps1')
} catch {
    Write-PublicNotification -Title 'Chroxy — сбой обновления' -Text 'Не удалось обновить подписку или списки. Работа продолжается по кэшу.' -Level 'warn' -EventKey 'update-fail'
    throw
}
$settings = Read-Settings
$ksTargets = Get-EffectiveAiKillSwitchTargets -Settings $settings
if ($ksTargets.Enabled) {
    & (Join-Path $PSScriptRoot 'setup-ai-lock.ps1') -Enable
} else {
    & (Join-Path $PSScriptRoot 'setup-ai-lock.ps1') -Disable
}
Write-UiMessage ("Готово: узлов в подписке $($res.TotalNodes), в автовыборе $($res.AutoNodes), доменов VPN $($res.VpnDomains), ИИ $($res.AiDomains).") 'Green'

if ($res.Changed) {
    Clear-WinDnsCache
    if (-not (Test-Path -LiteralPath $script:PausedFlagPath)) {
        Write-Utf8NoBom -Path $script:ReloadFlagPath -Content (Get-Date -Format 'o')
        $task = Get-ScheduledTask -TaskName $script:WatchdogTaskName -ErrorAction SilentlyContinue
        if ($task -and $task.State -ne 'Running') {
            Start-ScheduledTask -TaskName $script:WatchdogTaskName -ErrorAction SilentlyContinue
        }
        Write-UiMessage 'Конфигурация изменилась — фоновый сервис перезапустит туннель в течение нескольких секунд.' 'Green'
    } else {
        Write-UiMessage 'Конфигурация обновлена (сейчас Chroxy на паузе).' 'Yellow'
    }
} else {
    Write-UiMessage 'Изменений в конфигурации нет, перезапуск не требуется.'
}
