# Фоновый сторож Chroxy: держит sing-box (TUN) и дополнительный IKEv2 (если включён)

$ErrorActionPreference = 'Continue'
. (Join-Path $PSScriptRoot 'common.ps1')

Ensure-WinVpnDirectories

$createdNew = $false
$mutex = New-Object System.Threading.Mutex($true, 'Global\Chroxy-Watchdog', [ref]$createdNew)
if (-not $createdNew) {
    exit 0
}

Write-WinVpnLog -Message 'Сторож Chroxy запущен.'

$lastGateway = $null
$lastConflict = $null
$sbFailures = 0
$sbNextTry = [DateTime]::MinValue
$ikeFailures = 0
$ikeNextTry = [DateTime]::MinValue
$ikeLastFailover = [DateTime]::MinValue
$ikeLastHealthCheck = [DateTime]::MinValue
$ikeHealthFails = 0
$lastAuthFail = $false
$lastLoopUtc = [DateTime]::UtcNow
$lastLogRotateUtc = [DateTime]::MinValue
$ikeRecentConnects = New-Object 'System.Collections.Generic.List[datetime]'
$ikePingPongCount = 0
$ikeConnectedSince = [DateTime]::MinValue
$notifiedDupSession = $false
$lastAiHealUtc = [DateTime]::UtcNow
$pendingAiHealUtc = $null
$lastClashSummaryUtc = [DateTime]::MinValue
$cachedActiveNode = ''
$cachedActiveTag = ''
$cachedTopNodes = @()

try {
    while ($true) {
        try {
            $nowUtc = [DateTime]::UtcNow
            $jumpSec = ($nowUtc - $lastLoopUtc).TotalSeconds
            $lastLoopUtc = $nowUtc
            if ($jumpSec -gt 45) {
                Write-WinVpnLog -Message ("Обнаружен выход системы из сна ($([int]$jumpSec) с) — сбрасываем таймеры и кэш DNS.")
                $ikeNextTry = [DateTime]::MinValue
                $ikeLastFailover = [DateTime]::MinValue
                $ikeLastHealthCheck = $nowUtc.AddSeconds(-110)
                $ikeHealthFails = 0
                $ikePingPongCount = 0
                $ikeRecentConnects.Clear()
                $ikeConnectedSince = [DateTime]::MinValue
                $notifiedDupSession = $false
                $sbNextTry = [DateTime]::MinValue
                $pendingAiHealUtc = $nowUtc.AddSeconds(20)
                $lastClashSummaryUtc = [DateTime]::MinValue
                Clear-WinDnsCache
            }

            if (($nowUtc - $lastLogRotateUtc).TotalSeconds -ge 300) {
                Invoke-LogRotation
                $lastLogRotateUtc = $nowUtc
            }

            $settingsPre = Read-Settings
            $globalVpnPre = ($null -ne $settingsPre -and $settingsPre.PSObject.Properties['global_vpn_mode'] -and [bool]$settingsPre.global_vpn_mode)
            $workEnabledPre = ($null -ne $settingsPre -and $settingsPre.PSObject.Properties['work_vpn_enabled'] -and [bool]$settingsPre.work_vpn_enabled)

            # 1. Ручная пауза (Toggle.bat)
            if (Test-Path -LiteralPath $script:PausedFlagPath) {
                if ((Get-SingBoxProcesses).Count -gt 0) {
                    Write-WinVpnLog -Message 'Включена пауза — останавливаем sing-box.'
                    Stop-SingBoxProcess
                }
                if (Test-WorkVpnConnected) {
                    Disconnect-WorkVpn
                    $ikeConnectedSince = [DateTime]::MinValue
                }
                $pausedWorkStatus = if ($workEnabledPre) { 'На паузе' } else { 'Отключён' }
                Write-PublicStatus -State 'warn' -Title 'На паузе' -Sub 'Туннели остановлены вручную' -Paused $true -GlobalVpn $globalVpnPre -WorkStatus $pausedWorkStatus
                Start-Sleep -Seconds 5
                continue
            }

            # 2. Проверка наличия физического интернет-шлюза
            $gw = Get-ActivePhysicalDefaultGateway
            if ([string]::IsNullOrWhiteSpace($gw)) {
                if ($null -ne $lastGateway) {
                    Write-WinVpnLog -Message 'Физическая сеть потеряна, ждём восстановления подключения.'
                    $lastGateway = $null
                }
                Write-PublicStatus -State 'muted' -Title 'Нет сети' -Sub 'Ожидание подключения к интернету' -Paused $false -GlobalVpn $globalVpnPre
                Start-Sleep -Seconds 5
                continue
            }

            if ($gw -ne $lastGateway) {
                if ($null -ne $lastGateway) {
                    Write-WinVpnLog -Message "Сменился шлюз сети ($lastGateway -> $gw), сбрасываем таймеры переподключения."
                }
                $lastGateway = $gw
                $ikeNextTry = [DateTime]::MinValue
                $ikeFailures = 0
                $ikeLastFailover = [DateTime]::MinValue
                $ikeLastHealthCheck = $nowUtc.AddSeconds(-110)
                $ikeHealthFails = 0
                $ikePingPongCount = 0
                $ikeRecentConnects.Clear()
                $ikeConnectedSince = [DateTime]::MinValue
                $notifiedDupSession = $false
                $lastAuthFail = $false
                $pendingAiHealUtc = $nowUtc.AddSeconds(20)
                $lastClashSummaryUtc = [DateTime]::MinValue
            }

            # 3. Конфликт с другими VPN-приложениями (Happ, Hiddify, v2rayN, WireGuard и др.)
            $conflict = Get-ConflictingVpnName
            if (-not [string]::IsNullOrWhiteSpace($conflict)) {
                if ($conflict -ne $lastConflict) {
                    Write-WinVpnLog -Message "Обнаружен другой VPN ($conflict) — ставим Chroxy на паузу."
                    Write-Utf8NoBom -Path $script:ConflictFlagPath -Content $conflict
                    Write-PublicNotification -Title 'Chroxy на паузе' -Text "Обнаружен $conflict. Работа возобновится после его закрытия." -Level 'warn' -EventKey 'conflict'
                    $lastConflict = $conflict
                }
                if ((Get-SingBoxProcesses).Count -gt 0) {
                    Stop-SingBoxProcess
                }
                if (Test-WorkVpnConnected) {
                    Write-WinVpnLog -Message "Отключаем рабочий VPN ($($script:WorkVpnName)) на время работы $conflict."
                    Disconnect-WorkVpn
                    $ikeConnectedSince = [DateTime]::MinValue
                }
                $conflictWorkStatus = if ($workEnabledPre) { "На паузе ($conflict)" } else { 'Отключён' }
                Write-PublicStatus -State 'warn' -Title 'Пауза (другой VPN)' -Sub "Обнаружен $conflict" -Paused $false -GlobalVpn $globalVpnPre -WorkStatus $conflictWorkStatus
                Start-Sleep -Seconds 10
                continue
            } elseif ($null -ne $lastConflict) {
                Write-WinVpnLog -Message "Конфликтный VPN ($lastConflict) закрыт — возобновляем работу Chroxy."
                $lastConflict = $null
                $sbNextTry = [DateTime]::MinValue
                $sbFailures = 0
                $ikeNextTry = [DateTime]::MinValue
                $ikeFailures = 0
                if (Test-Path -LiteralPath $script:ConflictFlagPath) {
                    Remove-Item -LiteralPath $script:ConflictFlagPath -Force -ErrorAction SilentlyContinue
                }
            } elseif (Test-Path -LiteralPath $script:ConflictFlagPath) {
                Remove-Item -LiteralPath $script:ConflictFlagPath -Force -ErrorAction SilentlyContinue
            }

            # 4. Перезагрузка конфига по запросу (Update.bat / Chroxy-Update)
            if (Test-Path -LiteralPath $script:ReloadFlagPath) {
                Write-WinVpnLog -Message 'Получен флаг reload — перезапускаем sing-box.'
                Stop-SingBoxProcess
                Clear-WinDnsCache
                Remove-Item -LiteralPath $script:ReloadFlagPath -Force -ErrorAction SilentlyContinue
                $sbNextTry = [DateTime]::MinValue
                $sbFailures = 0
                $lastClashSummaryUtc = [DateTime]::MinValue
            }

            # 5. Контроль дополнительного IKEv2 VPN (если включён)
            $settings = Read-Settings
            $workEnabled = ($null -ne $settings -and $settings.PSObject.Properties['work_vpn_enabled'] -and [bool]$settings.work_vpn_enabled)
            $workAuto = Get-WorkVpnAutoHost -Settings $settings
            $currentHost = Get-WorkVpnHost -Settings $settings
            $workSubnet = Get-WorkVpnSubnet -Settings $settings
            $workCheckHost = Get-WorkVpnCheckHost -Settings $settings
            if ($workEnabled -and -not [string]::IsNullOrWhiteSpace($currentHost) -and -not [string]::IsNullOrWhiteSpace($workSubnet) -and (Test-Path -LiteralPath $script:WorkCredPath)) {
                $connected = Test-WorkVpnConnected
                $hasCorpRoute = $false
                if ($connected) {
                    $corpRoute = Get-NetRoute -AddressFamily IPv4 -DestinationPrefix $workSubnet -ErrorAction SilentlyContinue |
                        Where-Object { $_.InterfaceAlias -eq $script:WorkVpnName }
                    $hasCorpRoute = ($null -ne $corpRoute)
                    if (-not $hasCorpRoute) {
                        if (Repair-WorkVpnRoute -ConnectionName $script:WorkVpnName -Subnet $workSubnet -WaitMs 2500) {
                            Write-WinVpnLog -Message "Восстановлен маршрут $workSubnet на $($script:WorkVpnName)."
                            $hasCorpRoute = $true
                        }
                    }
                }

                if ($connected -and $hasCorpRoute) {
                    if ($ikeConnectedSince -eq [DateTime]::MinValue) {
                        $ikeConnectedSince = [DateTime]::UtcNow
                    } elseif (([DateTime]::UtcNow - $ikeConnectedSince).TotalSeconds -ge 90) {
                        $ikePingPongCount = 0
                        $ikeRecentConnects.Clear()
                        $notifiedDupSession = $false
                    }
                    $hcInterval = if ($ikeHealthFails -gt 0) { 15 } else { 120 }
                    if (-not [string]::IsNullOrWhiteSpace($workCheckHost) -and ([DateTime]::UtcNow - $ikeLastHealthCheck).TotalSeconds -ge $hcInterval) {
                        $ikeLastHealthCheck = [DateTime]::UtcNow
                        if (Test-WorkVpnAlive -HostName $workCheckHost -TimeoutMs 3000) {
                            $ikeHealthFails = 0
                        } else {
                            $ikeHealthFails++
                            Write-WinVpnLog -Message "Проверка дополнительного VPN ($currentHost) не ответила ($ikeHealthFails/3)."
                            if ($ikeHealthFails -ge 3) {
                                $ikeHealthFails = 0
                                Write-WinVpnLog -Message "Дополнительный VPN ($currentHost) не отвечает (${workCheckHost}:443) — переподключаем."
                                Disconnect-WorkVpn
                                Start-Sleep -Seconds 1
                                if ($workAuto -and (([DateTime]::UtcNow - $ikeLastFailover).TotalSeconds -ge 120)) {
                                    $ikeLastFailover = [DateTime]::UtcNow
                                    try {
                                        $pick = Invoke-WorkVpnFailover -Settings $settings -CurrentHost $currentHost -ExcludeCurrent -Notify
                                        if ($null -ne $pick) {
                                            $currentHost = $pick.BestHost
                                        }
                                    } catch {
                                        Write-WinVpnLog -Message "Ошибка автопереключения при проверке дополнительного VPN: $($_.Exception.Message)"
                                    }
                                }
                                $ikeFailures++
                                $ikeNextTry = [DateTime]::MinValue
                                $connected = $false
                            }
                        }
                    }
                }

                if (-not $connected -or -not $hasCorpRoute) {
                    $ikeConnectedSince = [DateTime]::MinValue
                    if ([DateTime]::UtcNow -ge $ikeNextTry) {
                        if ($connected -and -not $hasCorpRoute) {
                            Write-WinVpnLog -Message "Пропал маршрут $workSubnet, переподключаем $($script:WorkVpnName)."
                            Disconnect-WorkVpn
                            Start-Sleep -Seconds 1
                        }
                        try {
                            $cred = Load-WorkCredentials
                            if ($null -ne $cred -and -not [string]::IsNullOrWhiteSpace($cred.username)) {
                                $pbk = Get-PbkPath
                                $dialRes = Connect-WorkVpn -ConnectionName $script:WorkVpnName -Username $cred.username -Password $cred.password -PhonebookPath $pbk -Subnet $workSubnet
                                $rasCode = [int]$dialRes.ExitCode
                                $rasOut = [string]$dialRes.Output
                                if ($rasCode -eq 0) {
                                    $nowConn = [DateTime]::UtcNow
                                    for ($ri = $ikeRecentConnects.Count - 1; $ri -ge 0; $ri--) {
                                        if (($nowConn - $ikeRecentConnects[$ri]).TotalSeconds -gt 90) {
                                            $ikeRecentConnects.RemoveAt($ri)
                                        }
                                    }
                                    [void]$ikeRecentConnects.Add($nowConn)

                                    if ($ikeRecentConnects.Count -ge 4) {
                                        Disconnect-WorkVpn
                                        $ikePingPongCount++
                                        $pauseSec = [Math]::Min(300, 60 * $ikePingPongCount)
                                        $ikeNextTry = $nowConn.AddSeconds($pauseSec)
                                        $ikeRecentConnects.Clear()
                                        $ikeConnectedSince = [DateTime]::MinValue
                                        Write-WinVpnLog -Message "Рабочий VPN ($currentHost) сбрасывает сессию сервером (вероятно, логин уже используется на другом устройстве или роутере) — пауза $pauseSec с."
                                        if (-not $notifiedDupSession) {
                                            Write-PublicNotification -Title 'Chroxy — конфликт рабочего VPN' -Text "Сервер сбрасывает подключение ($currentHost): вероятно, этот логин уже активен на другом устройстве. Пауза $pauseSec с." -Level 'warn' -EventKey 'work-dup-session'
                                            $notifiedDupSession = $true
                                        }
                                    } else {
                                        Write-WinVpnLog -Message "Рабочий VPN $($script:WorkVpnName) подключён ($currentHost)."
                                        $ikeFailures = 0
                                        $ikeHealthFails = 0
                                        $ikeLastHealthCheck = $nowConn
                                        $ikeConnectedSince = $nowConn
                                        $lastAuthFail = $false
                                        $ikeNextTry = [DateTime]::MinValue
                                    }
                                } else {
                                    $ikeFailures++
                                    $errStr = ($rasOut | Out-String).Trim()
                                    if ($rasCode -eq 691 -or $errStr -match '691') {
                                        if (-not $lastAuthFail) {
                                            Write-PublicNotification -Title 'Chroxy — ошибка рабочего VPN (691)' -Text 'Проверьте логин и пароль в приложении Chroxy.' -Level 'err' -EventKey 'work-auth-691'
                                        }
                                        $lastAuthFail = $true
                                        $delay = 600
                                        Write-WinVpnLog -Message "Ошибка авторизации рабочего VPN (код 691). Обновите пароль через Install.bat."
                                        $ikeNextTry = [DateTime]::UtcNow.AddSeconds($delay)
                                    } else {
                                        $switched = $false
                                        if ($workAuto -and $ikeFailures -ge 2 -and (([DateTime]::UtcNow - $ikeLastFailover).TotalSeconds -ge 120)) {
                                            $ikeLastFailover = [DateTime]::UtcNow
                                            try {
                                                $pick = Invoke-WorkVpnFailover -Settings $settings -CurrentHost $currentHost -ExcludeCurrent -DisconnectFirst -Notify
                                                if ($null -ne $pick) {
                                                    $currentHost = $pick.BestHost
                                                    $ikeFailures = 0
                                                    $ikeHealthFails = 0
                                                    $ikeNextTry = [DateTime]::MinValue
                                                    $switched = $true
                                                }
                                            } catch {
                                                Write-WinVpnLog -Message "Ошибка автопереключения рабочего VPN: $($_.Exception.Message)"
                                            }
                                        }
                                        if (-not $switched) {
                                            $delays = @(15, 30, 60, 180)
                                            $idx = [Math]::Min($ikeFailures - 1, $delays.Count - 1)
                                            $delay = $delays[$idx]
                                            Write-WinVpnLog -Message "Не удалось подключить $($script:WorkVpnName) ($currentHost, код $rasCode, повтор через $delay с): $errStr"
                                            $ikeNextTry = [DateTime]::UtcNow.AddSeconds($delay)
                                        }
                                    }
                                }
                            }
                        } catch {
                            $ikeFailures++
                            $ikeNextTry = [DateTime]::UtcNow.AddSeconds(30)
                            Write-WinVpnLog -Message "Исключение при подключении рабочего VPN: $($_.Exception.Message)"
                        }
                    }
                }
            }

            # 6. Контроль процесса sing-box (TUN)
            if ((Get-SingBoxProcesses).Count -eq 0) {
                if ((Test-Path -LiteralPath $script:SingBoxExe) -and (Test-Path -LiteralPath $script:SingBoxConfigPath)) {
                    if ([DateTime]::UtcNow -ge $sbNextTry) {
                        try {
                            $bootErr = Join-Path $script:WinVpnLogs 'sing-box-boot.err'
                            Start-Process `
                                -FilePath $script:SingBoxExe `
                                -ArgumentList @('run', '-c', $script:SingBoxConfigPath) `
                                -WorkingDirectory $script:WinVpnRoot `
                                -WindowStyle Hidden `
                                -RedirectStandardError $bootErr | Out-Null
                            Start-Sleep -Seconds 2
                            if ((Get-SingBoxProcesses).Count -gt 0) {
                                Write-WinVpnLog -Message 'Процесс sing-box запущен.'
                                $sbFailures = 0
                                $sbNextTry = [DateTime]::MinValue
                            } else {
                                $sbFailures++
                                $delays = @(5, 15, 60)
                                $idx = [Math]::Min($sbFailures - 1, $delays.Count - 1)
                                $delay = $delays[$idx]
                                $errTail = ''
                                if (Test-Path -LiteralPath $bootErr) {
                                    $errTail = (Get-Content -LiteralPath $bootErr -Tail 5 -ErrorAction SilentlyContinue) -join ' | '
                                }
                                Write-WinVpnLog -Message "sing-box сразу завершился (повтор через $delay с): $errTail"
                                $sbNextTry = [DateTime]::UtcNow.AddSeconds($delay)
                            }
                        } catch {
                            $sbFailures++
                            $sbNextTry = [DateTime]::UtcNow.AddSeconds(15)
                            Write-WinVpnLog -Message "Ошибка запуска sing-box: $($_.Exception.Message)"
                        }
                    }
                }
            }
            # 6.5. Тихое фоновое самолечение ИИ (раз в час или через 20 с после смены сети)
            $sbAliveNow = ((Get-SingBoxProcesses).Count -gt 0)
            if ($sbAliveNow -and $null -ne $settings) {
                $shouldHealAi = $false
                if ($null -ne $pendingAiHealUtc -and [DateTime]::UtcNow -ge $pendingAiHealUtc) {
                    $shouldHealAi = $true
                    $pendingAiHealUtc = $null
                } elseif (([DateTime]::UtcNow - $lastAiHealUtc).TotalSeconds -ge 3600) {
                    $shouldHealAi = $true
                }
                if ($shouldHealAi) {
                    $lastAiHealUtc = [DateTime]::UtcNow
                    try {
                        $null = Invoke-BackgroundAiHeal -BudgetSec 25
                    } catch {
                        Write-WinVpnLog -Message "Ошибка фонового автоподбора ИИ: $($_.Exception.Message)"
                    }
                    $lastClashSummaryUtc = [DateTime]::MinValue
                }
            }

            # 7. Публикация безопасного состояния для значка в трее
            $globalVpn = ($null -ne $settings -and $settings.PSObject.Properties['global_vpn_mode'] -and [bool]$settings.global_vpn_mode)
            if ($sbAliveNow) {
                if (([DateTime]::UtcNow - $lastClashSummaryUtc).TotalSeconds -ge 30) {
                    $sum = Get-ClashVpnSummary -Settings $settings
                    $cachedActiveNode = [string]$sum.ActiveLabel
                    $cachedActiveTag = [string]$sum.ActiveTag
                    $cachedTopNodes = @($sum.TopNodes)
                    $lastClashSummaryUtc = [DateTime]::UtcNow
                }
                $dupPaused = ($notifiedDupSession -and [DateTime]::UtcNow -lt $ikeNextTry)
                Publish-ActiveVpnStatus -Settings $settings -ActiveNode $cachedActiveNode -ActiveTag $cachedActiveTag -TopNodes $cachedTopNodes -CurrentHost $currentHost -DupSessionPaused $dupPaused -LastAuthFail $lastAuthFail
            } else {
                Write-PublicStatus -State 'err' -Title 'sing-box не запущен' -Sub 'Ожидание перезапуска' -Paused $false -GlobalVpn $globalVpn -WorkStatus 'Остановлен'
            }
        } catch {
            Write-WinVpnLog -Message "Неожиданная ошибка в цикле сторожа: $($_.Exception.Message)"
        }

        for ($w = 0; $w -lt 10; $w++) {
            if ((Test-Path -LiteralPath $script:ReloadFlagPath) -or (Test-Path -LiteralPath $script:PausedFlagPath)) {
                break
            }
            Start-Sleep -Seconds 1
        }
    }
} finally {
    try { $mutex.ReleaseMutex() } catch { $null = $_ }
    $mutex.Dispose()
}
