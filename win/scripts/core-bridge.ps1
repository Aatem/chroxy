# Chroxy (Windows): PS 5.1-совместимый мост к кроссплатформенному Go-ядру chroxy-core.

function Find-ChroxyCore {
    $candidates = New-Object 'System.Collections.Generic.List[string]'
    if (-not [string]::IsNullOrWhiteSpace($env:CHROXY_CORE_BIN)) {
        [void]$candidates.Add($env:CHROXY_CORE_BIN.Trim())
    }
    if (-not [string]::IsNullOrWhiteSpace($script:ChroxyCoreExe)) {
        [void]$candidates.Add($script:ChroxyCoreExe)
    }
    if (-not [string]::IsNullOrWhiteSpace($PSScriptRoot)) {
        $parentDir = Split-Path -Parent $PSScriptRoot
        if (-not [string]::IsNullOrWhiteSpace($parentDir)) {
            [void]$candidates.Add((Join-Path $parentDir 'bundle\bin\amd64\chroxy-core.exe'))
            [void]$candidates.Add((Join-Path $parentDir 'bin\chroxy-core.exe'))
        }
    }
    foreach ($cand in $candidates) {
        if (-not [string]::IsNullOrWhiteSpace($cand) -and (Test-Path -LiteralPath $cand -PathType Leaf)) {
            return $cand
        }
    }
    return $null
}

function Format-CoreProcessArguments {
    param([string[]]$Arguments)
    $quoted = New-Object 'System.Collections.Generic.List[string]'
    foreach ($arg in $Arguments) {
        $s = if ($null -eq $arg) { '' } else { [string]$arg }
        if ($s.Length -eq 0) {
            [void]$quoted.Add('""')
            continue
        }
        if ($s -notmatch '[\s"]') {
            [void]$quoted.Add($s)
            continue
        }
        $sb = New-Object System.Text.StringBuilder
        [void]$sb.Append('"')
        $bsCount = 0
        foreach ($ch in $s.ToCharArray()) {
            if ($ch -eq '\') {
                $bsCount++
            } elseif ($ch -eq '"') {
                if ($bsCount -gt 0) {
                    [void]$sb.Append('\', $bsCount * 2)
                    $bsCount = 0
                }
                [void]$sb.Append('\"')
            } else {
                if ($bsCount -gt 0) {
                    [void]$sb.Append('\', $bsCount)
                    $bsCount = 0
                }
                [void]$sb.Append($ch)
            }
        }
        if ($bsCount -gt 0) {
            [void]$sb.Append('\', $bsCount * 2)
        }
        [void]$sb.Append('"')
        [void]$quoted.Add($sb.ToString())
    }
    return ($quoted.ToArray() -join ' ')
}

function ConvertTo-OrderedDictionary {
    param($InputObject)
    if ($null -eq $InputObject) { return $null }
    if ($InputObject -is [System.Collections.IDictionary]) {
        $dict = [ordered]@{}
        foreach ($k in $InputObject.Keys) {
            $val = ConvertTo-OrderedDictionary -InputObject $InputObject[$k]
            $dict[$k] = $val
        }
        return $dict
    }
    if ($InputObject -is [System.Management.Automation.PSCustomObject]) {
        $dict = [ordered]@{}
        foreach ($p in $InputObject.PSObject.Properties) {
            $val = ConvertTo-OrderedDictionary -InputObject $p.Value
            $dict[$p.Name] = $val
        }
        return $dict
    }
    if (($InputObject -is [System.Collections.IEnumerable]) -and -not ($InputObject -is [string])) {
        $list = New-Object 'System.Collections.Generic.List[object]'
        foreach ($item in $InputObject) {
            [void]$list.Add((ConvertTo-OrderedDictionary -InputObject $item))
        }
        return ,$list.ToArray()
    }
    return $InputObject
}

function Invoke-ChroxyCore {
    param(
        [Parameter(Mandatory = $true)][string[]]$Arguments,
        [AllowNull()][string]$StdinText = $null,
        [int]$TimeoutMs = 30000,
        [switch]$RawOutput
    )
    $coreBin = Find-ChroxyCore
    if ([string]::IsNullOrWhiteSpace($coreBin)) {
        throw 'Не найден бинарник chroxy-core. Переустановите Chroxy или проверьте наличие chroxy-core.exe.'
    }

    $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $coreBin
    $psi.UseShellExecute = $false
    $psi.CreateNoWindow = $true
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.RedirectStandardInput = ($null -ne $StdinText)
    $psi.StandardOutputEncoding = $utf8NoBom
    $psi.StandardErrorEncoding = $utf8NoBom

    if ($psi.PSObject.Properties['ArgumentList']) {
        foreach ($a in $Arguments) {
            [void]$psi.ArgumentList.Add($(if ($null -eq $a) { '' } else { [string]$a }))
        }
    } else {
        $psi.Arguments = Format-CoreProcessArguments -Arguments $Arguments
    }

    $proc = New-Object System.Diagnostics.Process
    $proc.StartInfo = $psi
    try {
        try {
            $started = $proc.Start()
            if (-not $started) {
                throw "Не удалось запустить chroxy-core ($coreBin)."
            }
        } catch [System.ComponentModel.Win32Exception] {
            throw "Не удалось запустить chroxy-core ($coreBin): $($_.Exception.Message)"
        }

        $stdoutTask = $proc.StandardOutput.ReadToEndAsync()
        $stderrTask = $proc.StandardError.ReadToEndAsync()

        if ($null -ne $StdinText) {
            $inBytes = $utf8NoBom.GetBytes($StdinText)
            if ($inBytes.Length -gt 0) {
                $proc.StandardInput.BaseStream.Write($inBytes, 0, $inBytes.Length)
                $proc.StandardInput.BaseStream.Flush()
            }
            $proc.StandardInput.Close()
        }

        if (-not $proc.WaitForExit($TimeoutMs)) {
            try { $proc.Kill() } catch { $null = $_ }
            throw "chroxy-core превысил таймаут ($TimeoutMs мс): $($Arguments -join ' ')"
        }

        $waitTasks = [System.Threading.Tasks.Task[]]@([System.Threading.Tasks.Task]$stdoutTask, [System.Threading.Tasks.Task]$stderrTask)
        [void][System.Threading.Tasks.Task]::WaitAll($waitTasks, 5000)

        $stdoutText = if ($stdoutTask.Status -eq [System.Threading.Tasks.TaskStatus]::RanToCompletion) { [string]$stdoutTask.Result } else { '' }
        $stderrText = if ($stderrTask.Status -eq [System.Threading.Tasks.TaskStatus]::RanToCompletion) { [string]$stderrTask.Result } else { '' }
        $exitCode = $proc.ExitCode

        if ($exitCode -ne 0) {
            $errMsg = $stderrText.Trim()
            if ([string]::IsNullOrWhiteSpace($errMsg)) {
                $errMsg = "chroxy-core завершился с кодом $exitCode ($($Arguments -join ' '))"
            }
            throw $errMsg
        }

        if ($RawOutput) {
            return $stdoutText
        }
        if ([string]::IsNullOrWhiteSpace($stdoutText)) {
            return $null
        }
        return ($stdoutText | ConvertFrom-Json)
    } finally {
        try { $proc.Dispose() } catch { $null = $_ }
    }
}

function Add-CoreOptArg {
    param(
        [Parameter(Mandatory = $true)][System.Collections.Generic.List[string]]$ArgList,
        [Parameter(Mandatory = $true)][string]$Flag,
        [AllowNull()][AllowEmptyString()]$Value = $null,
        [switch]$ForceInclude
    )
    if ($null -eq $Value) { return }
    if ($Value -is [System.Array] -or ($Value -is [System.Collections.IEnumerable] -and -not ($Value -is [string]))) {
        $clean = @($Value | Where-Object { -not [string]::IsNullOrWhiteSpace([string]$_) } | ForEach-Object { [string]$_ })
        if ($clean.Count -gt 0) {
            [void]$ArgList.Add($Flag)
            [void]$ArgList.Add(($clean -join ','))
        }
        return
    }
    $s = [string]$Value
    if ($ForceInclude -or -not [string]::IsNullOrWhiteSpace($s)) {
        [void]$ArgList.Add($Flag)
        [void]$ArgList.Add($s)
    }
}

function Invoke-CoreParseSub {
    param(
        [Parameter(Mandatory = $true)][AllowEmptyString()][string]$RawText,
        [string]$IncludeRegex = '',
        [string]$ExcludeRegex = '',
        [switch]$ExplicitExclude,
        [int]$TimeoutMs = 30000
    )
    $cliArgs = New-Object 'System.Collections.Generic.List[string]'
    [void]$cliArgs.Add('parse-sub')
    Add-CoreOptArg -ArgList $cliArgs -Flag '--include-regex' -Value $IncludeRegex
    Add-CoreOptArg -ArgList $cliArgs -Flag '--exclude-regex' -Value $ExcludeRegex -ForceInclude:$ExplicitExclude
    return Invoke-ChroxyCore -Arguments $cliArgs.ToArray() -StdinText $RawText -TimeoutMs $TimeoutMs
}

function Invoke-CoreLoadSub {
    param(
        [string]$Url = '',
        [string]$FilePath = '',
        [string]$CacheFile = '',
        [string]$ClashApi = '',
        [string]$Secret = '',
        [switch]$Ping,
        [switch]$IncludeRaw,
        [int]$TimeoutMs = 1400,
        [int]$HttpTimeoutSec = 20
    )
    $cliArgs = New-Object 'System.Collections.Generic.List[string]'
    [void]$cliArgs.Add('load-sub')
    Add-CoreOptArg -ArgList $cliArgs -Flag '--url' -Value $Url
    Add-CoreOptArg -ArgList $cliArgs -Flag '--file' -Value $FilePath
    Add-CoreOptArg -ArgList $cliArgs -Flag '--cache-file' -Value $CacheFile
    Add-CoreOptArg -ArgList $cliArgs -Flag '--clash-api' -Value $ClashApi
    Add-CoreOptArg -ArgList $cliArgs -Flag '--secret' -Value $Secret
    [void]$cliArgs.Add('--timeout-ms')
    [void]$cliArgs.Add([string]([Math]::Max(200, $TimeoutMs)))
    [void]$cliArgs.Add('--http-timeout-sec')
    [void]$cliArgs.Add([string]([Math]::Max(5, $HttpTimeoutSec)))
    if ($Ping) { [void]$cliArgs.Add('--ping') }
    if ($IncludeRaw) { [void]$cliArgs.Add('--include-raw') }
    $extraSec = if ($Ping) { 12 } else { 5 }
    $procTimeout = [Math]::Max(15000, ($HttpTimeoutSec * 2 + $extraSec) * 1000)
    return Invoke-ChroxyCore -Arguments $cliArgs.ToArray() -TimeoutMs $procTimeout
}

function Invoke-CoreBuildConfig {
    param(
        [Parameter(Mandatory = $true)]$Request,
        [string]$OutPath = '',
        [switch]$Meta,
        [int]$TimeoutMs = 30000
    )
    $cliArgs = New-Object 'System.Collections.Generic.List[string]'
    [void]$cliArgs.Add('build-config')
    Add-CoreOptArg -ArgList $cliArgs -Flag '--out' -Value $OutPath
    if ($Meta) { [void]$cliArgs.Add('--meta') }
    $reqJson = if ($Request -is [string]) { $Request } else { ($Request | ConvertTo-Json -Depth 15) }
    return Invoke-ChroxyCore -Arguments $cliArgs.ToArray() -StdinText $reqJson -TimeoutMs $TimeoutMs
}

function Invoke-CoreProbeAi {
    param(
        [string]$Service = 'all',
        [string]$ClashApi = '',
        [string]$Secret = '',
        [string]$ProxyUrl = '',
        [int]$TimeoutMs = 7000
    )
    $cliArgs = New-Object 'System.Collections.Generic.List[string]'
    [void]$cliArgs.Add('probe-ai')
    [void]$cliArgs.Add('--service')
    [void]$cliArgs.Add($Service)
    [void]$cliArgs.Add('--timeout-ms')
    [void]$cliArgs.Add([string]$TimeoutMs)
    Add-CoreOptArg -ArgList $cliArgs -Flag '--clash-api' -Value $ClashApi
    Add-CoreOptArg -ArgList $cliArgs -Flag '--secret' -Value $Secret
    Add-CoreOptArg -ArgList $cliArgs -Flag '--proxy' -Value $ProxyUrl
    $procTimeout = [Math]::Max(15000, $TimeoutMs * 2 + 5000)
    return Invoke-ChroxyCore -Arguments $cliArgs.ToArray() -TimeoutMs $procTimeout
}

function Invoke-CoreAutoPickAi {
    param(
        [string]$Service = 'all',
        [string]$ClashApi = '',
        [string]$Secret = '',
        [string]$ProxyUrl = '',
        [int]$TimeoutMs = 4000,
        [int]$BudgetSec = 25,
        [int]$MaxCandidates = 0,
        [string[]]$PreferTags = @(),
        [string[]]$ManualServices = @()
    )
    $effectiveClash = if (-not [string]::IsNullOrWhiteSpace($ClashApi)) {
        $ClashApi
    } elseif (-not [string]::IsNullOrWhiteSpace($script:ClashListen)) {
        "http://$($script:ClashListen)"
    } else {
        'http://127.0.0.1:9090'
    }

    $cliArgs = New-Object 'System.Collections.Generic.List[string]'
    [void]$cliArgs.Add('auto-pick-ai')
    [void]$cliArgs.Add('--service')
    [void]$cliArgs.Add($Service)
    [void]$cliArgs.Add('--clash-api')
    [void]$cliArgs.Add($effectiveClash)
    [void]$cliArgs.Add('--timeout-ms')
    [void]$cliArgs.Add([string]$TimeoutMs)
    [void]$cliArgs.Add('--budget-sec')
    [void]$cliArgs.Add([string]$BudgetSec)
    Add-CoreOptArg -ArgList $cliArgs -Flag '--secret' -Value $Secret
    Add-CoreOptArg -ArgList $cliArgs -Flag '--proxy' -Value $ProxyUrl
    if ($MaxCandidates -gt 0) {
        [void]$cliArgs.Add('--max-candidates')
        [void]$cliArgs.Add([string]$MaxCandidates)
    }
    Add-CoreOptArg -ArgList $cliArgs -Flag '--prefer-tags' -Value $PreferTags
    Add-CoreOptArg -ArgList $cliArgs -Flag '--manual-services' -Value $ManualServices
    $procTimeout = ([Math]::Max(15, $BudgetSec) + 20) * 1000
    return Invoke-ChroxyCore -Arguments $cliArgs.ToArray() -TimeoutMs $procTimeout
}

function Invoke-CorePickWork {
    param(
        [string[]]$Hosts = @(),
        [string[]]$ExcludeHosts = @(),
        [int]$TimeoutMs = 1500
    )
    $cliArgs = New-Object 'System.Collections.Generic.List[string]'
    [void]$cliArgs.Add('pick-work')
    [void]$cliArgs.Add('--timeout-ms')
    [void]$cliArgs.Add([string]$TimeoutMs)
    Add-CoreOptArg -ArgList $cliArgs -Flag '--hosts' -Value $Hosts
    Add-CoreOptArg -ArgList $cliArgs -Flag '--exclude' -Value $ExcludeHosts
    $procTimeout = [Math]::Max(10000, $TimeoutMs * 4 + 5000)
    return Invoke-ChroxyCore -Arguments $cliArgs.ToArray() -TimeoutMs $procTimeout
}

function Invoke-CoreRouteTest {
    param(
        [Parameter(Mandatory = $true)][string]$Domain,
        [string]$SettingsJsonPath = '',
        [string]$ListsJsonPath = '',
        [string]$RulesDir = '',
        [string]$SingBoxBin = '',
        [string]$ConfigPath = '',
        [switch]$ResolveDns,
        [int]$TimeoutMs = 15000
    )
    $cliArgs = New-Object 'System.Collections.Generic.List[string]'
    [void]$cliArgs.Add('route-test')
    [void]$cliArgs.Add('--domain')
    [void]$cliArgs.Add($Domain)
    Add-CoreOptArg -ArgList $cliArgs -Flag '--settings-json' -Value $SettingsJsonPath
    Add-CoreOptArg -ArgList $cliArgs -Flag '--lists-json' -Value $ListsJsonPath
    Add-CoreOptArg -ArgList $cliArgs -Flag '--rules-dir' -Value $RulesDir
    Add-CoreOptArg -ArgList $cliArgs -Flag '--sing-box' -Value $SingBoxBin
    Add-CoreOptArg -ArgList $cliArgs -Flag '--config' -Value $ConfigPath
    if ($ResolveDns) { [void]$cliArgs.Add('--resolve-dns') }
    return Invoke-ChroxyCore -Arguments $cliArgs.ToArray() -TimeoutMs $TimeoutMs
}

function Invoke-CoreFilterTopNodes {
    param(
        [Parameter(Mandatory = $true)]$Payload,
        [int]$Limit = 5,
        [string]$Group = 'VPN',
        [string]$ExcludeRegex = '',
        [int]$TimeoutMs = 10000
    )
    $cliArgs = New-Object 'System.Collections.Generic.List[string]'
    [void]$cliArgs.Add('filter-top-nodes')
    [void]$cliArgs.Add('--limit')
    [void]$cliArgs.Add([string]$Limit)
    Add-CoreOptArg -ArgList $cliArgs -Flag '--group' -Value $Group
    Add-CoreOptArg -ArgList $cliArgs -Flag '--exclude-regex' -Value $ExcludeRegex
    $inJson = if ($Payload -is [string]) { $Payload } else { ($Payload | ConvertTo-Json -Depth 10 -Compress) }
    return Invoke-ChroxyCore -Arguments $cliArgs.ToArray() -StdinText $inJson -TimeoutMs $TimeoutMs
}

function Invoke-CoreClashGroups {
    param(
        [Parameter(Mandatory = $true)]$Payload,
        [int]$TimeoutMs = 10000
    )
    $inJson = if ($Payload -is [string]) { $Payload } else { ($Payload | ConvertTo-Json -Depth 10 -Compress) }
    return Invoke-ChroxyCore -Arguments @('clash-groups') -StdinText $inJson -TimeoutMs $TimeoutMs
}

function Invoke-CoreSanitizeDiag {
    param(
        [AllowEmptyString()][string]$Text = '',
        [int]$TimeoutMs = 10000
    )
    if ([string]::IsNullOrEmpty($Text)) { return '' }
    try {
        return (Invoke-ChroxyCore -Arguments @('sanitize-diag') -StdinText $Text -TimeoutMs $TimeoutMs -RawOutput)
    } catch {
        # Fail-closed: никогда не возвращать сырой лог с возможными URI/токенами/ссылками подписки.
        $s = $Text -replace '(?i)(vless|ss|trojan|vmess|hysteria2|hy2)://\S+', '<URI_СКРЫТ>'
        $s = $s -replace '(?i)(Bearer\s+)[A-Za-z0-9._-]+', '$1<СЕКРЕТ_СКРЫТ>'
        $s = $s -replace 'https?://[^\s"''<>]+', '<URL_СКРЫТ>'
        return $s
    }
}

function Invoke-CoreHumanizeError {
    param(
        [AllowEmptyString()][string]$Text = '',
        [int]$Status = 0,
        [int]$TimeoutMs = 10000
    )
    $cliArgs = New-Object 'System.Collections.Generic.List[string]'
    [void]$cliArgs.Add('humanize-error')
    if ($Status -gt 0) {
        [void]$cliArgs.Add('--status')
        [void]$cliArgs.Add([string]$Status)
    }
    return Invoke-ChroxyCore -Arguments $cliArgs.ToArray() -StdinText $Text -TimeoutMs $TimeoutMs
}

function Invoke-CoreProfileNormalize {
    param(
        [Parameter(Mandatory = $true)][string]$RawJson,
        [switch]$AsTemplate,
        [string]$OutPath = '',
        [int]$TimeoutMs = 15000
    )
    $cliArgs = New-Object 'System.Collections.Generic.List[string]'
    [void]$cliArgs.Add('profile-normalize')
    if ($AsTemplate) { [void]$cliArgs.Add('--template') }
    Add-CoreOptArg -ArgList $cliArgs -Flag '--out' -Value $OutPath
    return Invoke-ChroxyCore -Arguments $cliArgs.ToArray() -StdinText $RawJson -TimeoutMs $TimeoutMs
}

function Invoke-CoreCheckUpdate {
    param(
        [int]$TimeoutMs = 5000
    )
    return Invoke-ChroxyCore -Arguments @('check-update', '--platform', 'windows', '--timeout-ms', [string]$TimeoutMs) -TimeoutMs ($TimeoutMs + 5000)
}

function ConvertFrom-SubscriptionAny {
    param(
        [Parameter(Mandatory = $true)][AllowEmptyString()][string]$RawText,
        [string]$IncludeRegex = '',
        [string]$ExcludeRegex = '',
        [switch]$ExplicitExclude
    )
    $coreRes = Invoke-CoreParseSub `
        -RawText $RawText `
        -IncludeRegex $IncludeRegex `
        -ExcludeRegex $ExcludeRegex `
        -ExplicitExclude:$ExplicitExclude
    if ($null -eq $coreRes) {
        throw 'chroxy-core parse-sub не вернул результат.'
    }

    $converted = New-Object 'System.Collections.Generic.List[object]'
    if ($coreRes.PSObject.Properties['outbounds'] -and $null -ne $coreRes.outbounds) {
        foreach ($ob in $coreRes.outbounds) {
            [void]$converted.Add((ConvertTo-OrderedDictionary -InputObject $ob))
        }
    }
    $tags = if ($coreRes.PSObject.Properties['tags'] -and $null -ne $coreRes.tags) { @($coreRes.tags | ForEach-Object { [string]$_ }) } else { @() }
    $filteredTags = if ($coreRes.PSObject.Properties['filtered_tags'] -and $null -ne $coreRes.filtered_tags) { @($coreRes.filtered_tags | ForEach-Object { [string]$_ }) } else { @() }
    $warns = if ($coreRes.PSObject.Properties['warnings'] -and $null -ne $coreRes.warnings) { @($coreRes.warnings) } else { @() }

    return [PSCustomObject]@{
        Outbounds    = @($converted.ToArray())
        Tags         = $tags
        FilteredTags = $filteredTags
        Skipped      = $warns
        Format       = if ($coreRes.PSObject.Properties['format']) { [string]$coreRes.format } else { '' }
        Stats        = if ($coreRes.PSObject.Properties['stats']) { $coreRes.stats } else { $null }
    }
}

function Format-HttpStatusError {
    param([int]$Status)
    if ($Status -eq 0) { return 'Нет ответа от сервера (таймаут или обрыв соединения).' }
    if ($Status -eq 401 -or $Status -eq 403) { return "Доступ отклонён сервером (HTTP $Status)." }
    if ($Status -eq 404) { return 'Проверочный адрес недоступен (HTTP 404).' }
    if ($Status -eq 429) { return 'Слишком много запросов (HTTP 429).' }
    if ($Status -ge 500 -and $Status -le 599) { return "Временный сбой сервера (HTTP $Status)." }
    return "Сервер вернул код HTTP $Status."
}

function Format-HumanError {
    param(
        [AllowEmptyString()][string]$RawMessage = '',
        [int]$HttpStatus = 0
    )
    try {
        $coreRes = Invoke-CoreHumanizeError -Text $RawMessage -Status $HttpStatus
        if ($null -ne $coreRes -and $coreRes.PSObject.Properties['message'] -and -not [string]::IsNullOrWhiteSpace([string]$coreRes.message)) {
            return [string]$coreRes.message
        }
    } catch {
        $null = $_
    }

    if ([string]::IsNullOrWhiteSpace($RawMessage)) {
        if ($HttpStatus -gt 0) {
            return Format-HttpStatusError -Status $HttpStatus
        }
        return 'Не удалось выполнить операцию. Попробуйте ещё раз или сохраните отчёт для помощи.'
    }
    $firstLine = @($RawMessage -split "`r?`n" | ForEach-Object { $_.Trim() } | Where-Object { -not [string]::IsNullOrWhiteSpace($_) }) | Select-Object -First 1
    if ([string]::IsNullOrWhiteSpace($firstLine)) {
        return 'Не удалось выполнить операцию. Попробуйте ещё раз или сохраните отчёт для помощи.'
    }
    $clean = ($firstLine -replace '\s+', ' ').Trim()
    if ($clean.Length -gt 240) {
        return $clean.Substring(0, 239) + '…'
    }
    return $clean
}
