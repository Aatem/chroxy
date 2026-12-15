# Chroxy (Windows): экспорт и импорт безопасного профиля / шаблона коллеги через chroxy-core (подключается из common.ps1).

function Export-WinVpnProfile {
    param(
        [Parameter(Mandatory = $true)][string]$DestinationPath,
        [string]$FallbackListsDir = '',
        [switch]$AsTemplate,
        [hashtable]$SettingsOverride = $null
    )
    $settings = if ($null -ne $SettingsOverride) { $SettingsOverride } else { Read-Settings }

    $getListPath = {
        param([string]$Key, [string]$FallbackDir)
        $p = Get-ListPathByKey -ListKey $Key
        if (-not (Test-Path -LiteralPath $p) -and -not [string]::IsNullOrWhiteSpace($FallbackDir)) {
            $p = Get-ListPathByKey -ListKey $Key -ListsDir $FallbackDir
        }
        return $p
    }

    $listsObj = [ordered]@{
        direct = @(Read-DomainList -Path (& $getListPath 'direct' $FallbackListsDir))
        vpn    = @(Read-DomainList -Path (& $getListPath 'vpn' $FallbackListsDir))
        work   = @(Read-DomainList -Path (& $getListPath 'work' $FallbackListsDir))
        ai     = @(Read-DomainList -Path (& $getListPath 'ai' $FallbackListsDir))
        apps   = @(Read-AppList -Path (& $getListPath 'apps' $FallbackListsDir))
    }

    $rawEnvelope = [ordered]@{
        format_version = 1
        app_version    = $script:WinVpnVersion
        exported_at    = (Get-Date -Format 'o')
        is_template    = [bool]$AsTemplate
        settings       = $(if ($null -ne $settings) { $settings } else { @{} })
        lists          = $listsObj
    }
    $rawJson = $rawEnvelope | ConvertTo-Json -Depth 10
    $coreOut = Invoke-CoreProfileNormalize -RawJson $rawJson -AsTemplate:$AsTemplate -OutPath $DestinationPath
    if ($null -eq $coreOut -or -not (Test-Path -LiteralPath $DestinationPath)) {
        throw "Не удалось сохранить профиль через chroxy-core: $DestinationPath"
    }
}

function Import-WinVpnProfile {
    param(
        [Parameter(Mandatory = $true)][string]$SourcePath,
        [string]$FallbackListsDir = ''
    )
    if (-not (Test-Path -LiteralPath $SourcePath)) {
        throw "Файл профиля не найден: $SourcePath"
    }
    $raw = [System.IO.File]::ReadAllText($SourcePath, [System.Text.Encoding]::UTF8)
    $parsedRaw = $raw | ConvertFrom-Json
    if ($null -eq $parsedRaw -or -not $parsedRaw.PSObject.Properties['format_version'] -or -not $parsedRaw.PSObject.Properties['lists']) {
        throw 'Файл не похож на профиль Chroxy (отсутствуют format_version или lists).'
    }

    $parsed = Invoke-CoreProfileNormalize -RawJson $raw
    if ($null -eq $parsed -or -not $parsed.PSObject.Properties['lists']) {
        throw 'chroxy-core profile-normalize не вернул корректный профиль.'
    }

    $addedCount = 0
    $lists = $parsed.lists
    foreach ($key in @('direct', 'vpn', 'work', 'ai')) {
        if ($lists.PSObject.Properties[$key] -and $null -ne $lists.$key) {
            foreach ($item in $lists.$key) {
                try {
                    $r = Add-DomainToUserList -ListKey $key -RawInput ([string]$item) -FallbackListsDir $FallbackListsDir
                    if ($r.Added) { $addedCount++ }
                } catch {
                    $null = $_
                }
            }
        }
    }
    if ($lists.PSObject.Properties['apps'] -and $null -ne $lists.apps) {
        foreach ($app in $lists.apps) {
            try {
                $r = Add-AppToUserList -RawInput ([string]$app) -FallbackListsDir $FallbackListsDir
                if ($r.Added) { $addedCount++ }
            } catch {
                $null = $_
            }
        }
    }

    $outSettings = if ($parsed.PSObject.Properties['settings']) { $parsed.settings } else { $null }
    $isTpl = ($parsed.PSObject.Properties['is_template'] -and [bool]$parsed.is_template)
    return [PSCustomObject]@{
        AddedCount = $addedCount
        IsTemplate = $isTpl
        Settings   = $outSettings
    }
}
