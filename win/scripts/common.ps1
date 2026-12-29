# Общие константы и вспомогательные функции Chroxy (PowerShell 5.1)
. (Join-Path $PSScriptRoot 'generated-spec.ps1')

$script:WinVpnRoot = 'C:\ProgramData\Chroxy'
$script:WinVpnBin = [System.IO.Path]::Combine($script:WinVpnRoot, 'bin')
$script:WinVpnScripts = [System.IO.Path]::Combine($script:WinVpnRoot, 'scripts')
$script:WinVpnLists = [System.IO.Path]::Combine($script:WinVpnRoot, 'lists')
$script:WinVpnRules = [System.IO.Path]::Combine($script:WinVpnRoot, 'rules')
$script:WinVpnLogs = [System.IO.Path]::Combine($script:WinVpnRoot, 'logs')
$script:WinVpnAssets = [System.IO.Path]::Combine($script:WinVpnRoot, 'assets')

$script:SettingsPath = [System.IO.Path]::Combine($script:WinVpnRoot, 'settings.json')
$script:WorkCredPath = [System.IO.Path]::Combine($script:WinVpnRoot, 'work-cred.dat')
$script:SingBoxConfigPath = [System.IO.Path]::Combine($script:WinVpnRoot, 'sing-box.json')
$script:SubCachePath = [System.IO.Path]::Combine($script:WinVpnRoot, 'sub-cache.txt')
$script:PausedFlagPath = [System.IO.Path]::Combine($script:WinVpnRoot, 'paused')
$script:ReloadFlagPath = [System.IO.Path]::Combine($script:WinVpnRoot, 'reload')
$script:ConflictFlagPath = [System.IO.Path]::Combine($script:WinVpnRoot, 'conflict')
$script:PublicStatusPath = [System.IO.Path]::Combine($script:WinVpnRoot, 'status-public.json')
$script:PublicNotifyPath = [System.IO.Path]::Combine($script:WinVpnRoot, 'notify-public.json')
$script:TrayRunRegPath = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Run'
$script:TrayRunValueName = 'Chroxy-Tray'

$script:SingBoxExe = [System.IO.Path]::Combine($script:WinVpnBin, 'sing-box.exe')
$script:WintunDll = [System.IO.Path]::Combine($script:WinVpnBin, 'wintun.dll')
$script:ChroxyCoreExe = [System.IO.Path]::Combine($script:WinVpnBin, 'chroxy-core.exe')

$script:WorkVpnName = 'Chroxy-Work'
$script:TunInterfaceName = 'chroxy-tun'
$script:ClashListen = '127.0.0.1:9090'

$script:WatchdogTaskName = 'Chroxy-Watchdog'
$script:UpdateTaskName = 'Chroxy-Update'

$commonDesktopDir = [Environment]::GetFolderPath('CommonDesktopDirectory')
$commonProgramsDir = [Environment]::GetFolderPath('CommonPrograms')
$script:DesktopShortcutPath = if (-not [string]::IsNullOrWhiteSpace($commonDesktopDir)) { Join-Path $commonDesktopDir 'Chroxy.lnk' } else { '' }
$script:StartMenuShortcutPath = if (-not [string]::IsNullOrWhiteSpace($commonProgramsDir)) { Join-Path $commonProgramsDir 'Chroxy.lnk' } else { '' }

$script:AiDnsListen = '127.0.0.199'
$script:AiLockTag = 'Chroxy-AI-Lock'

$script:DpapiEntropy = [System.Text.Encoding]::UTF8.GetBytes('Chroxy-WorkCred-v1')

function Enable-TlsModern {
    $global:ProgressPreference = 'SilentlyContinue'
    $protocols = [System.Net.SecurityProtocolType]::Tls12
    try {
        $tls13 = [Enum]::Parse([System.Net.SecurityProtocolType], 'Tls13')
        $protocols = $protocols -bor $tls13
    } catch {
        $null = $_
    }
    [System.Net.ServicePointManager]::SecurityProtocol = $protocols
}

function Test-IsAdministrator {
    $identity = [System.Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = New-Object System.Security.Principal.WindowsPrincipal($identity)
    return $principal.IsInRole([System.Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Ensure-WinVpnDirectories {
    foreach ($dir in @($script:WinVpnRoot, $script:WinVpnBin, $script:WinVpnScripts, $script:WinVpnLists, $script:WinVpnRules, $script:WinVpnLogs, $script:WinVpnAssets)) {
        if (-not [System.IO.Directory]::Exists($dir)) {
            [void][System.IO.Directory]::CreateDirectory($dir)
        }
    }
}

function Test-WritableDirectory {
    param([AllowNull()][string]$Path)
    if ([string]::IsNullOrWhiteSpace($Path)) { return $false }
    $probe = [System.IO.Path]::Combine($Path, ('.chroxy-write-test-' + [System.Guid]::NewGuid().ToString('N')))
    try {
        [void][System.IO.Directory]::CreateDirectory($Path)
        [System.IO.File]::WriteAllText($probe, '')
        [System.IO.File]::Delete($probe)
        return $true
    } catch {
        try {
            if ([System.IO.File]::Exists($probe)) {
                [System.IO.File]::Delete($probe)
            }
        } catch {
            $null = $_
        }
        return $false
    }
}

function Get-ChroxyTempRoot {
    $isWin = ([System.IO.Path]::DirectorySeparatorChar -eq '\')
    $candidates = New-Object 'System.Collections.Generic.List[string]'

    if (-not [string]::IsNullOrWhiteSpace($script:WinVpnRoot) -and ($isWin -or ($script:WinVpnRoot -notmatch '^[A-Za-z]:\\'))) {
        [void]$candidates.Add([System.IO.Path]::Combine($script:WinVpnRoot, 'tmp'))
    }

    if ($isWin) {
        if (-not [string]::IsNullOrWhiteSpace($env:SystemRoot)) {
            [void]$candidates.Add([System.IO.Path]::Combine($env:SystemRoot, 'Temp'))
        }
        try {
            $localAppData = [Environment]::GetFolderPath('LocalApplicationData')
            if (-not [string]::IsNullOrWhiteSpace($localAppData)) {
                [void]$candidates.Add([System.IO.Path]::Combine($localAppData, 'Temp'))
            }
        } catch {
            $null = $_
        }
    }

    try {
        $sysTmp = [System.IO.Path]::GetTempPath()
        if (-not [string]::IsNullOrWhiteSpace($sysTmp)) {
            [void]$candidates.Add($sysTmp.TrimEnd('\', '/'))
        }
    } catch {
        $null = $_
    }

    foreach ($cand in $candidates) {
        if (Test-WritableDirectory -Path $cand) {
            return $cand
        }
    }

    throw 'Не удалось найти доступный для записи временный каталог.'
}

function Repair-ProcessTempEnv {
    if ([System.IO.Path]::DirectorySeparatorChar -ne '\') { return $null }

    $tempVal = [string]$env:TEMP
    $tmpVal = [string]$env:TMP
    $tempBad = [string]::IsNullOrWhiteSpace($tempVal) -or ($tempVal -like '*~*') -or (-not [System.IO.Directory]::Exists($tempVal))
    $tmpBad = [string]::IsNullOrWhiteSpace($tmpVal) -or ($tmpVal -like '*~*') -or (-not [System.IO.Directory]::Exists($tmpVal))

    if (-not $tempBad -and -not $tmpBad) {
        return $tempVal
    }

    $safeTemp = Get-ChroxyTempRoot
    $env:TEMP = $safeTemp
    $env:TMP = $safeTemp
    return $safeTemp
}

function Write-Utf8NoBom {
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [Parameter(Mandatory = $true)][AllowEmptyString()][string]$Content
    )
    $parent = [System.IO.Path]::GetDirectoryName($Path)
    if ($parent -and -not [System.IO.Directory]::Exists($parent)) {
        [void][System.IO.Directory]::CreateDirectory($parent)
    }
    $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
    [System.IO.File]::WriteAllText($Path, $Content, $utf8NoBom)
}

function Protect-SecretFile {
    param([Parameter(Mandatory = $true)][string]$Path)
    if (-not (Test-Path -LiteralPath $Path)) { return }
    # SID S-1-5-18 = SYSTEM, S-1-5-32-544 = Administrators (не зависит от языка Windows)
    $null = & icacls $Path /inheritance:r /grant:r '*S-1-5-18:(F)' '*S-1-5-32-544:(F)' 2>&1
}

function Write-WinVpnLog {
    param(
        [Parameter(Mandatory = $true)][string]$Message,
        [string]$LogName = 'chroxy.log'
    )
    try {
        if (-not (Test-Path -LiteralPath $script:WinVpnLogs)) {
            New-Item -ItemType Directory -Path $script:WinVpnLogs -Force | Out-Null
        }
        $logPath = Join-Path $script:WinVpnLogs $LogName
        if (Test-Path -LiteralPath $logPath) {
            $item = Get-Item -LiteralPath $logPath -ErrorAction SilentlyContinue
            if ($item -and $item.Length -gt 2MB) {
                $oldPath = "$logPath.old"
                if (Test-Path -LiteralPath $oldPath) {
                    Remove-Item -LiteralPath $oldPath -Force -ErrorAction SilentlyContinue
                }
                Move-Item -LiteralPath $logPath -Destination $oldPath -Force -ErrorAction SilentlyContinue
            }
        }
        $line = "[{0}] {1}`r`n" -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $Message
        $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
        [System.IO.File]::AppendAllText($logPath, $line, $utf8NoBom)
    } catch {
        $null = $_
    }
}

function Invoke-LogRotation {
    param(
        [long]$MaxBytes = 2MB,
        [int]$TailBytes = 200KB
    )
    try {
        if (-not (Test-Path -LiteralPath $script:WinVpnLogs)) { return }
        foreach ($name in @('chroxy.log', 'sing-box.log', 'sing-box-boot.err')) {
            $p = Join-Path $script:WinVpnLogs $name
            if (-not (Test-Path -LiteralPath $p)) { continue }
            $item = Get-Item -LiteralPath $p -ErrorAction SilentlyContinue
            if ($null -eq $item -or $item.Length -le $MaxBytes) { continue }
            $old = "$p.old"
            if ($name -eq 'chroxy.log') {
                try {
                    if (Test-Path -LiteralPath $old) { Remove-Item -LiteralPath $old -Force -ErrorAction SilentlyContinue }
                    Move-Item -LiteralPath $p -Destination $old -Force -ErrorAction SilentlyContinue
                } catch {
                    $null = $_
                }
                continue
            }
            try {
                $fs = [System.IO.File]::Open($p, [System.IO.FileMode]::Open, [System.IO.FileAccess]::ReadWrite, [System.IO.FileShare]::ReadWrite)
                try {
                    $len = $fs.Length
                    if ($len -gt $MaxBytes) {
                        $take = [int][Math]::Min([long]$TailBytes, $len)
                        $buf = New-Object byte[] $take
                        [void]$fs.Seek($len - $take, [System.IO.SeekOrigin]::Begin)
                        $read = $fs.Read($buf, 0, $take)
                        if ($read -gt 0) {
                            if ($read -lt $take) {
                                $exact = New-Object byte[] $read
                                [Array]::Copy($buf, $exact, $read)
                                [System.IO.File]::WriteAllBytes($old, $exact)
                            } else {
                                [System.IO.File]::WriteAllBytes($old, $buf)
                            }
                        }
                        $fs.SetLength(0)
                        $fs.Flush()
                    }
                } finally {
                    $fs.Dispose()
                }
            } catch {
                $null = $_
            }
        }
    } catch {
        $null = $_
    }
}

function Select-TopVpnNodes {
    param(
        [Parameter(Mandatory = $true)]$AllProxies,
        [int]$Limit = 5,
        [string]$Group = 'VPN',
        [string]$ExcludeRegex = ''
    )
    $res = @{
        ActiveTag   = ''
        ActiveLabel = ''
        TopNodes    = @()
    }
    if ($null -eq $AllProxies) {
        return $res
    }

    $coreRes = Invoke-CoreFilterTopNodes -Payload $AllProxies -Limit $Limit -Group $Group -ExcludeRegex $ExcludeRegex
    if ($null -eq $coreRes) {
        throw 'chroxy-core filter-top-nodes не вернул результат.'
    }
    $res.ActiveTag = if ($coreRes.PSObject.Properties['active_tag'] -and $null -ne $coreRes.active_tag) { [string]$coreRes.active_tag } else { '' }
    $res.ActiveLabel = if ($coreRes.PSObject.Properties['active_label'] -and $null -ne $coreRes.active_label) { [string]$coreRes.active_label } else { $res.ActiveTag }
    $nodesOut = New-Object 'System.Collections.Generic.List[object]'
    if ($coreRes.PSObject.Properties['nodes'] -and $null -ne $coreRes.nodes) {
        foreach ($n in $coreRes.nodes) {
            [void]$nodesOut.Add([ordered]@{
                tag   = [string]$n.tag
                label = if ($n.PSObject.Properties['label'] -and -not [string]::IsNullOrWhiteSpace([string]$n.label)) { [string]$n.label } else { [string]$n.tag }
            })
        }
    }
    $res.TopNodes = @($nodesOut.ToArray())
    return $res
}

function Get-ClashProxies {
    param(
        $Settings,
        [int]$TimeoutSec = 3
    )
    if ($null -eq $Settings -or -not $Settings.PSObject.Properties['clash_secret'] -or [string]::IsNullOrWhiteSpace([string]$Settings.clash_secret)) {
        return $null
    }
    $hdr = @{ 'Authorization' = "Bearer $($Settings.clash_secret)" }
    return Invoke-RestMethod -Uri "http://$($script:ClashListen)/proxies" -Headers $hdr -TimeoutSec $TimeoutSec
}

function Get-ClashVpnSummary {
    param($Settings)
    $res = @{
        ActiveTag   = ''
        ActiveLabel = ''
        TopNodes    = @()
    }
    try {
        $allPx = Get-ClashProxies -Settings $Settings -TimeoutSec 2
        if ($null -eq $allPx -or -not $allPx.proxies -or -not $allPx.proxies.PSObject.Properties['VPN']) {
            return $res
        }
        return Select-TopVpnNodes -AllProxies $allPx -Limit 5 -Group 'VPN'
    } catch {
        $null = $_
    }
    return $res
}

function Get-ArchName {
    $arch = $env:PROCESSOR_ARCHITEW6432
    if ([string]::IsNullOrWhiteSpace($arch)) {
        $arch = $env:PROCESSOR_ARCHITECTURE
    }
    switch ($arch.ToUpperInvariant()) {
        'ARM64' { return 'arm64' }
        'AMD64' { return 'amd64' }
        default { throw "Неподдерживаемая архитектура Windows: $arch (нужна 64-битная AMD64 или ARM64)." }
    }
}

function Save-WorkCredentials {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingUsernameAndPasswordParams', '', Justification = 'DPAPI LocalMachine stores credentials for non-interactive rasdial service.')]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingPlainTextForPassword', '', Justification = 'Password comes from WPF PasswordBox / CLI and is immediately encrypted via DPAPI LocalMachine.')]
    param(
        [Parameter(Mandatory = $true)][string]$Username,
        [Parameter(Mandatory = $true)][string]$Password
    )
    Add-Type -AssemblyName System.Security
    $payload = @{
        username = $Username
        password = $Password
    } | ConvertTo-Json -Compress
    $bytes = [System.Text.Encoding]::UTF8.GetBytes($payload)
    $encrypted = [System.Security.Cryptography.ProtectedData]::Protect(
        $bytes,
        $script:DpapiEntropy,
        [System.Security.Cryptography.DataProtectionScope]::LocalMachine
    )
    $tmp = "$($script:WorkCredPath).tmp"
    [System.IO.File]::WriteAllBytes($tmp, $encrypted)
    Move-Item -LiteralPath $tmp -Destination $script:WorkCredPath -Force
    Protect-SecretFile -Path $script:WorkCredPath
}

function Load-WorkCredentials {
    if (-not (Test-Path -LiteralPath $script:WorkCredPath)) {
        return $null
    }
    try {
        Add-Type -AssemblyName System.Security
        $encrypted = [System.IO.File]::ReadAllBytes($script:WorkCredPath)
        $bytes = [System.Security.Cryptography.ProtectedData]::Unprotect(
            $encrypted,
            $script:DpapiEntropy,
            [System.Security.Cryptography.DataProtectionScope]::LocalMachine
        )
        $json = [System.Text.Encoding]::UTF8.GetString($bytes)
        return ($json | ConvertFrom-Json)
    } catch {
        return $null
    }
}

function Read-Settings {
    if (-not (Test-Path -LiteralPath $script:SettingsPath)) {
        return $null
    }
    $raw = [System.IO.File]::ReadAllText($script:SettingsPath, [System.Text.Encoding]::UTF8)
    return ($raw | ConvertFrom-Json)
}

function Save-Settings {
    param([Parameter(Mandatory = $true)]$SettingsObject)
    $json = $SettingsObject | ConvertTo-Json -Depth 10
    $tmp = "$($script:SettingsPath).tmp"
    Write-Utf8NoBom -Path $tmp -Content $json
    Move-Item -LiteralPath $tmp -Destination $script:SettingsPath -Force
    Protect-SecretFile -Path $script:SettingsPath
}

function Set-SettingProperty {
    param(
        [Parameter(Mandatory = $true)]$SettingsObject,
        [Parameter(Mandatory = $true)][string]$Name,
        $Value
    )
    if ($SettingsObject -is [System.Collections.IDictionary]) {
        $SettingsObject[$Name] = $Value
        return
    }
    if ($SettingsObject.PSObject.Properties[$Name]) {
        $SettingsObject.$Name = $Value
    } else {
        $SettingsObject | Add-Member -NotePropertyName $Name -NotePropertyValue $Value -Force
    }
}

function Download-FileVerified {
    param(
        [Parameter(Mandatory = $true)][string]$Url,
        [Parameter(Mandatory = $true)][string]$Destination,
        [string]$ExpectedSha256 = '',
        [int]$TimeoutSec = 90,
        [string]$UserAgent = "Chroxy/$($script:WinVpnVersion)"
    )
    Enable-TlsModern
    $parent = [System.IO.Path]::GetDirectoryName($Destination)
    if ($parent -and -not [System.IO.Directory]::Exists($parent)) {
        [void][System.IO.Directory]::CreateDirectory($parent)
    }
    $tmp = "$Destination.tmp.$([System.Guid]::NewGuid().ToString('N'))"
    try {
        Invoke-WebRequest -Uri $Url -OutFile $tmp -UseBasicParsing -TimeoutSec $TimeoutSec -Headers @{ 'User-Agent' = $UserAgent }
        if (-not (Test-Path -LiteralPath $tmp) -or ((Get-Item -LiteralPath $tmp).Length -le 0)) {
            throw "Скачан пустой файл с $Url"
        }
        if (-not [string]::IsNullOrWhiteSpace($ExpectedSha256)) {
            $actual = (Get-FileHash -LiteralPath $tmp -Algorithm SHA256).Hash.ToLowerInvariant()
            if ($actual -ne $ExpectedSha256.ToLowerInvariant()) {
                throw "Не совпала контрольная сумма SHA-256 для $Url (ожидалось $ExpectedSha256, получено $actual)"
            }
        }
        Move-Item -LiteralPath $tmp -Destination $Destination -Force
    } finally {
        if (Test-Path -LiteralPath $tmp) {
            Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue
        }
    }
}

function New-RandomSecretHex {
    param([int]$ByteCount = 16)
    $bytes = New-Object byte[] $ByteCount
    $rng = [System.Security.Cryptography.RandomNumberGenerator]::Create()
    try {
        $rng.GetBytes($bytes)
    } finally {
        $rng.Dispose()
    }
    return ([System.BitConverter]::ToString($bytes) -replace '-', '').ToLowerInvariant()
}

function Get-PbkPath {
    return (Join-Path $env:ProgramData 'Microsoft\Network\Connections\Pbk\rasphone.pbk')
}

function Get-SingBoxProcesses {
    return @(Get-Process -Name 'sing-box' -ErrorAction SilentlyContinue)
}

function Stop-SingBoxProcess {
    $procs = Get-SingBoxProcesses
    if ($procs.Count -eq 0) { return }
    foreach ($p in $procs) {
        try {
            Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue
        } catch {
            $null = $_
        }
    }
    Start-Sleep -Milliseconds 400
}

function Stop-WatchdogProcess {
    param([switch]$StopTask)
    if ($StopTask) {
        $task = Get-ScheduledTask -TaskName $script:WatchdogTaskName -ErrorAction SilentlyContinue
        if ($task) {
            Stop-ScheduledTask -TaskName $script:WatchdogTaskName -ErrorAction SilentlyContinue
        }
    }
    Get-CimInstance Win32_Process -Filter "Name = 'powershell.exe'" -ErrorAction SilentlyContinue |
        Where-Object { $_.CommandLine -like '*watchdog.ps1*' } |
        ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
}

function Invoke-WorkVpnFailover {
    param(
        [Parameter(Mandatory = $true)]$Settings,
        [string]$CurrentHost = '',
        [switch]$ExcludeCurrent,
        [switch]$DisconnectFirst,
        [switch]$Notify
    )
    $curHost = if (-not [string]::IsNullOrWhiteSpace($CurrentHost)) { $CurrentHost } else { Get-WorkVpnHost -Settings $Settings }
    $pool = @(Get-WorkVpnPool -Settings $Settings)
    $excl = if ($ExcludeCurrent -and -not [string]::IsNullOrWhiteSpace($curHost)) { @($curHost) } else { @() }
    $pick = Select-BestWorkVpnHost -Candidates $pool -PreferExcludeHosts $excl
    if ($null -eq $pick -or [string]::IsNullOrWhiteSpace([string]$pick.BestHost) -or ($pick.BestHost -ieq $curHost)) {
        return $null
    }
    if ($DisconnectFirst) {
        Disconnect-WorkVpn
    }
    Set-VpnConnection -Name $script:WorkVpnName -ServerAddress $pick.BestHost -AllUserConnection -ErrorAction Stop
    Set-SettingProperty -SettingsObject $Settings -Name 'work_vpn_host' -Value $pick.BestHost
    Save-Settings -SettingsObject $Settings
    if ($Notify) {
        Write-WinVpnLog -Message "Автопереключение рабочего VPN: $curHost -> $($pick.BestHost) ($($pick.BestRttMs) мс)"
        Write-PublicNotification -Title 'Chroxy — смена рабочего сервера' -Text "$curHost -> $($pick.BestHost) ($($pick.BestRttMs) мс)" -Level 'info' -EventKey 'work-failover'
    }
    return $pick
}

function Test-WorkVpnConnected {
    param([string]$ConnectionName = $script:WorkVpnName)
    $conn = Get-VpnConnection -Name $ConnectionName -AllUserConnection -ErrorAction SilentlyContinue
    if ($null -eq $conn) { return $false }
    return ($conn.ConnectionStatus -eq 'Connected')
}

function Disconnect-WorkVpn {
    param([string]$ConnectionName = $script:WorkVpnName)
    if (Test-WorkVpnConnected -ConnectionName $ConnectionName) {
        $null = & rasdial $ConnectionName /DISCONNECT 2>&1
    }
}

function Get-ConflictingVpnName {
    # Процессы других VPN-клиентов, конфликтующие с нашим TUN
    $procPatterns = @('Happ', 'Hiddify', 'v2rayN', 'Clash', 'clash-verge', 'mihomo', 'nekoray', 'nekobox', 'Throne', 'AmneziaVPN', 'Outline', 'WireGuard', 'openvpn')
    foreach ($p in (Get-Process -ErrorAction SilentlyContinue)) {
        foreach ($pat in $procPatterns) {
            if ($p.ProcessName -ieq $pat -or $p.ProcessName -like "*$pat*") {
                return "процесс $($p.ProcessName)"
            }
        }
    }
    # Активные сторонние TUN/VPN-адаптеры, кроме chroxy-tun и Chroxy-Work
    $adapters = Get-NetAdapter -ErrorAction SilentlyContinue | Where-Object { $_.Status -eq 'Up' }
    foreach ($a in $adapters) {
        if ($a.Name -eq $script:TunInterfaceName -or $a.Name -eq $script:WorkVpnName) { continue }
        $desc = "$($a.InterfaceDescription) $($a.Name)"
        if ($desc -match '(?i)(wintun|wireguard|amnezia|tap-windows|openvpn|clash|mihomo|hiddify|happ|outline|sing-box|tailscale|zerotier|proton|nordlynx)') {
            return "адаптер $($a.Name) ($($a.InterfaceDescription))"
        }
    }
    return $null
}

function Get-ActivePhysicalDefaultGateway {
    $routes = Get-NetRoute -AddressFamily IPv4 -DestinationPrefix '0.0.0.0/0' -ErrorAction SilentlyContinue |
        Where-Object { $_.NextHop -ne '0.0.0.0' -and $_.InterfaceAlias -ne $script:TunInterfaceName -and $_.InterfaceAlias -ne $script:WorkVpnName } |
        Sort-Object RouteMetric, InterfaceMetric
    if ($routes) {
        $r = $routes | Select-Object -First 1
        return "$($r.InterfaceIndex):$($r.NextHop)"
    }
    return $null
}

function Write-UiMessage {
    param(
        [Parameter(Mandatory = $true)][string]$Text,
        [string]$Color = 'White'
    )
    if ($null -ne $global:WinVpnLogQueue) {
        $global:WinVpnLogQueue.Enqueue($Text)
    } else {
        Write-Host $Text -ForegroundColor $Color
    }
}

function New-WinVpnDesktopShortcut {
    $guiPath = Join-Path $script:WinVpnScripts 'gui.ps1'
    if (-not (Test-Path -LiteralPath $guiPath)) { return }
    $psExe = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    $icoFile = Join-Path $script:WinVpnAssets 'chroxy.ico'
    $iconLoc = if (Test-Path -LiteralPath $icoFile) { "$icoFile,0" } else { "$env:SystemRoot\System32\shell32.dll,13" }
    $shell = New-Object -ComObject WScript.Shell
    try {
        foreach ($scPath in @($script:DesktopShortcutPath, $script:StartMenuShortcutPath)) {
            if ([string]::IsNullOrWhiteSpace($scPath)) { continue }
            $parentDir = Split-Path -Parent $scPath
            if ($parentDir -and -not (Test-Path -LiteralPath $parentDir)) {
                New-Item -ItemType Directory -Path $parentDir -Force | Out-Null
            }
            $sc = $shell.CreateShortcut($scPath)
            $sc.TargetPath = $psExe
            $sc.Arguments = "-STA -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$guiPath`""
            $sc.WorkingDirectory = $script:WinVpnRoot
            $sc.WindowStyle = 7
            $sc.IconLocation = $iconLoc
            $sc.Description = 'Chroxy — настройка и проверка подключения'
            $sc.Save()
        }
    } finally {
        [void][System.Runtime.InteropServices.Marshal]::ReleaseComObject($shell)
    }
}

function Remove-WinVpnDesktopShortcut {
    $deskDir = [Environment]::GetFolderPath('CommonDesktopDirectory')
    $progDir = [Environment]::GetFolderPath('CommonPrograms')
    $legacyDesk = if (-not [string]::IsNullOrWhiteSpace($deskDir)) { Join-Path $deskDir 'WinVPN.lnk' } else { '' }
    $legacyStart = if (-not [string]::IsNullOrWhiteSpace($progDir)) { Join-Path $progDir 'WinVPN.lnk' } else { '' }
    foreach ($scPath in @($script:DesktopShortcutPath, $script:StartMenuShortcutPath, $legacyDesk, $legacyStart)) {
        if (-not [string]::IsNullOrWhiteSpace($scPath) -and (Test-Path -LiteralPath $scPath)) {
            Remove-Item -LiteralPath $scPath -Force -ErrorAction SilentlyContinue
        }
    }
}

function Normalize-HostInput {
    param([string]$Raw)
    if ([string]::IsNullOrWhiteSpace($Raw)) { return '' }
    $h = $Raw.Trim().ToLowerInvariant()
    $h = $h -replace '^https?://', ''
    $h = ($h -split '/')[0]
    $h = ($h -split ':')[0]
    return $h.Trim()
}

function Test-ValidHostOrIp {
    param([string]$HostName)
    if ([string]::IsNullOrWhiteSpace($HostName)) { return $false }
    $ipObj = $null
    if ([System.Net.IPAddress]::TryParse($HostName, [ref]$ipObj)) {
        return ($ipObj.AddressFamily -eq [System.Net.Sockets.AddressFamily]::InterNetwork)
    }
    return ($HostName -match '^[a-z0-9]([a-z0-9-]*[a-z0-9])?(\.[a-z0-9]([a-z0-9-]*[a-z0-9])?)+$')
}

function Split-WorkHostPool {
    param([object]$RawPool)
    $out = New-Object 'System.Collections.Generic.List[string]'
    $seen = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::OrdinalIgnoreCase)
    if ($null -eq $RawPool) {
        return @()
    }
    $items = if ($RawPool -is [string]) {
        @($RawPool -split '[,\s;]+' | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
    } elseif ($RawPool -is [System.Collections.IEnumerable]) {
        $tmp = New-Object 'System.Collections.Generic.List[string]'
        foreach ($entry in $RawPool) {
            foreach ($tok in (([string]$entry) -split '[,\s;]+')) {
                if (-not [string]::IsNullOrWhiteSpace($tok)) { [void]$tmp.Add($tok) }
            }
        }
        @($tmp.ToArray())
    } else {
        @(([string]$RawPool) -split '[,\s;]+' | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
    }
    foreach ($item in $items) {
        $norm = Normalize-HostInput -Raw $item
        if (-not [string]::IsNullOrWhiteSpace($norm) -and (Test-ValidHostOrIp -HostName $norm)) {
            if ($seen.Add($norm)) { [void]$out.Add($norm) }
        }
    }
    return @($out.ToArray())
}

function Format-Ipv4Cidr {
    param([string]$Cidr)
    if ([string]::IsNullOrWhiteSpace($Cidr)) { return '' }
    $parts = $Cidr.Trim() -split '/'
    if ($parts.Count -ne 2) { return '' }
    $ipObj = $null
    if (-not [System.Net.IPAddress]::TryParse($parts[0].Trim(), [ref]$ipObj)) { return '' }
    if ($ipObj.AddressFamily -ne [System.Net.Sockets.AddressFamily]::InterNetwork) { return '' }
    $prefix = 0
    if (-not [int]::TryParse($parts[1].Trim(), [ref]$prefix) -or $prefix -lt 0 -or $prefix -gt 32) { return '' }
    $bytes = $ipObj.GetAddressBytes()
    [uint32]$val = ([uint32]$bytes[0] -shl 24) -bor ([uint32]$bytes[1] -shl 16) -bor ([uint32]$bytes[2] -shl 8) -bor [uint32]$bytes[3]
    [uint64]$allOnes = [uint64]4294967295
    [uint32]$mask = if ($prefix -eq 0) { [uint32]0 } else { [uint32](($allOnes -shl (32 - $prefix)) -band $allOnes) }
    [uint32]$net = $val -band $mask
    $outBytes = [byte[]]@(
        [byte](($net -shr 24) -band 0xFF),
        [byte](($net -shr 16) -band 0xFF),
        [byte](($net -shr 8) -band 0xFF),
        [byte]($net -band 0xFF)
    )
    $netIp = New-Object System.Net.IPAddress (, $outBytes)
    return "$($netIp.IPAddressToString)/$prefix"
}

function Test-ValidIpv4Cidr {
    param([string]$Cidr)
    return (-not [string]::IsNullOrWhiteSpace((Format-Ipv4Cidr -Cidr $Cidr)))
}

function Get-SettingFieldValue {
    param($Settings, [string]$Key)
    if ($null -eq $Settings) { return $null }
    if ($Settings -is [System.Collections.IDictionary]) {
        if ($Settings.Contains($Key)) { return $Settings[$Key] }
        return $null
    }
    if ($Settings.PSObject.Properties[$Key]) {
        return $Settings.PSObject.Properties[$Key].Value
    }
    return $null
}

function Get-WorkVpnHost {
    param($Settings)
    $rawHost = Get-SettingFieldValue -Settings $Settings -Key 'work_vpn_host'
    if ($null -ne $rawHost) {
        $h = Normalize-HostInput -Raw ([string]$rawHost)
        if (-not [string]::IsNullOrWhiteSpace($h)) {
            return $h
        }
    }
    if (-not [string]::IsNullOrWhiteSpace($script:WorkVpnHost)) {
        return $script:WorkVpnHost
    }
    return ''
}

function Get-WorkVpnPool {
    param($Settings)
    $rawPool = Get-SettingFieldValue -Settings $Settings -Key 'work_vpn_pool'
    if ($null -ne $rawPool) {
        $parsed = @(Split-WorkHostPool -RawPool $rawPool)
        if ($parsed.Count -gt 0) {
            return $parsed
        }
    }
    if ($null -ne $script:WorkVpnPool -and @($script:WorkVpnPool).Count -gt 0) {
        return @(Split-WorkHostPool -RawPool $script:WorkVpnPool)
    }
    return @()
}

function Get-WorkVpnSubnet {
    param($Settings)
    $rawSubnet = Get-SettingFieldValue -Settings $Settings -Key 'work_vpn_subnet'
    if ($null -ne $rawSubnet) {
        $norm = Format-Ipv4Cidr -Cidr ([string]$rawSubnet)
        if (-not [string]::IsNullOrWhiteSpace($norm)) {
            return $norm
        }
    }
    if (-not [string]::IsNullOrWhiteSpace($script:WorkVpnSubnet)) {
        return (Format-Ipv4Cidr -Cidr $script:WorkVpnSubnet)
    }
    return ''
}

function Get-WorkVpnCheckHost {
    param($Settings)
    $rawCheck = Get-SettingFieldValue -Settings $Settings -Key 'work_vpn_check_host'
    if ($null -ne $rawCheck) {
        $h = Normalize-HostInput -Raw ([string]$rawCheck)
        if (-not [string]::IsNullOrWhiteSpace($h) -and (Test-ValidHostOrIp -HostName $h)) {
            return $h
        }
    }
    if (-not [string]::IsNullOrWhiteSpace($script:WorkVpnCheckHost)) {
        $defH = Normalize-HostInput -Raw $script:WorkVpnCheckHost
        if (-not [string]::IsNullOrWhiteSpace($defH) -and (Test-ValidHostOrIp -HostName $defH)) {
            return $defH
        }
    }
    return ''
}

function Get-WorkVpnAutoHost {
    param($Settings)
    $val = Get-SettingFieldValue -Settings $Settings -Key 'work_vpn_auto_host'
    if ($null -ne $val) {
        return [bool]$val
    }
    return $false
}

function Test-AiLockActive {
    param($Settings = $null)
    $nrpt = @(Get-DnsClientNrptRule -ErrorAction SilentlyContinue |
        Where-Object { $_.DisplayName -eq $script:AiLockTag -or $_.Comment -eq $script:AiLockTag })
    if ($nrpt.Count -le 0) {
        return $false
    }
    $fw = @(Get-NetFirewallRule -Group $script:AiLockTag -ErrorAction SilentlyContinue)
    if ($fw.Count -gt 0) {
        return $true
    }
    $effSettings = if ($null -ne $Settings) { $Settings } else { Read-Settings }
    if ($null -ne $effSettings) {
        $targets = Get-EffectiveAiKillSwitchTargets -Settings $effSettings
        if ($targets.Enabled -and $targets.CidrsV4.Count -eq 0 -and $targets.CidrsV6.Count -eq 0) {
            return $true
        }
    }
    return $false
}

function Get-EffectiveAiKillSwitchTargets {
    param($Settings)
    $domSet = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::OrdinalIgnoreCase)
    $v4Set = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::OrdinalIgnoreCase)
    $v6Set = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::OrdinalIgnoreCase)
    $labels = New-Object 'System.Collections.Generic.List[string]'

    if ($null -eq $Settings) {
        return @{ Enabled = $false; IsGlobal = $false; Domains = @(); CidrsV4 = @(); CidrsV6 = @(); ServiceLabels = @() }
    }

    $getVal = {
        param($Obj, [string]$Key)
        if ($null -eq $Obj) { return $null }
        if ($Obj -is [System.Collections.IDictionary]) {
            if ($Obj.Contains($Key)) { return $Obj[$Key] }
            return $null
        }
        if ($Obj.PSObject.Properties[$Key]) { return $Obj.PSObject.Properties[$Key].Value }
        return $null
    }

    $globalKsRaw = & $getVal $Settings 'ai_killswitch_enabled'
    if ($null -eq $globalKsRaw) { $globalKsRaw = & $getVal $Settings 'ai_kill_switch' }
    $globalKs = ($null -ne $globalKsRaw -and [bool]$globalKsRaw)
    if ($globalKs) {
        foreach ($d in (Read-DomainList -Path ([System.IO.Path]::Combine($script:WinVpnLists, 'ai-domains.txt')))) { [void]$domSet.Add($d) }
        foreach ($svc in $script:AiServices) {
            foreach ($d in $svc.Domains) { [void]$domSet.Add($d) }
        }
        foreach ($c in $script:AiBlockedCidrsV4) { [void]$v4Set.Add($c) }
        foreach ($c in $script:AiBlockedCidrsV6) { [void]$v6Set.Add($c) }
        return @{
            Enabled       = $true
            IsGlobal      = $true
            Domains       = @($domSet)
            CidrsV4       = @($v4Set)
            CidrsV6       = @($v6Set)
            ServiceLabels = @()
        }
    }

    $aiDedRaw = & $getVal $Settings 'ai_dedicated_enabled'
    if ($null -eq $aiDedRaw) { $aiDedRaw = & $getVal $Settings 'ai_separate_node' }
    $aiDed = ($null -ne $aiDedRaw -and [bool]$aiDedRaw)
    $svcMap = & $getVal $Settings 'ai_services'
    $svcKsMap = & $getVal $Settings 'ai_service_kill_switch'
    foreach ($svc in $script:AiServices) {
        $svcKsEnabled = $false
        if ($aiDed -and $null -ne $svcMap) {
            $cfg = & $getVal $svcMap $svc.Id
            if ($null -ne $cfg) {
                $ksVal = & $getVal $cfg 'killswitch'
                if ($null -ne $ksVal -and [bool]$ksVal) {
                    $svcKsEnabled = $true
                }
            }
        }
        if (-not $svcKsEnabled -and $null -ne $svcKsMap) {
            $ksVal2 = & $getVal $svcKsMap $svc.Id
            if ($null -ne $ksVal2 -and [bool]$ksVal2) {
                $svcKsEnabled = $true
            }
        }
        if ($svcKsEnabled) {
            [void]$labels.Add([string]$svc.Label)
            foreach ($d in $svc.Domains) { [void]$domSet.Add($d) }
            foreach ($c in $svc.CidrsV4) { [void]$v4Set.Add($c) }
            foreach ($c in $svc.CidrsV6) { [void]$v6Set.Add($c) }
        }
    }

    return @{
        Enabled       = ($labels.Count -gt 0)
        IsGlobal      = $false
        Domains       = @($domSet)
        CidrsV4       = @($v4Set)
        CidrsV6       = @($v6Set)
        ServiceLabels = @($labels.ToArray())
    }
}

$script:LastPublicStatusJson = ''
function Write-PublicStatus {
    param(
        [Parameter(Mandatory = $true)][string]$State,
        [Parameter(Mandatory = $true)][string]$Title,
        [string]$Sub = '',
        [bool]$Paused = $false,
        [bool]$GlobalVpn = $false,
        [string]$ActiveNode = '',
        [string]$ActiveTag = '',
        [object[]]$TopNodes = @(),
        [string]$WorkStatus = ''
    )
    try {
        $safeTop = @()
        if ($null -ne $TopNodes -and $TopNodes.Count -gt 0) {
            $safeTop = @($TopNodes)
        }
        $obj = [ordered]@{
            state       = $State
            title       = $Title
            sub         = $Sub
            paused      = $Paused
            global_vpn  = $GlobalVpn
            active_node = $ActiveNode
            active_tag  = $ActiveTag
            top_nodes   = $safeTop
            work_status = $WorkStatus
            updated     = (Get-Date -Format 'o')
        }
        $json = $obj | ConvertTo-Json -Depth 5 -Compress
        $topKey = (@($safeTop | ForEach-Object { "$($_.tag)=$($_.label)" }) -join ',')
        $keyOnly = "$State|$Title|$Sub|$Paused|$GlobalVpn|$ActiveNode|$ActiveTag|$WorkStatus|$topKey"
        if ($script:LastPublicStatusJson -eq $keyOnly -and (Test-Path -LiteralPath $script:PublicStatusPath)) {
            return
        }
        $tmp = "$($script:PublicStatusPath).tmp"
        Write-Utf8NoBom -Path $tmp -Content $json
        Move-Item -LiteralPath $tmp -Destination $script:PublicStatusPath -Force
        $script:LastPublicStatusJson = $keyOnly
    } catch {
        $null = $_
    }
}

function Publish-ActiveVpnStatus {
    param(
        [Parameter(Mandatory = $true)]$Settings,
        [string]$ActiveNode = '',
        [string]$ActiveTag = '',
        [object[]]$TopNodes = @(),
        [string]$CurrentHost = '',
        [bool]$DupSessionPaused = $false,
        [bool]$LastAuthFail = $false
    )
    $globalVpn = ($Settings.PSObject.Properties['global_vpn_mode'] -and [bool]$Settings.global_vpn_mode)
    $workEnabled = ($Settings.PSObject.Properties['work_vpn_enabled'] -and [bool]$Settings.work_vpn_enabled)
    $hostAddr = if (-not [string]::IsNullOrWhiteSpace($CurrentHost)) { $CurrentHost } else { Get-WorkVpnHost -Settings $Settings }
    $prefix = if ($globalVpn) { 'весь трафик · ' } else { '' }
    $workConnNow = if ($workEnabled) { Test-WorkVpnConnected } else { $false }
    $workNote = if ($workEnabled) {
        if ($workConnNow) { "рабочий VPN ($hostAddr)" }
        elseif ($DupSessionPaused) { 'рабочий VPN: пауза (дубль логина)' }
        else { 'рабочий VPN подключается' }
    } else {
        'без рабочего VPN'
    }
    $workStatusText = if ($workEnabled) {
        if ($workConnNow) { "Подключён ($hostAddr)" }
        elseif ($DupSessionPaused) { 'Пауза (дубль логина)' }
        elseif ($LastAuthFail) { 'Ошибка логина/пароля (691)' }
        else { "Подключается ($hostAddr)..." }
    } else {
        'Отключён'
    }
    Write-PublicStatus -State 'ok' -Title 'Работает в фоне' -Sub "$prefix$workNote" -Paused $false -GlobalVpn $globalVpn -ActiveNode $ActiveNode -ActiveTag $ActiveTag -TopNodes $TopNodes -WorkStatus $workStatusText
}

function Set-TrayAutostart {
    param([bool]$Enabled)
    $trayPath = Join-Path $script:WinVpnScripts 'tray.ps1'
    if ($Enabled -and (Test-Path -LiteralPath $trayPath)) {
        $psExe = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
        $cmd = "`"$psExe`" -STA -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$trayPath`""
        New-ItemProperty -Path $script:TrayRunRegPath -Name $script:TrayRunValueName -Value $cmd -PropertyType String -Force | Out-Null
    } else {
        Remove-ItemProperty -Path $script:TrayRunRegPath -Name $script:TrayRunValueName -ErrorAction SilentlyContinue
    }
}

function Stop-TrayProcess {
    Get-CimInstance Win32_Process -Filter "Name = 'powershell.exe'" -ErrorAction SilentlyContinue |
        Where-Object { $_.CommandLine -like '*tray.ps1*' } |
        ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
}

# Подключение вынесенных модулей (общая область видимости с common.ps1)
. (Join-Path $PSScriptRoot 'core-bridge.ps1')
. (Join-Path $PSScriptRoot 'lists-io.ps1')
. (Join-Path $PSScriptRoot 'ai-probes.ps1')
. (Join-Path $PSScriptRoot 'work-ikev2.ps1')
. (Join-Path $PSScriptRoot 'profile-io.ps1')
