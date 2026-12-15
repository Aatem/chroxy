# Сборка и валидация sing-box.json из подписки, локальных списков и .srs-правил через chroxy-core
param(
    [switch]$SkipRulesDownload
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'common.ps1')

function Complete-SingBoxConfigSwap {
    param(
        [Parameter(Mandatory = $true)][string]$TempConfigPath,
        [Parameter(Mandatory = $true)][hashtable]$Summary
    )
    if (-not (Test-Path -LiteralPath $script:SingBoxExe)) {
        throw "Не найден sing-box.exe по пути $($script:SingBoxExe)"
    }
    $checkOutput = & $script:SingBoxExe check -c $TempConfigPath 2>&1
    if ($LASTEXITCODE -ne 0) {
        throw "Проверка конфига sing-box завершилась ошибкой (код $LASTEXITCODE): $($checkOutput -join "`n")"
    }

    $newText = [System.IO.File]::ReadAllText($TempConfigPath, [System.Text.Encoding]::UTF8)
    $changed = $true
    if (Test-Path -LiteralPath $script:SingBoxConfigPath) {
        $existingText = [System.IO.File]::ReadAllText($script:SingBoxConfigPath, [System.Text.Encoding]::UTF8)
        if ($existingText -eq $newText) {
            $changed = $false
        }
    }

    if ($changed) {
        Move-Item -LiteralPath $TempConfigPath -Destination $script:SingBoxConfigPath -Force
        Protect-SecretFile -Path $script:SingBoxConfigPath
    } else {
        Remove-Item -LiteralPath $TempConfigPath -Force -ErrorAction SilentlyContinue
    }

    Write-WinVpnLog -Message ("Конфиг обновлён: всего узлов=$($Summary.TotalNodes), в автовыборе=$($Summary.AutoNodes), ИИ=$($Summary.AiTarget), Kill-Switch=$($Summary.AiKillSwitch), реклама=$($Summary.AdsBlock), глобальный=$($Summary.GlobalVpn), программ=$($Summary.DirectApps), доменов ИИ=$($Summary.AiDomains), VPN=$($Summary.VpnDomains), прямых=$($Summary.DirectCount), изменился=$changed")
    return [PSCustomObject]@{
        Changed      = $changed
        TotalNodes   = [int]$Summary.TotalNodes
        AutoNodes    = [int]$Summary.AutoNodes
        VpnDomains   = [int]$Summary.VpnDomains
        DirectCount  = [int]$Summary.DirectCount
        AiDomains    = [int]$Summary.AiDomains
        AiTarget     = [string]$Summary.AiTarget
        AiNodeName   = [string]$Summary.AiNodeName
        AiKillSwitch = [bool]$Summary.AiKillSwitch
        DirectApps   = [int]$Summary.DirectApps
        AdsBlock     = [bool]$Summary.AdsBlock
    }
}

Ensure-WinVpnDirectories
Enable-TlsModern

$settings = Read-Settings
if ($null -eq $settings -or [string]::IsNullOrWhiteSpace($settings.sub_url)) {
    throw "Не найдены настройки или ссылка подписки в $($script:SettingsPath). Сначала запустите Install.bat."
}

$singBoxUa = "sing-box/$($script:SingBoxVersion)"

# 1. Скачать/обновить 11 бинарных списков правил (.srs)
if (-not $SkipRulesDownload) {
    foreach ($tag in $script:RuleSetSources.Keys) {
        $url = $script:RuleSetSources[$tag]
        $dest = Join-Path $script:WinVpnRules "$tag.srs"
        $secTimeout = if (Test-Path -LiteralPath $dest) { 15 } else { 60 }
        try {
            Download-FileVerified -Url $url -Destination $dest -TimeoutSec $secTimeout -UserAgent $singBoxUa
        } catch {
            Write-WinVpnLog -Message "Предупреждение: не удалось обновить список $tag ($url): $($_.Exception.Message)"
            if ($tag -eq 'ru-blocked-all' -and (-not (Test-Path -LiteralPath $dest) -or ((Get-Item -LiteralPath $dest).Length -le 0))) {
                throw "Не удалось скачать обязательный список $tag и нет его сохранённой копии."
            }
        }
    }
}

$availRuleSetSet = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::OrdinalIgnoreCase)
foreach ($tag in $script:RuleSetSources.Keys) {
    $srsFile = Join-Path $script:WinVpnRules "$tag.srs"
    if ((Test-Path -LiteralPath $srsFile) -and ((Get-Item -LiteralPath $srsFile).Length -gt 0)) {
        [void]$availRuleSetSet.Add($tag)
    }
}

# 2. Скачать подписку (или взять кэш при сбое сети) через chroxy-core load-sub
$loadedSub = Invoke-CoreLoadSub -Url $settings.sub_url -CacheFile $script:SubCachePath -IncludeRaw -HttpTimeoutSec 30
if ($null -eq $loadedSub -or -not $loadedSub.PSObject.Properties['raw_subscription'] -or [string]::IsNullOrWhiteSpace([string]$loadedSub.raw_subscription)) {
    throw 'Не удалось скачать подписку, а сохранённого кэша ещё нет.'
}
$rawSub = [string]$loadedSub.raw_subscription
if ($loadedSub.PSObject.Properties['from_cache'] -and [bool]$loadedSub.from_cache) {
    Write-WinVpnLog -Message 'Используется сохранённый кэш подписки (sub-cache.txt), так как свежая подписка не скачалась.'
} elseif (Test-Path -LiteralPath $script:SubCachePath) {
    Protect-SecretFile -Path $script:SubCachePath
}

$logOutPath = (Join-Path $script:WinVpnLogs 'sing-box.log') -replace '\\', '/'
$cachePath = (Join-Path $script:WinVpnRoot 'cache.db') -replace '\\', '/'
$tmpConfig = "$($script:SingBoxConfigPath).tmp"

$strictRoute = $false
if ($settings.PSObject.Properties['strict_route'] -and $null -ne $settings.strict_route) {
    $strictRoute = [bool]$settings.strict_route
}
$clashSecret = if ($settings.PSObject.Properties['clash_secret'] -and -not [string]::IsNullOrWhiteSpace($settings.clash_secret)) {
    [string]$settings.clash_secret
} else {
    New-RandomSecretHex
}
$workEnabled = ($settings.PSObject.Properties['work_vpn_enabled'] -and [bool]$settings.work_vpn_enabled)
$workAutoHost = Get-WorkVpnAutoHost -Settings $settings
$workHost = Get-WorkVpnHost -Settings $settings
$adsBlock = ($settings.PSObject.Properties['ads_block_enabled'] -and [bool]$settings.ads_block_enabled)
$globalVpn = ($settings.PSObject.Properties['global_vpn_mode'] -and [bool]$settings.global_vpn_mode)
$aiDedicated = ($settings.PSObject.Properties['ai_dedicated_enabled'] -and [bool]$settings.ai_dedicated_enabled)
$aiNodeSpec = if ($settings.PSObject.Properties['ai_node']) { ([string]$settings.ai_node).Trim() } else { '' }
$incRegex = if ($settings.PSObject.Properties['include_node_regex']) { [string]$settings.include_node_regex } else { '' }
$excRegexRaw = if ($settings.PSObject.Properties['exclude_node_regex']) { [string]$settings.exclude_node_regex } else { '' }

try {
    $coreSettings = [ordered]@{
        work_vpn_enabled      = $workEnabled
        work_vpn_auto_host    = $workAutoHost
        work_vpn_host         = $workHost
        resolve_work_hosts    = $true
        ai_dedicated_enabled  = $aiDedicated
        ai_node               = $aiNodeSpec
        ai_killswitch_enabled = ($settings.PSObject.Properties['ai_killswitch_enabled'] -and [bool]$settings.ai_killswitch_enabled)
        ads_block_enabled     = $adsBlock
        global_vpn_mode       = $globalVpn
        strict_route          = $strictRoute
        include_node_regex    = $incRegex
        exclude_node_regex    = $excRegexRaw
        clash_secret          = $clashSecret
        tun_interface         = $script:TunInterfaceName
        clash_listen          = $script:ClashListen
        ai_dns_listen         = $script:AiDnsListen
        ai_dns_upstream_port  = 53
    }
    if ($settings.PSObject.Properties['ai_services'] -and $null -ne $settings.ai_services) {
        $coreSettings['ai_services'] = $settings.ai_services
    }
    $coreLists = [ordered]@{
        direct_domains = @(Read-DomainList -Path (Join-Path $script:WinVpnLists 'direct-domains.txt'))
        ai_domains     = @(Read-DomainList -Path (Join-Path $script:WinVpnLists 'ai-domains.txt'))
        work_domains   = @(Read-DomainList -Path (Join-Path $script:WinVpnLists 'work-domains.txt'))
        vpn_domains    = @(Read-DomainList -Path (Join-Path $script:WinVpnLists 'vpn-domains.txt'))
        direct_apps    = @(Read-AppList -Path (Join-Path $script:WinVpnLists 'direct-apps.txt'))
    }
    $coreReq = [ordered]@{
        platform         = 'windows'
        raw_subscription = $rawSub
        settings         = $coreSettings
        lists            = $coreLists
        rules_dir        = $script:WinVpnRules
        available_rules  = @($availRuleSetSet)
        cache_db_path    = $cachePath
        log_path         = $logOutPath
    }
    $coreRes = Invoke-CoreBuildConfig -Request $coreReq -OutPath $tmpConfig
    if ($null -eq $coreRes -or -not $coreRes.PSObject.Properties['summary'] -or -not (Test-Path -LiteralPath $tmpConfig)) {
        throw 'chroxy-core build-config не вернул конфигурацию sing-box.'
    }
    $sum = $coreRes.summary
    return Complete-SingBoxConfigSwap -TempConfigPath $tmpConfig -Summary @{
        TotalNodes   = [int]$sum.total_nodes
        AutoNodes    = [int]$sum.auto_nodes
        VpnDomains   = [int]$sum.vpn_domains
        DirectCount  = [int]$sum.direct_count
        AiDomains    = [int]$sum.ai_domains
        AiTarget     = [string]$sum.ai_target
        AiNodeName   = [string]$sum.ai_node_name
        AiKillSwitch = [bool]$sum.ai_kill_switch
        DirectApps   = [int]$sum.direct_apps
        AdsBlock     = [bool]$sum.ads_block
        GlobalVpn    = [bool]$sum.global_vpn
    }
} finally {
    if (Test-Path -LiteralPath $tmpConfig) {
        Remove-Item -LiteralPath $tmpConfig -Force -ErrorAction SilentlyContinue
    }
}
