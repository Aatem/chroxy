# Полное удаление Chroxy с компьютера
param(
    [switch]$Force
)

$ErrorActionPreference = 'Continue'
. (Join-Path $PSScriptRoot 'common.ps1')

if (-not (Test-IsAdministrator)) {
    throw 'Запустите удаление от имени администратора (через Uninstall.bat).'
}

if (-not $Force) {
    Write-UiMessage 'Вы действительно хотите полностью удалить Chroxy, фоновые задачи и рабочий профиль VPN?' 'Yellow'
    $confirm = Read-Host 'Введите YES (или Д) для подтверждения'
    if ($confirm -notin @('YES', 'yes', 'y', 'Y', 'Д', 'д', 'ДА', 'да')) {
        Write-UiMessage 'Удаление отменено.'
        exit 0
    }
}

Write-UiMessage 'Останавливаем фоновые задачи и процессы...'
foreach ($tName in @($script:WatchdogTaskName, $script:UpdateTaskName, 'WinVPN-Watchdog', 'WinVPN-Update')) {
    $t = Get-ScheduledTask -TaskName $tName -ErrorAction SilentlyContinue
    if ($t) {
        Stop-ScheduledTask -TaskName $tName -ErrorAction SilentlyContinue
        Unregister-ScheduledTask -TaskName $tName -Confirm:$false -ErrorAction SilentlyContinue
    }
}

Stop-WatchdogProcess
Stop-SingBoxProcess

Write-UiMessage "Удаляем подключение $($script:WorkVpnName)..."
Disconnect-WorkVpn
$conn = Get-VpnConnection -Name $script:WorkVpnName -AllUserConnection -ErrorAction SilentlyContinue
if ($conn) {
    Remove-VpnConnection -Name $script:WorkVpnName -AllUserConnection -Force -ErrorAction SilentlyContinue
}

Write-UiMessage "Удаляем правила защиты ИИ..."
$aiLockScript = Join-Path $PSScriptRoot 'setup-ai-lock.ps1'
if (Test-Path -LiteralPath $aiLockScript) {
    & $aiLockScript -Disable
} else {
    Get-DnsClientNrptRule -ErrorAction SilentlyContinue |
        Where-Object { $_.DisplayName -eq $script:AiLockTag -or $_.Comment -eq $script:AiLockTag } |
        ForEach-Object { Remove-DnsClientNrptRule -Name $_.Name -Force -ErrorAction SilentlyContinue }
    Remove-NetFirewallRule -Group $script:AiLockTag -ErrorAction SilentlyContinue
}

Set-TrayAutostart -Enabled $false
Remove-ItemProperty -Path $script:TrayRunRegPath -Name 'WinVPN-Tray' -ErrorAction SilentlyContinue
Stop-TrayProcess
Remove-WinVpnDesktopShortcut

Remove-Item -Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\Chroxy' -Force -ErrorAction SilentlyContinue
Remove-Item -Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\WinVPN' -Force -ErrorAction SilentlyContinue

if (Test-Path -LiteralPath $script:WinVpnRoot) {
    Write-UiMessage "Удаляем каталог $($script:WinVpnRoot)..."
    Start-Sleep -Milliseconds 500
    Remove-Item -LiteralPath $script:WinVpnRoot -Recurse -Force -ErrorAction SilentlyContinue
}

Write-UiMessage 'Chroxy полностью удалён.' 'Green'
