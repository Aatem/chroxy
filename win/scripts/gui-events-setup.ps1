# Chroxy (Windows): обработчики вкладки «Настройка» и верхней панели действий (подключается из gui.ps1).

function Format-SingleLineClipboard([string]$Raw) {
    if ([string]::IsNullOrEmpty($Raw)) { return '' }
    return (($Raw -replace '[\r\n]+', '')).Trim()
}

function Set-AllAiKillSwitches([bool]$Val) {
    if ($script:UpdatingAiToggles) { return }
    $script:UpdatingAiToggles = $true
    try {
        foreach ($sid in $script:AiServiceIds) { $script:AiKsBoxes[$sid].IsChecked = $Val }
        $script:ChkAiAllKs.IsChecked = $Val
        $script:ChkAiKillSwitch.IsChecked = $Val
    } finally {
        $script:UpdatingAiToggles = $false
    }
}

$script:ChkWorkVpn.Add_Checked({
    Sync-SectionVisibility
    Sync-WorkHostMode
    if (-not $script:Sync.Busy) {
        $script:TxtWorkUser.IsEnabled = $true
        $script:BtnPasteWorkUser.IsEnabled = $true
        $script:TxtWorkPass.IsEnabled = $true
        $script:TxtWorkPassPlain.IsEnabled = $true
        $script:BtnTogglePass.IsEnabled = $true
        $script:BtnPasteWorkPass.IsEnabled = $true
    }
})
$script:ChkWorkVpn.Add_Unchecked({
    Sync-SectionVisibility
    Sync-WorkHostMode
    if (-not $script:Sync.Busy) {
        $script:TxtWorkUser.IsEnabled = $false
        $script:BtnPasteWorkUser.IsEnabled = $false
        $script:TxtWorkPass.IsEnabled = $false
        $script:TxtWorkPassPlain.IsEnabled = $false
        $script:BtnTogglePass.IsEnabled = $false
        $script:BtnPasteWorkPass.IsEnabled = $false
    }
})

$script:BtnPasteWorkUser.Add_Click({
    try {
        $clip = Format-SingleLineClipboard -Raw ([System.Windows.Clipboard]::GetText())
        if (-not [string]::IsNullOrWhiteSpace($clip)) {
            $script:TxtWorkUser.Text = $clip
        }
    } catch { $null = $_ }
})

$script:BtnPasteWorkPass.Add_Click({
    try {
        $clip = Format-SingleLineClipboard -Raw ([System.Windows.Clipboard]::GetText())
        if (-not [string]::IsNullOrWhiteSpace($clip)) {
            if ($script:ShowWorkPass) {
                $script:TxtWorkPassPlain.Text = $clip
            } else {
                $script:TxtWorkPass.Password = $clip
            }
        }
    } catch { $null = $_ }
})

$script:BtnTogglePass.Add_Click({
    if ($script:ShowWorkPass) {
        $script:TxtWorkPass.Password = $script:TxtWorkPassPlain.Text
        $script:TxtWorkPassPlain.Visibility = [System.Windows.Visibility]::Collapsed
        $script:TxtWorkPass.Visibility = [System.Windows.Visibility]::Visible
        $script:BtnTogglePass.Content = 'Показать'
        $script:ShowWorkPass = $false
    } else {
        $script:TxtWorkPassPlain.Text = $script:TxtWorkPass.Password
        $script:TxtWorkPass.Visibility = [System.Windows.Visibility]::Collapsed
        $script:TxtWorkPassPlain.Visibility = [System.Windows.Visibility]::Visible
        $script:BtnTogglePass.Content = 'Скрыть'
        $script:ShowWorkPass = $true
    }
})

$script:ChkWorkAutoHost.Add_Checked({
    $script:TxtWorkHostInfo.Text = ''
    $script:TxtWorkHostInfo.Visibility = [System.Windows.Visibility]::Collapsed
    $script:LastWorkHostOk = $null
    Sync-WorkHostMode
})
$script:ChkWorkAutoHost.Add_Unchecked({
    $script:TxtWorkHostInfo.Text = ''
    $script:TxtWorkHostInfo.Visibility = [System.Windows.Visibility]::Collapsed
    $script:LastWorkHostOk = $null
    Sync-WorkHostMode
})

$script:BtnPickWorkHost.Add_Click({
    $poolList = @(Split-WorkHostPool -RawPool $script:TxtWorkPool.Text)
    if ($poolList.Count -eq 0) {
        [void](Show-GuiMessage -Text 'Заполните поле «Пул серверов» хотя бы одним доменом или IPv4 через запятую.' -Icon 'Warning')
        return
    }
    Start-GuiAction -Action 'pick-work-host' -Label 'Подбираем лучший сервер IKEv2...' -Params @{ WorkPool = $poolList }
})

$script:BtnCheckUpdate.Add_Click({
    Start-GuiAction -Action 'check-update' -Label 'Проверяем обновления на GitHub...'
})

$script:BtnDownloadUpdate.Add_Click({
    $targetUrl = if (-not [string]::IsNullOrWhiteSpace($script:LatestReleaseUrl)) { $script:LatestReleaseUrl } else { "https://github.com/$($script:GithubRepo)/releases/latest" }
    try { Start-Process $targetUrl } catch { $null = $_ }
})

$script:BtnDismissUpdate.Add_Click({
    $script:BannerUpdate.Visibility = [System.Windows.Visibility]::Collapsed
})

$script:ChkAiDedicated.Add_Checked({
    if ($script:UpdatingAiToggles) { return }
    Sync-SectionVisibility
    if (-not $script:Sync.Busy) {
        Set-UiBusy -Busy $false -Label $script:TxtProgressLabel.Text
        $sub = $script:TxtSubUrl.Text.Trim()
        if ($script:AiNodeCombos['claude'].Items.Count -eq 0 -and ($sub -match '^https?://\S+$')) {
            Start-GuiAction -Action 'load-sub-nodes' -Label 'Загружаем список узлов из подписки...' -Params @{ SubUrl = $sub }
        }
    }
})
$script:ChkAiDedicated.Add_Unchecked({
    if ($script:UpdatingAiToggles) { return }
    Sync-SectionVisibility
    if (-not $script:Sync.Busy) { Set-UiBusy -Busy $false -Label $script:TxtProgressLabel.Text }
})

$script:ChkAiAllAuto.Add_Checked({
    if ($script:UpdatingAiToggles) { return }
    $script:UpdatingAiToggles = $true
    try {
        foreach ($sid in $script:AiServiceIds) { $script:AiAutoBoxes[$sid].IsChecked = $true }
    } finally { $script:UpdatingAiToggles = $false }
    Sync-SectionVisibility
})
$script:ChkAiAllAuto.Add_Unchecked({
    if ($script:UpdatingAiToggles) { return }
    $script:UpdatingAiToggles = $true
    try {
        foreach ($sid in $script:AiServiceIds) { $script:AiAutoBoxes[$sid].IsChecked = $false }
    } finally { $script:UpdatingAiToggles = $false }
    Sync-SectionVisibility
})

$script:ChkAiAllKs.Add_Checked({ Set-AllAiKillSwitches -Val $true })
$script:ChkAiAllKs.Add_Unchecked({ Set-AllAiKillSwitches -Val $false })
$script:ChkAiKillSwitch.Add_Checked({ Set-AllAiKillSwitches -Val $true })
$script:ChkAiKillSwitch.Add_Unchecked({ Set-AllAiKillSwitches -Val $false })

$onAiPasteClick = {
    param($srcBtn, $clickArgs)
    $null = $clickArgs
    $sidKey = if ($null -ne $srcBtn -and $srcBtn.Tag) { [string]$srcBtn.Tag } else { '' }
    if ([string]::IsNullOrWhiteSpace($sidKey) -or -not $script:AiNodeCombos.ContainsKey($sidKey)) { return }
    try {
        $clip = Format-SingleLineClipboard -Raw ([System.Windows.Clipboard]::GetText())
        if (-not [string]::IsNullOrWhiteSpace($clip)) {
            $script:AiNodeCombos[$sidKey].Text = $clip
            Sync-AiSavedHints
        }
    } catch { $null = $_ }
}

foreach ($sid in $script:AiServiceIds) {
    $svcKey = $sid
    $script:AiAutoBoxes[$svcKey].Add_Checked({ Sync-SectionVisibility; Sync-AiMasterCheckboxes; Sync-AiSavedHints })
    $script:AiAutoBoxes[$svcKey].Add_Unchecked({ Sync-SectionVisibility; Sync-AiMasterCheckboxes; Sync-AiSavedHints })
    $script:AiKsBoxes[$svcKey].Add_Checked({ Sync-AiMasterCheckboxes })
    $script:AiKsBoxes[$svcKey].Add_Unchecked({ Sync-AiMasterCheckboxes })
    $script:AiNodeCombos[$svcKey].Add_LostFocus({ Sync-AiSavedHints })
    $script:AiNodeCombos[$svcKey].Add_SelectionChanged({
        param($cmbSender, $selArgs)
        $null = $cmbSender
        $null = $selArgs
        if ($null -ne $script:Window) {
            $null = $script:Window.Dispatcher.BeginInvoke([Action]{ Sync-AiSavedHints })
        }
    })
    $script:AiPasteBtns[$svcKey].Tag = $svcKey
    $script:AiPasteBtns[$svcKey].Add_Click($onAiPasteClick)
}

$script:TxtSubUrl.Add_TextChanged({
    Sync-SubUrlValidation
})

$script:BtnLoadAiNodes.Add_Click({
    $sub = $script:TxtSubUrl.Text.Trim()
    if ($sub -notmatch '^https?://\S+$') {
        [void](Show-GuiMessage -Text 'Сначала вставьте корректную ссылку подписки VPN (начинается с http:// или https://).' -Icon 'Warning')
        return
    }
    Start-GuiAction -Action 'load-sub-nodes' -Label 'Загружаем список узлов из подписки...' -Params @{ SubUrl = $sub }
})

$script:BtnPasteSub.Add_Click({
    try {
        $clip = Format-SingleLineClipboard -Raw ([System.Windows.Clipboard]::GetText())
        if (-not [string]::IsNullOrWhiteSpace($clip)) {
            $script:TxtSubUrl.Text = $clip
            if ([bool]$script:ChkAiDedicated.IsChecked -and ($clip -match '^https?://\S+$') -and (-not $script:Sync.Busy)) {
                Start-GuiAction -Action 'load-sub-nodes' -Label 'Загружаем список узлов из подписки...' -Params @{ SubUrl = $clip }
            }
        }
    } catch { $null = $_ }
})

$script:BtnBulbaSub.Add_Click({
    try { Start-Process $script:SubscriptionReferralUrl } catch { $null = $_ }
})

$script:BtnCheck.Add_Click({
    Start-GuiAction -Action 'check' -Label 'Проверяем каналы...'
})

$script:BtnRestartAll.Add_Click({
    Start-GuiAction -Action 'restart-all' -Label 'Перезапускаем туннели и очищаем DNS...'
})

$script:BtnToggle.Add_Click({
    Start-GuiAction -Action 'toggle' -Label 'Переключаем Chroxy...'
})

$script:BtnGlobalMode.Add_Click({
    Start-GuiAction -Action 'toggle-global' -Label 'Переключаем режим трафика...'
})

$script:BtnUpdate.Add_Click({
    Start-GuiAction -Action 'update' -Label 'Обновляем подписку и списки...'
})

$script:BtnInstall.Add_Click({
    $sub = $script:TxtSubUrl.Text.Trim()
    if ($sub -notmatch '^https?://\S+$') {
        [void](Show-GuiMessage -Text 'Введите корректную ссылку подписки (начинается с http:// или https://).' -Icon 'Warning')
        return
    }
    $workOn = [bool]$script:ChkWorkVpn.IsChecked
    $workAuto = [bool]$script:ChkWorkAutoHost.IsChecked
    $workSubnet = Format-Ipv4Cidr -Cidr $script:TxtWorkSubnet.Text
    $workPool = @(Split-WorkHostPool -RawPool $script:TxtWorkPool.Text)
    $workHost = Normalize-HostInput -Raw $script:TxtWorkHost.Text
    $workCheckHost = Normalize-HostInput -Raw $script:TxtWorkCheckHost.Text
    $user = $script:TxtWorkUser.Text.Trim()
    $pass = if ($script:ShowWorkPass) { $script:TxtWorkPassPlain.Text } else { $script:TxtWorkPass.Password }
    if ($workOn) {
        if ([string]::IsNullOrWhiteSpace($workSubnet)) {
            [void](Show-GuiMessage -Text 'Введите корректную IPv4-подсеть (CIDR, например 10.10.0.0/16).' -Icon 'Warning')
            return
        }
        if ($workAuto) {
            if ($workPool.Count -eq 0) {
                [void](Show-GuiMessage -Text 'Для автоподбора укажите хотя бы один сервер в пуле IKEv2.' -Icon 'Warning')
                return
            }
        } elseif (-not (Test-ValidHostOrIp -HostName $workHost)) {
            [void](Show-GuiMessage -Text 'Введите корректный адрес сервера дополнительного VPN (домен или IPv4, например vpn.example.com).' -Icon 'Warning')
            return
        }
        if (-not [string]::IsNullOrWhiteSpace($workCheckHost) -and -not (Test-ValidHostOrIp -HostName $workCheckHost)) {
            [void](Show-GuiMessage -Text 'Введите корректный хост проверки доступности (домен или IPv4) или оставьте поле пустым.' -Icon 'Warning')
            return
        }
        if ([string]::IsNullOrWhiteSpace($user)) {
            [void](Show-GuiMessage -Text 'Введите логин дополнительного VPN или снимите галочку IKEv2 VPN.' -Icon 'Warning')
            return
        }
        if ([string]::IsNullOrEmpty($pass) -and -not $script:HasSavedPass) {
            [void](Show-GuiMessage -Text 'Введите пароль дополнительного VPN.' -Icon 'Warning')
            return
        }
    }
    $aiDed = [bool]$script:ChkAiDedicated.IsChecked
    $aiKs = [bool]$script:ChkAiKillSwitch.IsChecked
    $trayOn = [bool]$script:ChkTrayIcon.IsChecked
    $adsOn = [bool]$script:ChkAdsBlock.IsChecked
    $globalOn = [bool]$script:ChkGlobalVpn.IsChecked

    $aiSvcsReq = [ordered]@{}
    foreach ($svc in $script:AiServices) {
        $sid = [string]$svc.Id
        $isAuto = [bool]$script:AiAutoBoxes[$sid].IsChecked
        $nodeVal = ([string]$script:AiNodeCombos[$sid].Text).Trim()
        if ($script:SubNodeLabelToTag.ContainsKey($nodeVal)) {
            $nodeVal = [string]$script:SubNodeLabelToTag[$nodeVal]
        } elseif ($nodeVal -match '^(.+?)\s+·\s+\d+\s*мс$') {
            $nodeVal = $Matches[1].Trim()
        }
        $hasSaved = [bool]$script:AiServiceSavedLink[$sid]
        if ($aiDed -and (-not $isAuto) -and [string]::IsNullOrWhiteSpace($nodeVal) -and (-not $hasSaved)) {
            [void](Show-GuiMessage -Text "Для $($svc.Label) снята галочка «Автоузел» — выберите узел из подписки или вставьте ссылку (vless://, trojan://, ss://, hy2://)." -Icon 'Warning')
            return
        }
        $aiSvcsReq[$sid] = [ordered]@{
            auto       = $isAuto
            node       = $nodeVal
            killswitch = [bool]$script:AiKsBoxes[$sid].IsChecked
        }
    }
    $aiSvcsJson = $aiSvcsReq | ConvertTo-Json -Depth 4 -Compress

    Start-GuiAction -Action 'install' -Label 'Применяем настройки Chroxy...' -Params @{
        SubUrl         = $sub
        WorkEnabled    = $workOn
        WorkAutoHost   = $workAuto
        WorkHost       = $workHost
        WorkPool       = $workPool
        WorkSubnet     = $workSubnet
        WorkCheckHost  = $workCheckHost
        WorkUser       = $user
        WorkPass       = $pass
        KeepSavedPass  = $script:HasSavedPass
        AiDedicated    = $aiDed
        AiNode         = ''
        AiServicesJson = $aiSvcsJson
        AiKillSwitch   = $aiKs
        TrayEnabled    = $trayOn
        AdsBlock       = $adsOn
        GlobalVpn      = $globalOn
    }
})

$script:BtnUninstall.Add_Click({
    $res = Show-GuiMessage -Text 'Полностью удалить конфигурацию Chroxy (службы, туннели, подписку, пароли, списки и логи) и вернуть всё в изначальное состояние?' -Title 'Удаление Chroxy' -Buttons 'YesNo' -Icon 'Question'
    if ($res -eq [System.Windows.MessageBoxResult]::Yes) {
        Start-GuiAction -Action 'uninstall' -Label 'Удаление Chroxy...'
    }
})
