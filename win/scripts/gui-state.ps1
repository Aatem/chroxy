# Chroxy (Windows): управление состоянием WPF-формы, фоновым запуском действий и обновлением UI (подключается из gui.ps1).

$script:LastOverallState = 'neutral'
$script:LastCheckStates = @{}
$script:LastRouteKind = ''
$script:LastWorkHostOk = $null
$script:LatestReleaseUrl = "https://github.com/$($script:GithubRepo)/releases/latest"

function Get-StatusTokenName([string]$State) {
    switch ($State) {
        'ok'    { return 'Success' }
        'warn'  { return 'Caution' }
        'err'   { return 'Critical' }
        default { return 'Neutral' }
    }
}

function Show-GuiMessage {
    param(
        [Parameter(Mandatory = $true)][string]$Text,
        [string]$Title = 'Chroxy',
        [string]$Icon = 'Information',
        [string]$Buttons = 'OK'
    )
    $btnEnum = [System.Windows.MessageBoxButton]::$Buttons
    $imgEnum = [System.Windows.MessageBoxImage]::$Icon
    return [System.Windows.MessageBox]::Show($Text, $Title, $btnEnum, $imgEnum)
}

function Set-ComboItems {
    param(
        [Parameter(Mandatory = $true)]$ComboBox,
        [AllowNull()][AllowEmptyCollection()][object[]]$Items = @(),
        [string]$SelectedTag = '',
        [string]$TagKey = 'Tag',
        [string]$LabelKey = 'Label'
    )
    $ComboBox.Items.Clear()
    $matched = $null
    if ($null -ne $Items) {
        foreach ($entry in $Items) {
            if ($null -eq $entry) { continue }
            $tg = if ($entry -is [System.Collections.IDictionary]) { [string]$entry[$TagKey] } else { [string]$entry.$TagKey }
            $lbl = if ($entry -is [System.Collections.IDictionary]) { [string]$entry[$LabelKey] } else { [string]$entry.$LabelKey }
            $ci = New-Object System.Windows.Controls.ComboBoxItem
            $ci.Tag = $tg
            $ci.Content = $lbl
            [void]$ComboBox.Items.Add($ci)
            if (-not [string]::IsNullOrEmpty($SelectedTag) -and $tg -eq $SelectedTag) {
                $matched = $ci
            }
        }
    }
    if ($null -ne $matched) {
        $ComboBox.SelectedItem = $matched
    } elseif ($ComboBox.Items.Count -gt 0) {
        $ComboBox.SelectedIndex = 0
    }
}

function Get-StatusGlyphGeometry([string]$State) {
    $data = switch ($State) {
        'ok'   { 'M 2,6 L 5,9 L 10,3' }
        'warn' { 'M 6,2.5 L 6,6.5 M 6,9 L 6,9.6' }
        'err'  { 'M 3,3 L 9,9 M 9,3 L 3,9' }
        'info' { 'M 6,2.5 L 6,3.1 M 6,5 L 6,9.5' }
        default { 'M 3,6 L 9,6' }
    }
    try {
        return [System.Windows.Media.Geometry]::Parse($data)
    } catch {
        return $null
    }
}

function Set-StatusGlyph($PathControl, [string]$State) {
    if ($null -eq $PathControl) { return }
    $geom = Get-StatusGlyphGeometry -State $State
    if ($null -ne $geom) {
        $PathControl.Data = $geom
    }
}

function Set-DotState($Dot, $Label, [string]$State, [string]$Text) {
    $tok = Get-StatusTokenName $State
    $Dot.Fill = Get-ThemeBrush -Key "SystemFillColor${tok}Brush"
    if (-not [string]::IsNullOrWhiteSpace($Dot.Name)) {
        $script:LastCheckStates[$Dot.Name] = $State
        $glyphMap = @{
            'DotChk1' = $script:GlyphChk1
            'DotChk2' = $script:GlyphChk2
            'DotChk3' = $script:GlyphChk3
            'DotChk4' = $script:GlyphChk4
            'DotChk5' = $script:GlyphChk5
            'DotChk6' = $script:GlyphChk6
            'DotChk7' = $script:GlyphChk7
        }
        if ($glyphMap.ContainsKey($Dot.Name)) {
            Set-StatusGlyph -PathControl $glyphMap[$Dot.Name] -State $State
        }
    }
    $Label.Text = $Text
}

function Set-OverallBadge([string]$State, [string]$Title, [string]$Sub) {
    $script:LastOverallState = $State
    $tok = Get-StatusTokenName $State
    $script:DotOverall.Fill = Get-ThemeBrush -Key "SystemFillColor${tok}Brush"
    Set-StatusGlyph -PathControl $script:GlyphOverall -State $State
    $script:BadgeOverall.Background = Get-ThemeBrush -Key "SystemFillColor${tok}BackgroundBrush"
    $script:BadgeOverall.BorderBrush = Get-ThemeBrush -Key "SystemFillColor${tok}BorderBrush"
    $script:TxtOverallTitle.Foreground = if ($tok -eq 'Neutral') {
        Get-ThemeBrush -Key 'TextFillColorPrimaryBrush'
    } else {
        Get-ThemeBrush -Key "SystemFillColor${tok}Brush"
    }
    $script:TxtOverallTitle.Text = $Title
    $script:TxtOverallSub.Text = $Sub
}

function Set-RouteBannerStyle([string]$Kind) {
    $script:LastRouteKind = $Kind
    $tok = switch ($Kind) {
        'vpn'      { 'Attention' }
        'ai'       { 'Ai' }
        'work'     { 'Caution' }
        'work-vpn' { 'Caution' }
        'reject'   { 'Critical' }
        default    { 'Success' }
    }
    $glyphState = switch ($Kind) {
        'reject' { 'err' }
        'vpn'    { 'info' }
        'ai'     { 'info' }
        'work'     { 'info' }
        'work-vpn' { 'info' }
        default  { 'ok' }
    }
    $script:BannerRoute.Background = Get-ThemeBrush -Key "SystemFillColor${tok}BackgroundBrush"
    $script:BannerRoute.BorderBrush = Get-ThemeBrush -Key "SystemFillColor${tok}BorderBrush"
    if ($null -ne $script:DotRouteIcon) {
        $script:DotRouteIcon.Fill = Get-ThemeBrush -Key "SystemFillColor${tok}Brush"
    }
    Set-StatusGlyph -PathControl $script:GlyphRouteIcon -State $glyphState
}

function Refresh-ThemeDynamicBrushes {
    Sync-GlobalModeButton -Active $script:IsGlobalVpn
    $tok = Get-StatusTokenName $script:LastOverallState
    $script:DotOverall.Fill = Get-ThemeBrush -Key "SystemFillColor${tok}Brush"
    $script:BadgeOverall.Background = Get-ThemeBrush -Key "SystemFillColor${tok}BackgroundBrush"
    $script:BadgeOverall.BorderBrush = Get-ThemeBrush -Key "SystemFillColor${tok}BorderBrush"
    $script:TxtOverallTitle.Foreground = if ($tok -eq 'Neutral') {
        Get-ThemeBrush -Key 'TextFillColorPrimaryBrush'
    } else {
        Get-ThemeBrush -Key "SystemFillColor${tok}Brush"
    }
    $dotMap = @{
        'DotChk1' = $script:DotChk1
        'DotChk2' = $script:DotChk2
        'DotChk3' = $script:DotChk3
        'DotChk4' = $script:DotChk4
        'DotChk5' = $script:DotChk5
        'DotChk6' = $script:DotChk6
        'DotChk7' = $script:DotChk7
    }
    foreach ($dotName in $dotMap.Keys) {
        if ($script:LastCheckStates.ContainsKey($dotName)) {
            $cTok = Get-StatusTokenName ([string]$script:LastCheckStates[$dotName])
            $dotMap[$dotName].Fill = Get-ThemeBrush -Key "SystemFillColor${cTok}Brush"
        }
    }
    if (-not [string]::IsNullOrWhiteSpace($script:LastRouteKind)) {
        Set-RouteBannerStyle -Kind $script:LastRouteKind
    }
    Sync-SubUrlValidation
    if ($null -ne $script:LastWorkHostOk) {
        $wKey = if ([bool]$script:LastWorkHostOk) { 'SystemFillColorSuccessBrush' } else { 'SystemFillColorCautionBrush' }
        $script:TxtWorkHostInfo.Foreground = Get-ThemeBrush -Key $wKey
    }
}

function Sync-SubUrlValidation {
    if ($null -eq $script:TxtSubUrlHint -or $null -eq $script:TxtSubUrl) { return }
    $raw = ([string]$script:TxtSubUrl.Text).Trim()
    if ([string]::IsNullOrWhiteSpace($raw)) {
        $script:TxtSubUrlHint.Text = ''
        $script:TxtSubUrlHint.Visibility = [System.Windows.Visibility]::Collapsed
        return
    }
    if ($raw -match '^https?://\S+$') {
        $script:TxtSubUrlHint.Text = '✓ Ссылка вставлена'
        $script:TxtSubUrlHint.Foreground = Get-ThemeBrush -Key 'SystemFillColorSuccessBrush'
    } else {
        $script:TxtSubUrlHint.Text = 'Ссылка должна начинаться с https:// или http:// без пробелов'
        $script:TxtSubUrlHint.Foreground = Get-ThemeBrush -Key 'SystemFillColorCautionBrush'
    }
    $script:TxtSubUrlHint.Visibility = [System.Windows.Visibility]::Visible
}

function Sync-AiSavedHints {
    if ($null -eq $script:AiSavedHints) { return }
    foreach ($sid in $script:AiServiceIds) {
        if (-not $script:AiSavedHints.ContainsKey($sid) -or $null -eq $script:AiSavedHints[$sid]) { continue }
        $hasSaved = [bool]$script:AiServiceSavedLink[$sid]
        $curText = ([string]$script:AiNodeCombos[$sid].Text).Trim()
        $script:AiSavedHints[$sid].Visibility = if ($hasSaved -and [string]::IsNullOrWhiteSpace($curText)) {
            [System.Windows.Visibility]::Visible
        } else {
            [System.Windows.Visibility]::Collapsed
        }
    }
}

$script:HasSavedPass = $false
$script:IsInstalled = $false
$script:IsGlobalVpn = $false
$script:ShowWorkPass = $false
$script:UpdatingAiToggles = $false
$script:CurrentAiGroups = @()
$script:CurrentAiLegacyNodes = @()
$script:CurrentAiLegacyActive = ''
$script:AiServiceIds = @($script:AiServices | ForEach-Object { [string]$_.Id })
$script:AiServiceSavedLink = @{}
foreach ($sid in $script:AiServiceIds) { $script:AiServiceSavedLink[$sid] = $false }

function Sync-AiMasterCheckboxes {
    if ($script:UpdatingAiToggles) { return }
    $script:UpdatingAiToggles = $true
    try {
        $allAuto = $true
        $allKs = $true
        foreach ($sid in $script:AiServiceIds) {
            if (-not [bool]$script:AiAutoBoxes[$sid].IsChecked) { $allAuto = $false }
            if (-not [bool]$script:AiKsBoxes[$sid].IsChecked) { $allKs = $false }
        }
        $script:ChkAiAllAuto.IsChecked = $allAuto
        $script:ChkAiAllKs.IsChecked = $allKs
        $script:ChkAiKillSwitch.IsChecked = $allKs
    } finally {
        $script:UpdatingAiToggles = $false
    }
}

$script:SubNodeLabelToTag = @{}
function Populate-AiSubNodeCombos([object[]]$Tags) {
    $script:SubNodeLabelToTag = @{}
    foreach ($sid in $script:AiServiceIds) {
        $cmb = $script:AiNodeCombos[$sid]
        $prev = $cmb.Text
        $cmb.Items.Clear()
        foreach ($item in $Tags) {
            if ($item -is [System.Collections.IDictionary]) {
                $lbl = [string]$item['Label']
                $tg = [string]$item['Tag']
                if (-not [string]::IsNullOrWhiteSpace($lbl)) {
                    $script:SubNodeLabelToTag[$lbl] = $tg
                    [void]$cmb.Items.Add($lbl)
                }
            } else {
                $ts = [string]$item
                if (-not [string]::IsNullOrWhiteSpace($ts)) {
                    [void]$cmb.Items.Add($ts)
                }
            }
        }
        $cmb.Text = $prev
    }
    if ($Tags.Count -gt 0) {
        $script:TxtLoadedNodesCount.Text = "Узлов: $($Tags.Count)"
    } else {
        $script:TxtLoadedNodesCount.Text = ''
    }
}

function Refresh-AiGroupNodesDropdown {
    $script:CmbActiveAiNode.Items.Clear()
    if ($script:CurrentAiGroups.Count -gt 0) {
        $selGrp = $script:CmbAiGroup.SelectedItem
        $gTag = if ($null -ne $selGrp -and $selGrp.Tag) { [string]$selGrp.Tag } else { [string]$script:CurrentAiGroups[0].GroupTag }
        $grpObj = $script:CurrentAiGroups | Where-Object { $_.GroupTag -eq $gTag } | Select-Object -First 1
        if ($null -eq $grpObj) { $grpObj = $script:CurrentAiGroups[0] }
        $grpNodes = if ($null -ne $grpObj.Nodes) { @($grpObj.Nodes) } else { @() }
        Set-ComboItems -ComboBox $script:CmbActiveAiNode -Items $grpNodes -SelectedTag ([string]$grpObj.ActiveTag)
        $svcMatch = $script:AiServices | Where-Object { $_.SelectorTag -eq [string]$grpObj.GroupTag } | Select-Object -First 1
        if ($null -ne $svcMatch) {
            $meta = Resolve-AiServiceAlias -Service ([string]$svcMatch.Id)
            $script:BtnPickCleanGoogleRow.Content = 'Авто'
            $script:BtnPickCleanGoogleRow.ToolTip = "Подобрать чистый узел подписки для $($grpObj.Label)"
            $script:BtnPickCleanGoogleRow.Tag = $meta.Id
            $script:BtnPickCleanGoogleRow.Visibility = [System.Windows.Visibility]::Visible
        } else {
            $script:BtnPickCleanGoogleRow.Visibility = [System.Windows.Visibility]::Collapsed
        }
    } elseif ($script:CurrentAiLegacyNodes.Count -gt 0) {
        Set-ComboItems -ComboBox $script:CmbActiveAiNode -Items @($script:CurrentAiLegacyNodes) -SelectedTag $script:CurrentAiLegacyActive
        $script:BtnPickCleanGoogleRow.Visibility = [System.Windows.Visibility]::Collapsed
    }
}

function Sync-GlobalModeButton([bool]$Active) {
    $script:IsGlobalVpn = $Active
    if ($null -eq $script:BtnGlobalMode) { return }
    $script:BtnGlobalMode.ClearValue([System.Windows.Controls.Control]::BackgroundProperty)
    $script:BtnGlobalMode.ClearValue([System.Windows.Controls.Control]::ForegroundProperty)
    if ($Active) {
        $script:BtnGlobalMode.Content = 'Весь трафик: ВКЛ'
        $script:BtnGlobalMode.Style = $script:Window.FindResource('PrimaryButton')
    } else {
        $script:BtnGlobalMode.Content = 'Весь трафик'
        $script:BtnGlobalMode.Style = $script:Window.FindResource('GhostButton')
    }
}

function Get-SelectedListKey {
    $sel = $script:CmbDomainList.SelectedItem
    if ($null -ne $sel -and $sel.Tag) {
        return [string]$sel.Tag
    }
    return 'vpn'
}

function Refresh-CustomDomainList {
    if ($null -eq $script:LstCustomDomains) { return }
    $key = Get-SelectedListKey
    $activePath = Get-ListPathByKey -ListKey $key
    if (-not (Test-Path -LiteralPath $activePath)) {
        $fallbackDir = Join-Path (Split-Path -Parent $PSScriptRoot) 'lists'
        $activePath = Get-ListPathByKey -ListKey $key -ListsDir $fallbackDir
    }
    $script:LstCustomDomains.Items.Clear()
    $items = if ($key -eq 'apps') {
        Read-AppList -Path $activePath
    } else {
        Read-DomainList -Path $activePath
    }
    foreach ($d in $items) {
        [void]$script:LstCustomDomains.Items.Add($d)
    }
    if ($null -ne $script:BtnTestRoute) {
        $script:BtnTestRoute.IsEnabled = (-not $script:Sync.Busy) -and ($key -ne 'apps')
    }
    if ($null -ne $script:BtnRemoveDomain) {
        $script:BtnRemoveDomain.IsEnabled = (-not $script:Sync.Busy) -and ($null -ne $script:LstCustomDomains.SelectedItem)
    }
    if ($null -ne $script:TxtListsEmpty) {
        $script:TxtListsEmpty.Visibility = if ($script:LstCustomDomains.Items.Count -eq 0) {
            [System.Windows.Visibility]::Visible
        } else {
            [System.Windows.Visibility]::Collapsed
        }
    }
    if ($null -ne $script:BannerRoute) {
        $script:BannerRoute.Visibility = [System.Windows.Visibility]::Collapsed
    }
}

function Sync-WorkHostMode {
    $workOn = [bool]$script:ChkWorkVpn.IsChecked
    $autoOn = [bool]$script:ChkWorkAutoHost.IsChecked
    if ($autoOn) {
        $script:LblWorkHost.Text = 'Текущий сервер (подбирается из пула автоматически)'
    } else {
        $script:LblWorkHost.Text = 'Адрес сервера (домен или IP)'
    }
    $script:TxtWorkSubnet.IsEnabled = (-not $script:Sync.Busy) -and $workOn
    $script:TxtWorkCheckHost.IsEnabled = (-not $script:Sync.Busy) -and $workOn
    $script:ChkWorkAutoHost.IsEnabled = (-not $script:Sync.Busy) -and $workOn
    $script:TxtWorkPool.IsEnabled = (-not $script:Sync.Busy) -and $workOn
    $script:TxtWorkHost.IsEnabled = (-not $script:Sync.Busy) -and $workOn -and (-not $autoOn)
    $script:BtnPickWorkHost.IsEnabled = (-not $script:Sync.Busy) -and $workOn
}

function Sync-SectionVisibility {
    $script:PanelWorkFields.Visibility = if ([bool]$script:ChkWorkVpn.IsChecked) {
        [System.Windows.Visibility]::Visible
    } else {
        [System.Windows.Visibility]::Collapsed
    }
    $aiDed = [bool]$script:ChkAiDedicated.IsChecked
    $script:PanelAiNode.Visibility = if ($aiDed) {
        [System.Windows.Visibility]::Visible
    } else {
        [System.Windows.Visibility]::Collapsed
    }
    $script:ChkAiKillSwitch.Visibility = if ($aiDed) {
        [System.Windows.Visibility]::Collapsed
    } else {
        [System.Windows.Visibility]::Visible
    }
    foreach ($sid in $script:AiServiceIds) {
        $isAuto = [bool]$script:AiAutoBoxes[$sid].IsChecked
        $script:AiManualRows[$sid].Visibility = if ($aiDed -and (-not $isAuto)) {
            [System.Windows.Visibility]::Visible
        } else {
            [System.Windows.Visibility]::Collapsed
        }
    }
}

function Load-FormDefaults {
    $script:TxtVersion.Text = "v$($script:WinVpnVersion)"
    $settings = Read-Settings
    $cred = Load-WorkCredentials
    $script:IsInstalled = ($null -ne $settings -and -not [string]::IsNullOrWhiteSpace($settings.sub_url))
    if ($script:IsInstalled) {
        $script:TxtSubUrl.Text = [string]$settings.sub_url
        $script:ChkWorkVpn.IsChecked = [bool]$settings.work_vpn_enabled
        $script:ChkWorkAutoHost.IsChecked = Get-WorkVpnAutoHost -Settings $settings
        $script:BtnInstall.Content = 'Сохранить и применить'
    } else {
        $script:TxtSubUrl.Text = ''
        $script:ChkWorkVpn.IsChecked = $false
        $script:ChkWorkAutoHost.IsChecked = $false
        $script:BtnInstall.Content = 'Установить и запустить'
    }
    $script:LastWorkHostOk = $null
    $script:TxtWorkSubnet.Text = Get-WorkVpnSubnet -Settings $settings
    $script:TxtWorkCheckHost.Text = Get-WorkVpnCheckHost -Settings $settings
    $script:TxtWorkPool.Text = (Get-WorkVpnPool -Settings $settings) -join ', '
    $script:TxtWorkHost.Text = Get-WorkVpnHost -Settings $settings
    $script:TxtWorkHostInfo.Text = ''
    $script:TxtWorkHostInfo.Visibility = [System.Windows.Visibility]::Collapsed
    Sync-SubUrlValidation
    if ($cred -and -not [string]::IsNullOrWhiteSpace($cred.username)) {
        $script:TxtWorkUser.Text = [string]$cred.username
        $script:HasSavedPass = (-not [string]::IsNullOrEmpty($cred.password))
    } else {
        $script:TxtWorkUser.Text = ''
        $script:HasSavedPass = $false
    }
    $script:ShowWorkPass = $false
    $script:TxtWorkPass.Password = ''
    $script:TxtWorkPassPlain.Text = ''
    $script:TxtWorkPass.Visibility = [System.Windows.Visibility]::Visible
    $script:TxtWorkPassPlain.Visibility = [System.Windows.Visibility]::Collapsed
    $script:BtnTogglePass.Content = 'Показать'
    if ($script:HasSavedPass) {
        $script:LblWorkPass.Text = 'Пароль (сохранён)'
    } else {
        $script:LblWorkPass.Text = 'Пароль'
    }

    $script:UpdatingAiToggles = $true
    try {
        foreach ($sid in $script:AiServiceIds) {
            $script:AiAutoBoxes[$sid].IsChecked = $true
            $script:AiKsBoxes[$sid].IsChecked = $false
            $script:AiNodeCombos[$sid].Text = ''
            $script:AiServiceSavedLink[$sid] = $false
        }
        if ($script:IsInstalled) {
            $script:ChkAiDedicated.IsChecked = ($settings.PSObject.Properties['ai_dedicated_enabled'] -and [bool]$settings.ai_dedicated_enabled)
            $legacyAiNode = if ($settings.PSObject.Properties['ai_node']) { [string]$settings.ai_node } else { '' }
            $globalKs = ($settings.PSObject.Properties['ai_killswitch_enabled'] -and [bool]$settings.ai_killswitch_enabled)
            $script:ChkAiKillSwitch.IsChecked = $globalKs
            $svcMap = if ($settings.PSObject.Properties['ai_services']) { $settings.ai_services } else { $null }
            if ($null -ne $svcMap -and @($svcMap.PSObject.Properties).Count -gt 0) {
                foreach ($sid in $script:AiServiceIds) {
                    $prop = $svcMap.PSObject.Properties[$sid]
                    if ($null -ne $prop -and $null -ne $prop.Value) {
                        $c = $prop.Value
                        $isAuto = if ($c.PSObject.Properties['auto']) { [bool]$c.auto } else { $true }
                        $rawN = if ($c.PSObject.Properties['node']) { [string]$c.node } else { '' }
                        $ksVal = $globalKs -or ($c.PSObject.Properties['killswitch'] -and [bool]$c.killswitch)
                        $script:AiAutoBoxes[$sid].IsChecked = $isAuto
                        $script:AiKsBoxes[$sid].IsChecked = $ksVal
                        if ($rawN -match '://') {
                            $script:AiNodeCombos[$sid].Text = ''
                            $script:AiServiceSavedLink[$sid] = $true
                        } else {
                            $script:AiNodeCombos[$sid].Text = $rawN
                            $script:AiServiceSavedLink[$sid] = ($c.PSObject.Properties['has_saved_link'] -and [bool]$c.has_saved_link)
                        }
                    } else {
                        $script:AiKsBoxes[$sid].IsChecked = $globalKs
                    }
                }
            } else {
                foreach ($sid in $script:AiServiceIds) {
                    $script:AiKsBoxes[$sid].IsChecked = $globalKs
                }
                if (-not [string]::IsNullOrWhiteSpace($legacyAiNode)) {
                    $script:AiAutoBoxes['claude'].IsChecked = $false
                    if ($legacyAiNode -match '://') {
                        $script:AiServiceSavedLink['claude'] = $true
                    } else {
                        $script:AiNodeCombos['claude'].Text = $legacyAiNode
                    }
                }
            }
            $script:ChkTrayIcon.IsChecked = if ($settings.PSObject.Properties['tray_enabled'] -and $null -ne $settings.tray_enabled) { [bool]$settings.tray_enabled } else { $true }
            $script:ChkAdsBlock.IsChecked = ($settings.PSObject.Properties['ads_block_enabled'] -and [bool]$settings.ads_block_enabled)
            $gMode = ($settings.PSObject.Properties['global_vpn_mode'] -and [bool]$settings.global_vpn_mode)
            $script:ChkGlobalVpn.IsChecked = $gMode
            Sync-GlobalModeButton -Active $gMode
        } else {
            $script:ChkAiDedicated.IsChecked = $false
            $script:ChkAiKillSwitch.IsChecked = $false
            $script:ChkTrayIcon.IsChecked = $true
            $script:ChkAdsBlock.IsChecked = $false
            $script:ChkGlobalVpn.IsChecked = $false
            Sync-GlobalModeButton -Active $false
        }
    } finally {
        $script:UpdatingAiToggles = $false
    }
    Sync-AiMasterCheckboxes

    $cachedTags = @()
    if ((Test-Path -LiteralPath $script:SubCachePath) -and (Get-Command ConvertFrom-SubscriptionAny -ErrorAction SilentlyContinue)) {
        try {
            $rawSubCache = [System.IO.File]::ReadAllText($script:SubCachePath, [System.Text.Encoding]::UTF8)
            $parsedSub = ConvertFrom-SubscriptionAny -RawText $rawSubCache
            $cachedTags = @($parsedSub.Outbounds | ForEach-Object { [string]$_['tag'] })
        } catch { $null = $_ }
    }
    Populate-AiSubNodeCombos -Tags $cachedTags
    Sync-AiSavedHints
    Sync-SectionVisibility
    Sync-WorkHostMode
    Refresh-CustomDomainList
}

function Set-UiBusy([bool]$Busy, [string]$Label = 'Готово') {
    $script:BtnCheck.IsEnabled = (-not $Busy) -and $script:IsInstalled
    $script:BtnRestartAll.IsEnabled = (-not $Busy) -and $script:IsInstalled
    $script:BtnGlobalMode.IsEnabled = (-not $Busy) -and $script:IsInstalled
    $script:BtnToggle.IsEnabled = (-not $Busy) -and $script:IsInstalled
    $script:BtnUpdate.IsEnabled = (-not $Busy) -and $script:IsInstalled
    $script:BtnCheckUpdate.IsEnabled = (-not $Busy)
    $script:BtnInstall.IsEnabled = (-not $Busy)
    $script:BtnUninstall.IsEnabled = (-not $Busy) -and $script:IsInstalled
    $script:BtnPasteSub.IsEnabled = (-not $Busy)
    $script:BtnBulbaSub.IsEnabled = (-not $Busy)
    $script:TxtSubUrl.IsEnabled = (-not $Busy)
    $script:ChkWorkVpn.IsEnabled = (-not $Busy)
    $script:TxtWorkUser.IsEnabled = (-not $Busy) -and [bool]$script:ChkWorkVpn.IsChecked
    $script:BtnPasteWorkUser.IsEnabled = (-not $Busy) -and [bool]$script:ChkWorkVpn.IsChecked
    $script:TxtWorkPass.IsEnabled = (-not $Busy) -and [bool]$script:ChkWorkVpn.IsChecked
    $script:TxtWorkPassPlain.IsEnabled = (-not $Busy) -and [bool]$script:ChkWorkVpn.IsChecked
    $script:BtnTogglePass.IsEnabled = (-not $Busy) -and [bool]$script:ChkWorkVpn.IsChecked
    $script:BtnPasteWorkPass.IsEnabled = (-not $Busy) -and [bool]$script:ChkWorkVpn.IsChecked
    $script:ChkAiDedicated.IsEnabled = (-not $Busy)
    $script:BtnLoadAiNodes.IsEnabled = (-not $Busy) -and [bool]$script:ChkAiDedicated.IsChecked
    $script:ChkAiAllAuto.IsEnabled = (-not $Busy) -and [bool]$script:ChkAiDedicated.IsChecked
    $script:ChkAiAllKs.IsEnabled = (-not $Busy) -and [bool]$script:ChkAiDedicated.IsChecked
    foreach ($sid in $script:AiServiceIds) {
        $script:AiAutoBoxes[$sid].IsEnabled = (-not $Busy) -and [bool]$script:ChkAiDedicated.IsChecked
        $script:AiKsBoxes[$sid].IsEnabled = (-not $Busy) -and [bool]$script:ChkAiDedicated.IsChecked
        $script:AiNodeCombos[$sid].IsEnabled = (-not $Busy) -and [bool]$script:ChkAiDedicated.IsChecked
        $script:AiPasteBtns[$sid].IsEnabled = (-not $Busy) -and [bool]$script:ChkAiDedicated.IsChecked
    }
    $script:ChkAiKillSwitch.IsEnabled = (-not $Busy)
    $script:ChkTrayIcon.IsEnabled = (-not $Busy)
    $script:ChkAdsBlock.IsEnabled = (-not $Busy)
    $script:ChkGlobalVpn.IsEnabled = (-not $Busy)
    $script:TxtCustomDomain.IsEnabled = (-not $Busy)
    $script:CmbDomainList.IsEnabled = (-not $Busy)
    $script:BtnAddDomain.IsEnabled = (-not $Busy)
    $script:BtnTestRoute.IsEnabled = (-not $Busy) -and ((Get-SelectedListKey) -ne 'apps')
    $script:LstCustomDomains.IsEnabled = (-not $Busy)
    $script:BtnRemoveDomain.IsEnabled = (-not $Busy) -and ($null -ne $script:LstCustomDomains.SelectedItem)
    $script:BtnExportTemplate.IsEnabled = (-not $Busy)
    $script:BtnExportProfile.IsEnabled = (-not $Busy)
    $script:BtnImportProfile.IsEnabled = (-not $Busy)
    $script:BtnExportDiag.IsEnabled = (-not $Busy)
    $script:BtnOpenNetSettings.IsEnabled = (-not $Busy)
    $script:CmbActiveNode.IsEnabled = (-not $Busy) -and $script:IsInstalled -and ($script:CmbActiveNode.Items.Count -gt 0)
    $script:BtnSwitchNode.IsEnabled = (-not $Busy) -and $script:IsInstalled -and ($script:CmbActiveNode.Items.Count -gt 0)
    $script:BtnPingNodes.IsEnabled = (-not $Busy) -and $script:IsInstalled
    $script:CmbAiGroup.IsEnabled = (-not $Busy) -and $script:IsInstalled -and ($script:CmbAiGroup.Items.Count -gt 1)
    $script:CmbActiveAiNode.IsEnabled = (-not $Busy) -and $script:IsInstalled -and ($script:CmbActiveAiNode.Items.Count -gt 0)
    $script:BtnSwitchAiNode.IsEnabled = (-not $Busy) -and $script:IsInstalled -and ($script:CmbActiveAiNode.Items.Count -gt 0)
    $script:BtnPingAiNodes.IsEnabled = (-not $Busy) -and $script:IsInstalled -and ($script:CmbActiveAiNode.Items.Count -gt 0)
    $script:BtnPickCleanGoogleRow.IsEnabled = (-not $Busy) -and $script:IsInstalled
    $script:BtnPickCleanAllAi.IsEnabled = (-not $Busy) -and $script:IsInstalled
    $script:BtnPickCleanGoogle.IsEnabled = (-not $Busy) -and $script:IsInstalled
    $script:BtnPickCleanClaude.IsEnabled = (-not $Busy) -and $script:IsInstalled
    $script:BtnPickCleanChatGpt.IsEnabled = (-not $Busy) -and $script:IsInstalled
    $script:BtnPickCleanCursor.IsEnabled = (-not $Busy) -and $script:IsInstalled
    $script:BtnPickCleanPerplexity.IsEnabled = (-not $Busy) -and $script:IsInstalled
    $fallbackListsDir = Join-Path (Split-Path -Parent $PSScriptRoot) 'lists'
    $script:BtnOpenLists.IsEnabled = (-not $Busy) -and ((Test-Path -LiteralPath $script:WinVpnLists) -or (Test-Path -LiteralPath $fallbackListsDir))
    $script:BtnOpenLogs.IsEnabled = (Test-Path -LiteralPath $script:WinVpnLogs)

    $script:ProgressBar.IsIndeterminate = $Busy
    $script:ProgressBar.Visibility = if ($Busy) {
        [System.Windows.Visibility]::Visible
    } else {
        [System.Windows.Visibility]::Collapsed
    }
    $script:TxtProgressLabel.Text = $Label
    Sync-WorkHostMode
}

$script:Sync = [hashtable]::Synchronized(@{
    Busy              = $false
    Completed         = $false
    LastAction        = ''
    ErrorText         = ''
    StatusText        = 'Готово'
    OverallState      = 'muted'
    OverallTitle      = 'Не установлено'
    OverallSub        = ''
    Paused            = $false
    GlobalVpn         = $false
    Installed         = $false
    Checks            = @()
    VpnNodes          = @()
    ActiveVpnTag      = ''
    AiNodes           = @()
    ActiveAiTag       = ''
    AiGroups          = @()
    CleanGoogleResult = $null
    RouteResult       = $null
    WorkPickResult    = $null
    UpdateResult      = $null
    LoadedSubNodes    = $null
    ExportPath        = ''
    RefreshForm       = $false
    LogQueue          = (New-Object 'System.Collections.Concurrent.ConcurrentQueue[string]')
})

$script:ActiveRunspace = $null
$script:ActivePowerShell = $null
$script:AsyncResult = $null

function Start-GuiAction([string]$Action, [hashtable]$Params = @{}, [string]$Label = 'Выполняется...') {
    if ($script:Sync.Busy) { return }
    $script:Sync.Busy = $true
    $script:Sync.Completed = $false
    $script:Sync.LastAction = $Action
    $script:Sync.ErrorText = ''
    $script:Sync.RouteResult = $null
    $script:Sync.WorkPickResult = $null
    $script:Sync.UpdateResult = $null
    $script:Sync.LoadedSubNodes = $null
    $script:Sync.CleanGoogleResult = $null
    $script:Sync.ExportPath = ''
    $script:Sync.RefreshForm = $false
    $script:Sync.StatusText = $Label
    Set-UiBusy -Busy $true -Label $Label

    $ps = [powershell]::Create()
    $rs = [runspacefactory]::CreateRunspace()
    $rs.ApartmentState = 'MTA'
    $rs.Open()
    $ps.Runspace = $rs
    [void]$ps.AddScript($script:workerBody).AddArgument($script:Sync).AddArgument($Action).AddArgument($Params).AddArgument($PSScriptRoot)

    $script:ActivePowerShell = $ps
    $script:ActiveRunspace = $rs
    $script:AsyncResult = $ps.BeginInvoke()
}

$script:Timer = New-Object System.Windows.Threading.DispatcherTimer
$script:Timer.Interval = [TimeSpan]::FromMilliseconds(150)
$script:Timer.Add_Tick({
    $msg = $null
    $added = $false
    while ($script:Sync.LogQueue.TryDequeue([ref]$msg)) {
        $script:TxtLog.AppendText("[$((Get-Date).ToString('HH:mm:ss'))] $msg`r`n")
        $added = $true
    }
    if ($added) {
        $script:TxtLog.ScrollToEnd()
    }

    if ($script:Sync.Busy) {
        $script:TxtProgressLabel.Text = $script:Sync.StatusText
        return
    }

    if ($script:Sync.Completed) {
        $script:Sync.Completed = $false
        if ($null -ne $script:ActivePowerShell) {
            try { $script:ActivePowerShell.EndInvoke($script:AsyncResult) } catch { $null = $_ }
            try { $script:ActivePowerShell.Dispose() } catch { $null = $_ }
            try { $script:ActiveRunspace.Close(); $script:ActiveRunspace.Dispose() } catch { $null = $_ }
            $script:ActivePowerShell = $null
            $script:ActiveRunspace = $null
            $script:AsyncResult = $null
        }

        if ($script:Sync.RefreshForm) {
            Load-FormDefaults
        } else {
            $script:IsInstalled = [bool]$script:Sync.Installed
        }

        if ($script:Sync.LastAction -in @('check', 'install', 'update', 'toggle', 'toggle-global', 'uninstall', 'switch-node', 'ping-nodes', 'switch-ai-node', 'ping-ai-nodes', 'pick-clean-ai', 'auto-pick-all-ai', 'restart-all')) {
            Set-OverallBadge -State $script:Sync.OverallState -Title $script:Sync.OverallTitle -Sub $script:Sync.OverallSub
            $script:BtnToggle.Content = if ($script:Sync.Paused) { 'Включить' } else { 'Пауза' }
            Sync-GlobalModeButton -Active ([bool]$script:Sync.GlobalVpn)

            if ($script:Sync.Checks.Count -ge 6) {
                Set-DotState -Dot $script:DotChk1 -Label $script:TxtChk1 -State $script:Sync.Checks[0].State -Text $script:Sync.Checks[0].Text
                Set-DotState -Dot $script:DotChk2 -Label $script:TxtChk2 -State $script:Sync.Checks[1].State -Text $script:Sync.Checks[1].Text
                Set-DotState -Dot $script:DotChk3 -Label $script:TxtChk3 -State $script:Sync.Checks[2].State -Text $script:Sync.Checks[2].Text
                Set-DotState -Dot $script:DotChk4 -Label $script:TxtChk4 -State $script:Sync.Checks[3].State -Text $script:Sync.Checks[3].Text
                Set-DotState -Dot $script:DotChk5 -Label $script:TxtChk5 -State $script:Sync.Checks[4].State -Text $script:Sync.Checks[4].Text
                Set-DotState -Dot $script:DotChk6 -Label $script:TxtChk6 -State $script:Sync.Checks[5].State -Text $script:Sync.Checks[5].Text
                $aiHint = if ($script:Sync.Checks[5].ContainsKey('Hint')) { [string]$script:Sync.Checks[5].Hint } else { '' }
                if (-not [string]::IsNullOrWhiteSpace($aiHint)) {
                    $script:TxtAiHint.Text = $aiHint
                    $failedAiList = if ($script:Sync.Checks[5].ContainsKey('FailedAi') -and $null -ne $script:Sync.Checks[5].FailedAi) { @($script:Sync.Checks[5].FailedAi) } else { @('gemini') }
                    if ($failedAiList.Count -eq 0) { $failedAiList = @('gemini') }
                    $script:BtnPickCleanGoogle.Visibility = if ($failedAiList -contains 'gemini') { [System.Windows.Visibility]::Visible } else { [System.Windows.Visibility]::Collapsed }
                    $script:BtnPickCleanClaude.Visibility = if ($failedAiList -contains 'claude') { [System.Windows.Visibility]::Visible } else { [System.Windows.Visibility]::Collapsed }
                    $script:BtnPickCleanChatGpt.Visibility = if ($failedAiList -contains 'chatgpt') { [System.Windows.Visibility]::Visible } else { [System.Windows.Visibility]::Collapsed }
                    $script:BtnPickCleanCursor.Visibility = if ($failedAiList -contains 'cursor') { [System.Windows.Visibility]::Visible } else { [System.Windows.Visibility]::Collapsed }
                    $script:BtnPickCleanPerplexity.Visibility = if ($failedAiList -contains 'perplexity') { [System.Windows.Visibility]::Visible } else { [System.Windows.Visibility]::Collapsed }
                    $script:BannerAiHint.Visibility = [System.Windows.Visibility]::Visible
                } else {
                    $script:TxtAiHint.Text = ''
                    $script:BannerAiHint.Visibility = [System.Windows.Visibility]::Collapsed
                }
            }
            if ($script:Sync.Checks.Count -ge 7) {
                Set-DotState -Dot $script:DotChk7 -Label $script:TxtChk7 -State $script:Sync.Checks[6].State -Text $script:Sync.Checks[6].Text
                $dnsHint = if ($script:Sync.Checks[6].ContainsKey('Hint')) { [string]$script:Sync.Checks[6].Hint } else { '' }
                if (-not [string]::IsNullOrWhiteSpace($dnsHint)) {
                    $script:TxtDnsHint.Text = "Как исправить:`r`n$dnsHint"
                    $dnsActionTags = if ($script:Sync.Checks[6].ContainsKey('ActionTags') -and $null -ne $script:Sync.Checks[6].ActionTags) { @($script:Sync.Checks[6].ActionTags) } else { @() }
                    $script:BtnOpenNetSettings.Visibility = if ($dnsActionTags -contains 'network') { [System.Windows.Visibility]::Visible } else { [System.Windows.Visibility]::Collapsed }
                    $script:BannerDnsHint.Visibility = [System.Windows.Visibility]::Visible
                } else {
                    $script:TxtDnsHint.Text = ''
                    $script:BtnOpenNetSettings.Visibility = [System.Windows.Visibility]::Collapsed
                    $script:BannerDnsHint.Visibility = [System.Windows.Visibility]::Collapsed
                }
            }

            $vpnItems = if ($null -ne $script:Sync.VpnNodes) { @($script:Sync.VpnNodes) } else { @() }
            Set-ComboItems -ComboBox $script:CmbActiveNode -Items $vpnItems -SelectedTag ([string]$script:Sync.ActiveVpnTag)
            $script:RowVpnNodeControl.Visibility = if ($vpnItems.Count -gt 0) { [System.Windows.Visibility]::Visible } else { [System.Windows.Visibility]::Collapsed }

            $prevGroupTag = ''
            if ($null -ne $script:CmbAiGroup.SelectedItem -and $script:CmbAiGroup.SelectedItem.Tag) {
                $prevGroupTag = [string]$script:CmbAiGroup.SelectedItem.Tag
            }
            $script:CurrentAiGroups = if ($null -ne $script:Sync.AiGroups) { @($script:Sync.AiGroups) } else { @() }
            $script:CurrentAiLegacyNodes = if ($null -ne $script:Sync.AiNodes) { @($script:Sync.AiNodes) } else { @() }
            $script:CurrentAiLegacyActive = [string]$script:Sync.ActiveAiTag
            if ($script:CurrentAiGroups.Count -gt 0) {
                $targetGroupTag = $prevGroupTag
                if ([string]::IsNullOrWhiteSpace($targetGroupTag)) {
                    $gemGrp = $script:CurrentAiGroups | Where-Object { $_.GroupTag -eq 'AI-GEMINI' } | Select-Object -First 1
                    $targetGroupTag = if ($null -ne $gemGrp) { 'AI-GEMINI' } else { [string]$script:CurrentAiGroups[0].GroupTag }
                }
                Set-ComboItems -ComboBox $script:CmbAiGroup -Items $script:CurrentAiGroups -SelectedTag $targetGroupTag -TagKey 'GroupTag' -LabelKey 'Label'
                Refresh-AiGroupNodesDropdown
                $script:RowAiNodeControl.Visibility = [System.Windows.Visibility]::Visible
            } elseif ($script:CurrentAiLegacyNodes.Count -gt 0) {
                Set-ComboItems -ComboBox $script:CmbAiGroup -Items @(@{ Tag = 'AI'; Label = 'ИИ-узел' }) -SelectedTag 'AI'
                Refresh-AiGroupNodesDropdown
                $script:RowAiNodeControl.Visibility = [System.Windows.Visibility]::Visible
            } else {
                $script:CmbAiGroup.Items.Clear()
                $script:CmbActiveAiNode.Items.Clear()
                $script:RowAiNodeControl.Visibility = [System.Windows.Visibility]::Collapsed
            }
        }

        if ($null -ne $script:Sync.RouteResult) {
            $rr = $script:Sync.RouteResult
            Set-RouteBannerStyle -Kind ([string]$rr.Kind)
            $script:TxtRouteResult.Text = "$($rr.Domain) -> $($rr.Title) · правило: $($rr.Rule) · $($rr.Dns)"
            $script:BannerRoute.Visibility = [System.Windows.Visibility]::Visible
        }

        if ($script:Sync.LastAction -eq 'pick-work-host' -and $null -ne $script:Sync.WorkPickResult) {
            $pick = $script:Sync.WorkPickResult
            if ($pick.BestHost) {
                $script:LastWorkHostOk = $true
                $script:TxtWorkHost.Text = [string]$pick.BestHost
                $saveHint = if ($script:IsInstalled) { ' · нажмите «Сохранить и применить»' } else { '' }
                $script:TxtWorkHostInfo.Text = "Лучший: $($pick.BestHost) ($($pick.BestRttMs) мс) · доступно узлов: $($pick.AliveCount) из $($pick.TotalCount)$saveHint"
                $script:TxtWorkHostInfo.Foreground = Get-ThemeBrush -Key 'SystemFillColorSuccessBrush'
            } else {
                $script:LastWorkHostOk = $false
                $script:TxtWorkHostInfo.Text = 'Ни один сервер пула IKEv2 не ответил по UDP 500'
                $script:TxtWorkHostInfo.Foreground = Get-ThemeBrush -Key 'SystemFillColorCautionBrush'
            }
            $script:TxtWorkHostInfo.Visibility = [System.Windows.Visibility]::Visible
        }

        if ($script:Sync.LastAction -eq 'load-sub-nodes' -and $null -ne $script:Sync.LoadedSubNodes) {
            Populate-AiSubNodeCombos -Tags @($script:Sync.LoadedSubNodes)
            Sync-AiSavedHints
        }

        if ($script:Sync.LastAction -eq 'pick-clean-ai' -and $null -ne $script:Sync.CleanGoogleResult) {
            if (-not [bool]$script:Sync.CleanGoogleResult.Found) {
                $rTitle = if ($script:Sync.CleanGoogleResult.ContainsKey('Title') -and $script:Sync.CleanGoogleResult.Title) { [string]$script:Sync.CleanGoogleResult.Title } else { 'Google' }
                [void](Show-GuiMessage -Text ([string]$script:Sync.CleanGoogleResult.Detail) -Title "Chroxy — Подбор для $rTitle")
            }
        }

        if ($null -ne $script:Sync.UpdateResult) {
            $upd = $script:Sync.UpdateResult
            if ([bool]$upd.update_available) {
                $latestVer = [string]$upd.latest_version
                $curVer = if (-not [string]::IsNullOrWhiteSpace([string]$upd.current_version)) { [string]$upd.current_version } else { $script:WinVpnVersion }
                $dlUrl = if (-not [string]::IsNullOrWhiteSpace([string]$upd.download_url)) { [string]$upd.download_url } else { [string]$upd.release_url }
                if (-not [string]::IsNullOrWhiteSpace($dlUrl)) {
                    $script:LatestReleaseUrl = $dlUrl
                }
                $script:TxtUpdateInfo.Text = "Доступна версия v$latestVer (установлена v$curVer)"
                $script:BannerUpdate.Visibility = [System.Windows.Visibility]::Visible
            } elseif ($script:Sync.LastAction -eq 'check-update' -and [string]::IsNullOrWhiteSpace($script:Sync.ErrorText)) {
                $curVer = if (-not [string]::IsNullOrWhiteSpace([string]$upd.current_version)) { [string]$upd.current_version } else { $script:WinVpnVersion }
                [void](Show-GuiMessage -Text "Установлена последняя версия Chroxy (v$curVer)." -Title 'Обновления не найдены')
            }
        }

        if ($script:Sync.LastAction -eq 'uninstall' -and [string]::IsNullOrWhiteSpace($script:Sync.ErrorText)) {
            $script:TxtLog.Clear()
            $script:BannerRoute.Visibility = [System.Windows.Visibility]::Collapsed
            $script:LastRouteKind = ''
            $script:LastWorkHostOk = $null
        }

        Set-UiBusy -Busy $false -Label 'Готово'

        if (-not [string]::IsNullOrWhiteSpace($script:Sync.ErrorText)) {
            $script:ExpLog.IsExpanded = $true
            $script:MainTabs.SelectedIndex = 2
            [void](Show-GuiMessage -Text $script:Sync.ErrorText -Title 'Chroxy — Ошибка' -Icon 'Error')
        } elseif ($script:Sync.LastAction -eq 'uninstall') {
            $script:MainTabs.SelectedIndex = 0
        } elseif ($script:Sync.LastAction -in @('install', 'toggle', 'update')) {
            $script:MainTabs.SelectedIndex = 2
        } elseif (-not [string]::IsNullOrWhiteSpace($script:Sync.ExportPath)) {
            try { Start-Process explorer.exe -ArgumentList "/select,`"$($script:Sync.ExportPath)`"" } catch { $null = $_ }
            [void](Show-GuiMessage -Text "Обезличенный отчёт (без паролей и ссылки подписки) сохранён:`n$($script:Sync.ExportPath)" -Title 'Отчёт готов')
        }
    }
})
