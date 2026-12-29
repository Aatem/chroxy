# Установщик Chroxy для Windows 10/11 (запускать от администратора через Chroxy.bat или Install.bat)
param(
    [switch]$NonInteractive,
    [string]$SubUrl = '',
    [bool]$WorkEnabled = $false,
    [bool]$WorkAutoHost = $false,
    [string]$WorkHost = '',
    [string[]]$WorkPool = @(),
    [string]$WorkSubnet = '',
    [string]$WorkCheckHost = '',
    [string]$WorkUser = '',
    [string]$WorkPass = '',
    [switch]$KeepSavedPass,
    [bool]$AiDedicated = $false,
    [string]$AiNode = '',
    [string]$AiServicesJson = '',
    [bool]$AiKillSwitch = $false,
    [bool]$TrayEnabled = $true,
    [bool]$AdsBlock = $false,
    [bool]$GlobalVpn = $false,
    [switch]$SkipStatus
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'common.ps1')

if (-not (Test-IsAdministrator)) {
    throw 'Запустите установку от имени администратора.'
}

$sourceRoot = Split-Path -Parent $PSScriptRoot
Ensure-WinVpnDirectories
$null = Repair-ProcessTempEnv
Enable-TlsModern

Write-UiMessage '=== Установка / настройка Chroxy ===' 'Cyan'

$prevSettingsRaw = if (Test-Path -LiteralPath $script:SettingsPath) {
    [System.IO.File]::ReadAllText($script:SettingsPath, [System.Text.Encoding]::UTF8)
} else {
    $null
}

$arch = Get-ArchName
$sbMeta = $script:SingBoxDownloads[$arch]
$needSingBox = $true
if (Test-Path -LiteralPath $script:SingBoxExe) {
    try {
        $verOut = (& $script:SingBoxExe version 2>&1 | Out-String)
        if ($verOut -match [regex]::Escape($script:SingBoxVersion)) {
            $needSingBox = $false
        }
    } catch {
        $needSingBox = $true
    }
}
$needWintun = (-not (Test-Path -LiteralPath $script:WintunDll))

$bundleBinDir = Join-Path $sourceRoot "bundle\bin\$arch"
$bundleSingBox = Join-Path $bundleBinDir 'sing-box.exe'
$bundleWintun = Join-Path $bundleBinDir 'wintun.dll'
$bundleCore = Join-Path $bundleBinDir 'chroxy-core.exe'
if (-not (Test-Path -LiteralPath $bundleCore)) {
    $bundleCore = Join-Path $sourceRoot 'bundle\bin\amd64\chroxy-core.exe'
}
$bundleRulesDir = Join-Path $sourceRoot 'bundle\rules'

$needChroxyCore = (-not (Test-Path -LiteralPath $script:ChroxyCoreExe))
if ((-not $needChroxyCore) -and (Test-Path -LiteralPath $bundleCore)) {
    $srcCoreFull = [System.IO.Path]::GetFullPath($bundleCore)
    $dstCoreFull = [System.IO.Path]::GetFullPath($script:ChroxyCoreExe)
    if ($srcCoreFull -ine $dstCoreFull) {
        try {
            $srcHash = (Get-FileHash -LiteralPath $srcCoreFull -Algorithm SHA256).Hash
            $dstHash = (Get-FileHash -LiteralPath $dstCoreFull -Algorithm SHA256).Hash
            if ($srcHash -ne $dstHash) { $needChroxyCore = $true }
        } catch {
            $needChroxyCore = $true
        }
    }
}

function Copy-FileIfDifferent {
    param(
        [Parameter(Mandatory = $true)][string]$Source,
        [Parameter(Mandatory = $true)][string]$Destination,
        [switch]$Unblock,
        [switch]$SkipExisting
    )
    if ($SkipExisting -and (Test-Path -LiteralPath $Destination)) { return }
    $srcFull = [System.IO.Path]::GetFullPath($Source)
    $dstFull = [System.IO.Path]::GetFullPath($Destination)
    if ($srcFull -ine $dstFull) {
        Copy-Item -LiteralPath $srcFull -Destination $dstFull -Force
        if ($Unblock) {
            Unblock-File -LiteralPath $dstFull -ErrorAction SilentlyContinue
        }
    }
}

function Read-YesNoPrompt {
    param(
        [Parameter(Mandatory = $true)][string]$Question,
        [bool]$Default = $false
    )
    $defStr = if ($Default) { 'Д' } else { 'Н' }
    $ans = Read-Host "$Question [Д/Н, Enter — $defStr]"
    if ([string]::IsNullOrWhiteSpace($ans)) { return $Default }
    return ($ans.Trim() -match '^(y|yes|д|да|1)$')
}

function ConvertFrom-SecurePrompt {
    param([Parameter(Mandatory = $true)][System.Security.SecureString]$SecretValue)
    $bstr = [System.Runtime.InteropServices.Marshal]::SecureStringToBSTR($SecretValue)
    try {
        return [System.Runtime.InteropServices.Marshal]::PtrToStringAuto($bstr)
    } finally {
        [System.Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bstr)
    }
}

# 1. Останавливаем службы заранее только если требуется установка/обновление бинарников
Write-UiMessage '[1/6] Подготовка каталогов...'
if ($needSingBox -or $needWintun -or $needChroxyCore) {
    Stop-WatchdogProcess -StopTask
    Stop-SingBoxProcess
}

# 2. Копирование скриптов, утилит и начальных списков доменов (с защитой от перезаписи самого себя)
Write-UiMessage '[2/6] Копирование скриптов и списков доменов в C:\ProgramData\Chroxy...'
Get-ChildItem -LiteralPath $PSScriptRoot -Filter '*.ps1' | ForEach-Object {
    Copy-FileIfDifferent -Source $_.FullName -Destination (Join-Path $script:WinVpnScripts $_.Name) -Unblock
}

foreach ($doc in @('Chroxy.vbs', 'Chroxy.bat', 'Install.bat', 'Status.bat', 'Update.bat', 'Toggle.bat', 'Uninstall.bat', 'README.md')) {
    $srcFile = Join-Path $sourceRoot $doc
    if (Test-Path -LiteralPath $srcFile) {
        Copy-FileIfDifferent -Source $srcFile -Destination (Join-Path $script:WinVpnRoot $doc) -Unblock
    }
}

$srcAssets = Join-Path $sourceRoot 'assets'
if (Test-Path -LiteralPath $srcAssets) {
    Get-ChildItem -LiteralPath $srcAssets -File | ForEach-Object {
        Copy-FileIfDifferent -Source $_.FullName -Destination (Join-Path $script:WinVpnAssets $_.Name) -Unblock
    }
}

$srcLists = Join-Path $sourceRoot 'lists'
if (Test-Path -LiteralPath $srcLists) {
    Get-ChildItem -LiteralPath $srcLists -Filter '*.txt' | ForEach-Object {
        Copy-FileIfDifferent -Source $_.FullName -Destination (Join-Path $script:WinVpnLists $_.Name) -SkipExisting
    }
}

# 3. Скачивание и проверка SHA-256 бинарников sing-box, chroxy-core и wintun.dll
Write-UiMessage '[3/6] Проверка и загрузка sing-box, chroxy-core и wintun.dll...'

$tmpBase = Get-ChroxyTempRoot
$tmpDir = [System.IO.Path]::Combine($tmpBase, ('chroxy-setup-' + [System.Guid]::NewGuid().ToString('N')))
[void][System.IO.Directory]::CreateDirectory($tmpDir)

try {
    if ($needSingBox) {
        if (Test-Path -LiteralPath $bundleSingBox) {
            Write-UiMessage "  Устанавливаем sing-box ($arch) из офлайн-комплекта..."
            Copy-Item -LiteralPath $bundleSingBox -Destination $script:SingBoxExe -Force
        } else {
            Write-UiMessage "  Скачиваем sing-box v$($script:SingBoxVersion) ($arch)..."
            $sbZip = Join-Path $tmpDir 'sing-box.zip'
            Download-FileVerified -Url $sbMeta.Url -Destination $sbZip -ExpectedSha256 $sbMeta.Sha256 -TimeoutSec 120
            $sbExtract = Join-Path $tmpDir 'sb'
            Expand-Archive -LiteralPath $sbZip -DestinationPath $sbExtract -Force
            $exeFound = Get-ChildItem -Path $sbExtract -Recurse -Filter 'sing-box.exe' | Select-Object -First 1
            if (-not $exeFound) { throw 'В архиве sing-box не найден sing-box.exe' }
            Copy-Item -LiteralPath $exeFound.FullName -Destination $script:SingBoxExe -Force
        }
    } else {
        Write-UiMessage "  sing-box v$($script:SingBoxVersion) уже установлен."
    }

    if (-not $needWintun) {
        Write-UiMessage '  wintun.dll уже установлен.'
    } elseif (Test-Path -LiteralPath $bundleWintun) {
        Write-UiMessage "  Устанавливаем драйвер wintun ($arch) из офлайн-комплекта..."
        Copy-Item -LiteralPath $bundleWintun -Destination $script:WintunDll -Force
    } else {
        Write-UiMessage "  Скачиваем драйвер wintun 0.14.1 ($arch)..."
        $wtZip = Join-Path $tmpDir 'wintun.zip'
        Download-FileVerified -Url $script:WintunUrl -Destination $wtZip -ExpectedSha256 $script:WintunZipSha256 -TimeoutSec 90
        $wtExtract = Join-Path $tmpDir 'wt'
        Expand-Archive -LiteralPath $wtZip -DestinationPath $wtExtract -Force
        $dllPath = Join-Path $wtExtract "wintun\bin\$arch\wintun.dll"
        if (-not (Test-Path -LiteralPath $dllPath)) {
            $dllFound = Get-ChildItem -Path $wtExtract -Recurse -Filter 'wintun.dll' |
                Where-Object { $_.FullName -like "*\$arch\wintun.dll" } |
                Select-Object -First 1
            if ($dllFound) { $dllPath = $dllFound.FullName }
        }
        if (-not (Test-Path -LiteralPath $dllPath)) { throw "В архиве wintun не найден wintun.dll для $arch" }
        Copy-Item -LiteralPath $dllPath -Destination $script:WintunDll -Force
    }

    if (Test-Path -LiteralPath $bundleCore) {
        $srcCoreFull = [System.IO.Path]::GetFullPath($bundleCore)
        $dstCoreFull = [System.IO.Path]::GetFullPath($script:ChroxyCoreExe)
        if (($srcCoreFull -ine $dstCoreFull) -and $needChroxyCore) {
            Write-UiMessage '  Устанавливаем ядро chroxy-core.exe из комплекта...'
            Copy-Item -LiteralPath $srcCoreFull -Destination $dstCoreFull -Force
            Unblock-File -LiteralPath $dstCoreFull -ErrorAction SilentlyContinue
        } else {
            Write-UiMessage '  chroxy-core.exe уже актуален.'
        }
    } elseif (-not (Test-Path -LiteralPath $script:ChroxyCoreExe)) {
        throw 'Не найден обязательный компонент chroxy-core.exe (отсутствует в bundle\bin\amd64\ и в C:\ProgramData\Chroxy\bin\). Пересоберите установщик через just build-win.'
    }

    $copiedRulesCount = 0
    if (Test-Path -LiteralPath $bundleRulesDir) {
        Get-ChildItem -LiteralPath $bundleRulesDir -Filter '*.srs' -ErrorAction SilentlyContinue | ForEach-Object {
            $dstSrs = Join-Path $script:WinVpnRules $_.Name
            $shouldCopy = -not (Test-Path -LiteralPath $dstSrs)
            if (-not $shouldCopy) {
                $dstItem = Get-Item -LiteralPath $dstSrs
                if ($_.LastWriteTimeUtc -gt $dstItem.LastWriteTimeUtc) {
                    $shouldCopy = $true
                }
            }
            if ($shouldCopy) {
                Copy-Item -LiteralPath $_.FullName -Destination $dstSrs -Force
                $copiedRulesCount++
            }
        }
        if ($copiedRulesCount -gt 0) {
            Write-UiMessage "  Скопировано списков правил .srs из комплекта: $copiedRulesCount"
        }
    }
} finally {
    if ($tmpDir -and [System.IO.Directory]::Exists($tmpDir)) {
        try {
            [System.IO.Directory]::Delete($tmpDir, $true)
        } catch {
            Remove-Item -LiteralPath $tmpDir -Recurse -Force -ErrorAction SilentlyContinue
        }
    }
}

# 4. Параметры подключения (интерактивно или из GUI)
Write-UiMessage '[4/6] Проверка параметров подключения...' 'Cyan'

$prevSettings = Read-Settings
$prevSub = if ($prevSettings -and $prevSettings.sub_url) { [string]$prevSettings.sub_url } else { '' }
$prevCred = Load-WorkCredentials
$prevUser = if ($prevCred -and $prevCred.username) { [string]$prevCred.username } else { '' }

$prevHost = Get-WorkVpnHost -Settings $prevSettings
$prevWorkPool = @(Get-WorkVpnPool -Settings $prevSettings)
$prevWorkSubnet = Get-WorkVpnSubnet -Settings $prevSettings
$prevWorkCheckHost = Get-WorkVpnCheckHost -Settings $prevSettings
$prevWorkAutoHost = if ($prevSettings) { Get-WorkVpnAutoHost -Settings $prevSettings } else { $false }
$prevAiDedicated = ($prevSettings -and $prevSettings.PSObject.Properties['ai_dedicated_enabled'] -and [bool]$prevSettings.ai_dedicated_enabled)
$prevAiNode = if ($prevSettings -and $prevSettings.PSObject.Properties['ai_node']) { [string]$prevSettings.ai_node } else { '' }
$prevAiServices = if ($prevSettings -and $prevSettings.PSObject.Properties['ai_services']) { $prevSettings.ai_services } else { $null }
$prevAiKillSwitch = ($prevSettings -and $prevSettings.PSObject.Properties['ai_killswitch_enabled'] -and [bool]$prevSettings.ai_killswitch_enabled)
$prevEffectiveKsTargets = Get-EffectiveAiKillSwitchTargets -Settings $prevSettings
$prevAiKillSwitchEffective = [bool]$prevEffectiveKsTargets.Enabled
$prevTrayEnabled = if ($prevSettings -and $prevSettings.PSObject.Properties['tray_enabled'] -and $null -ne $prevSettings.tray_enabled) { [bool]$prevSettings.tray_enabled } else { $true }
$prevAdsBlock = ($prevSettings -and $prevSettings.PSObject.Properties['ads_block_enabled'] -and [bool]$prevSettings.ads_block_enabled)
$prevGlobalVpn = ($prevSettings -and $prevSettings.PSObject.Properties['global_vpn_mode'] -and [bool]$prevSettings.global_vpn_mode)

$finalSubUrl = ''
$finalWorkEnabled = $false
$finalWorkAutoHost = $prevWorkAutoHost
$finalWorkHost = $prevHost
$finalWorkPool = $prevWorkPool
$finalWorkSubnet = $prevWorkSubnet
$finalWorkCheckHost = $prevWorkCheckHost
$finalWorkUser = ''
$finalWorkPass = ''
$finalAiDedicated = $false
$finalAiNode = ''
$finalAiServices = $prevAiServices
$finalAiKillSwitch = $false
$finalTrayEnabled = $prevTrayEnabled
$finalAdsBlock = $prevAdsBlock
$finalGlobalVpn = $prevGlobalVpn

if ($NonInteractive) {
    $finalSubUrl = $SubUrl.Trim()
    if ($finalSubUrl -notmatch '^https?://\S+$') {
        throw 'Ссылка подписки должна начинаться с http:// или https:// и не содержать пробелов.'
    }
    $finalWorkEnabled = [bool]$WorkEnabled
    $finalWorkAutoHost = [bool]$WorkAutoHost
    $rawPoolInput = if ($WorkPool.Count -gt 0) { $WorkPool } else { $prevWorkPool }
    $finalWorkPool = @(Split-WorkHostPool -RawPool $rawPoolInput)
    $candSubnetRaw = if (-not [string]::IsNullOrWhiteSpace($WorkSubnet)) { $WorkSubnet } else { $prevWorkSubnet }
    $finalWorkSubnet = Format-Ipv4Cidr -Cidr $candSubnetRaw
    $candCheckRaw = if (-not [string]::IsNullOrWhiteSpace($WorkCheckHost)) { $WorkCheckHost } else { $prevWorkCheckHost }
    $candCheckNorm = Normalize-HostInput -Raw $candCheckRaw
    $finalWorkCheckHost = if (-not [string]::IsNullOrWhiteSpace($candCheckNorm) -and (Test-ValidHostOrIp -HostName $candCheckNorm)) { $candCheckNorm } else { '' }
    if ($finalWorkEnabled) {
        if ([string]::IsNullOrWhiteSpace($finalWorkSubnet)) {
            throw 'Укажите корректную IPv4-подсеть для дополнительного IKEv2 VPN (например, 10.10.0.0/16).'
        }
        $candHost = Normalize-HostInput -Raw $WorkHost
        if ($finalWorkAutoHost) {
            if ($finalWorkPool.Count -eq 0) {
                throw 'Для автоподбора укажите хотя бы один сервер в пуле IKEv2.'
            }
            if (Test-ValidHostOrIp -HostName $candHost) {
                $finalWorkHost = $candHost
            } elseif (-not (Test-ValidHostOrIp -HostName $finalWorkHost)) {
                $finalWorkHost = $finalWorkPool[0]
            }
        } else {
            $finalWorkHost = $candHost
            if (-not (Test-ValidHostOrIp -HostName $finalWorkHost)) {
                throw 'Укажите корректный адрес сервера дополнительного VPN (домен или IPv4).'
            }
        }
        $finalWorkUser = $WorkUser.Trim()
        if ([string]::IsNullOrWhiteSpace($finalWorkUser)) {
            throw 'Укажите логин рабочего VPN или снимите галочку рабочего VPN.'
        }
        if (-not [string]::IsNullOrEmpty($WorkPass)) {
            $finalWorkPass = $WorkPass
        } elseif ($KeepSavedPass -and $prevCred -and -not [string]::IsNullOrEmpty($prevCred.password)) {
            $finalWorkPass = [string]$prevCred.password
        } else {
            throw 'Укажите пароль рабочего VPN.'
        }
    }
    $finalAiDedicated = [bool]$AiDedicated
    $finalAiNode = $AiNode.Trim()
    $finalAiServices = $null
    if (-not [string]::IsNullOrWhiteSpace($AiServicesJson)) {
        $parsedSvcs = $AiServicesJson | ConvertFrom-Json
        $svcOut = [ordered]@{}
        foreach ($svc in $script:AiServices) {
            $p = $parsedSvcs.PSObject.Properties[$svc.Id]
            if ($null -eq $p -or $null -eq $p.Value) { continue }
            $inCfg = $p.Value
            $isAuto = if ($inCfg.PSObject.Properties['auto']) { [bool]$inCfg.auto } else { $true }
            $rawNode = if ($inCfg.PSObject.Properties['node']) { ([string]$inCfg.node).Trim() } else { '' }
            $ksVal = if ($inCfg.PSObject.Properties['killswitch'] -and $null -ne $inCfg.killswitch) { [bool]$inCfg.killswitch } else { $false }
            if ($finalAiDedicated -and -not $isAuto -and [string]::IsNullOrWhiteSpace($rawNode)) {
                if ($null -ne $prevAiServices -and $prevAiServices.PSObject.Properties[$svc.Id] -and -not [string]::IsNullOrWhiteSpace([string]$prevAiServices.($svc.Id).node)) {
                    $rawNode = [string]$prevAiServices.($svc.Id).node
                } else {
                    throw "Для $($svc.Label) снят автовыбор — укажите узел из подписки или прямую ссылку."
                }
            }
            $svcOut[$svc.Id] = [ordered]@{
                auto       = $isAuto
                node       = $rawNode
                killswitch = $ksVal
            }
        }
        $finalAiServices = $svcOut
    } elseif ($finalAiDedicated -and [string]::IsNullOrWhiteSpace($finalAiNode)) {
        throw 'Укажите ссылку или название отдельного узла для ИИ-трафика.'
    }
    $finalAiKillSwitch = [bool]$AiKillSwitch
    $finalTrayEnabled = [bool]$TrayEnabled
    $finalAdsBlock = [bool]$AdsBlock
    $finalGlobalVpn = [bool]$GlobalVpn
} else {
    while ($true) {
        if ($prevSub) {
            $inSub = Read-Host 'Вставьте ссылку подписки VPN (Enter — оставить прежнюю)'
            if ([string]::IsNullOrWhiteSpace($inSub)) { $finalSubUrl = $prevSub } else { $finalSubUrl = $inSub.Trim() }
        } else {
            $inSub = Read-Host 'Вставьте ссылку подписки VPN (http:// или https://)'
            $finalSubUrl = $inSub.Trim()
        }
        if ($finalSubUrl -match '^https?://\S+$') { break }
        Write-UiMessage 'Ссылка должна начинаться с http:// или https:// и не содержать пробелов.' 'Yellow'
    }

    if ($prevUser) {
        $inUser = Read-Host "Логин дополнительного IKEv2 VPN (Enter — оставить '$prevUser', '-' — отключить)"
        if ($inUser -eq '-') {
            $finalWorkEnabled = $false
        } elseif ([string]::IsNullOrWhiteSpace($inUser)) {
            $finalWorkEnabled = $true
            $finalWorkUser = $prevUser
        } else {
            $finalWorkEnabled = $true
            $finalWorkUser = $inUser.Trim()
        }
    } else {
        $inUser = Read-Host 'Логин дополнительного IKEv2 VPN (Enter — пропустить)'
        if (-not [string]::IsNullOrWhiteSpace($inUser)) {
            $finalWorkEnabled = $true
            $finalWorkUser = $inUser.Trim()
        }
    }

    if ($finalWorkEnabled) {
        while ($true) {
            $subPrompt = if ($prevWorkSubnet) { "IPv4-подсеть split-tunnel (Enter — оставить '$prevWorkSubnet', например 10.10.0.0/16)" } else { 'IPv4-подсеть split-tunnel (например, 10.10.0.0/16)' }
            $inSub = Read-Host $subPrompt
            $candSub = if ([string]::IsNullOrWhiteSpace($inSub)) { $prevWorkSubnet } else { $inSub }
            $normSub = Format-Ipv4Cidr -Cidr $candSub
            if (-not [string]::IsNullOrWhiteSpace($normSub)) {
                $finalWorkSubnet = $normSub
                break
            }
            Write-UiMessage 'Некорректная подсеть IPv4 (нужен формат CIDR, например 10.10.0.0/16).' 'Yellow'
        }

        $prevPoolStr = $prevWorkPool -join ', '
        $inPool = Read-Host "Пул серверов IKEv2 через запятую (необязательно, Enter — оставить '$prevPoolStr')"
        if (-not [string]::IsNullOrWhiteSpace($inPool)) {
            $finalWorkPool = @(Split-WorkHostPool -RawPool $inPool)
        }

        $finalWorkAutoHost = if ($finalWorkPool.Count -gt 0) {
            Read-YesNoPrompt -Question 'Автоподбор лучшего сервера из пула?' -Default $prevWorkAutoHost
        } else {
            $false
        }
        if (-not $finalWorkAutoHost) {
            while ($true) {
                $inHost = Read-Host "Адрес сервера IKEv2 (Enter — оставить '$prevHost')"
                $candHost = if ([string]::IsNullOrWhiteSpace($inHost)) { $prevHost } else { Normalize-HostInput -Raw $inHost }
                if (Test-ValidHostOrIp -HostName $candHost) {
                    $finalWorkHost = $candHost
                    break
                }
                Write-UiMessage 'Некорректный адрес сервера (нужен домен, например vpn.example.com, или IPv4).' 'Yellow'
            }
        }

        $inCheck = Read-Host "Внутренний хост для проверки доступности (необязательно, Enter — оставить '$prevWorkCheckHost')"
        if (-not [string]::IsNullOrWhiteSpace($inCheck)) {
            $chkNorm = Normalize-HostInput -Raw $inCheck
            if (Test-ValidHostOrIp -HostName $chkNorm) {
                $finalWorkCheckHost = $chkNorm
            }
        }

        if ($prevCred -and $finalWorkUser -eq $prevUser -and $prevCred.password) {
            $secPass = Read-Host 'Пароль рабочего VPN (Enter — оставить прежний)' -AsSecureString
            if ($secPass.Length -eq 0) {
                $finalWorkPass = $prevCred.password
            } else {
                $finalWorkPass = ConvertFrom-SecurePrompt -SecretValue $secPass
            }
        } else {
            while ($true) {
                $secPass = Read-Host 'Пароль рабочего VPN' -AsSecureString
                if ($secPass.Length -gt 0) {
                    $finalWorkPass = ConvertFrom-SecurePrompt -SecretValue $secPass
                    break
                }
                Write-UiMessage 'Пароль не может быть пустым.' 'Yellow'
            }
        }
    }

    $finalAiDedicated = Read-YesNoPrompt -Question 'Использовать отдельный стабильный узел для ИИ?' -Default $prevAiDedicated
    if ($finalAiDedicated) {
        $hasPrevAiSvcs = ($null -ne $prevAiServices)
        while ($true) {
            $promptNode = if ($prevAiNode -or $hasPrevAiSvcs) { 'Ссылка узла или имя из подписки для ИИ (Enter — оставить прежние настройки ИИ)' } else { 'Ссылка узла (vless://...) или название узла из подписки для ИИ' }
            $inAiNode = Read-Host $promptNode
            if ([string]::IsNullOrWhiteSpace($inAiNode)) {
                $finalAiNode = $prevAiNode
                if (-not [string]::IsNullOrWhiteSpace($finalAiNode) -or $hasPrevAiSvcs) { break }
            } else {
                $finalAiNode = $inAiNode.Trim()
                break
            }
            Write-UiMessage 'Узел для ИИ не может быть пустым.' 'Yellow'
        }
    }

    $finalAiKillSwitch = Read-YesNoPrompt -Question 'Блокировать ИИ-трафик при падении или обходе узла (Kill-Switch)?' -Default $prevAiKillSwitch
    $finalAdsBlock = Read-YesNoPrompt -Question 'Включить блокировку рекламы (ads.srs)?' -Default $prevAdsBlock
}

$clashSecret = if ($prevSettings -and $prevSettings.clash_secret) { [string]$prevSettings.clash_secret } else { New-RandomSecretHex }
$strictRoute = if ($prevSettings -and $prevSettings.PSObject.Properties['strict_route'] -and $null -ne $prevSettings.strict_route) { [bool]$prevSettings.strict_route } else { $false }
$incRegex = if ($prevSettings -and $prevSettings.PSObject.Properties['include_node_regex']) { [string]$prevSettings.include_node_regex } else { '' }
$excRegex = if ($prevSettings -and $prevSettings.PSObject.Properties['exclude_node_regex']) { [string]$prevSettings.exclude_node_regex } else { '' }

$settingsObj = [ordered]@{
    sub_url               = $finalSubUrl
    work_vpn_enabled      = $finalWorkEnabled
    work_vpn_auto_host    = $finalWorkAutoHost
    work_vpn_host         = $finalWorkHost
    work_vpn_pool         = @($finalWorkPool)
    work_vpn_subnet       = $finalWorkSubnet
    work_vpn_check_host   = $finalWorkCheckHost
    ai_dedicated_enabled  = $finalAiDedicated
    ai_node               = $finalAiNode
    ai_services           = $finalAiServices
    ai_killswitch_enabled = $finalAiKillSwitch
    tray_enabled          = $finalTrayEnabled
    ads_block_enabled     = $finalAdsBlock
    global_vpn_mode       = $finalGlobalVpn
    clash_secret          = $clashSecret
    strict_route          = $strictRoute
    include_node_regex    = $incRegex
    exclude_node_regex    = $excRegex
}
# 5. Применение настроек с автоматическим откатом при ошибке
Write-UiMessage '[5/6] Настройка подключений и сборка конфигурации...' 'Cyan'

try {
    Save-Settings -SettingsObject $settingsObj

    if ($finalWorkEnabled) {
        if ($finalWorkAutoHost) {
            Write-UiMessage 'Подбираем лучший сервер дополнительного VPN из пула...' 'Cyan'
            $pick = Select-BestWorkVpnHost -Candidates $finalWorkPool
            $tryHosts = New-Object 'System.Collections.Generic.List[string]'
            $trySeen = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::OrdinalIgnoreCase)
            if ($pick -and $pick.Ranked -and $pick.Ranked.Count -gt 0) {
                $aliveSummary = ($pick.Ranked | ForEach-Object { "$($_.Host) ($($_.RttMs) мс)" }) -join ', '
                Write-UiMessage "  Доступные серверы IKEv2: $aliveSummary" 'Gray'
                foreach ($r in ($pick.Ranked | Select-Object -First 3)) {
                    if ($trySeen.Add($r.Host)) { [void]$tryHosts.Add($r.Host) }
                }
            }
            if ($tryHosts.Count -eq 0) {
                $fbHost = if (Test-ValidHostOrIp -HostName $finalWorkHost) { $finalWorkHost } elseif ($finalWorkPool.Count -gt 0) { $finalWorkPool[0] } else { '' }
                if ([string]::IsNullOrWhiteSpace($fbHost)) {
                    throw 'Ни один сервер пула не ответил и запасной сервер не задан.'
                }
                [void]$tryHosts.Add($fbHost)
                Write-UiMessage "  Ни один сервер пула не ответил на UDP 500 — пробуем запасной адрес $fbHost." 'Yellow'
            }

            $connectedHost = $null
            $lastErr = $null
            foreach ($candHost in $tryHosts) {
                try {
                    & (Join-Path $script:WinVpnScripts 'setup-ikev2.ps1') `
                        -Username $finalWorkUser `
                        -Password $finalWorkPass `
                        -ConnectionName $script:WorkVpnName `
                        -ServerAddress $candHost `
                        -Subnet $finalWorkSubnet
                    $connectedHost = $candHost
                    break
                } catch {
                    $errMsg = Format-HumanError $_.Exception.Message
                    if ($errMsg -match 'код 691|\b691\b') {
                        throw
                    }
                    $lastErr = $_
                    Write-UiMessage "  Не удалось подключиться к ${candHost}: $errMsg" 'Yellow'
                }
            }
            if ([string]::IsNullOrWhiteSpace($connectedHost)) {
                if ($null -ne $lastErr) { throw $lastErr }
                throw 'Не удалось подключиться ни к одному серверу дополнительного VPN из пула.'
            }
            $finalWorkHost = $connectedHost
            $settingsObj['work_vpn_host'] = $finalWorkHost
            Save-Settings -SettingsObject $settingsObj
        } else {
            & (Join-Path $script:WinVpnScripts 'setup-ikev2.ps1') `
                -Username $finalWorkUser `
                -Password $finalWorkPass `
                -ConnectionName $script:WorkVpnName `
                -ServerAddress $finalWorkHost `
                -Subnet $finalWorkSubnet
        }
    }

    $allBundledRulesPresent = $true
    foreach ($rTag in $script:RuleSetSources.Keys) {
        if (-not (Test-Path -LiteralPath (Join-Path $script:WinVpnRules "$rTag.srs"))) {
            $allBundledRulesPresent = $false
            break
        }
    }
    if ($allBundledRulesPresent -and ($copiedRulesCount -gt 0 -or (Test-Path -LiteralPath $bundleRulesDir))) {
        $buildResult = & (Join-Path $script:WinVpnScripts 'build-config.ps1') -SkipRulesDownload
    } else {
        $buildResult = & (Join-Path $script:WinVpnScripts 'build-config.ps1')
    }
    $aiNote = if ($buildResult.AiTarget -and $buildResult.AiTarget -ne 'VPN') { "ИИ: $($buildResult.AiNodeName)" } else { 'ИИ: общий VPN' }
    Write-UiMessage ("  Конфиг sing-box готов: узлов $($buildResult.TotalNodes), в автовыборе $($buildResult.AutoNodes), $aiNote.") 'Green'

    if (-not $finalWorkEnabled -and (Test-Path -LiteralPath $script:WorkCredPath)) {
        Disconnect-WorkVpn
        Remove-Item -LiteralPath $script:WorkCredPath -Force -ErrorAction SilentlyContinue
    }

    $effKsTargets = Get-EffectiveAiKillSwitchTargets -Settings ($settingsObj | ConvertTo-Json -Depth 10 | ConvertFrom-Json)
    if ($effKsTargets.Enabled) {
        & (Join-Path $script:WinVpnScripts 'setup-ai-lock.ps1') -Enable
    } else {
        & (Join-Path $script:WinVpnScripts 'setup-ai-lock.ps1') -Disable
    }
} catch {
    if ($null -ne $prevSettingsRaw) {
        Write-UiMessage 'Возникла ошибка — возвращаем прежние настройки...' 'Yellow'
        try {
            Write-Utf8NoBom -Path $script:SettingsPath -Content $prevSettingsRaw
            Protect-SecretFile -Path $script:SettingsPath
            if ($prevAiKillSwitchEffective) {
                & (Join-Path $script:WinVpnScripts 'setup-ai-lock.ps1') -Enable
            } else {
                & (Join-Path $script:WinVpnScripts 'setup-ai-lock.ps1') -Disable
            }
        } catch { $null = $_ }
    }
    throw
}

if (Test-Path -LiteralPath $script:PausedFlagPath) {
    Remove-Item -LiteralPath $script:PausedFlagPath -Force -ErrorAction SilentlyContinue
}

# 6. Регистрация задач в Планировщике Windows (тихий запуск от SYSTEM) и ярлыков
Write-UiMessage '[6/6] Регистрация фоновых задач и запуск службы...'

$principal = New-ScheduledTaskPrincipal -UserId 'NT AUTHORITY\SYSTEM' -LogonType ServiceAccount -RunLevel Highest

$wdAction = New-ScheduledTaskAction `
    -Execute 'powershell.exe' `
    -Argument "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$(Join-Path $script:WinVpnScripts 'watchdog.ps1')`""
$wdTrigger = New-ScheduledTaskTrigger -AtStartup
$wdSettings = New-ScheduledTaskSettingsSet `
    -AllowStartIfOnBatteries `
    -DontStopIfGoingOnBatteries `
    -StartWhenAvailable `
    -ExecutionTimeLimit ([TimeSpan]::Zero) `
    -RestartCount 999 `
    -RestartInterval (New-TimeSpan -Minutes 1) `
    -MultipleInstances IgnoreNew

# Cleanup legacy WinVPN scheduled tasks if upgrading in-place
foreach ($oldTask in @('WinVPN-Watchdog', 'WinVPN-Update')) {
    $ot = Get-ScheduledTask -TaskName $oldTask -ErrorAction SilentlyContinue
    if ($ot) {
        Stop-ScheduledTask -TaskName $oldTask -ErrorAction SilentlyContinue
        Unregister-ScheduledTask -TaskName $oldTask -Confirm:$false -ErrorAction SilentlyContinue
    }
}
Remove-ItemProperty -Path $script:TrayRunRegPath -Name 'WinVPN-Tray' -ErrorAction SilentlyContinue

Register-ScheduledTask `
    -TaskName $script:WatchdogTaskName `
    -Action $wdAction `
    -Trigger $wdTrigger `
    -Principal $principal `
    -Settings $wdSettings `
    -Description 'Chroxy: фоновое поддержание туннеля sing-box и рабочего IKEv2' `
    -Force | Out-Null

$updAction = New-ScheduledTaskAction `
    -Execute 'powershell.exe' `
    -Argument "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$(Join-Path $script:WinVpnScripts 'update.ps1')`""
$updTrigger = New-ScheduledTaskTrigger -Daily -At '04:00'
$updSettings = New-ScheduledTaskSettingsSet `
    -AllowStartIfOnBatteries `
    -DontStopIfGoingOnBatteries `
    -StartWhenAvailable `
    -ExecutionTimeLimit (New-TimeSpan -Minutes 10) `
    -MultipleInstances IgnoreNew

Register-ScheduledTask `
    -TaskName $script:UpdateTaskName `
    -Action $updAction `
    -Trigger $updTrigger `
    -Principal $principal `
    -Settings $updSettings `
    -Description 'Chroxy: ежедневное обновление подписки и списков доменов' `
    -Force | Out-Null

try {
    New-WinVpnDesktopShortcut
} catch {
    Write-UiMessage ("  Предупреждение: не удалось создать ярлыки: " + (Format-HumanError $_.Exception.Message)) 'Yellow'
}

try {
    Set-TrayAutostart -Enabled $finalTrayEnabled
    if ($finalTrayEnabled) {
        $trayRunning = Get-CimInstance Win32_Process -Filter "Name = 'powershell.exe'" -ErrorAction SilentlyContinue |
            Where-Object { $_.CommandLine -like '*tray.ps1*' }
        if (-not $trayRunning) {
            $psExe = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
            $trayScript = Join-Path $script:WinVpnScripts 'tray.ps1'
            if (Test-Path -LiteralPath $trayScript) {
                Start-Process -FilePath $psExe -ArgumentList @('-STA', '-NoProfile', '-ExecutionPolicy', 'Bypass', '-WindowStyle', 'Hidden', '-File', "`"$trayScript`"") -WindowStyle Hidden | Out-Null
            }
        }
    } else {
        Stop-TrayProcess
    }
} catch {
    Write-UiMessage ("  Предупреждение по значку в трее: " + (Format-HumanError $_.Exception.Message)) 'Yellow'
}

# Перезапускаем фонового сторожа, чтобы подхватились свежие скрипты и новый конфиг
Stop-WatchdogProcess -StopTask
Stop-SingBoxProcess

Start-ScheduledTask -TaskName $script:WatchdogTaskName
Write-UiMessage 'Ожидаем запуск туннелей (6 секунд)...'
Start-Sleep -Seconds 6

if (-not $SkipStatus) {
    Write-UiMessage ''
    & (Join-Path $script:WinVpnScripts 'status.ps1')
}

Write-UiMessage 'Готово! Настройки применены, окно можно закрыть — Chroxy работает в фоне сам.' 'Green'
