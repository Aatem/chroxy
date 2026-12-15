# Chroxy (Windows): проверки доступности ИИ-сервисов и автоподбор чистых узлов через chroxy-core (подключается из common.ps1).

function Resolve-AiServiceAlias {
    param([string]$Service = 'gemini')
    $raw = if ([string]::IsNullOrWhiteSpace($Service)) { 'gemini' } else { $Service.Trim().ToLowerInvariant() }
    switch ($raw) {
        { $_ -in @('claude', 'ai-claude', 'anthropic') } {
            return [PSCustomObject]@{ Id = 'claude'; Label = 'Claude'; Title = 'Claude'; SelectorTag = 'AI-CLAUDE' }
        }
        { $_ -in @('chatgpt', 'ai-chatgpt', 'openai') } {
            return [PSCustomObject]@{ Id = 'chatgpt'; Label = 'ChatGPT'; Title = 'ChatGPT'; SelectorTag = 'AI-CHATGPT' }
        }
        { $_ -in @('cursor', 'ai-cursor') } {
            return [PSCustomObject]@{ Id = 'cursor'; Label = 'Cursor'; Title = 'Cursor'; SelectorTag = 'AI-CURSOR' }
        }
        { $_ -in @('perplexity', 'ai-perplexity') } {
            return [PSCustomObject]@{ Id = 'perplexity'; Label = 'Perplexity'; Title = 'Perplexity'; SelectorTag = 'AI-PERPLEXITY' }
        }
        default {
            return [PSCustomObject]@{ Id = 'gemini'; Label = 'Gemini / Antigravity'; Title = 'Google AI'; SelectorTag = 'AI-GEMINI' }
        }
    }
}

function Get-ManualAiServiceIds {
    param($Settings)
    $manual = New-Object 'System.Collections.Generic.List[string]'
    if ($null -eq $Settings) { return @() }
    $aiDed = ($Settings.PSObject.Properties['ai_dedicated_enabled'] -and [bool]$Settings.ai_dedicated_enabled)
    if (-not $aiDed) { return @() }
    $svcMap = if ($Settings.PSObject.Properties['ai_services']) { $Settings.ai_services } else { $null }
    if ($null -eq $svcMap) { return @() }
    foreach ($svc in $script:AiServices) {
        $p = $svcMap.PSObject.Properties[$svc.Id]
        if ($null -eq $p -or $null -eq $p.Value) { continue }
        $c = $p.Value
        $isAuto = if ($c.PSObject.Properties['auto']) { [bool]$c.auto } else { $true }
        if (-not $isAuto) {
            [void]$manual.Add([string]$svc.Id)
        }
    }
    return @($manual.ToArray())
}

function Get-CloudflareTrace {
    param(
        [Parameter(Mandatory = $true)][string]$Url,
        [int]$TimeoutSec = 5
    )
    try {
        $resp = Invoke-WebRequest -Uri $Url -UseBasicParsing -TimeoutSec $TimeoutSec -Headers @{ 'User-Agent' = 'curl/8.7.1' }
        $ip = ''
        $loc = ''
        foreach ($line in (($resp.Content) -split "`r?`n")) {
            if ($line -match '^ip=(.+)$') { $ip = $Matches[1].Trim() }
            elseif ($line -match '^loc=(.+)$') { $loc = $Matches[1].Trim() }
        }
        if (-not [string]::IsNullOrWhiteSpace($ip)) {
            return [PSCustomObject]@{ Ip = $ip; Loc = $loc }
        }
    } catch {
        $null = $_
    }
    return $null
}

function Test-AllAiServicesAccess {
    param(
        [int]$TimeoutSec = 4,
        [string]$ClashApi = '',
        [string]$Secret = ''
    )
    $coreRes = Invoke-CoreProbeAi -Service 'all' -ClashApi $ClashApi -Secret $Secret -TimeoutMs ($TimeoutSec * 1000)
    if ($null -eq $coreRes -or -not $coreRes.PSObject.Properties['results'] -or $null -eq $coreRes.results) {
        throw 'chroxy-core probe-ai не вернул список результатов.'
    }
    $items = New-Object 'System.Collections.Generic.List[object]'
    $failedIds = New-Object 'System.Collections.Generic.List[string]'
    $failedDetails = New-Object 'System.Collections.Generic.List[string]'
    $sampleIp = ''
    $sampleCountry = ''
    foreach ($r in $coreRes.results) {
        $rIp = if ($r.PSObject.Properties['ip'] -and $null -ne $r.ip) { [string]$r.ip } else { '' }
        $rCc = if ($r.PSObject.Properties['country'] -and $null -ne $r.country) { [string]$r.country } else { '' }
        if ([string]::IsNullOrWhiteSpace($sampleIp) -and -not [string]::IsNullOrWhiteSpace($rIp)) {
            $sampleIp = $rIp
            $sampleCountry = $rCc
        }
        $ok = [bool]$r.ok
        $det = [string]$r.detail
        $sid = [string]$r.service
        [void]$items.Add([PSCustomObject]@{
            Service      = $sid
            Label        = if ($r.PSObject.Properties['label']) { [string]$r.label } else { $sid }
            Ok           = $ok
            Detail       = $det
            Ip           = $rIp
            Country      = $rCc
            NetworkError = ($r.PSObject.Properties['network_error'] -and [bool]$r.network_error)
        })
        if (-not $ok) {
            [void]$failedIds.Add($sid)
            [void]$failedDetails.Add($det)
        }
    }
    return [PSCustomObject]@{
        AllOk         = ($failedIds.Count -eq 0 -and $items.Count -gt 0)
        Results       = @($items.ToArray())
        FailedIds     = @($failedIds.ToArray())
        FailedDetails = @($failedDetails.ToArray())
        Ip            = $sampleIp
        Country       = $sampleCountry
    }
}

function Invoke-PickCleanAiNode {
    param(
        [string]$Service = 'gemini',
        [string[]]$PreferFirstTags = @(),
        [int]$MaxCandidates = 20,
        [Nullable[datetime]]$Deadline = $null
    )
    $meta = Resolve-AiServiceAlias -Service $Service
    $svc = $meta.Id
    $svcTitle = $meta.Title

    $settings = Read-Settings
    if ($null -eq $settings -or -not $settings.PSObject.Properties['clash_secret'] -or [string]::IsNullOrWhiteSpace([string]$settings.clash_secret)) {
        throw 'Clash API не настроен.'
    }

    $budgetSec = if ($null -ne $Deadline) {
        [Math]::Max(3, [int][Math]::Ceiling(($Deadline - [datetime]::UtcNow).TotalSeconds))
    } else {
        35
    }
    $coreRes = Invoke-CoreAutoPickAi `
        -Service $svc `
        -ClashApi "http://$($script:ClashListen)" `
        -Secret ([string]$settings.clash_secret) `
        -TimeoutMs 4000 `
        -BudgetSec $budgetSec `
        -MaxCandidates $MaxCandidates `
        -PreferTags $PreferFirstTags
    if ($null -eq $coreRes) {
        throw "chroxy-core auto-pick-ai не вернул результат для $svcTitle."
    }
    if ([bool]$coreRes.found) {
        Clear-WinDnsCache
        return @{
            Found  = $true
            Tag    = [string]$coreRes.selected_tag
            Detail = [string]$coreRes.detail
            Title  = $svcTitle
        }
    }
    $det = [string]$coreRes.detail
    return @{
        Found       = $false
        Tag         = $null
        Detail      = $det
        Title       = $svcTitle
        NetworkDead = ($det -match 'таймаут|нет ответа')
    }
}

function Invoke-AutoPickAllAi {
    param(
        [int]$BudgetSec = 25,
        [switch]$WaitForClash,
        [switch]$EmitUiMessages
    )
    $settings = Read-Settings
    if ($null -eq $settings -or -not $settings.PSObject.Properties['clash_secret'] -or [string]::IsNullOrWhiteSpace([string]$settings.clash_secret)) {
        return @{ Picked = @(); Failed = @(); Aborted = $true; ClashReady = $false; Message = 'Chroxy ещё не настроен или VPN остановлен.' }
    }

    $hdr = @{ 'Authorization' = "Bearer $($settings.clash_secret)" }
    $maxTries = if ($WaitForClash) { 8 } else { 1 }
    $clashReady = $false
    for ($w = 0; $w -lt $maxTries; $w++) {
        try {
            Invoke-RestMethod -Uri "http://$($script:ClashListen)/proxies" -Headers $hdr -TimeoutSec 2 | Out-Null
            $clashReady = $true
            break
        } catch {
            if ($w + 1 -lt $maxTries) { Start-Sleep -Milliseconds 500 }
        }
    }
    if (-not $clashReady) {
        $msg = 'Clash API не успел подняться для автоподбора ИИ.'
        if ($EmitUiMessages) { Write-UiMessage $msg }
        return @{ Picked = @(); Failed = @(); Aborted = $true; ClashReady = $false; Message = $msg }
    }

    $manualIds = Get-ManualAiServiceIds -Settings $settings
    $coreRes = Invoke-CoreAutoPickAi `
        -Service 'all' `
        -ClashApi "http://$($script:ClashListen)" `
        -Secret ([string]$settings.clash_secret) `
        -TimeoutMs 3000 `
        -BudgetSec $BudgetSec `
        -MaxCandidates 8 `
        -ManualServices $manualIds
    if ($null -eq $coreRes) {
        throw 'chroxy-core auto-pick-ai не вернул результат.'
    }

    $pickedArr = if ($coreRes.PSObject.Properties['picked'] -and $null -ne $coreRes.picked) { @($coreRes.picked | ForEach-Object { [string]$_ }) } else { @() }
    $failedArr = if ($coreRes.PSObject.Properties['failed'] -and $null -ne $coreRes.failed) { @($coreRes.failed | ForEach-Object { [string]$_ }) } else { @() }
    $abortedFlag = ($coreRes.PSObject.Properties['aborted'] -and [bool]$coreRes.aborted)
    if ($pickedArr.Count -gt 0) {
        Clear-WinDnsCache
    }
    $uiMsg = if ($coreRes.PSObject.Properties['summary'] -and -not [string]::IsNullOrWhiteSpace([string]$coreRes.summary)) {
        [string]$coreRes.summary
    } else {
        'Автопроверка ИИ завершена.'
    }
    if ($EmitUiMessages) { Write-UiMessage $uiMsg }
    return @{
        Picked     = $pickedArr
        Failed     = $failedArr
        Aborted    = $abortedFlag
        ClashReady = $true
        Message    = $uiMsg
    }
}

function Invoke-BackgroundAiHeal {
    param(
        [int]$BudgetSec = 25,
        [switch]$ForceNotify,
        [switch]$Interactive
    )
    $settings = Read-Settings
    if ($null -eq $settings -or -not $settings.PSObject.Properties['clash_secret'] -or [string]::IsNullOrWhiteSpace([string]$settings.clash_secret)) {
        if ($ForceNotify) {
            Write-PublicNotification -Title 'Chroxy — проверка ИИ' -Text 'Chroxy ещё не настроен или VPN остановлен.' -Level 'warn' -EventKey 'ai-auto-heal'
        }
        return @{ Picked = @(); Failed = @(); Aborted = $true }
    }

    $res = Invoke-AutoPickAllAi -BudgetSec $BudgetSec
    if (-not $res.ClashReady) {
        if ($ForceNotify) {
            Write-PublicNotification -Title 'Chroxy — проверка ИИ' -Text 'Туннель VPN сейчас не отвечает. Запустите Chroxy и попробуйте снова.' -Level 'warn' -EventKey 'ai-auto-heal'
        }
        return @{ Picked = @(); Failed = @(); Aborted = $true }
    }

    $pickedArr = @($res.Picked)
    $failedArr = @($res.Failed)
    $aborted = [bool]$res.Aborted

    if ($pickedArr.Count -gt 0) {
        $summary = ($pickedArr -join '; ')
        $prefixLog = if ($Interactive) { 'Проверка ИИ из трея' } else { 'Фоновое самолечение ИИ' }
        Write-WinVpnLog -Message "${prefixLog}: переключены узлы — $summary"
        Write-PublicNotification -Title 'Chroxy — обновлён узел ИИ' -Text $summary -Level 'info' -EventKey 'ai-auto-heal'
    } elseif ($ForceNotify) {
        if ($aborted) {
            Write-PublicNotification -Title 'Chroxy — проверка ИИ' -Text 'Нет ответа через VPN-туннель. Проверьте сеть или подписку.' -Level 'warn' -EventKey 'ai-auto-heal'
        } elseif ($failedArr.Count -gt 0) {
            Write-PublicNotification -Title 'Chroxy — проверка ИИ' -Text ('Не удалось подобрать чистый узел для: ' + ($failedArr -join ', ')) -Level 'warn' -EventKey 'ai-auto-heal'
        } else {
            Write-PublicNotification -Title 'Chroxy — проверка ИИ' -Text 'Все ИИ-сервисы работают без ограничений региона.' -Level 'info' -EventKey 'ai-auto-heal'
        }
    }

    return @{
        Picked  = $pickedArr
        Failed  = $failedArr
        Aborted = $aborted
    }
}
