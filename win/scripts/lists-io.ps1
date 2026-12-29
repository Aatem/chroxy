# Chroxy (Windows): пользовательские списки доменов/программ и проверка маршрута Test-DomainRoute (подключается из common.ps1).

function Read-DomainList {
    param([Parameter(Mandatory = $true)][string]$Path)
    if (-not (Test-Path -LiteralPath $Path)) {
        return @()
    }
    $seen = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::OrdinalIgnoreCase)
    $result = New-Object 'System.Collections.Generic.List[string]'
    $lines = [System.IO.File]::ReadAllLines($Path, [System.Text.Encoding]::UTF8)
    foreach ($rawLine in $lines) {
        $line = $rawLine -replace '#.*$', ''
        $line = $line.Trim().TrimStart('.').ToLowerInvariant()
        if ([string]::IsNullOrWhiteSpace($line)) { continue }
        $line = $line -replace '^https?://', ''
        $line = ($line -split '/')[0]
        $line = ($line -split ':')[0]
        if ([string]::IsNullOrWhiteSpace($line)) { continue }
        if ($line -notmatch '^[a-z0-9.-]+\.[a-z]{2,}$') { continue }
        if ($seen.Add($line)) {
            [void]$result.Add($line)
        }
    }
    return @($result.ToArray())
}

function Get-ListPathByKey {
    param(
        [Parameter(Mandatory = $true)][string]$ListKey,
        [string]$ListsDir = $script:WinVpnLists
    )
    switch ($ListKey.ToLowerInvariant()) {
        'vpn'    { return ([System.IO.Path]::Combine($ListsDir, 'vpn-domains.txt')) }
        'direct' { return ([System.IO.Path]::Combine($ListsDir, 'direct-domains.txt')) }
        'ai'     { return ([System.IO.Path]::Combine($ListsDir, 'ai-domains.txt')) }
        'work'   { return ([System.IO.Path]::Combine($ListsDir, 'work-domains.txt')) }
        'apps'   { return ([System.IO.Path]::Combine($ListsDir, 'direct-apps.txt')) }
        default  { throw "Неизвестный ключ списка: $ListKey" }
    }
}

function Initialize-UserListsDir {
    param([string]$FallbackListsDir = '')
    Ensure-WinVpnDirectories
    if (-not [string]::IsNullOrWhiteSpace($FallbackListsDir) -and (Test-Path -LiteralPath $FallbackListsDir)) {
        Get-ChildItem -Path $FallbackListsDir -Filter '*.txt' -ErrorAction SilentlyContinue | ForEach-Object {
            $dst = Join-Path $script:WinVpnLists $_.Name
            if (-not (Test-Path -LiteralPath $dst)) {
                Copy-Item -LiteralPath $_.FullName -Destination $dst -Force
            }
        }
    }
}

function Add-LineToUserList {
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [Parameter(Mandatory = $true)][string]$Entry
    )
    $rawText = if (Test-Path -LiteralPath $Path) {
        [System.IO.File]::ReadAllText($Path, [System.Text.Encoding]::UTF8)
    } else {
        ''
    }
    if ($rawText.Length -gt 0 -and -not $rawText.EndsWith("`n")) {
        $rawText += "`r`n"
    }
    $rawText += "$Entry`r`n"
    Write-Utf8NoBom -Path $Path -Content $rawText
}

function Remove-LineFromUserList {
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [Parameter(Mandatory = $true)][AllowEmptyString()][string]$Target,
        [Parameter(Mandatory = $true)][scriptblock]$NormalizeLine
    )
    if (-not (Test-Path -LiteralPath $Path) -or [string]::IsNullOrWhiteSpace($Target)) { return $false }
    $lines = [System.IO.File]::ReadAllLines($Path, [System.Text.Encoding]::UTF8)
    $out = New-Object 'System.Collections.Generic.List[string]'
    $removed = $false
    foreach ($rawLine in $lines) {
        $clean = & $NormalizeLine ($rawLine -replace '#.*$', '')
        if ($clean -eq $Target) {
            $removed = $true
            continue
        }
        [void]$out.Add($rawLine)
    }
    if ($removed) {
        $content = ($out.ToArray() -join "`r`n")
        if ($content.Length -gt 0) { $content += "`r`n" }
        Write-Utf8NoBom -Path $Path -Content $content
    }
    return $removed
}

function Remove-DomainFromUserList {
    param(
        [Parameter(Mandatory = $true)][string]$ListKey,
        [Parameter(Mandatory = $true)][string]$Domain,
        [string]$FallbackListsDir = ''
    )
    $path = Get-ListPathByKey -ListKey $ListKey
    if (-not (Test-Path -LiteralPath $path) -and -not [string]::IsNullOrWhiteSpace($FallbackListsDir)) {
        Initialize-UserListsDir -FallbackListsDir $FallbackListsDir
    }
    $target = (Normalize-HostInput -Raw $Domain).TrimStart('.')
    return Remove-LineFromUserList -Path $path -Target $target -NormalizeLine {
        param([string]$s)
        return $s.Trim().TrimStart('.').ToLowerInvariant()
    }
}

function Add-DomainToUserList {
    param(
        [Parameter(Mandatory = $true)][string]$ListKey,
        [Parameter(Mandatory = $true)][string]$RawInput,
        [string]$FallbackListsDir = ''
    )
    $domain = (Normalize-HostInput -Raw $RawInput).TrimStart('.')
    $ipTmp = $null
    if ([System.Net.IPAddress]::TryParse($domain, [ref]$ipTmp) -or -not (Test-ValidHostOrIp -HostName $domain)) {
        throw "Введите корректный домен (например, example.com), а не '$RawInput'."
    }

    Initialize-UserListsDir -FallbackListsDir $FallbackListsDir
    $path = Get-ListPathByKey -ListKey $ListKey

    if ($ListKey -in @('vpn', 'ai', 'work')) {
        [void](Remove-DomainFromUserList -ListKey 'direct' -Domain $domain)
    } elseif ($ListKey -eq 'direct') {
        [void](Remove-DomainFromUserList -ListKey 'vpn' -Domain $domain)
    }

    $existing = @(Read-DomainList -Path $path)
    if ($existing -contains $domain) {
        return [PSCustomObject]@{ Domain = $domain; Added = $false }
    }

    Add-LineToUserList -Path $path -Entry $domain
    return [PSCustomObject]@{ Domain = $domain; Added = $true }
}

function Test-DomainRoute {
    param(
        [Parameter(Mandatory = $true)][string]$RawInput,
        [string]$FallbackListsDir = '',
        $Settings = $null,
        $Lists = $null,
        [switch]$SkipDns
    )
    $domain = (Normalize-HostInput -Raw $RawInput).TrimStart('.')
    $ipTmp = $null
    if ([System.Net.IPAddress]::TryParse($domain, [ref]$ipTmp) -or -not (Test-ValidHostOrIp -HostName $domain)) {
        throw "Введите корректный домен (например, example.com), а не '$RawInput'."
    }

    $getProp = {
        param($Obj, [string]$Key)
        if ($null -eq $Obj) { return $null }
        if ($Obj -is [System.Collections.IDictionary]) {
            if ($Obj.Contains($Key)) { return $Obj[$Key] }
            return $null
        }
        if ($Obj.PSObject.Properties[$Key]) { return $Obj.PSObject.Properties[$Key].Value }
        return $null
    }

    $settings = if ($null -ne $Settings) { $Settings } else { Read-Settings }

    $getList = {
        param([string]$Key, [string]$LongKey, $ListsInput, [string]$FallbackDir)
        if ($null -ne $ListsInput) {
            $combined = New-Object 'System.Collections.Generic.List[string]'
            foreach ($kName in @($LongKey, $Key)) {
                $val = & $getProp $ListsInput $kName
                if ($null -ne $val) {
                    foreach ($entry in @($val)) {
                        $sEntry = [string]$entry
                        if (-not [string]::IsNullOrWhiteSpace($sEntry)) { [void]$combined.Add($sEntry) }
                    }
                }
            }
            return @($combined.ToArray())
        }
        $p = Get-ListPathByKey -ListKey $Key
        if (-not (Test-Path -LiteralPath $p) -and -not [string]::IsNullOrWhiteSpace($FallbackDir)) {
            $p = Get-ListPathByKey -ListKey $Key -ListsDir $FallbackDir
        }
        return @(Read-DomainList -Path $p)
    }

    $directList = & $getList 'direct' 'direct_domains' $Lists $FallbackListsDir
    $aiList = & $getList 'ai' 'ai_domains' $Lists $FallbackListsDir
    $workList = & $getList 'work' 'work_domains' $Lists $FallbackListsDir
    $vpnList = & $getList 'vpn' 'vpn_domains' $Lists $FallbackListsDir

    $tmpSettings = $null
    $tmpLists = $null
    try {
        $tmpBase = Get-ChroxyTempRoot
        $uid = [System.Guid]::NewGuid().ToString('N')
        if ($null -ne $settings) {
            $tmpSettings = Join-Path $tmpBase "chroxy-rt-st-$uid.json"
            Write-Utf8NoBom -Path $tmpSettings -Content ($settings | ConvertTo-Json -Depth 10)
        }
        $tmpLists = Join-Path $tmpBase "chroxy-rt-ls-$uid.json"
        $listsPayload = [ordered]@{
            direct_domains = @($directList)
            ai_domains     = @($aiList)
            work_domains   = @($workList)
            vpn_domains    = @($vpnList)
        }
        Write-Utf8NoBom -Path $tmpLists -Content ($listsPayload | ConvertTo-Json -Depth 6)

        $packageRoot = if (-not [string]::IsNullOrWhiteSpace($FallbackListsDir)) {
            Split-Path -Parent $FallbackListsDir
        } elseif (-not [string]::IsNullOrWhiteSpace($PSScriptRoot)) {
            Split-Path -Parent $PSScriptRoot
        } else { '' }
        $rulesDirArg = ''
        if (Test-Path -LiteralPath ([System.IO.Path]::Combine($script:WinVpnRules, 'ru-blocked-all.srs'))) {
            $rulesDirArg = $script:WinVpnRules
        } elseif (-not [string]::IsNullOrWhiteSpace($packageRoot) -and (Test-Path -LiteralPath ([System.IO.Path]::Combine($packageRoot, 'bundle\rules\ru-blocked-all.srs')))) {
            $rulesDirArg = [System.IO.Path]::Combine($packageRoot, 'bundle\rules')
        } elseif (Test-Path -LiteralPath $script:WinVpnRules) {
            $rulesDirArg = $script:WinVpnRules
        }
        $sbArg = ''
        if (Test-Path -LiteralPath $script:SingBoxExe) {
            $sbArg = $script:SingBoxExe
        } elseif (-not [string]::IsNullOrWhiteSpace($packageRoot)) {
            foreach ($cand in @(
                (Join-Path $packageRoot 'bundle\bin\amd64\sing-box.exe'),
                (Join-Path $packageRoot 'bundle\bin\sing-box.exe')
            )) {
                if (Test-Path -LiteralPath $cand -PathType Leaf) {
                    $sbArg = $cand
                    break
                }
            }
        }
        $cfgArg = if (Test-Path -LiteralPath $script:SingBoxConfigPath) { $script:SingBoxConfigPath } else { '' }
        $coreRes = Invoke-CoreRouteTest `
            -Domain $RawInput `
            -SettingsJsonPath $(if ($tmpSettings) { $tmpSettings } else { '' }) `
            -ListsJsonPath $tmpLists `
            -RulesDir $rulesDirArg `
            -SingBoxBin $sbArg `
            -ConfigPath $cfgArg `
            -ResolveDns:(-not $SkipDns)
        if ($null -eq $coreRes) {
            throw 'chroxy-core route-test не вернул результат.'
        }
        return [PSCustomObject]@{
            Domain       = [string]$coreRes.domain
            Kind         = [string]$coreRes.kind
            Service      = if ($coreRes.PSObject.Properties['service'] -and $null -ne $coreRes.service) { [string]$coreRes.service } else { '' }
            ServiceLabel = if ($coreRes.PSObject.Properties['service_label'] -and $null -ne $coreRes.service_label) { [string]$coreRes.service_label } else { '' }
            Outbound     = if ($coreRes.PSObject.Properties['outbound'] -and $null -ne $coreRes.outbound) { [string]$coreRes.outbound } else { '' }
            Title        = [string]$coreRes.title
            Rule         = [string]$coreRes.rule
            Matched      = if ($coreRes.PSObject.Properties['matched'] -and $null -ne $coreRes.matched) { [string]$coreRes.matched } else { '' }
            Dns          = if ($coreRes.PSObject.Properties['dns'] -and $null -ne $coreRes.dns) { [string]$coreRes.dns } else { '' }
        }
    } finally {
        foreach ($tmpFile in @($tmpSettings, $tmpLists)) {
            if ($tmpFile) {
                try {
                    if ([System.IO.File]::Exists($tmpFile)) {
                        [System.IO.File]::Delete($tmpFile)
                    }
                } catch {
                    $null = $_
                }
            }
        }
    }
}

function Normalize-AppInput {
    param([string]$Raw)
    if ([string]::IsNullOrWhiteSpace($Raw)) { return '' }
    $s = $Raw.Trim().Trim('"').Trim("'")
    if ($s -match '[\\/]') {
        $s = ($s -split '[\\/]')[-1]
    }
    $s = $s.Trim().ToLowerInvariant()
    if (-not [string]::IsNullOrWhiteSpace($s) -and -not $s.EndsWith('.exe') -and ($s -match '^[a-z0-9._-]+$')) {
        $s = "$s.exe"
    }
    return $s
}

function Read-AppList {
    param([Parameter(Mandatory = $true)][string]$Path)
    if (-not (Test-Path -LiteralPath $Path)) { return @() }
    $seen = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::OrdinalIgnoreCase)
    $result = New-Object 'System.Collections.Generic.List[string]'
    foreach ($rawLine in ([System.IO.File]::ReadAllLines($Path, [System.Text.Encoding]::UTF8))) {
        $clean = ($rawLine -replace '#.*$', '').Trim()
        if ([string]::IsNullOrWhiteSpace($clean)) { continue }
        $app = Normalize-AppInput -Raw $clean
        if ($app -notmatch '^[a-z0-9._-]+\.exe$') { continue }
        if ($seen.Add($app)) {
            [void]$result.Add($app)
        }
    }
    return @($result.ToArray())
}

function Add-AppToUserList {
    param(
        [Parameter(Mandatory = $true)][string]$RawInput,
        [string]$FallbackListsDir = ''
    )
    $app = Normalize-AppInput -Raw $RawInput
    if ($app -notmatch '^[a-z0-9._-]+\.exe$') {
        throw "Введите корректное имя программы (например, steam.exe), а не '$RawInput'."
    }
    Initialize-UserListsDir -FallbackListsDir $FallbackListsDir
    $path = Get-ListPathByKey -ListKey 'apps'
    $existing = @(Read-AppList -Path $path)
    if ($existing -contains $app) {
        return [PSCustomObject]@{ App = $app; Added = $false }
    }
    Add-LineToUserList -Path $path -Entry $app
    return [PSCustomObject]@{ App = $app; Added = $true }
}

function Remove-AppFromUserList {
    param(
        [Parameter(Mandatory = $true)][string]$AppName,
        [string]$FallbackListsDir = ''
    )
    $path = Get-ListPathByKey -ListKey 'apps'
    if (-not (Test-Path -LiteralPath $path) -and -not [string]::IsNullOrWhiteSpace($FallbackListsDir)) {
        Initialize-UserListsDir -FallbackListsDir $FallbackListsDir
    }
    $target = Normalize-AppInput -Raw $AppName
    return Remove-LineFromUserList -Path $path -Target $target -NormalizeLine {
        param([string]$s)
        return (Normalize-AppInput -Raw $s)
    }
}
