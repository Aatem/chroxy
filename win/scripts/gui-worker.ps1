# Chroxy (Windows): фоновый runspace-воркер для долгих операций GUI (подключается из gui.ps1).

$workerBody = {
    param([hashtable]$Sync, [string]$Action, [hashtable]$Params, [string]$ScriptsRoot)

    $ErrorActionPreference = 'Stop'
    $global:WinVpnLogQueue = $Sync.LogQueue
    . (Join-Path $ScriptsRoot 'common.ps1')
    Enable-TlsModern

    function Get-WorkerClashState {
        param(
            [hashtable]$State,
            $Settings,
            [object[]]$SingBoxProcs
        )
        $State.VpnNodes = @()
        $State.ActiveVpnTag = ''
        $State.AiNodes = @()
        $State.ActiveAiTag = ''
        $State.AiGroups = @()
        $customAiActiveParts = New-Object 'System.Collections.Generic.List[string]'
        $nodeDesc = ''

        if ($SingBoxProcs.Count -eq 0 -or -not $Settings.clash_secret) {
            return [PSCustomObject]@{
                NodeDesc            = $nodeDesc
                CustomAiActiveParts = @($customAiActiveParts.ToArray())
            }
        }

        try {
            $allProxies = Get-ClashProxies -Settings $Settings -TimeoutSec 3
            $groups = if ($null -ne $allProxies) { Invoke-CoreClashGroups -Payload $allProxies } else { $null }
            if ($null -eq $groups) {
                $nodeDesc = 'Туннель не отвечает'
            } else {
                $nodeDesc = [string]$groups.node_desc
                $State.ActiveVpnTag = [string]$groups.active_vpn_tag
                $State.ActiveAiTag = [string]$groups.active_ai_tag
                $State.VpnNodes = @(
                    if ($groups.PSObject.Properties['vpn_nodes'] -and $null -ne $groups.vpn_nodes) {
                        $groups.vpn_nodes | ForEach-Object { @{ Tag = [string]$_.tag; Label = [string]$_.label } }
                    }
                )
                $State.AiNodes = @(
                    if ($groups.PSObject.Properties['ai_nodes'] -and $null -ne $groups.ai_nodes) {
                        $groups.ai_nodes | ForEach-Object { @{ Tag = [string]$_.tag; Label = [string]$_.label } }
                    }
                )
                $State.AiGroups = @(
                    if ($groups.PSObject.Properties['ai_groups'] -and $null -ne $groups.ai_groups) {
                        $groups.ai_groups | ForEach-Object {
                            $gNodes = if ($_.PSObject.Properties['nodes'] -and $null -ne $_.nodes) {
                                @($_.nodes | ForEach-Object { @{ Tag = [string]$_.tag; Label = [string]$_.label } })
                            } else { @() }
                            @{
                                Id        = [string]$_.id
                                Label     = [string]$_.label
                                GroupTag  = [string]$_.group_tag
                                ActiveTag = [string]$_.active_tag
                                Nodes     = $gNodes
                            }
                        }
                    }
                )
                if ($groups.PSObject.Properties['custom_ai_active_parts'] -and $null -ne $groups.custom_ai_active_parts) {
                    foreach ($part in $groups.custom_ai_active_parts) {
                        [void]$customAiActiveParts.Add([string]$part)
                    }
                }
            }
        } catch {
            $nodeDesc = 'Туннель не отвечает'
        }

        return [PSCustomObject]@{
            NodeDesc            = $nodeDesc
            CustomAiActiveParts = @($customAiActiveParts.ToArray())
        }
    }

    function Invoke-WorkerDirectCheck {
        param([bool]$GlobalVpn)
        try {
            $sw = [System.Diagnostics.Stopwatch]::StartNew()
            try {
                $null = Invoke-WebRequest -Uri 'https://ya.ru/robots.txt' -UseBasicParsing -TimeoutSec 6
            } catch {
                $null = Invoke-WebRequest -Uri 'https://yandex.ru/robots.txt' -UseBasicParsing -TimeoutSec 6
            }
            $sw.Stop()
            $trDirect = Get-CloudflareTrace -Url 'https://www.cloudflare.com/cdn-cgi/trace' -TimeoutSec 4
            $ipSuffix = if ($trDirect) {
                if ($trDirect.Loc) { " · $($trDirect.Ip) ($($trDirect.Loc))" } else { " · $($trDirect.Ip)" }
            } else { '' }
            $gNote = if ($GlobalVpn) { ' (через VPN)' } else { '' }
            return @{ State = 'ok'; Text = "OK$gNote · $($sw.ElapsedMilliseconds) мс$ipSuffix" }
        } catch {
            return @{ State = 'err'; Text = (Format-HumanError $_.Exception.Message) }
        }
    }

    function Invoke-WorkerVpnCheck {
        param(
            [bool]$Paused,
            [string]$Conflict
        )
        if ($Paused -or -not [string]::IsNullOrWhiteSpace($Conflict)) {
            return @{ State = 'warn'; Text = 'На паузе' }
        }
        try {
            $sw = [System.Diagnostics.Stopwatch]::StartNew()
            $null = Invoke-WebRequest -Uri 'https://www.youtube.com/generate_204' -UseBasicParsing -TimeoutSec 8
            $sw.Stop()
            $trVpn = Get-CloudflareTrace -Url 'https://medium.com/cdn-cgi/trace' -TimeoutSec 5
            if ($null -eq $trVpn) {
                $trVpn = Get-CloudflareTrace -Url 'https://rutracker.org/cdn-cgi/trace' -TimeoutSec 5
            }
            $vpnIpSuffix = if ($trVpn) {
                if ($trVpn.Loc) { " · $($trVpn.Ip) ($($trVpn.Loc))" } else { " · $($trVpn.Ip)" }
            } else { '' }
            return @{ State = 'ok'; Text = "OK · $($sw.ElapsedMilliseconds) мс$vpnIpSuffix" }
        } catch {
            return @{ State = 'err'; Text = (Format-HumanError $_.Exception.Message) }
        }
    }

    function Invoke-WorkerWorkVpnStatus {
        param(
            $Settings,
            [bool]$Paused,
            [string]$Conflict
        )
        if (-not $Settings.work_vpn_enabled) {
            return [PSCustomObject]@{
                Check4 = @{ State = 'muted'; Text = 'Отключён в настройках' }
                Check5 = @{ State = 'muted'; Text = 'Отключён в настройках' }
            }
        }

        $workHost = Get-WorkVpnHost -Settings $Settings
        $workSubnet = Get-WorkVpnSubnet -Settings $Settings
        $workCheckHost = Get-WorkVpnCheckHost -Settings $Settings
        $workAutoNote = if (Get-WorkVpnAutoHost -Settings $Settings) { 'авто, ' } else { '' }
        $conn = Get-VpnConnection -Name $script:WorkVpnName -AllUserConnection -ErrorAction SilentlyContinue
        $routeSub = if (-not [string]::IsNullOrWhiteSpace($workSubnet)) { Get-NetRoute -AddressFamily IPv4 -DestinationPrefix $workSubnet -ErrorAction SilentlyContinue } else { $null }
        $subShown = if (-not [string]::IsNullOrWhiteSpace($workSubnet)) { $workSubnet } else { 'подсеть не задана' }

        if ($conn -and $conn.ConnectionStatus -eq 'Connected' -and $routeSub) {
            $c4 = @{ State = 'ok'; Text = "Подключён к $workHost ($workAutoNote$subShown)" }
        } elseif ($Paused) {
            $c4 = @{ State = 'warn'; Text = 'Отключён (на паузе)' }
        } elseif (-not [string]::IsNullOrWhiteSpace($Conflict)) {
            $c4 = @{ State = 'warn'; Text = "На паузе ($Conflict)" }
        } else {
            $st = if ($conn) { [string]$conn.ConnectionStatus } else { 'нет профиля' }
            $c4 = @{ State = 'err'; Text = "Не подключён к $workHost ($st)" }
        }

        if (($Paused -or -not [string]::IsNullOrWhiteSpace($Conflict)) -and $c4.State -ne 'ok') {
            $pauseText = if ($Paused) { 'На паузе' } else { "На паузе ($Conflict)" }
            return [PSCustomObject]@{
                Check4 = $c4
                Check5 = @{ State = 'warn'; Text = $pauseText }
            }
        }

        if ([string]::IsNullOrWhiteSpace($workCheckHost)) {
            return [PSCustomObject]@{
                Check4 = $c4
                Check5 = @{ State = 'muted'; Text = 'Проверочный хост не задан' }
            }
        }

        $c5 = $null
        try {
            $ips = @([System.Net.Dns]::GetHostAddresses($workCheckHost) |
                Where-Object { $_.AddressFamily -eq [System.Net.Sockets.AddressFamily]::InterNetwork } |
                ForEach-Object { $_.IPAddressToString })
            if ($ips.Count -eq 0) {
                $c5 = @{ State = 'err'; Text = "DNS не вернул IPv4 для $workCheckHost" }
            } else {
                $ip0 = $ips[0]
                $tcp = New-Object System.Net.Sockets.TcpClient
                try {
                    $ar = $tcp.BeginConnect($ip0, 443, $null, $null)
                    $ok = $ar.AsyncWaitHandle.WaitOne(4000, $false)
                    if ($ok -and $tcp.Connected) {
                        $tcp.EndConnect($ar)
                        $c5 = @{ State = 'ok'; Text = "OK ($ip0`:443)" }
                    } else {
                        $c5 = @{ State = 'warn'; Text = "$ip0`:443 не ответил за 4 с" }
                    }
                } finally {
                    $tcp.Close()
                }
            }
        } catch {
            $c5 = @{ State = 'err'; Text = (Format-HumanError $_.Exception.Message) }
        }

        return [PSCustomObject]@{
            Check4 = $c4
            Check5 = $c5
        }
    }

    function Invoke-WorkerAiStatus {
        param(
            [hashtable]$State,
            $Settings,
            [bool]$Paused,
            [string]$Conflict,
            [object[]]$SingBoxProcs,
            [bool]$TunUp,
            [string[]]$CustomAiActiveParts
        )
        $aiDed = ($Settings.PSObject.Properties['ai_dedicated_enabled'] -and [bool]$Settings.ai_dedicated_enabled)
        $ksTargets = Get-EffectiveAiKillSwitchTargets -Settings $Settings
        $aiKs = [bool]$ksTargets.Enabled
        $ksActive = Test-AiLockActive -Settings $Settings

        $aiRouteLabel = if ($CustomAiActiveParts.Count -gt 0) {
            $CustomAiActiveParts -join ', '
        } elseif ($State.AiGroups.Count -gt 0) {
            'Автоподбор (все ИИ)'
        } elseif ($aiDed) {
            if ($SingBoxProcs.Count -gt 0 -and $Settings.clash_secret -and $State.AiNodes.Count -gt 0) {
                "Узел: $($State.ActiveAiTag)"
            } else {
                'Отдельные узлы'
            }
        } else {
            'Общий VPN'
        }

        $ksScope = if ($ksTargets.ServiceLabels.Count -gt 0) { ' (' + ($ksTargets.ServiceLabels -join ', ') + ')' } else { '' }
        $ksLabel = if ($aiKs) {
            if ($ksActive) { "Kill-Switch активен$ksScope" } else { "Kill-Switch: правила не найдены$ksScope" }
        } else {
            'Kill-Switch выключен'
        }

        if ($Paused -or -not [string]::IsNullOrWhiteSpace($Conflict)) {
            if ($aiKs -and $ksActive) {
                return @{ State = 'ok'; Text = "Заблокирован ($ksLabel)"; Hint = '' }
            }
            if ($aiKs -and -not $ksActive) {
                return @{ State = 'warn'; Text = "$aiRouteLabel · $ksLabel"; Hint = '' }
            }
            return @{ State = 'warn'; Text = "На паузе · $ksLabel"; Hint = '' }
        }

        if (-not ($SingBoxProcs.Count -gt 0 -and $TunUp)) {
            return @{ State = 'err'; Text = "sing-box не запущен · $ksLabel"; Hint = '' }
        }

        if ($aiKs -and -not $ksActive) {
            return @{ State = 'warn'; Text = "$aiRouteLabel · $ksLabel"; Hint = '' }
        }

        $dnsNote = ''
        try {
            $aiIps = @([System.Net.Dns]::GetHostAddresses('claude.ai') |
                Where-Object { $_.AddressFamily -eq [System.Net.Sockets.AddressFamily]::InterNetwork } |
                ForEach-Object { $_.IPAddressToString })
            if ($aiIps -and ($aiIps[0] -like '198.19.*')) {
                $dnsNote = ' · DNS в туннеле'
            }
        } catch {
            $null = $_
        }

        $clashApiUrl = if ($Settings.clash_secret) { "http://$($script:ClashListen)" } else { '' }
        $aiProbe = Test-AllAiServicesAccess -TimeoutSec 4 -ClashApi $clashApiUrl -Secret ([string]$Settings.clash_secret)

        $aiIpNote = ''
        if (-not [string]::IsNullOrWhiteSpace([string]$aiProbe.Ip)) {
            $aiIpNote = if (-not [string]::IsNullOrWhiteSpace([string]$aiProbe.Country)) {
                " · $($aiProbe.Ip) ($($aiProbe.Country))"
            } else {
                " · $($aiProbe.Ip)"
            }
        } else {
            $trAi = Get-CloudflareTrace -Url 'https://chatgpt.com/cdn-cgi/trace' -TimeoutSec 4
            if ($null -eq $trAi) {
                $trAi = Get-CloudflareTrace -Url 'https://claude.ai/cdn-cgi/trace' -TimeoutSec 4
            }
            if ($trAi) {
                $aiIpNote = if ($trAi.Loc) { " · $($trAi.Ip) ($($trAi.Loc))" } else { " · $($trAi.Ip)" }
            }
        }

        $failedAi = @($aiProbe.FailedIds)
        $failedDetails = @($aiProbe.FailedDetails)
        if ($failedAi.Count -gt 0) {
            return @{
                State    = 'warn'
                Text     = "$aiRouteLabel$aiIpNote · $($failedDetails -join '; ') · $ksLabel$dnsNote"
                Hint     = 'Для части ИИ текущий узел отклонён по региону/IP. Нажмите «Подобрать для всех ИИ» или выберите узел вручную.'
                FailedAi = $failedAi
            }
        }

        return @{
            State    = 'ok'
            Text     = "$aiRouteLabel$aiIpNote · Все ИИ: OK (Google, Claude, ChatGPT, Cursor, Perplexity) · $ksLabel$dnsNote"
            Hint     = ''
            FailedAi = @()
        }
    }

    function Invoke-WorkerDiagnostics {
        param([hashtable]$State)
        $settings = Read-Settings
        if ($null -eq $settings -or [string]::IsNullOrWhiteSpace($settings.sub_url)) {
            $State.Installed = $false
            $State.Paused = $false
            $State.GlobalVpn = $false
            $State.OverallState = 'muted'
            $State.OverallTitle = 'Не настроено'
            $State.OverallSub = 'Введите ссылку подписки и при необходимости настройте доп. VPN, затем нажмите «Установить и запустить»'
            $State.Checks = @(
                @{ State = 'muted'; Text = 'Не установлено' },
                @{ State = 'muted'; Text = 'Ожидает настройки' },
                @{ State = 'muted'; Text = 'Ожидает настройки' },
                @{ State = 'muted'; Text = 'Ожидает настройки' },
                @{ State = 'muted'; Text = 'Ожидает настройки' },
                @{ State = 'muted'; Text = 'Ожидает настройки' },
                @{ State = 'muted'; Text = 'Ожидает настройки' }
            )
            return
        }

        $State.Installed = $true
        $globalVpn = ($settings.PSObject.Properties['global_vpn_mode'] -and [bool]$settings.global_vpn_mode)
        $State.GlobalVpn = $globalVpn
        $paused = Test-Path -LiteralPath $script:PausedFlagPath
        $State.Paused = $paused
        $conflict = $null
        if (Test-Path -LiteralPath $script:ConflictFlagPath) {
            $conflict = ([System.IO.File]::ReadAllText($script:ConflictFlagPath, [System.Text.Encoding]::UTF8)).Trim()
        }

        $sbProcs = Get-SingBoxProcesses
        $tunAdapter = Get-NetAdapter -Name $script:TunInterfaceName -ErrorAction SilentlyContinue
        $tunUp = ($null -ne $tunAdapter -and $tunAdapter.Status -eq 'Up')
        $task = Get-ScheduledTask -TaskName $script:WatchdogTaskName -ErrorAction SilentlyContinue
        $taskState = if ($task) { [string]$task.State } else { 'нет задачи' }

        $clashInfo = Get-WorkerClashState -State $State -Settings $settings -SingBoxProcs $sbProcs
        $nodeDesc = [string]$clashInfo.NodeDesc

        $c1 = if ($sbProcs.Count -gt 0 -and $tunUp) {
            @{ State = 'ok'; Text = "$nodeDesc ($script:TunInterfaceName Up)" }
        } elseif ($paused -or -not [string]::IsNullOrWhiteSpace($conflict)) {
            @{ State = 'warn'; Text = "Пауза ($taskState)" }
        } else {
            @{ State = 'err'; Text = "Не запущен ($taskState)" }
        }

        $c2 = Invoke-WorkerDirectCheck -GlobalVpn $globalVpn
        $c3 = Invoke-WorkerVpnCheck -Paused $paused -Conflict $conflict
        $workStatus = Invoke-WorkerWorkVpnStatus -Settings $settings -Paused $paused -Conflict $conflict
        $c4 = $workStatus.Check4
        $c5 = $workStatus.Check5
        $c6 = Invoke-WorkerAiStatus `
            -State $State `
            -Settings $settings `
            -Paused $paused `
            -Conflict $conflict `
            -SingBoxProcs $sbProcs `
            -TunUp $tunUp `
            -CustomAiActiveParts @($clashInfo.CustomAiActiveParts)
        $c7 = Get-DnsAndIpv6Audit

        $State.Checks = @($c1, $c2, $c3, $c4, $c5, $c6, $c7)

        $mainRule = Join-Path $script:WinVpnRules 'ru-blocked-all.srs'
        $updDate = if (Test-Path -LiteralPath $mainRule) { (Get-Item -LiteralPath $mainRule).LastWriteTime.ToString('dd.MM HH:mm') } else { 'нет' }

        if ($paused) {
            $State.OverallState = 'warn'
            $State.OverallTitle = 'На паузе'
            $State.OverallSub = 'Туннели остановлены · нажмите «Включить», чтобы продолжить'
        } elseif (-not [string]::IsNullOrWhiteSpace($conflict)) {
            $State.OverallState = 'warn'
            $State.OverallTitle = 'Другой VPN'
            $State.OverallSub = "Пауза из-за $conflict · включится сам после его закрытия"
        } else {
            $allOk = (
                $c1.State -eq 'ok' -and
                $c2.State -eq 'ok' -and
                $c3.State -eq 'ok' -and
                ($c4.State -in @('ok', 'muted')) -and
                ($c5.State -in @('ok', 'muted')) -and
                ($c6.State -in @('ok', 'muted')) -and
                ($c7.State -in @('ok', 'muted'))
            )
            if ($allOk) {
                $State.OverallState = 'ok'
                $State.OverallTitle = 'Работает в фоне'
            } else {
                $State.OverallState = 'warn'
                $State.OverallTitle = 'Есть замечания'
            }
            $gPrefix = if ($globalVpn) { 'весь трафик через VPN · ' } else { '' }
            $State.OverallSub = "$gPrefix$nodeDesc · списки от $updDate · окно можно закрыть"
        }
    }

    function Invoke-WorkerInstall {
        param([hashtable]$State, [hashtable]$ActionParams, [string]$RootDir)
        $State.StatusText = 'Применяем настройки...'
        & (Join-Path $RootDir 'install.ps1') `
            -NonInteractive `
            -SubUrl $ActionParams.SubUrl `
            -WorkEnabled $ActionParams.WorkEnabled `
            -WorkAutoHost $ActionParams.WorkAutoHost `
            -WorkHost $ActionParams.WorkHost `
            -WorkPool $ActionParams.WorkPool `
            -WorkSubnet $ActionParams.WorkSubnet `
            -WorkCheckHost $ActionParams.WorkCheckHost `
            -WorkUser $ActionParams.WorkUser `
            -WorkPass $ActionParams.WorkPass `
            -KeepSavedPass:([bool]$ActionParams.KeepSavedPass) `
            -AiDedicated $ActionParams.AiDedicated `
            -AiNode $ActionParams.AiNode `
            -AiServicesJson $ActionParams.AiServicesJson `
            -AiKillSwitch $ActionParams.AiKillSwitch `
            -TrayEnabled $ActionParams.TrayEnabled `
            -AdsBlock $ActionParams.AdsBlock `
            -GlobalVpn $ActionParams.GlobalVpn `
            -SkipStatus
        $State.RefreshForm = $true
        Clear-WinDnsCache
        $State.StatusText = 'Проверяем и подбираем чистые узлы для всех ИИ...'
        Write-UiMessage 'Проверяем доступность ИИ-сервисов и подбираем чистые узлы...'
        try {
            $null = Invoke-AutoPickAllAi -BudgetSec 25 -WaitForClash -EmitUiMessages
        } catch {
            Write-UiMessage ('Предупреждение автоподбора ИИ: ' + (Format-HumanError $_.Exception.Message))
        }
        $State.StatusText = 'Проверка после настройки...'
        Write-UiMessage 'Проверяем все каналы...'
        Invoke-WorkerDiagnostics -State $State
    }

    function Invoke-WorkerPickWorkHost {
        param([hashtable]$State, [hashtable]$ActionParams = @{})
        $State.StatusText = 'Подбираем лучший сервер IKEv2...'
        $pool = if ($ActionParams -and $ActionParams.ContainsKey('WorkPool') -and $null -ne $ActionParams.WorkPool) {
            @(Split-WorkHostPool -RawPool $ActionParams.WorkPool)
        } else {
            @(Get-WorkVpnPool -Settings (Read-Settings))
        }
        Write-UiMessage "Опрашиваем пул IKEv2 ($($pool -join ', ')) по UDP 500..."
        $pick = Select-BestWorkVpnHost -Candidates $pool
        foreach ($resItem in $pick.Results) {
            if ($resItem.Alive) {
                Write-UiMessage ("  [OK] $($resItem.Host) ($($resItem.Ip)) · $($resItem.RttMs) мс")
            } elseif (-not [string]::IsNullOrWhiteSpace($resItem.Ip)) {
                Write-UiMessage ("  [--] $($resItem.Host) ($($resItem.Ip)) · нет ответа UDP 500")
            } else {
                Write-UiMessage ("  [--] $($resItem.Host) · не разрешился по DNS")
            }
        }
        if ($pick.BestHost) {
            Write-UiMessage "Лучший сервер: $($pick.BestHost) ($($pick.BestRttMs) мс)"
        } else {
            Write-UiMessage 'Ни один сервер не ответил по UDP 500.'
        }
        $State.WorkPickResult = $pick
    }

    function Invoke-WorkerSwitchNode {
        param([hashtable]$State, [hashtable]$ActionParams)
        $State.StatusText = "Переключаем узел на $($ActionParams.NodeTag)..."
        $settings = Read-Settings
        if ($null -eq $settings -or -not $settings.clash_secret) {
            throw 'Clash API не настроен.'
        }
        $hdr = @{ 'Authorization' = "Bearer $($settings.clash_secret)" }
        $bodyJson = (@{ name = $ActionParams.NodeTag } | ConvertTo-Json -Compress)
        $bodyBytes = [System.Text.Encoding]::UTF8.GetBytes($bodyJson)
        Invoke-RestMethod -Method Put -Uri "http://$($script:ClashListen)/proxies/VPN" -Headers $hdr -ContentType 'application/json; charset=utf-8' -Body $bodyBytes -TimeoutSec 4 | Out-Null
        Clear-WinDnsCache
        Write-UiMessage "Узел VPN переключён на: $($ActionParams.NodeTag)"
        Start-Sleep -Milliseconds 500
        Invoke-WorkerDiagnostics -State $State
    }

    function Invoke-WorkerPingNodes {
        param([hashtable]$State)
        $State.StatusText = 'Замеряем пинг всех узлов...'
        $settings = Read-Settings
        if ($null -eq $settings -or -not $settings.clash_secret) {
            throw 'Clash API не настроен.'
        }
        $hdr = @{ 'Authorization' = "Bearer $($settings.clash_secret)" }
        $testUrlEnc = [System.Uri]::EscapeDataString('https://www.gstatic.com/generate_204')
        try {
            Invoke-RestMethod -Uri "http://$($script:ClashListen)/group/VPN/delay?url=$testUrlEnc&timeout=4000" -Headers $hdr -TimeoutSec 12 | Out-Null
        } catch {
            $allProxies = Invoke-RestMethod -Uri "http://$($script:ClashListen)/proxies" -Headers $hdr -TimeoutSec 3
            if ($allProxies.proxies.VPN -and $allProxies.proxies.VPN.all) {
                foreach ($pTag in $allProxies.proxies.VPN.all) {
                    $t = [string]$pTag
                    if ($t -eq 'VPN-auto') { continue }
                    $esc = [System.Uri]::EscapeDataString($t)
                    try {
                        Invoke-RestMethod -Uri "http://$($script:ClashListen)/proxies/$esc/delay?url=$testUrlEnc&timeout=3500" -Headers $hdr -TimeoutSec 5 | Out-Null
                    } catch {
                        $null = $_
                    }
                }
            }
        }
        Write-UiMessage 'Замер задержки узлов завершён.'
        Invoke-WorkerDiagnostics -State $State
    }

    function Invoke-WorkerSwitchAiNode {
        param([hashtable]$State, [hashtable]$ActionParams)
        $targetGrp = if ($ActionParams.ContainsKey('GroupTag') -and -not [string]::IsNullOrWhiteSpace([string]$ActionParams.GroupTag)) { [string]$ActionParams.GroupTag } else { 'AI' }
        $State.StatusText = "Переключаем ИИ-узел ($targetGrp) на $($ActionParams.NodeTag)..."
        $settings = Read-Settings
        if ($null -eq $settings -or -not $settings.clash_secret) {
            throw 'Clash API не настроен.'
        }
        $hdr = @{ 'Authorization' = "Bearer $($settings.clash_secret)" }
        $bodyJson = (@{ name = $ActionParams.NodeTag } | ConvertTo-Json -Compress)
        $bodyBytes = [System.Text.Encoding]::UTF8.GetBytes($bodyJson)
        $grpEsc = [System.Uri]::EscapeDataString($targetGrp)
        Invoke-RestMethod -Method Put -Uri "http://$($script:ClashListen)/proxies/$grpEsc" -Headers $hdr -ContentType 'application/json; charset=utf-8' -Body $bodyBytes -TimeoutSec 4 | Out-Null
        Clear-WinDnsCache
        if ($targetGrp -eq 'AI' -and ([string]$ActionParams.NodeTag -notlike 'AI: *')) {
            Set-SettingProperty -SettingsObject $settings -Name 'ai_node' -Value ([string]$ActionParams.NodeTag)
            Save-Settings -SettingsObject $settings
            $State.RefreshForm = $true
        }
        Write-UiMessage "Узел ($targetGrp) переключён на: $($ActionParams.NodeTag)"
        Start-Sleep -Milliseconds 500
        Invoke-WorkerDiagnostics -State $State
    }

    function Invoke-WorkerPingAiNodes {
        param([hashtable]$State, [hashtable]$ActionParams)
        $targetGrp = if ($ActionParams.ContainsKey('GroupTag') -and -not [string]::IsNullOrWhiteSpace([string]$ActionParams.GroupTag)) { [string]$ActionParams.GroupTag } else { 'AI' }
        $State.StatusText = "Замеряем пинг ИИ-узлов ($targetGrp)..."
        $settings = Read-Settings
        if ($null -eq $settings -or -not $settings.clash_secret) {
            throw 'Clash API не настроен.'
        }
        $hdr = @{ 'Authorization' = "Bearer $($settings.clash_secret)" }
        $testUrlEnc = [System.Uri]::EscapeDataString('https://www.gstatic.com/generate_204')
        $grpEsc = [System.Uri]::EscapeDataString($targetGrp)
        try {
            Invoke-RestMethod -Uri "http://$($script:ClashListen)/group/$grpEsc/delay?url=$testUrlEnc&timeout=4000" -Headers $hdr -TimeoutSec 12 | Out-Null
        } catch {
            $allProxies = Invoke-RestMethod -Uri "http://$($script:ClashListen)/proxies" -Headers $hdr -TimeoutSec 3
            if ($allProxies.proxies.PSObject.Properties[$targetGrp] -and $allProxies.proxies.$targetGrp.all) {
                foreach ($aTag in $allProxies.proxies.$targetGrp.all) {
                    $t = [string]$aTag
                    if ($t -eq 'AI-GEMINI-auto' -or $t -eq 'VPN-auto') { continue }
                    $esc = [System.Uri]::EscapeDataString($t)
                    try {
                        Invoke-RestMethod -Uri "http://$($script:ClashListen)/proxies/$esc/delay?url=$testUrlEnc&timeout=3500" -Headers $hdr -TimeoutSec 5 | Out-Null
                    } catch {
                        $null = $_
                    }
                }
            }
        }
        Write-UiMessage "Замер задержки ($targetGrp) завершён."
        Invoke-WorkerDiagnostics -State $State
    }

    function Invoke-WorkerAutoPickAi {
        param([hashtable]$State)
        $State.StatusText = 'Проверяем и подбираем чистые узлы для всех ИИ...'
        Write-UiMessage 'Запущен автоподбор чистых узлов для всех ИИ-сервисов...'
        $null = Invoke-AutoPickAllAi -BudgetSec 45 -EmitUiMessages
        Invoke-WorkerDiagnostics -State $State
    }

    function Invoke-WorkerPickCleanAi {
        param([hashtable]$State, [hashtable]$ActionParams)
        $svcRaw = if ($ActionParams -and $ActionParams.ContainsKey('Service')) { ([string]$ActionParams.Service).Trim().ToLowerInvariant() } else { 'gemini' }
        $State.StatusText = 'Проверяем узлы подписки для ИИ...'
        Write-UiMessage 'Ищем узел подписки без ограничения региона...'
        $pickRes = Invoke-PickCleanAiNode -Service $svcRaw -MaxCandidates 20
        Write-UiMessage ([string]$pickRes.Detail)
        $State.CleanGoogleResult = @{ Found = [bool]$pickRes.Found; Detail = [string]$pickRes.Detail; Title = [string]$pickRes.Title }
        Invoke-WorkerDiagnostics -State $State
    }

    function Invoke-WorkerLoadSub {
        param([hashtable]$State, [hashtable]$ActionParams)
        $State.StatusText = 'Загружаем и пингуем узлы подписки...'
        $stCfg = Read-Settings
        $secret = if ($stCfg -and $stCfg.PSObject.Properties['clash_secret'] -and -not [string]::IsNullOrWhiteSpace([string]$stCfg.clash_secret)) { [string]$stCfg.clash_secret } else { '' }
        $clashApi = if (-not [string]::IsNullOrWhiteSpace($secret)) { "http://$($script:ClashListen)" } else { '' }
        $loaded = Invoke-CoreLoadSub -Url ([string]$ActionParams.SubUrl) -ClashApi $clashApi -Secret $secret -Ping -TimeoutMs 1400 -HttpTimeoutSec 20
        if ($null -eq $loaded -or -not $loaded.PSObject.Properties['nodes'] -or $null -eq $loaded.nodes) {
            throw 'В подписке не найдено ни одного рабочего узла.'
        }
        $sorted = @(
            $loaded.nodes | ForEach-Object {
                $dm = if ($_.PSObject.Properties['delay_ms'] -and $null -ne $_.delay_ms) { [int]$_.delay_ms } else { 0 }
                $lbl = if ($_.PSObject.Properties['label'] -and -not [string]::IsNullOrWhiteSpace([string]$_.label)) { [string]$_.label } else { [string]$_.tag }
                @{ Tag = [string]$_.tag; DelayMs = $dm; Label = $lbl }
            }
        )
        $pingedCount = if ($loaded.PSObject.Properties['pinged_count'] -and $null -ne $loaded.pinged_count) { [int]$loaded.pinged_count } else { 0 }
        $State.LoadedSubNodes = $sorted
        if ($pingedCount -gt 0) {
            Write-UiMessage "Загружено узлов: $($sorted.Count) (ответили по пингу: $pingedCount, отсортированы по скорости)"
        } else {
            Write-UiMessage "Загружено узлов из подписки: $($sorted.Count)"
        }
    }

    function Invoke-WorkerRestartAll {
        param([hashtable]$State)
        $State.StatusText = 'Перезапускаем службы и туннели...'
        Write-UiMessage 'Перезапуск всех туннелей Chroxy...'
        if (Test-Path -LiteralPath $script:PausedFlagPath) {
            Remove-Item -LiteralPath $script:PausedFlagPath -Force -ErrorAction SilentlyContinue
        }
        $task = Get-ScheduledTask -TaskName $script:WatchdogTaskName -ErrorAction SilentlyContinue
        Stop-WatchdogProcess -StopTask
        Stop-SingBoxProcess
        Disconnect-WorkVpn

        $settings = Read-Settings
        if ($settings -and $settings.work_vpn_enabled -and (Get-WorkVpnAutoHost -Settings $settings)) {
            try {
                $pick = Invoke-WorkVpnFailover -Settings $settings
                if ($null -ne $pick) {
                    Write-UiMessage "Выбран рабочий сервер: $($pick.BestHost) ($($pick.BestRttMs) мс)"
                }
            } catch {
                $null = $_
            }
        }

        Clear-WinDnsCache
        if ($task) {
            Start-ScheduledTask -TaskName $script:WatchdogTaskName -ErrorAction SilentlyContinue
        }
        $State.StatusText = 'Ожидаем запуск туннелей...'
        Start-Sleep -Seconds 6
        Clear-WinDnsCache
        $State.StatusText = 'Проверяем каналы после перезапуска...'
        Invoke-WorkerDiagnostics -State $State
    }

    try {
        switch ($Action) {
            'check' {
                $Sync.StatusText = 'Проверка подключения...'
                Write-UiMessage 'Запущена проверка работы Chroxy...'
                Invoke-WorkerDiagnostics -State $Sync
                if ($Params -and $Params.ContainsKey('CheckUpdates') -and [bool]$Params['CheckUpdates']) {
                    try {
                        $Sync.UpdateResult = Invoke-CoreCheckUpdate -TimeoutMs 4000
                    } catch {
                        $null = $_
                    }
                }
                Write-UiMessage 'Проверка завершена.'
            }
            'check-update' {
                $Sync.StatusText = 'Проверяем обновления на GitHub...'
                $Sync.UpdateResult = Invoke-CoreCheckUpdate -TimeoutMs 6000
            }
            'install' {
                Invoke-WorkerInstall -State $Sync -ActionParams $Params -RootDir $ScriptsRoot
            }
            'pick-work-host' {
                Invoke-WorkerPickWorkHost -State $Sync -ActionParams $Params
            }
            'switch-node' {
                Invoke-WorkerSwitchNode -State $Sync -ActionParams $Params
            }
            'ping-nodes' {
                Invoke-WorkerPingNodes -State $Sync
            }
            'switch-ai-node' {
                Invoke-WorkerSwitchAiNode -State $Sync -ActionParams $Params
            }
            'ping-ai-nodes' {
                Invoke-WorkerPingAiNodes -State $Sync -ActionParams $Params
            }
            'auto-pick-all-ai' {
                Invoke-WorkerAutoPickAi -State $Sync
            }
            'pick-clean-ai' {
                Invoke-WorkerPickCleanAi -State $Sync -ActionParams $Params
            }
            'route-test' {
                $Sync.StatusText = 'Проверяем маршрут сайта...'
                $Sync.RouteResult = Test-DomainRoute -RawInput $Params.RawDomain -FallbackListsDir $Params.FallbackListsDir
            }
            'load-sub-nodes' {
                Invoke-WorkerLoadSub -State $Sync -ActionParams $Params
            }
            'restart-all' {
                Invoke-WorkerRestartAll -State $Sync
            }
            'export-diag' {
                $Sync.StatusText = 'Собираем диагностический отчёт...'
                $Sync.ExportPath = & (Join-Path $ScriptsRoot 'export-diag.ps1')
            }
            'update' {
                $Sync.StatusText = 'Обновление правил и подписки...'
                & (Join-Path $ScriptsRoot 'update.ps1')
                Start-Sleep -Seconds 3
                $Sync.StatusText = 'Проверка после обновления...'
                Invoke-WorkerDiagnostics -State $Sync
            }
            'toggle' {
                $Sync.StatusText = 'Переключение состояния...'
                & (Join-Path $ScriptsRoot 'toggle.ps1') -NoStatus
                $Sync.StatusText = 'Проверка состояния...'
                Invoke-WorkerDiagnostics -State $Sync
            }
            'toggle-global' {
                $Sync.StatusText = 'Переключаем режим трафика...'
                & (Join-Path $ScriptsRoot 'toggle.ps1') -GlobalMode -NoStatus
                $Sync.RefreshForm = $true
                $Sync.StatusText = 'Проверка после смены режима...'
                Invoke-WorkerDiagnostics -State $Sync
            }
            'uninstall' {
                $Sync.StatusText = 'Удаление Chroxy...'
                & (Join-Path $ScriptsRoot 'uninstall.ps1') -Force
                $Sync.RefreshForm = $true
                Invoke-WorkerDiagnostics -State $Sync
            }
        }
    } catch {
        $humanErr = Format-HumanError $_.Exception.Message
        $Sync.ErrorText = $humanErr
        Write-UiMessage "Ошибка: $humanErr"
        try { Invoke-WorkerDiagnostics -State $Sync } catch { $null = $_ }
    } finally {
        $Sync.Busy = $false
        $Sync.Completed = $true
    }
}
$script:workerBody = $workerBody
