# Минималистичный графический интерфейс Chroxy для Windows 10/11 (WPF / PowerShell 5.1)
# Точка входа: UAC-подъём, загрузка XAML, привязка элементов управления и подключение модулей GUI.
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'common.ps1')

if (-not (Test-IsAdministrator)) {
    $psExe = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    try {
        Start-Process -FilePath $psExe `
            -ArgumentList @('-STA', '-NoProfile', '-ExecutionPolicy', 'Bypass', '-WindowStyle', 'Hidden', '-File', "`"$PSCommandPath`"") `
            -Verb RunAs `
            -WindowStyle Hidden | Out-Null
    } catch {
        Add-Type -AssemblyName PresentationFramework
        [System.Windows.MessageBox]::Show(
            'Для настройки VPN требуются права администратора.',
            'Chroxy',
            [System.Windows.MessageBoxButton]::OK,
            [System.Windows.MessageBoxImage]::Warning
        ) | Out-Null
    }
    exit 0
}

$null = Repair-ProcessTempEnv

Add-Type -AssemblyName PresentationFramework
Add-Type -AssemblyName PresentationCore
Add-Type -AssemblyName WindowsBase

. (Join-Path $PSScriptRoot 'xaml-layout.ps1')

[xml]$parsedXaml = $script:xamlText
$reader = New-Object System.Xml.XmlNodeReader($parsedXaml)
$window = [System.Windows.Markup.XamlReader]::Load($reader)
$script:Window = $window

# Привязка элементов управления WPF (используются в gui-state.ps1 и gui-events-*.ps1)
$script:ImgAppIcon = $window.FindName('ImgAppIcon')
$script:TxtVersion = $window.FindName('TxtVersion')
$script:BtnCheckUpdate = $window.FindName('BtnCheckUpdate')
$script:BannerUpdate = $window.FindName('BannerUpdate')
$script:TxtUpdateInfo = $window.FindName('TxtUpdateInfo')
$script:BtnDownloadUpdate = $window.FindName('BtnDownloadUpdate')
$script:BtnDismissUpdate = $window.FindName('BtnDismissUpdate')
$script:BadgeOverall = $window.FindName('BadgeOverall')
$script:DotOverall = $window.FindName('DotOverall')
$script:GlyphOverall = $window.FindName('GlyphOverall')
$script:TxtOverallTitle = $window.FindName('TxtOverallTitle')
$script:TxtOverallSub = $window.FindName('TxtOverallSub')
$script:BtnGlobalMode = $window.FindName('BtnGlobalMode')
$script:BtnToggle = $window.FindName('BtnToggle')
$script:BtnUpdate = $window.FindName('BtnUpdate')
$script:MainTabs = $window.FindName('MainTabs')

$script:TxtSubUrl = $window.FindName('TxtSubUrl')
$script:BtnPasteSub = $window.FindName('BtnPasteSub')
$script:BtnBulbaSub = $window.FindName('BtnBulbaSub')
$script:ImgBulbaLogo = $window.FindName('ImgBulbaLogo')
$script:TxtSubUrlHint = $window.FindName('TxtSubUrlHint')
$script:ChkWorkVpn = $window.FindName('ChkWorkVpn')
$script:PanelWorkFields = $window.FindName('PanelWorkFields')
$script:TxtWorkSubnet = $window.FindName('TxtWorkSubnet')
$script:TxtWorkCheckHost = $window.FindName('TxtWorkCheckHost')
$script:ChkWorkAutoHost = $window.FindName('ChkWorkAutoHost')
$script:TxtWorkPool = $window.FindName('TxtWorkPool')
$script:LblWorkHost = $window.FindName('LblWorkHost')
$script:TxtWorkHost = $window.FindName('TxtWorkHost')
$script:BtnPickWorkHost = $window.FindName('BtnPickWorkHost')
$script:TxtWorkHostInfo = $window.FindName('TxtWorkHostInfo')
$script:TxtWorkUser = $window.FindName('TxtWorkUser')
$script:BtnPasteWorkUser = $window.FindName('BtnPasteWorkUser')
$script:LblWorkPass = $window.FindName('LblWorkPass')
$script:TxtWorkPass = $window.FindName('TxtWorkPass')
$script:TxtWorkPassPlain = $window.FindName('TxtWorkPassPlain')
$script:BtnTogglePass = $window.FindName('BtnTogglePass')
$script:BtnPasteWorkPass = $window.FindName('BtnPasteWorkPass')
$script:ChkAiDedicated = $window.FindName('ChkAiDedicated')
$script:PanelAiNode = $window.FindName('PanelAiNode')
$script:TxtLoadedNodesCount = $window.FindName('TxtLoadedNodesCount')
$script:BtnLoadAiNodes = $window.FindName('BtnLoadAiNodes')
$script:ChkAiAllAuto = $window.FindName('ChkAiAllAuto')
$script:ChkAiAllKs = $window.FindName('ChkAiAllKs')

$script:AiAutoBoxes = @{
    'claude'     = $window.FindName('ChkAiAuto_claude')
    'chatgpt'    = $window.FindName('ChkAiAuto_chatgpt')
    'gemini'     = $window.FindName('ChkAiAuto_gemini')
    'cursor'     = $window.FindName('ChkAiAuto_cursor')
    'perplexity' = $window.FindName('ChkAiAuto_perplexity')
}
$script:AiKsBoxes = @{
    'claude'     = $window.FindName('ChkAiKs_claude')
    'chatgpt'    = $window.FindName('ChkAiKs_chatgpt')
    'gemini'     = $window.FindName('ChkAiKs_gemini')
    'cursor'     = $window.FindName('ChkAiKs_cursor')
    'perplexity' = $window.FindName('ChkAiKs_perplexity')
}
$script:AiManualRows = @{
    'claude'     = $window.FindName('RowAiManual_claude')
    'chatgpt'    = $window.FindName('RowAiManual_chatgpt')
    'gemini'     = $window.FindName('RowAiManual_gemini')
    'cursor'     = $window.FindName('RowAiManual_cursor')
    'perplexity' = $window.FindName('RowAiManual_perplexity')
}
$script:AiNodeCombos = @{
    'claude'     = $window.FindName('CmbAiNode_claude')
    'chatgpt'    = $window.FindName('CmbAiNode_chatgpt')
    'gemini'     = $window.FindName('CmbAiNode_gemini')
    'cursor'     = $window.FindName('CmbAiNode_cursor')
    'perplexity' = $window.FindName('CmbAiNode_perplexity')
}
$script:AiPasteBtns = @{
    'claude'     = $window.FindName('BtnPasteAi_claude')
    'chatgpt'    = $window.FindName('BtnPasteAi_chatgpt')
    'gemini'     = $window.FindName('BtnPasteAi_gemini')
    'cursor'     = $window.FindName('BtnPasteAi_cursor')
    'perplexity' = $window.FindName('BtnPasteAi_perplexity')
}
$script:AiSavedHints = @{
    'claude'     = $window.FindName('TxtAiSaved_claude')
    'chatgpt'    = $window.FindName('TxtAiSaved_chatgpt')
    'gemini'     = $window.FindName('TxtAiSaved_gemini')
    'cursor'     = $window.FindName('TxtAiSaved_cursor')
    'perplexity' = $window.FindName('TxtAiSaved_perplexity')
}

$script:ChkAiKillSwitch = $window.FindName('ChkAiKillSwitch')
$script:ChkTrayIcon = $window.FindName('ChkTrayIcon')
$script:ChkAdsBlock = $window.FindName('ChkAdsBlock')
$script:ChkGlobalVpn = $window.FindName('ChkGlobalVpn')
$script:BtnInstall = $window.FindName('BtnInstall')
$script:BtnUninstall = $window.FindName('BtnUninstall')

$script:TxtCustomDomain = $window.FindName('TxtCustomDomain')
$script:CmbDomainList = $window.FindName('CmbDomainList')
$script:BtnAddDomain = $window.FindName('BtnAddDomain')
$script:BtnTestRoute = $window.FindName('BtnTestRoute')
$script:BannerRoute = $window.FindName('BannerRoute')
$script:DotRouteIcon = $window.FindName('DotRouteIcon')
$script:GlyphRouteIcon = $window.FindName('GlyphRouteIcon')
$script:TxtRouteResult = $window.FindName('TxtRouteResult')
$script:LstCustomDomains = $window.FindName('LstCustomDomains')
$script:TxtListsEmpty = $window.FindName('TxtListsEmpty')
$script:BtnRemoveDomain = $window.FindName('BtnRemoveDomain')
$script:BtnExportTemplate = $window.FindName('BtnExportTemplate')
$script:BtnExportProfile = $window.FindName('BtnExportProfile')
$script:BtnImportProfile = $window.FindName('BtnImportProfile')
$script:BtnOpenLists = $window.FindName('BtnOpenLists')

$script:BtnCheck = $window.FindName('BtnCheck')
$script:BtnRestartAll = $window.FindName('BtnRestartAll')
$script:BtnExportDiag = $window.FindName('BtnExportDiag')
$script:BtnOpenLogs = $window.FindName('BtnOpenLogs')
$script:RowVpnNodeControl = $window.FindName('RowVpnNodeControl')
$script:CmbActiveNode = $window.FindName('CmbActiveNode')
$script:BtnSwitchNode = $window.FindName('BtnSwitchNode')
$script:BtnPingNodes = $window.FindName('BtnPingNodes')
$script:RowAiNodeControl = $window.FindName('RowAiNodeControl')
$script:CmbAiGroup = $window.FindName('CmbAiGroup')
$script:CmbActiveAiNode = $window.FindName('CmbActiveAiNode')
$script:BtnSwitchAiNode = $window.FindName('BtnSwitchAiNode')
$script:BtnPingAiNodes = $window.FindName('BtnPingAiNodes')
$script:BtnPickCleanGoogleRow = $window.FindName('BtnPickCleanGoogleRow')
$script:DotChk1 = $window.FindName('DotChk1')
$script:GlyphChk1 = $window.FindName('GlyphChk1')
$script:TxtChk1 = $window.FindName('TxtChk1')
$script:DotChk2 = $window.FindName('DotChk2')
$script:GlyphChk2 = $window.FindName('GlyphChk2')
$script:TxtChk2 = $window.FindName('TxtChk2')
$script:DotChk3 = $window.FindName('DotChk3')
$script:GlyphChk3 = $window.FindName('GlyphChk3')
$script:TxtChk3 = $window.FindName('TxtChk3')
$script:DotChk4 = $window.FindName('DotChk4')
$script:GlyphChk4 = $window.FindName('GlyphChk4')
$script:TxtChk4 = $window.FindName('TxtChk4')
$script:DotChk5 = $window.FindName('DotChk5')
$script:GlyphChk5 = $window.FindName('GlyphChk5')
$script:TxtChk5 = $window.FindName('TxtChk5')
$script:DotChk6 = $window.FindName('DotChk6')
$script:GlyphChk6 = $window.FindName('GlyphChk6')
$script:TxtChk6 = $window.FindName('TxtChk6')
$script:DotChk7 = $window.FindName('DotChk7')
$script:GlyphChk7 = $window.FindName('GlyphChk7')
$script:TxtChk7 = $window.FindName('TxtChk7')
$script:BannerAiHint = $window.FindName('BannerAiHint')
$script:TxtAiHint = $window.FindName('TxtAiHint')
$script:BtnPickCleanAllAi = $window.FindName('BtnPickCleanAllAi')
$script:BtnPickCleanGoogle = $window.FindName('BtnPickCleanGoogle')
$script:BtnPickCleanClaude = $window.FindName('BtnPickCleanClaude')
$script:BtnPickCleanChatGpt = $window.FindName('BtnPickCleanChatGpt')
$script:BtnPickCleanCursor = $window.FindName('BtnPickCleanCursor')
$script:BtnPickCleanPerplexity = $window.FindName('BtnPickCleanPerplexity')
$script:BannerDnsHint = $window.FindName('BannerDnsHint')
$script:TxtDnsHint = $window.FindName('TxtDnsHint')
$script:BtnOpenNetSettings = $window.FindName('BtnOpenNetSettings')
$script:ExpLog = $window.FindName('ExpLog')
$script:TxtLog = $window.FindName('TxtLog')
$script:PopupInfoHint = $window.FindName('PopupInfoHint')
$script:TxtHintTitle = $window.FindName('TxtHintTitle')
$script:TxtHintBody = $window.FindName('TxtHintBody')
$script:LastHintTarget = $null
$script:TxtProgressLabel = $window.FindName('TxtProgressLabel')
$script:ProgressBar = $window.FindName('ProgressBar')

$script:AssetsLocalDir = Join-Path (Split-Path -Parent $PSScriptRoot) 'assets'
function Get-AssetPath([string]$FileName) {
    $p1 = Join-Path $script:AssetsLocalDir $FileName
    if (Test-Path -LiteralPath $p1) { return $p1 }
    $p2 = Join-Path $script:WinVpnAssets $FileName
    if (Test-Path -LiteralPath $p2) { return $p2 }
    return ''
}
function Set-ImageControlFromFile($ImgControl, [string]$FilePath) {
    if ($null -eq $ImgControl -or [string]::IsNullOrWhiteSpace($FilePath) -or -not (Test-Path -LiteralPath $FilePath)) { return }
    try {
        $bmp = New-Object System.Windows.Media.Imaging.BitmapImage
        $bmp.BeginInit()
        $bmp.UriSource = New-Object System.Uri($FilePath)
        $bmp.CacheOption = [System.Windows.Media.Imaging.BitmapCacheOption]::OnLoad
        $bmp.EndInit()
        $bmp.Freeze()
        $ImgControl.Source = $bmp
    } catch { $null = $_ }
}
try {
    $icoPath = Get-AssetPath 'chroxy.ico'
    if (-not [string]::IsNullOrWhiteSpace($icoPath)) {
        $window.Icon = [System.Windows.Media.Imaging.BitmapFrame]::Create((New-Object System.Uri($icoPath)))
    }
    Set-ImageControlFromFile -ImgControl $script:ImgAppIcon -FilePath (Get-AssetPath 'app-icon.png')
    Set-ImageControlFromFile -ImgControl $script:ImgBulbaLogo -FilePath (Get-AssetPath 'bulba-logo.png')
} catch { $null = $_ }

# Подключаем тему Fluent 2, фоновый воркер, управление состоянием и обработчики вкладок в общий скоуп
. (Join-Path $PSScriptRoot 'gui-theme.ps1')
$null = Apply-FluentTheme -Window $window
. (Join-Path $PSScriptRoot 'gui-worker.ps1')
. (Join-Path $PSScriptRoot 'gui-state.ps1')
. (Join-Path $PSScriptRoot 'gui-events-setup.ps1')
. (Join-Path $PSScriptRoot 'gui-events-lists-check.ps1')

$window.Add_SourceInitialized({
    $null = Enable-FluentWindowBackdrop -Window $script:Window
    Refresh-ThemeDynamicBrushes
})

Register-FluentThemeListener -Window $window -OnThemeChanged {
    Refresh-ThemeDynamicBrushes
}

function Show-InfoHintPopup {
    param(
        [Parameter(Mandatory = $true)][string]$Key,
        [Parameter(Mandatory = $true)]$Target
    )
    if ($null -eq $script:PopupInfoHint -or $null -eq $script:UiHints) { return }
    if ($script:PopupInfoHint.IsOpen -and [object]::ReferenceEquals($script:LastHintTarget, $Target)) {
        $script:PopupInfoHint.IsOpen = $false
        $script:LastHintTarget = $null
        return
    }
    if (-not $script:UiHints.Contains($Key)) { return }
    $hint = $script:UiHints[$Key]
    $script:TxtHintTitle.Text = [string]$hint.Title
    $script:TxtHintBody.Text = [string]$hint.Body
    $script:PopupInfoHint.PlacementTarget = $Target
    $script:PopupInfoHint.IsOpen = $true
    $script:LastHintTarget = $Target
}

if ($null -ne $script:PopupInfoHint) {
    $script:PopupInfoHint.Add_Closed({
        $script:LastHintTarget = $null
    })
}

$window.AddHandler(
    [System.Windows.Controls.Primitives.ButtonBase]::ClickEvent,
    [System.Windows.RoutedEventHandler]{
        param($clickSender, $clickArgs)
        $null = $clickSender
        $cur = $clickArgs.OriginalSource -as [System.Windows.DependencyObject]
        while ($null -ne $cur -and -not ($cur -is [System.Windows.Controls.Button])) {
            $cur = [System.Windows.Media.VisualTreeHelper]::GetParent($cur)
        }
        $btn = $cur -as [System.Windows.Controls.Button]
        if ($null -ne $btn -and $btn.Tag -is [string] -and $btn.Tag.StartsWith('hint:')) {
            $hintKey = $btn.Tag.Substring(5)
            Show-InfoHintPopup -Key $hintKey -Target $btn
            $clickArgs.Handled = $true
        }
    }
)

$window.Add_ContentRendered({
    Load-FormDefaults
    $script:Timer.Start()
    Start-GuiAction -Action 'check' -Params @{ CheckUpdates = $true } -Label 'Проверяем состояние...'
})

$window.Add_PreviewKeyDown({
    param($keySender, $keyArgs)
    $null = $keySender
    $mods = [System.Windows.Input.Keyboard]::Modifiers
    if ($mods -eq [System.Windows.Input.ModifierKeys]::Control) {
        if ($keyArgs.Key -eq [System.Windows.Input.Key]::D1) {
            $script:MainTabs.SelectedIndex = 0
            $keyArgs.Handled = $true
        } elseif ($keyArgs.Key -eq [System.Windows.Input.Key]::D2) {
            $script:MainTabs.SelectedIndex = 1
            $keyArgs.Handled = $true
        } elseif ($keyArgs.Key -eq [System.Windows.Input.Key]::D3) {
            $script:MainTabs.SelectedIndex = 2
            $keyArgs.Handled = $true
        } elseif ($keyArgs.Key -eq [System.Windows.Input.Key]::R -and $script:BtnCheck.IsEnabled) {
            Start-GuiAction -Action 'check' -Label 'Проверяем каналы...'
            $keyArgs.Handled = $true
        }
    } elseif ($keyArgs.Key -eq [System.Windows.Input.Key]::F5 -and $mods -eq [System.Windows.Input.ModifierKeys]::None -and $script:BtnCheck.IsEnabled) {
        Start-GuiAction -Action 'check' -Label 'Проверяем каналы...'
        $keyArgs.Handled = $true
    }
})

$window.Add_Closing({
    Unregister-FluentThemeListener
    $script:Timer.Stop()
    if ($null -ne $script:ActivePowerShell) {
        try { $script:ActivePowerShell.Stop() } catch { $null = $_ }
        try { $script:ActivePowerShell.Dispose() } catch { $null = $_ }
    }
    if ($null -ne $script:ActiveRunspace) {
        try { $script:ActiveRunspace.Close(); $script:ActiveRunspace.Dispose() } catch { $null = $_ }
    }
})

[void]$window.ShowDialog()
