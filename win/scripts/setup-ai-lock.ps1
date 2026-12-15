# Управление блокировкой ИИ-трафика при обходе или падении узла (NRPT DNS + Windows Firewall)
param(
    [switch]$Enable,
    [switch]$Disable
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'common.ps1')

if (-not (Test-IsAdministrator)) {
    throw 'Для изменения правил защиты ИИ требуются права администратора.'
}

function Remove-AiLockRules {
    foreach ($tag in @($script:AiLockTag, 'WinVPN-AI-Lock')) {
        $nrptRules = @(Get-DnsClientNrptRule -ErrorAction SilentlyContinue |
            Where-Object { $_.DisplayName -eq $tag -or $_.Comment -eq $tag })
        foreach ($r in $nrptRules) {
            Remove-DnsClientNrptRule -Name $r.Name -Force -ErrorAction SilentlyContinue
        }
        Remove-NetFirewallRule -Group $tag -ErrorAction SilentlyContinue
    }
}

Remove-AiLockRules

if ($Enable -and -not $Disable) {
    $settings = Read-Settings
    $targets = Get-EffectiveAiKillSwitchTargets -Settings $settings
    if (-not $targets.Enabled) {
        Clear-DnsClientCache -ErrorAction SilentlyContinue
        Write-WinVpnLog -Message 'Защита ИИ (Kill-Switch) отключена (нет активных целей).'
        return
    }

    $aiDomains = @($targets.Domains)
    if ($aiDomains.Count -gt 0) {
        $namespaces = @($aiDomains | ForEach-Object { ".$_" })
        Add-DnsClientNrptRule `
            -Namespace $namespaces `
            -NameServers $script:AiDnsListen `
            -DisplayName $script:AiLockTag `
            -Comment $script:AiLockTag | Out-Null
    } else {
        Write-WinVpnLog -Message 'Предупреждение: список доменов ИИ пуст, правило DNS NRPT не добавлено.'
    }

    if ($targets.CidrsV4.Count -gt 0) {
        New-NetFirewallRule `
            -DisplayName "$($script:AiLockTag)-IPv4" `
            -Group $script:AiLockTag `
            -Direction Outbound `
            -Action Block `
            -RemoteAddress @($targets.CidrsV4) `
            -Profile Any `
            -Enabled True | Out-Null
    }

    if ($targets.CidrsV6.Count -gt 0) {
        New-NetFirewallRule `
            -DisplayName "$($script:AiLockTag)-IPv6" `
            -Group $script:AiLockTag `
            -Direction Outbound `
            -Action Block `
            -RemoteAddress @($targets.CidrsV6) `
            -Profile Any `
            -Enabled True | Out-Null
    }

    Clear-DnsClientCache -ErrorAction SilentlyContinue
    $scopeText = if ($targets.ServiceLabels.Count -gt 0) { " ($($targets.ServiceLabels -join ', '))" } else { ' (все ИИ)' }
    Write-WinVpnLog -Message ("Защита ИИ (Kill-Switch) включена${scopeText}: доменов=$($aiDomains.Count), IPv4=$($targets.CidrsV4.Count), IPv6=$($targets.CidrsV6.Count).")
    Write-UiMessage "Защита ИИ (Kill-Switch) включена${scopeText} (доменов: $($aiDomains.Count))." 'Green'
} else {
    Clear-DnsClientCache -ErrorAction SilentlyContinue
    Write-WinVpnLog -Message 'Защита ИИ (Kill-Switch) отключена.'
    if ($Disable) {
        Write-UiMessage 'Защита ИИ (Kill-Switch) снята.' 'Yellow'
    }
}
