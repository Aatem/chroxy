# Chroxy (Windows): обработчики вкладок «Списки / Профили» и «Проверка / Диагностика» (подключается из gui.ps1).

$script:BtnOpenLists.Add_Click({
    if (Test-Path -LiteralPath $script:WinVpnLists) {
        Start-Process explorer.exe $script:WinVpnLists
    } else {
        $fallbackDir = Join-Path (Split-Path -Parent $PSScriptRoot) 'lists'
        if (Test-Path -LiteralPath $fallbackDir) {
            Start-Process explorer.exe $fallbackDir
        }
    }
})

$script:BtnOpenNetSettings.Add_Click({
    try { Start-Process 'ms-settings:network' } catch { $null = $_ }
})

function Invoke-GuiProfileExport {
    param([switch]$AsTemplate)
    $dlg = New-Object Microsoft.Win32.SaveFileDialog
    $dlg.Title = if ($AsTemplate) { 'Шаблон настроек для коллеги Chroxy' } else { 'Экспорт списков и настроек Chroxy' }
    $dlg.Filter = 'Профиль Chroxy (*.json)|*.json'
    $prefix = if ($AsTemplate) { 'Chroxy-Template' } else { 'Chroxy-Profile' }
    $dlg.FileName = "$prefix-$(Get-Date -Format 'yyyyMMdd').json"
    $desk = [Environment]::GetFolderPath('Desktop')
    if (-not [string]::IsNullOrWhiteSpace($desk) -and (Test-Path -LiteralPath $desk)) {
        $dlg.InitialDirectory = $desk
    }
    if ($dlg.ShowDialog() -ne $true) { return }
    try {
        $fallbackDir = Join-Path (Split-Path -Parent $PSScriptRoot) 'lists'
        $svcsOv = [ordered]@{}
        foreach ($sid in $script:AiServiceIds) {
            if ($AsTemplate) {
                $nv = ''
                $hasSaved = $false
            } else {
                $nv = ([string]$script:AiNodeCombos[$sid].Text).Trim()
                if ($script:SubNodeLabelToTag.ContainsKey($nv)) { $nv = [string]$script:SubNodeLabelToTag[$nv] }
                elseif ($nv -match '^(.+?)\s+·\s+\d+\s*мс$') { $nv = $Matches[1].Trim() }
                $hasSaved = [bool]$script:AiServiceSavedLink[$sid]
            }
            $svcsOv[$sid] = @{
                auto           = [bool]$script:AiAutoBoxes[$sid].IsChecked
                node           = $nv
                has_saved_link = $hasSaved
                killswitch     = [bool]$script:AiKsBoxes[$sid].IsChecked
            }
        }
        $override = @{
            work_vpn_enabled      = [bool]$script:ChkWorkVpn.IsChecked
            work_vpn_auto_host    = [bool]$script:ChkWorkAutoHost.IsChecked
            work_vpn_host         = (Normalize-HostInput -Raw $script:TxtWorkHost.Text)
            work_vpn_pool         = @(Split-WorkHostPool -RawPool $script:TxtWorkPool.Text)
            work_vpn_subnet       = (Format-Ipv4Cidr -Cidr $script:TxtWorkSubnet.Text)
            work_vpn_check_host   = (Normalize-HostInput -Raw $script:TxtWorkCheckHost.Text)
            ai_dedicated_enabled  = [bool]$script:ChkAiDedicated.IsChecked
            ai_killswitch_enabled = [bool]$script:ChkAiKillSwitch.IsChecked
            ai_services           = $svcsOv
            tray_enabled          = [bool]$script:ChkTrayIcon.IsChecked
            ads_block_enabled     = [bool]$script:ChkAdsBlock.IsChecked
            global_vpn_mode       = [bool]$script:ChkGlobalVpn.IsChecked
        }
        Export-WinVpnProfile -DestinationPath $dlg.FileName -FallbackListsDir $fallbackDir -AsTemplate:$AsTemplate -SettingsOverride $override
        if ($AsTemplate) {
            $script:TxtLog.AppendText("[$((Get-Date).ToString('HH:mm:ss'))] Шаблон для коллеги сохранён в $($dlg.FileName).`r`n")
            $script:TxtLog.ScrollToEnd()
            [void](Show-GuiMessage -Title 'Шаблон для коллеги готов' -Text "Файл сохранён:`n$($dlg.FileName)`n`nВ шаблон вошли: параметры доп. IKEv2 VPN, списки доменов и программ, блокировка рекламы, ИИ-режим и Kill-Switch.`nВаша ссылка подписки, логин, пароль и привязка к личным узлам автоматически удалены.")
        } else {
            $script:TxtLog.AppendText("[$((Get-Date).ToString('HH:mm:ss'))] Профиль экспортирован в $($dlg.FileName).`r`n")
            $script:TxtLog.ScrollToEnd()
            [void](Show-GuiMessage -Title 'Экспорт завершён' -Text "Списки и настройки сохранены в:`n$($dlg.FileName)`n`nПароли и ссылка подписки в файл не включаются.")
        }
    } catch {
        $errTitle = if ($AsTemplate) { 'Ошибка экспорта шаблона' } else { 'Ошибка экспорта' }
        [void](Show-GuiMessage -Title $errTitle -Text (Format-HumanError $_.Exception.Message) -Icon 'Error')
    }
}

$script:BtnExportTemplate.Add_Click({ Invoke-GuiProfileExport -AsTemplate })
$script:BtnExportProfile.Add_Click({ Invoke-GuiProfileExport })

$script:BtnImportProfile.Add_Click({
    $dlg = New-Object Microsoft.Win32.OpenFileDialog
    $dlg.Title = 'Импорт списков и настроек Chroxy'
    $dlg.Filter = 'Профиль Chroxy (*.json)|*.json'
    $desk = [Environment]::GetFolderPath('Desktop')
    if (-not [string]::IsNullOrWhiteSpace($desk) -and (Test-Path -LiteralPath $desk)) {
        $dlg.InitialDirectory = $desk
    }
    if ($dlg.ShowDialog() -eq $true) {
        try {
            $fallbackDir = Join-Path (Split-Path -Parent $PSScriptRoot) 'lists'
            $imp = Import-WinVpnProfile -SourcePath $dlg.FileName -FallbackListsDir $fallbackDir
            if ($null -ne $imp.Settings) {
                $s = $imp.Settings
                if ($s.PSObject.Properties['sub_url'] -and ([string]$s.sub_url) -match '^https?://\S+$') {
                    $script:TxtSubUrl.Text = ([string]$s.sub_url).Trim()
                    Sync-SubUrlValidation
                }
                if ($s.PSObject.Properties['work_vpn_enabled']) { $script:ChkWorkVpn.IsChecked = [bool]$s.work_vpn_enabled }
                if ($s.PSObject.Properties['work_vpn_auto_host']) { $script:ChkWorkAutoHost.IsChecked = [bool]$s.work_vpn_auto_host }
                if ($s.PSObject.Properties['work_vpn_host'] -and -not [string]::IsNullOrWhiteSpace([string]$s.work_vpn_host)) {
                    $script:TxtWorkHost.Text = Normalize-HostInput -Raw ([string]$s.work_vpn_host)
                }
                if ($s.PSObject.Properties['work_vpn_pool']) {
                    $script:TxtWorkPool.Text = (Split-WorkHostPool -RawPool $s.work_vpn_pool) -join ', '
                }
                if ($s.PSObject.Properties['work_vpn_subnet']) {
                    $script:TxtWorkSubnet.Text = Format-Ipv4Cidr -Cidr ([string]$s.work_vpn_subnet)
                }
                if ($s.PSObject.Properties['work_vpn_check_host']) {
                    $script:TxtWorkCheckHost.Text = Normalize-HostInput -Raw ([string]$s.work_vpn_check_host)
                }
                $script:UpdatingAiToggles = $true
                try {
                    if ($s.PSObject.Properties['ai_dedicated_enabled']) { $script:ChkAiDedicated.IsChecked = [bool]$s.ai_dedicated_enabled }
                    $globalKsImp = ($s.PSObject.Properties['ai_killswitch_enabled'] -and [bool]$s.ai_killswitch_enabled)
                    $script:ChkAiKillSwitch.IsChecked = $globalKsImp
                    $impSvcs = if ($s.PSObject.Properties['ai_services']) { $s.ai_services } else { $null }
                    foreach ($sid in $script:AiServiceIds) {
                        $script:AiAutoBoxes[$sid].IsChecked = $true
                        $script:AiKsBoxes[$sid].IsChecked = $globalKsImp
                        $script:AiNodeCombos[$sid].Text = ''
                        $script:AiServiceSavedLink[$sid] = $false
                        if ($null -ne $impSvcs -and $impSvcs.PSObject.Properties[$sid] -and $null -ne $impSvcs.$sid) {
                            $c = $impSvcs.$sid
                            $script:AiAutoBoxes[$sid].IsChecked = if ($c.PSObject.Properties['auto']) { [bool]$c.auto } else { $true }
                            if ($c.PSObject.Properties['node']) { $script:AiNodeCombos[$sid].Text = [string]$c.node }
                            if ($c.PSObject.Properties['killswitch'] -and [bool]$c.killswitch) { $script:AiKsBoxes[$sid].IsChecked = $true }
                            if ($c.PSObject.Properties['has_saved_link'] -and [bool]$c.has_saved_link) { $script:AiServiceSavedLink[$sid] = $true }
                        }
                    }
                } finally {
                    $script:UpdatingAiToggles = $false
                }
                Sync-AiMasterCheckboxes
                if ($s.PSObject.Properties['tray_enabled']) { $script:ChkTrayIcon.IsChecked = [bool]$s.tray_enabled }
                if ($s.PSObject.Properties['ads_block_enabled']) { $script:ChkAdsBlock.IsChecked = [bool]$s.ads_block_enabled }
                if ($s.PSObject.Properties['global_vpn_mode']) { $script:ChkGlobalVpn.IsChecked = [bool]$s.global_vpn_mode }
                Sync-SectionVisibility
                Sync-WorkHostMode
            }
            Refresh-CustomDomainList
            $script:TxtLog.AppendText("[$((Get-Date).ToString('HH:mm:ss'))] Импортировано записей в списки: $($imp.AddedCount).`r`n")
            $script:TxtLog.ScrollToEnd()
            if ($imp.IsTemplate) {
                if (-not $script:IsInstalled) { $script:MainTabs.SelectedIndex = 0 }
                [void](Show-GuiMessage -Title 'Шаблон коллеги загружен' -Text "Новых записей в списки добавлено: $($imp.AddedCount).`nПараметры рабочего VPN, рекламы и ИИ перенесены на вкладку «Настройка».`n`nОсталось ввести вашу ссылку подписки VPN и логин/пароль рабочего VPN и нажать «Установить и запустить».")
            } else {
                [void](Show-GuiMessage -Title 'Импорт завершён' -Text "Импортировано новых записей в списки: $($imp.AddedCount).`nПараметры без паролей перенесены на вкладку «Настройка» — если меняли их, нажмите «Сохранить и применить».")
            }
            if ($script:IsInstalled -and $imp.AddedCount -gt 0) {
                Start-GuiAction -Action 'update' -Label 'Применяем импортированные списки...'
            }
        } catch {
            [void](Show-GuiMessage -Title 'Ошибка импорта' -Text (Format-HumanError $_.Exception.Message) -Icon 'Error')
        }
    }
})

$script:BtnOpenLogs.Add_Click({
    if (Test-Path -LiteralPath $script:WinVpnLogs) {
        Start-Process explorer.exe $script:WinVpnLogs
    }
})

$script:BtnExportDiag.Add_Click({
    Start-GuiAction -Action 'export-diag' -Label 'Собираем отчёт для помощи...'
})

$script:BtnSwitchNode.Add_Click({
    $sel = $script:CmbActiveNode.SelectedItem
    if ($null -eq $sel -or -not $sel.Tag) { return }
    $tag = [string]$sel.Tag
    Start-GuiAction -Action 'switch-node' -Label "Переключаем узел на $tag..." -Params @{ NodeTag = $tag }
})

$script:BtnPingNodes.Add_Click({
    Start-GuiAction -Action 'ping-nodes' -Label 'Замеряем пинг узлов...'
})

$script:CmbAiGroup.Add_SelectionChanged({
    Refresh-AiGroupNodesDropdown
})

$script:BtnSwitchAiNode.Add_Click({
    $sel = $script:CmbActiveAiNode.SelectedItem
    if ($null -eq $sel -or -not $sel.Tag) { return }
    $tag = [string]$sel.Tag
    $grpSel = $script:CmbAiGroup.SelectedItem
    $grpTag = if ($null -ne $grpSel -and $grpSel.Tag) { [string]$grpSel.Tag } else { 'AI' }
    Start-GuiAction -Action 'switch-ai-node' -Label "Переключаем ИИ-узел ($grpTag) на $tag..." -Params @{ NodeTag = $tag; GroupTag = $grpTag }
})

$script:BtnPingAiNodes.Add_Click({
    $grpSel = $script:CmbAiGroup.SelectedItem
    $grpTag = if ($null -ne $grpSel -and $grpSel.Tag) { [string]$grpSel.Tag } else { 'AI' }
    Start-GuiAction -Action 'ping-ai-nodes' -Label "Замеряем пинг ИИ-узлов ($grpTag)..." -Params @{ GroupTag = $grpTag }
})

$script:BtnPickCleanAllAi.Add_Click({
    Start-GuiAction -Action 'auto-pick-all-ai' -Label 'Проверяем и подбираем чистые узлы для всех ИИ...'
})

$onAiPickClick = {
    param($srcBtn, $clickArgs)
    $null = $clickArgs
    $svc = if ($null -ne $srcBtn -and $srcBtn.Tag) { [string]$srcBtn.Tag } else { 'gemini' }
    $meta = Resolve-AiServiceAlias -Service $svc
    Start-GuiAction -Action 'pick-clean-ai' -Label "Подбираем чистый узел для $($meta.Title)..." -Params @{ Service = $meta.Id }
}
$script:BtnPickCleanGoogleRow.Add_Click($onAiPickClick)

$aiPickBtnBindings = @(
    @{ Btn = $script:BtnPickCleanGoogle; Service = 'gemini' },
    @{ Btn = $script:BtnPickCleanClaude; Service = 'claude' },
    @{ Btn = $script:BtnPickCleanChatGpt; Service = 'chatgpt' },
    @{ Btn = $script:BtnPickCleanCursor; Service = 'cursor' },
    @{ Btn = $script:BtnPickCleanPerplexity; Service = 'perplexity' }
)
foreach ($binding in $aiPickBtnBindings) {
    $binding.Btn.Tag = $binding.Service
    $binding.Btn.Add_Click($onAiPickClick)
}

$script:BtnTestRoute.Add_Click({
    $raw = $script:TxtCustomDomain.Text
    if ([string]::IsNullOrWhiteSpace($raw)) {
        [void](Show-GuiMessage -Text 'Введите домен или ссылку, чтобы проверить маршрут.')
        return
    }
    $fallbackDir = Join-Path (Split-Path -Parent $PSScriptRoot) 'lists'
    Start-GuiAction -Action 'route-test' -Label 'Проверяем маршрут сайта...' -Params @{
        RawDomain        = $raw
        FallbackListsDir = $fallbackDir
    }
})

$script:CmbDomainList.Add_SelectionChanged({
    if ($null -ne $script:LstCustomDomains) {
        Refresh-CustomDomainList
    }
})

$script:LstCustomDomains.Add_SelectionChanged({
    if ($null -ne $script:BtnRemoveDomain) {
        $script:BtnRemoveDomain.IsEnabled = (-not $script:Sync.Busy) -and ($null -ne $script:LstCustomDomains.SelectedItem)
    }
})

$script:BtnAddDomain.Add_Click({
    $raw = $script:TxtCustomDomain.Text
    if ([string]::IsNullOrWhiteSpace($raw)) { return }
    $key = Get-SelectedListKey
    $fallbackDir = Join-Path (Split-Path -Parent $PSScriptRoot) 'lists'
    try {
        if ($key -eq 'apps') {
            $addRes = Add-AppToUserList -RawInput $raw -FallbackListsDir $fallbackDir
            $addedItem = $addRes.App
        } else {
            $addRes = Add-DomainToUserList -ListKey $key -RawInput $raw -FallbackListsDir $fallbackDir
            $addedItem = $addRes.Domain
        }
        $script:TxtCustomDomain.Text = ''
        Refresh-CustomDomainList
        $script:TxtLog.AppendText("[$((Get-Date).ToString('HH:mm:ss'))] Добавлено '$addedItem' в список '$key'.`r`n")
        $script:TxtLog.ScrollToEnd()
        if ($script:IsInstalled) {
            Start-GuiAction -Action 'update' -Label "Применяем '$addedItem'..."
        }
    } catch {
        [void](Show-GuiMessage -Text (Format-HumanError $_.Exception.Message) -Icon 'Warning')
    }
})

$script:TxtCustomDomain.Add_KeyDown({
    if ($_.Key -eq 'Return' -and $script:BtnAddDomain.IsEnabled) {
        $script:BtnAddDomain.RaiseEvent((New-Object System.Windows.RoutedEventArgs([System.Windows.Controls.Primitives.ButtonBase]::ClickEvent)))
    }
})

$script:BtnRemoveDomain.Add_Click({
    $sel = $script:LstCustomDomains.SelectedItem
    if ($null -eq $sel) {
        [void](Show-GuiMessage -Text 'Выберите элемент в списке, чтобы удалить его.')
        return
    }
    $entry = [string]$sel
    $key = Get-SelectedListKey
    $fallbackDir = Join-Path (Split-Path -Parent $PSScriptRoot) 'lists'
    $removed = if ($key -eq 'apps') {
        Remove-AppFromUserList -AppName $entry -FallbackListsDir $fallbackDir
    } else {
        Remove-DomainFromUserList -ListKey $key -Domain $entry -FallbackListsDir $fallbackDir
    }
    Refresh-CustomDomainList
    if ($removed) {
        $script:TxtLog.AppendText("[$((Get-Date).ToString('HH:mm:ss'))] Удалено '$entry' из списка '$key'.`r`n")
        $script:TxtLog.ScrollToEnd()
        if ($script:IsInstalled) {
            Start-GuiAction -Action 'update' -Label "Обновляем правила после удаления '$entry'..."
        }
    }
})
