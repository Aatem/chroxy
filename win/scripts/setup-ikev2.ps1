# Настройка встроенного Windows IKEv2 VPN (Chroxy-Work) в режиме split-tunneling для заданной подсети
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingPlainTextForPassword', '', Justification = 'Win32 EAPHost/RasDial requires plain password string from DPAPI/GUI installer.')]
param(
    [Parameter(Mandatory = $true)][string]$Username,
    [Parameter(Mandatory = $true)][string]$Password,
    [string]$ConnectionName = 'Chroxy-Work',
    [Parameter(Mandatory = $true)][string]$ServerAddress,
    [Parameter(Mandatory = $true)][string]$Subnet
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'common.ps1')

function Set-PbkSectionOptions {
    param(
        [Parameter(Mandatory = $true)][string]$PbkPath,
        [Parameter(Mandatory = $true)][string]$SectionName,
        [Parameter(Mandatory = $true)][hashtable]$Options
    )
    if (-not (Test-Path -LiteralPath $PbkPath)) {
        throw "Файл телефонной книги VPN не найден: $PbkPath"
    }
    $lines = [System.IO.File]::ReadAllLines($PbkPath, [System.Text.Encoding]::Default)
    $out = New-Object 'System.Collections.Generic.List[string]'
    $inTarget = $false
    $foundSection = $false
    $writtenKeys = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::OrdinalIgnoreCase)

    foreach ($line in $lines) {
        if ($line -match '^\[(.+)\]\s*$') {
            if ($inTarget) {
                foreach ($k in $Options.Keys) {
                    if (-not $writtenKeys.Contains($k)) {
                        [void]$out.Add("$k=$($Options[$k])")
                    }
                }
                $inTarget = $false
            }
            if ($Matches[1] -eq $SectionName) {
                $inTarget = $true
                $foundSection = $true
            }
            [void]$out.Add($line)
            continue
        }

        if ($inTarget -and $line -match '^([^=]+)=(.*)$') {
            $key = $Matches[1].Trim()
            if ($Options.ContainsKey($key)) {
                [void]$out.Add("$key=$($Options[$key])")
                [void]$writtenKeys.Add($key)
                continue
            }
        }
        [void]$out.Add($line)
    }

    if ($inTarget) {
        foreach ($k in $Options.Keys) {
            if (-not $writtenKeys.Contains($k)) {
                [void]$out.Add("$k=$($Options[$k])")
            }
        }
    }

    if (-not $foundSection) {
        throw "Секция [$SectionName] не найдена в $PbkPath"
    }

    [System.IO.File]::WriteAllLines($PbkPath, $out.ToArray(), [System.Text.Encoding]::Default)
}

Ensure-WinVpnDirectories

# Отключить и пересоздать системное подключение (для всех пользователей / SYSTEM)
Disconnect-WorkVpn -ConnectionName $ConnectionName
$existing = Get-VpnConnection -Name $ConnectionName -AllUserConnection -ErrorAction SilentlyContinue
if ($existing) {
    Remove-VpnConnection -Name $ConnectionName -AllUserConnection -Force -ErrorAction SilentlyContinue
    Start-Sleep -Milliseconds 300
}

[xml]$eapXml = Get-WorkVpnEapConfigXml

Add-VpnConnection `
    -Name $ConnectionName `
    -ServerAddress $ServerAddress `
    -TunnelType Ikev2 `
    -EncryptionLevel Required `
    -AuthenticationMethod Eap `
    -EapConfigXmlStream $eapXml `
    -SplitTunneling `
    -AllUserConnection `
    -RememberCredential:$true `
    -Force

# Добавляем split-tunnel маршрут для заданной подсети
Add-VpnConnectionRoute `
    -ConnectionName $ConnectionName `
    -DestinationPrefix $Subnet `
    -AllUserConnection `
    -ErrorAction Stop | Out-Null

# Отключаем классовый маршрут (иначе Windows пустит в VPN всю 10.0.0.0/8) и ставим split-tunnel флаги в rasphone.pbk
$pbk = Get-PbkPath
Set-PbkSectionOptions -PbkPath $pbk -SectionName $ConnectionName -Options @{
    'DisableClassBasedDefaultRoute' = '1'
    'IpPrioritizeRemote'            = '0'
    'UseRasCredentials'             = '1'
    'CacheCredentials'              = '1'
    'PreviewUserPw'                 = '0'
    'PreviewDomain'                 = '0'
}

# Сохраняем учётные данные локально в зашифрованном виде (DPAPI LocalMachine)
Save-WorkCredentials -Username $Username -Password $Password

# Проверяем подключение (если Windows отклоняет шифрование 13868 — подбираем политику как на strongSwan)
Write-UiMessage "Проверка подключения $ConnectionName к $ServerAddress..." 'Cyan'
$dialRes = Connect-WorkVpn -ConnectionName $ConnectionName -Username $Username -Password $Password -PhonebookPath $pbk -Subnet $Subnet
$rasCode = [int]$dialRes.ExitCode
$rasOut = [string]$dialRes.Output

if ($rasCode -ne 0) {
    $rasText = ($rasOut | Out-String)
    if ($rasText -match '13868|policy|политик') {
        Write-UiMessage 'Пробуем альтернативные параметры шифрования IKEv2...' 'Yellow'
        Set-VpnConnectionIPsecConfiguration `
            -ConnectionName $ConnectionName `
            -EncryptionMethod AES256 `
            -IntegrityCheckMethod SHA256 `
            -DHGroup Group14 `
            -CipherTransformConstants AES256 `
            -AuthenticationTransformConstants SHA256128 `
            -PfsGroup None `
            -Force
        $dialRes = Connect-WorkVpn -ConnectionName $ConnectionName -Username $Username -Password $Password -PhonebookPath $pbk -Subnet $Subnet
        $rasCode = [int]$dialRes.ExitCode
        $rasOut = [string]$dialRes.Output
    }
}

if ($rasCode -ne 0) {
    $errMsg = ($rasOut | Out-String).Trim()
    Write-WinVpnLog -Message "Ошибка тестового подключения $ConnectionName (код $rasCode): $errMsg"
    throw "Не удалось подключиться к рабочему VPN ($ConnectionName), код $rasCode. Проверьте логин, пароль и доступность $ServerAddress.`n$errMsg"
}

Write-WinVpnLog -Message "Рабочий IKEv2 ($ConnectionName) настроен и успешно прошёл проверку."
Write-UiMessage "Дополнительный VPN $ConnectionName успешно подключён (маршрут $Subnet)." 'Green'
