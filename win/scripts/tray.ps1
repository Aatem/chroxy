# Тихий индикатор состояния Chroxy в системном трее (работает от обычного пользователя)
$ErrorActionPreference = 'Continue'
. (Join-Path $PSScriptRoot 'common.ps1')

$createdNew = $false
$mutex = New-Object System.Threading.Mutex($true, 'Local\Chroxy-Tray', [ref]$createdNew)
if (-not $createdNew) {
    exit 0
}

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing

function New-StatusIcon {
    param([string]$HexColor)
    $bmp = New-Object System.Drawing.Bitmap(16, 16)
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    try {
        $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
        $g.Clear([System.Drawing.Color]::Transparent)
        $fillColor = [System.Drawing.ColorTranslator]::FromHtml($HexColor)
        $brush = New-Object System.Drawing.SolidBrush($fillColor)
        $pen = New-Object System.Drawing.Pen([System.Drawing.Color]::White, 1.5)
        try {
            $g.FillEllipse($brush, 2, 2, 12, 12)
            $g.DrawEllipse($pen, 2, 2, 12, 12)
        } finally {
            $brush.Dispose()
            $pen.Dispose()
        }
        $hIcon = $bmp.GetHicon()
        return [System.Drawing.Icon]::FromHandle($hIcon)
    } finally {
        $g.Dispose()
        $bmp.Dispose()
    }
}

$icons = @{
    ok    = New-StatusIcon -HexColor '#0F7B0F'
    warn  = New-StatusIcon -HexColor '#9D5D00'
    err   = New-StatusIcon -HexColor '#C42B1C'
    muted = New-StatusIcon -HexColor '#767676'
}

$menu = New-Object System.Windows.Forms.ContextMenuStrip
$miOpen = New-Object System.Windows.Forms.ToolStripMenuItem('Открыть Chroxy')
$miOpen.Font = New-Object System.Drawing.Font($miOpen.Font, [System.Drawing.FontStyle]::Bold)
$miNodeInfo = New-Object System.Windows.Forms.ToolStripMenuItem('Узел: проверка...')
$miNodeInfo.Enabled = $false
$miWorkInfo = New-Object System.Windows.Forms.ToolStripMenuItem('Доп. VPN: проверка...')
$miWorkInfo.Enabled = $false
$miNodesRoot = New-Object System.Windows.Forms.ToolStripMenuItem('Быстрый выбор узла (топ-5)')
$miCheckAi = New-Object System.Windows.Forms.ToolStripMenuItem('Проверить и подобрать ИИ')
$miToggle = New-Object System.Windows.Forms.ToolStripMenuItem('Пауза / Включить')
$miGlobal = New-Object System.Windows.Forms.ToolStripMenuItem('Весь трафик через VPN')
$miUpdate = New-Object System.Windows.Forms.ToolStripMenuItem('Обновить подписку')
$miReport = New-Object System.Windows.Forms.ToolStripMenuItem('Собрать отчёт для помощи')
$miExit = New-Object System.Windows.Forms.ToolStripMenuItem('Скрыть значок')

[void]$menu.Items.Add($miOpen)
[void]$menu.Items.Add($miNodeInfo)
[void]$menu.Items.Add($miWorkInfo)
[void]$menu.Items.Add((New-Object System.Windows.Forms.ToolStripSeparator))
[void]$menu.Items.Add($miNodesRoot)
[void]$menu.Items.Add($miCheckAi)
[void]$menu.Items.Add((New-Object System.Windows.Forms.ToolStripSeparator))
[void]$menu.Items.Add($miToggle)
[void]$menu.Items.Add($miGlobal)
[void]$menu.Items.Add($miUpdate)
[void]$menu.Items.Add($miReport)
[void]$menu.Items.Add((New-Object System.Windows.Forms.ToolStripSeparator))
[void]$menu.Items.Add($miExit)

$notify = New-Object System.Windows.Forms.NotifyIcon
$notify.Icon = $icons['muted']
$notify.Text = 'Chroxy: проверка...'
$notify.ContextMenuStrip = $menu
$notify.Visible = $true

$psExe = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'

function Start-ScriptElevated {
    param(
        [string]$ScriptName,
        [string]$ExtraArgs = '',
        [switch]$Sta
    )
    $path = Join-Path $PSScriptRoot $ScriptName
    if (-not (Test-Path -LiteralPath $path)) { return }
    $argList = @()
    if ($Sta) { $argList += '-STA' }
    $argList += @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-WindowStyle', 'Hidden', '-File', "`"$path`"")
    if (-not [string]::IsNullOrWhiteSpace($ExtraArgs)) {
        $argList += $ExtraArgs
    }
    try {
        Start-Process -FilePath $psExe -ArgumentList $argList -Verb RunAs -WindowStyle Hidden | Out-Null
    } catch {
        $null = $_
    }
}

$miOpen.Add_Click({ Start-ScriptElevated -ScriptName 'gui.ps1' -Sta })
$notify.Add_DoubleClick({ Start-ScriptElevated -ScriptName 'gui.ps1' -Sta })
$miCheckAi.Add_Click({ Start-ScriptElevated -ScriptName 'toggle.ps1' -ExtraArgs '-CheckAi -NoStatus' })
$miToggle.Add_Click({ Start-ScriptElevated -ScriptName 'toggle.ps1' -ExtraArgs '-NoStatus' })
$miGlobal.Add_Click({ Start-ScriptElevated -ScriptName 'toggle.ps1' -ExtraArgs '-GlobalMode -NoStatus' })
$miUpdate.Add_Click({ Start-ScriptElevated -ScriptName 'update.ps1' })
$miReport.Add_Click({ Start-ScriptElevated -ScriptName 'export-diag.ps1' -ExtraArgs '-OpenExplorer' })

$script:LastNodesSignature = ''
$onSwitchNodeClick = {
    param($clickSender, $clickEvent)
    $null = $clickEvent
    $b64 = [string]$clickSender.Tag
    if (-not [string]::IsNullOrWhiteSpace($b64)) {
        Start-ScriptElevated -ScriptName 'toggle.ps1' -ExtraArgs "-SwitchNodeB64 $b64 -NoStatus"
    }
}

$ctx = New-Object System.Windows.Forms.ApplicationContext

$script:LastNotifyId = ''
if (Test-Path -LiteralPath $script:PublicNotifyPath) {
    try {
        $initRaw = [System.IO.File]::ReadAllText($script:PublicNotifyPath, [System.Text.Encoding]::UTF8)
        $initObj = $initRaw | ConvertFrom-Json
        if ($initObj -and $initObj.id) {
            $initTs = [DateTimeOffset]::MinValue
            $isFresh = $false
            if ($initObj.ts -and [DateTimeOffset]::TryParse([string]$initObj.ts, [ref]$initTs)) {
                $isFresh = (([DateTimeOffset]::UtcNow - $initTs.ToUniversalTime()).TotalSeconds -le 60)
            }
            if (-not $isFresh) {
                $script:LastNotifyId = [string]$initObj.id
            }
        }
    } catch {
        $null = $_
    }
}

$updateTray = {
    $state = 'muted'
    $title = 'Не настроен'
    $paused = $false
    $globalVpn = $false
    $activeNode = ''
    $activeTag = ''
    $workStatus = ''
    $topNodes = @()

    if (Test-Path -LiteralPath $script:PublicStatusPath) {
        try {
            $raw = [System.IO.File]::ReadAllText($script:PublicStatusPath, [System.Text.Encoding]::UTF8)
            $st = $raw | ConvertFrom-Json
            if ($st) {
                $state = [string]$st.state
                $title = [string]$st.title
                $paused = [bool]$st.paused
                if ($st.PSObject.Properties['global_vpn']) { $globalVpn = [bool]$st.global_vpn }
                if ($st.PSObject.Properties['active_node'] -and $null -ne $st.active_node) { $activeNode = [string]$st.active_node }
                if ($st.PSObject.Properties['active_tag'] -and $null -ne $st.active_tag) { $activeTag = [string]$st.active_tag }
                if ($st.PSObject.Properties['work_status'] -and $null -ne $st.work_status) { $workStatus = [string]$st.work_status }
                if ($st.PSObject.Properties['top_nodes'] -and $null -ne $st.top_nodes) { $topNodes = @($st.top_nodes) }
            }
        } catch {
            $null = $_
        }
    } elseif ((Get-SingBoxProcesses).Count -gt 0) {
        $state = 'ok'
        $title = 'Работает в фоне'
    }

    if (-not $icons.ContainsKey($state)) { $state = 'muted' }
    $notify.Icon = $icons[$state]
    $miToggle.Text = if ($paused) { 'Включить Chroxy' } else { 'Пауза Chroxy' }
    $miGlobal.Checked = $globalVpn
    $miNodeInfo.Text = if ([string]::IsNullOrWhiteSpace($activeNode)) { "Узел: $title" } else { "Узел: $activeNode" }
    if ([string]::IsNullOrWhiteSpace($workStatus)) {
        $miWorkInfo.Visible = $false
    } else {
        $miWorkInfo.Text = "Доп. VPN: $workStatus"
        $miWorkInfo.Visible = $true
    }
    $isRunning = ($state -eq 'ok' -and -not $paused)
    $miNodesRoot.Enabled = $isRunning
    $miCheckAi.Enabled = $isRunning

    $sigParts = New-Object 'System.Collections.Generic.List[string]'
    [void]$sigParts.Add("$state|$paused|$activeTag")
    foreach ($tn in $topNodes) {
        if ($null -ne $tn -and $tn.PSObject.Properties['tag']) {
            [void]$sigParts.Add("$($tn.tag)=$($tn.label)")
        }
    }
    $nodesSig = ($sigParts.ToArray() -join ';')
    if (-not $menu.Visible -and $nodesSig -ne $script:LastNodesSignature) {
        $script:LastNodesSignature = $nodesSig
        $miNodesRoot.DropDownItems.Clear()
        if (-not $isRunning) {
            $emptyMi = New-Object System.Windows.Forms.ToolStripMenuItem('Туннель не запущен')
            $emptyMi.Enabled = $false
            [void]$miNodesRoot.DropDownItems.Add($emptyMi)
        } else {
            $autoMi = New-Object System.Windows.Forms.ToolStripMenuItem('Автовыбор (быстрый)')
            $autoMi.Checked = ($activeTag -eq 'VPN-auto' -or [string]::IsNullOrWhiteSpace($activeTag))
            $autoMi.Tag = [System.Convert]::ToBase64String([System.Text.Encoding]::UTF8.GetBytes('VPN-auto'))
            $autoMi.Add_Click($onSwitchNodeClick)
            [void]$miNodesRoot.DropDownItems.Add($autoMi)
            if ($topNodes.Count -gt 0) {
                [void]$miNodesRoot.DropDownItems.Add((New-Object System.Windows.Forms.ToolStripSeparator))
                foreach ($tn in $topNodes) {
                    if ($null -eq $tn -or -not $tn.PSObject.Properties['tag']) { continue }
                    $tTag = [string]$tn.tag
                    if ([string]::IsNullOrWhiteSpace($tTag)) { continue }
                    $tLbl = if ($tn.PSObject.Properties['label'] -and -not [string]::IsNullOrWhiteSpace([string]$tn.label)) { [string]$tn.label } else { $tTag }
                    $nodeMi = New-Object System.Windows.Forms.ToolStripMenuItem($tLbl)
                    $nodeMi.Checked = ($activeTag -eq $tTag)
                    $nodeMi.Tag = [System.Convert]::ToBase64String([System.Text.Encoding]::UTF8.GetBytes($tTag))
                    $nodeMi.Add_Click($onSwitchNodeClick)
                    [void]$miNodesRoot.DropDownItems.Add($nodeMi)
                }
            }
        }
    }

    $gSuffix = if ($globalVpn) { ' · весь трафик' } else { '' }
    $tipBase = if (-not [string]::IsNullOrWhiteSpace($activeNode) -and $state -eq 'ok') { $activeNode } else { $title }
    $tip = "Chroxy: $tipBase$gSuffix"
    if ($tip.Length -gt 60) { $tip = $tip.Substring(0, 60) }
    $notify.Text = $tip

    if (Test-Path -LiteralPath $script:PublicNotifyPath) {
        try {
            $nRaw = [System.IO.File]::ReadAllText($script:PublicNotifyPath, [System.Text.Encoding]::UTF8)
            $nObj = $nRaw | ConvertFrom-Json
            if ($nObj -and $nObj.id -and ([string]$nObj.id -ne $script:LastNotifyId)) {
                $script:LastNotifyId = [string]$nObj.id
                $iconType = switch ([string]$nObj.level) {
                    'err'  { [System.Windows.Forms.ToolTipIcon]::Error }
                    'warn' { [System.Windows.Forms.ToolTipIcon]::Warning }
                    default { [System.Windows.Forms.ToolTipIcon]::Info }
                }
                $bTitle = if ([string]::IsNullOrWhiteSpace([string]$nObj.title)) { 'Chroxy' } else { [string]$nObj.title }
                $bText = [string]$nObj.text
                if (-not [string]::IsNullOrWhiteSpace($bText)) {
                    $notify.ShowBalloonTip(6000, $bTitle, $bText, $iconType)
                }
            }
        } catch {
            $null = $_
        }
    }
}

$timer = New-Object System.Windows.Forms.Timer
$timer.Interval = 5000
$timer.Add_Tick($updateTray)
& $updateTray
$timer.Start()

$miExit.Add_Click({
    $timer.Stop()
    $notify.Visible = $false
    $ctx.ExitThread()
})

try {
    [System.Windows.Forms.Application]::Run($ctx)
} finally {
    $timer.Dispose()
    $notify.Visible = $false
    $notify.Dispose()
    $menu.Dispose()
    foreach ($ic in $icons.Values) {
        try { $ic.Dispose() } catch { $null = $_ }
    }
    try { $mutex.ReleaseMutex() } catch { $null = $_ }
    $mutex.Dispose()
}
