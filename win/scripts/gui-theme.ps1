# Chroxy (Windows): Fluent 2 темизация (Light/Dark/High Contrast, системный акцент) и Win11 DWM Mica backdrop.

$script:FluentThemePreferenceHandler = $null

function ConvertFrom-HexToMediaColor {
    param([Parameter(Mandatory = $true)][string]$Hex)
    return [System.Windows.Media.ColorConverter]::ConvertFromString($Hex)
}

function New-FrozenBrush {
    param([Parameter(Mandatory = $true)][string]$Hex)
    $color = ConvertFrom-HexToMediaColor -Hex $Hex
    $brush = New-Object System.Windows.Media.SolidColorBrush($color)
    $brush.Freeze()
    return $brush
}

function New-FrozenElevationBrush {
    param(
        [Parameter(Mandatory = $true)][string]$StartHex,
        [Parameter(Mandatory = $true)][string]$EndHex,
        [double]$BreakOffset = 0.9,
        [switch]$BreakIsStart
    )
    $brush = New-Object System.Windows.Media.LinearGradientBrush
    $brush.StartPoint = New-Object System.Windows.Point(0, 0)
    $brush.EndPoint = New-Object System.Windows.Point(0, 1)
    $cStart = ConvertFrom-HexToMediaColor -Hex $StartHex
    $cEnd = ConvertFrom-HexToMediaColor -Hex $EndHex
    [void]$brush.GradientStops.Add((New-Object System.Windows.Media.GradientStop($cStart, 0.0)))
    if ($BreakIsStart) {
        [void]$brush.GradientStops.Add((New-Object System.Windows.Media.GradientStop($cEnd, $BreakOffset)))
    } else {
        [void]$brush.GradientStops.Add((New-Object System.Windows.Media.GradientStop($cStart, $BreakOffset)))
    }
    [void]$brush.GradientStops.Add((New-Object System.Windows.Media.GradientStop($cEnd, 1.0)))
    $brush.Freeze()
    return $brush
}

function Get-RelativeLuminance {
    param([int]$R, [int]$G, [int]$B)
    $channels = @(($R / 255.0), ($G / 255.0), ($B / 255.0))
    $lin = New-Object double[] 3
    for ($i = 0; $i -lt 3; $i++) {
        $c = $channels[$i]
        if ($c -le 0.03928) {
            $lin[$i] = $c / 12.92
        } else {
            $lin[$i] = [Math]::Pow((($c + 0.055) / 1.055), 2.4)
        }
    }
    return (0.2126 * $lin[0] + 0.7152 * $lin[1] + 0.0722 * $lin[2])
}

function Format-RgbHex {
    param([int]$A = 255, [int]$R, [int]$G, [int]$B)
    $ca = [Math]::Max(0, [Math]::Min(255, $A))
    $cr = [Math]::Max(0, [Math]::Min(255, $R))
    $cg = [Math]::Max(0, [Math]::Min(255, $G))
    $cb = [Math]::Max(0, [Math]::Min(255, $B))
    return ('#{0:X2}{1:X2}{2:X2}{3:X2}' -f $ca, $cr, $cg, $cb)
}

function Get-AccessibleAccentPalette {
    param(
        [int[]]$BaseRgb,
        [bool]$IsDark
    )
    $r = $BaseRgb[0]
    $g = $BaseRgb[1]
    $b = $BaseRgb[2]

    if (-not $IsDark) {
        # Белый текст (#FFFFFF) поверх акцента: требуем контраст >= 4.5:1 (L <= 0.1833)
        for ($step = 0; $step -lt 8; $step++) {
            $lum = Get-RelativeLuminance -R $r -G $g -B $b
            if ($lum -le 0.1833) { break }
            $r = [int][Math]::Round($r * 0.84)
            $g = [int][Math]::Round($g * 0.84)
            $b = [int][Math]::Round($b * 0.84)
        }
        if ((Get-RelativeLuminance -R $r -G $g -B $b) -gt 0.20) {
            $r = 0; $g = 95; $b = 184
        }
        return @{
            Default     = Format-RgbHex -R $r -G $g -B $b
            Secondary   = Format-RgbHex -A 230 -R $r -G $g -B $b
            Tertiary    = Format-RgbHex -A 204 -R $r -G $g -B $b
            TextPrimary = Format-RgbHex -R ([int][Math]::Round($r * 0.85)) -G ([int][Math]::Round($g * 0.85)) -B ([int][Math]::Round($b * 0.85))
        }
    }

    # Чёрный текст (#000000) поверх акцента в тёмной теме: требуем контраст >= 4.5:1 (L >= 0.175)
    $dr = $r; $dg = $g; $db = $b
    for ($step = 0; $step -lt 8; $step++) {
        $lum = Get-RelativeLuminance -R $dr -G $dg -B $db
        if ($lum -ge 0.28) { break }
        $dr = [int][Math]::Round($dr + (255 - $dr) * 0.22)
        $dg = [int][Math]::Round($dg + (255 - $dg) * 0.22)
        $db = [int][Math]::Round($db + (255 - $db) * 0.22)
    }
    if ((Get-RelativeLuminance -R $dr -G $dg -B $db) -lt 0.20) {
        $dr = 96; $dg = 205; $db = 255
    }
    return @{
        Default     = Format-RgbHex -R $dr -G $dg -B $db
        Secondary   = Format-RgbHex -A 230 -R $dr -G $dg -B $db
        Tertiary    = Format-RgbHex -A 204 -R $dr -G $dg -B $db
        TextPrimary = Format-RgbHex -R ([int][Math]::Min(255, [Math]::Round($dr * 1.08))) -G ([int][Math]::Min(255, [Math]::Round($dg * 1.08))) -B ([int][Math]::Min(255, [Math]::Round($db * 1.08)))
    }
}

function Get-WindowsThemeInfo {
    $isDark = $false
    $transparency = $true
    $highContrast = $false
    $accentRgb = @(0, 95, 184)
    $build = 0

    try {
        $build = [System.Environment]::OSVersion.Version.Build
        if ($build -lt 22000) {
            $ntVer = Get-ItemProperty -LiteralPath 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion' -Name 'CurrentBuildNumber' -ErrorAction SilentlyContinue
            if ($null -ne $ntVer -and $ntVer.PSObject.Properties['CurrentBuildNumber']) {
                $regBuild = 0
                if ([int]::TryParse([string]$ntVer.CurrentBuildNumber, [ref]$regBuild)) {
                    $build = [Math]::Max($build, $regBuild)
                }
            }
        }
    } catch {
        $null = $_
    }

    try {
        if ('System.Windows.SystemParameters' -as [type]) {
            $highContrast = [bool][System.Windows.SystemParameters]::HighContrast
        }
    } catch {
        $null = $_
    }

    try {
        $persKey = 'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Themes\Personalize'
        if (Test-Path -LiteralPath $persKey) {
            $pers = Get-ItemProperty -LiteralPath $persKey -ErrorAction SilentlyContinue
            if ($null -ne $pers) {
                if ($pers.PSObject.Properties['AppsUseLightTheme'] -and $null -ne $pers.AppsUseLightTheme) {
                    $isDark = ([int]$pers.AppsUseLightTheme -eq 0)
                }
                if ($pers.PSObject.Properties['EnableTransparency'] -and $null -ne $pers.EnableTransparency) {
                    $transparency = ([int]$pers.EnableTransparency -ne 0)
                }
            }
        }
    } catch {
        $null = $_
    }

    try {
        $dwmKey = 'HKCU:\SOFTWARE\Microsoft\Windows\DWM'
        if (Test-Path -LiteralPath $dwmKey) {
            $dwm = Get-ItemProperty -LiteralPath $dwmKey -ErrorAction SilentlyContinue
            if ($null -ne $dwm -and $dwm.PSObject.Properties['AccentColor'] -and $null -ne $dwm.AccentColor) {
                $abgr = [uint32]([int64]$dwm.AccentColor -band 0xFFFFFFFF)
                $r = [int]($abgr -band 0xFF)
                $g = [int](($abgr -shr 8) -band 0xFF)
                $b = [int](($abgr -shr 16) -band 0xFF)
                if (($r + $g + $b) -gt 0) {
                    $accentRgb = @($r, $g, $b)
                }
            }
        }
    } catch {
        $null = $_
    }

    return [PSCustomObject]@{
        IsDark              = $isDark
        TransparencyEnabled = $transparency
        HighContrast        = $highContrast
        AccentRgb           = $accentRgb
        Build               = $build
        SupportsMica        = (($build -ge 22621) -and $transparency -and (-not $highContrast))
    }
}

function Ensure-FluentDwmType {
    if ('Chroxy.FluentDwm' -as [type]) { return $true }
    $code = @'
using System;
using System.Runtime.InteropServices;
using System.Windows;
using System.Windows.Media;

namespace Chroxy
{
    [StructLayout(LayoutKind.Sequential)]
    public struct DWM_MARGINS
    {
        public int cxLeftWidth;
        public int cxRightWidth;
        public int cyTopHeight;
        public int cyBottomHeight;
    }

    public static class FluentDwm
    {
        [DllImport("dwmapi.dll")]
        public static extern int DwmSetWindowAttribute(IntPtr hwnd, int dwAttribute, ref int pvAttribute, int cbAttribute);

        [DllImport("dwmapi.dll")]
        public static extern int DwmExtendFrameIntoClientArea(IntPtr hwnd, ref DWM_MARGINS pMarInset);

        public static void SetBrushResource(ResourceDictionary dict, string key, Brush brush)
        {
            dict[key] = brush;
        }
    }
}
'@
    try {
        Add-Type -TypeDefinition $code -ReferencedAssemblies @('PresentationFramework', 'PresentationCore', 'WindowsBase', 'System.Xaml') -ErrorAction Stop | Out-Null
        return $true
    } catch {
        return $false
    }
}

function Get-FluentPaletteTokens {
    param(
        [Parameter(Mandatory = $true)]$ThemeInfo,
        [bool]$MicaActive = $false
    )
    if ($ThemeInfo.HighContrast) {
        return @{
            SolidBackgroundFillColorBaseBrush    = [System.Windows.SystemColors]::WindowBrush
            LayerFillColorDefaultBrush           = [System.Windows.SystemColors]::WindowBrush
            CardBackgroundFillColorDefaultBrush  = [System.Windows.SystemColors]::WindowBrush
            CardBackgroundFillColorSecondaryBrush= [System.Windows.SystemColors]::WindowBrush
            CardStrokeColorDefaultBrush          = [System.Windows.SystemColors]::WindowTextBrush
            DividerStrokeColorDefaultBrush       = [System.Windows.SystemColors]::WindowTextBrush
            FlyoutBackgroundBrush                = [System.Windows.SystemColors]::WindowBrush
            TextFillColorPrimaryBrush            = [System.Windows.SystemColors]::WindowTextBrush
            TextFillColorSecondaryBrush          = [System.Windows.SystemColors]::WindowTextBrush
            TextFillColorTertiaryBrush           = [System.Windows.SystemColors]::WindowTextBrush
            TextFillColorDisabledBrush           = [System.Windows.SystemColors]::GrayTextBrush
            TextOnAccentFillColorPrimaryBrush    = [System.Windows.SystemColors]::HighlightTextBrush
            ControlFillColorDefaultBrush         = [System.Windows.SystemColors]::ControlBrush
            ControlFillColorSecondaryBrush       = [System.Windows.SystemColors]::HighlightBrush
            ControlFillColorTertiaryBrush        = [System.Windows.SystemColors]::ControlDarkBrush
            ControlFillColorDisabledBrush        = [System.Windows.SystemColors]::ControlBrush
            ControlFillColorInputActiveBrush     = [System.Windows.SystemColors]::WindowBrush
            SubtleFillColorSecondaryBrush        = [System.Windows.SystemColors]::HighlightBrush
            SubtleFillColorTertiaryBrush         = [System.Windows.SystemColors]::ControlBrush
            ControlStrokeColorDefaultBrush       = [System.Windows.SystemColors]::WindowTextBrush
            ControlStrokeColorSecondaryBrush     = [System.Windows.SystemColors]::WindowTextBrush
            ControlStrongStrokeColorDefaultBrush = [System.Windows.SystemColors]::WindowTextBrush
            ControlElevationBorderBrush          = [System.Windows.SystemColors]::WindowTextBrush
            SystemFillColorOnStatusBrush         = [System.Windows.SystemColors]::WindowBrush
            AccentFillColorDefaultBrush          = [System.Windows.SystemColors]::HighlightBrush
            AccentFillColorSecondaryBrush        = [System.Windows.SystemColors]::HighlightBrush
            AccentFillColorTertiaryBrush         = [System.Windows.SystemColors]::HighlightBrush
            AccentTextFillColorPrimaryBrush      = [System.Windows.SystemColors]::HighlightBrush
            FocusStrokeColorOuterBrush           = [System.Windows.SystemColors]::HighlightBrush
            SystemFillColorSuccessBrush          = [System.Windows.SystemColors]::WindowTextBrush
            SystemFillColorSuccessBackgroundBrush= [System.Windows.SystemColors]::WindowBrush
            SystemFillColorSuccessBorderBrush    = [System.Windows.SystemColors]::WindowTextBrush
            SystemFillColorCautionBrush          = [System.Windows.SystemColors]::WindowTextBrush
            SystemFillColorCautionBackgroundBrush= [System.Windows.SystemColors]::WindowBrush
            SystemFillColorCautionBorderBrush    = [System.Windows.SystemColors]::WindowTextBrush
            SystemFillColorCriticalBrush         = [System.Windows.SystemColors]::WindowTextBrush
            SystemFillColorCriticalBackgroundBrush=[System.Windows.SystemColors]::WindowBrush
            SystemFillColorCriticalBorderBrush   = [System.Windows.SystemColors]::WindowTextBrush
            SystemFillColorAttentionBrush        = [System.Windows.SystemColors]::HighlightBrush
            SystemFillColorAttentionBackgroundBrush=[System.Windows.SystemColors]::WindowBrush
            SystemFillColorAttentionBorderBrush  = [System.Windows.SystemColors]::HighlightBrush
            SystemFillColorAiBrush               = [System.Windows.SystemColors]::HighlightBrush
            SystemFillColorAiBackgroundBrush     = [System.Windows.SystemColors]::WindowBrush
            SystemFillColorAiBorderBrush         = [System.Windows.SystemColors]::HighlightBrush
            SystemFillColorNeutralBrush          = [System.Windows.SystemColors]::WindowTextBrush
            SystemFillColorNeutralBackgroundBrush= [System.Windows.SystemColors]::WindowBrush
            SystemFillColorNeutralBorderBrush    = [System.Windows.SystemColors]::WindowTextBrush
        }
    }

    $accent = Get-AccessibleAccentPalette -BaseRgb $ThemeInfo.AccentRgb -IsDark $ThemeInfo.IsDark

    if ($ThemeInfo.IsDark) {
        $hexMap = @{
            SolidBackgroundFillColorBaseBrush       = '#FF202020'
            LayerFillColorDefaultBrush              = $(if ($MicaActive) { '#0DFFFFFF' } else { '#FF272727' })
            CardBackgroundFillColorDefaultBrush     = $(if ($MicaActive) { '#0DFFFFFF' } else { '#FF2B2B2B' })
            CardBackgroundFillColorSecondaryBrush   = '#08FFFFFF'
            CardStrokeColorDefaultBrush             = '#18FFFFFF'
            DividerStrokeColorDefaultBrush          = '#15FFFFFF'
            FlyoutBackgroundBrush                   = '#FF2C2C2C'
            TextFillColorPrimaryBrush               = '#FFFFFFFF'
            TextFillColorSecondaryBrush             = '#C5FFFFFF'
            TextFillColorTertiaryBrush              = '#8BFFFFFF'
            TextFillColorDisabledBrush              = '#5DFFFFFF'
            TextOnAccentFillColorPrimaryBrush       = '#FF000000'
            ControlFillColorDefaultBrush            = '#0FFFFFFF'
            ControlFillColorSecondaryBrush          = '#15FFFFFF'
            ControlFillColorTertiaryBrush           = '#08FFFFFF'
            ControlFillColorDisabledBrush           = '#0BFFFFFF'
            ControlFillColorInputActiveBrush        = '#B31E1E1E'
            SubtleFillColorSecondaryBrush           = '#0FFFFFFF'
            SubtleFillColorTertiaryBrush            = '#0AFFFFFF'
            ControlStrokeColorDefaultBrush          = '#12FFFFFF'
            ControlStrokeColorSecondaryBrush        = '#18FFFFFF'
            ControlStrongStrokeColorDefaultBrush    = '#8BFFFFFF'
            AccentFillColorDefaultBrush             = $accent.Default
            AccentFillColorSecondaryBrush           = $accent.Secondary
            AccentFillColorTertiaryBrush            = $accent.Tertiary
            AccentTextFillColorPrimaryBrush         = $accent.TextPrimary
            FocusStrokeColorOuterBrush              = '#FFFFFFFF'
            SystemFillColorSuccessBrush             = '#FF6CCB5F'
            SystemFillColorSuccessBackgroundBrush   = '#FF393D1B'
            SystemFillColorSuccessBorderBrush       = '#446CCB5F'
            SystemFillColorCautionBrush             = '#FFFCE100'
            SystemFillColorCautionBackgroundBrush   = '#FF433519'
            SystemFillColorCautionBorderBrush       = '#44FCE100'
            SystemFillColorCriticalBrush            = '#FFFF99A4'
            SystemFillColorCriticalBackgroundBrush  = '#FF442726'
            SystemFillColorCriticalBorderBrush      = '#44FF99A4'
            SystemFillColorAttentionBrush           = '#FF60CDFF'
            SystemFillColorAttentionBackgroundBrush = '#FF1E2E3E'
            SystemFillColorAttentionBorderBrush     = '#4460CDFF'
            SystemFillColorAiBrush                  = '#FFC4A5F7'
            SystemFillColorAiBackgroundBrush        = '#FF2D233D'
            SystemFillColorAiBorderBrush            = '#44C4A5F7'
            SystemFillColorNeutralBrush             = '#8BFFFFFF'
            SystemFillColorNeutralBackgroundBrush   = '#0FFFFFFF'
            SystemFillColorNeutralBorderBrush       = '#1AFFFFFF'
            SystemFillColorOnStatusBrush            = '#FF000000'
        }
    } else {
        $hexMap = @{
            SolidBackgroundFillColorBaseBrush       = '#FFF3F3F3'
            LayerFillColorDefaultBrush              = $(if ($MicaActive) { '#80FFFFFF' } else { '#FFFBFBFB' })
            CardBackgroundFillColorDefaultBrush     = $(if ($MicaActive) { '#B3FFFFFF' } else { '#FFFFFFFF' })
            CardBackgroundFillColorSecondaryBrush   = '#06000000'
            CardStrokeColorDefaultBrush             = '#0F000000'
            DividerStrokeColorDefaultBrush          = '#0F000000'
            FlyoutBackgroundBrush                   = '#FFFCFCFC'
            TextFillColorPrimaryBrush               = '#E4000000'
            TextFillColorSecondaryBrush             = '#9E000000'
            TextFillColorTertiaryBrush              = '#72000000'
            TextFillColorDisabledBrush              = '#5C000000'
            TextOnAccentFillColorPrimaryBrush       = '#FFFFFFFF'
            ControlFillColorDefaultBrush            = '#B3FFFFFF'
            ControlFillColorSecondaryBrush          = '#80F9F9F9'
            ControlFillColorTertiaryBrush           = '#4DF9F9F9'
            ControlFillColorDisabledBrush           = '#4DF9F9F9'
            ControlFillColorInputActiveBrush        = '#FFFFFFFF'
            SubtleFillColorSecondaryBrush           = '#09000000'
            SubtleFillColorTertiaryBrush            = '#06000000'
            ControlStrokeColorDefaultBrush          = '#0F000000'
            ControlStrokeColorSecondaryBrush        = '#29000000'
            ControlStrongStrokeColorDefaultBrush    = '#72000000'
            AccentFillColorDefaultBrush             = $accent.Default
            AccentFillColorSecondaryBrush           = $accent.Secondary
            AccentFillColorTertiaryBrush            = $accent.Tertiary
            AccentTextFillColorPrimaryBrush         = $accent.TextPrimary
            FocusStrokeColorOuterBrush              = '#E4000000'
            SystemFillColorSuccessBrush             = '#FF0F7B0F'
            SystemFillColorSuccessBackgroundBrush   = '#FFDFF6DD'
            SystemFillColorSuccessBorderBrush       = '#2E0F7B0F'
            SystemFillColorCautionBrush             = '#FF9D5D00'
            SystemFillColorCautionBackgroundBrush   = '#FFFFF4CE'
            SystemFillColorCautionBorderBrush       = '#339D5D00'
            SystemFillColorCriticalBrush            = '#FFC42B1C'
            SystemFillColorCriticalBackgroundBrush  = '#FFFDE7E9'
            SystemFillColorCriticalBorderBrush      = '#33C42B1C'
            SystemFillColorAttentionBrush           = '#FF005FB8'
            SystemFillColorAttentionBackgroundBrush = '#FFEAF3FC'
            SystemFillColorAttentionBorderBrush     = '#33005FB8'
            SystemFillColorAiBrush                  = '#FF744DA9'
            SystemFillColorAiBackgroundBrush        = '#FFF3EEFA'
            SystemFillColorAiBorderBrush            = '#33744DA9'
            SystemFillColorNeutralBrush             = '#72000000'
            SystemFillColorNeutralBackgroundBrush   = '#09000000'
            SystemFillColorNeutralBorderBrush       = '#14000000'
            SystemFillColorOnStatusBrush            = '#FFFFFFFF'
        }
    }

    $brushes = @{}
    foreach ($k in $hexMap.Keys) {
        $brushes[$k] = New-FrozenBrush -Hex $hexMap[$k]
    }
    if ($ThemeInfo.IsDark) {
        $brushes['ControlElevationBorderBrush'] = New-FrozenElevationBrush -StartHex '#18FFFFFF' -EndHex '#12FFFFFF' -BreakOffset 0.1 -BreakIsStart
    } else {
        $brushes['ControlElevationBorderBrush'] = New-FrozenElevationBrush -StartHex '#0F000000' -EndHex '#29000000' -BreakOffset 0.9
    }
    return $brushes
}

function Apply-FluentTheme {
    param(
        [Parameter(Mandatory = $true)]$Window,
        [AllowNull()]$ForceDark = $null,
        [bool]$MicaActive = $false
    )
    $info = Get-WindowsThemeInfo
    if ($null -ne $ForceDark) {
        $info.IsDark = [bool]$ForceDark
        if ($info.HighContrast) { $info.HighContrast = $false }
    }
    $script:CurrentThemeInfo = $info
    $script:CurrentMicaActive = $MicaActive

    $tokens = Get-FluentPaletteTokens -ThemeInfo $info -MicaActive $MicaActive
    $hasHelper = Ensure-FluentDwmType
    foreach ($k in $tokens.Keys) {
        if ($hasHelper) {
            [Chroxy.FluentDwm]::SetBrushResource($Window.Resources, $k, $tokens[$k])
        } else {
            $Window.Resources[$k] = $tokens[$k]
        }
    }

    if ($MicaActive -and (-not $info.HighContrast)) {
        $Window.Background = [System.Windows.Media.Brushes]::Transparent
    } else {
        $Window.Background = $Window.Resources['SolidBackgroundFillColorBaseBrush']
    }
    $Window.Foreground = $Window.Resources['TextFillColorPrimaryBrush']
    return $info
}

function Enable-FluentWindowBackdrop {
    param(
        [Parameter(Mandatory = $true)]$Window,
        [AllowNull()]$ForceDark = $null
    )
    $info = Get-WindowsThemeInfo
    if ($null -ne $ForceDark) {
        $info.IsDark = [bool]$ForceDark
        if ($info.HighContrast) { $info.HighContrast = $false }
    }

    $micaApplied = $false
    $hwnd = [IntPtr]::Zero
    try {
        $helper = New-Object System.Windows.Interop.WindowInteropHelper($Window)
        $hwnd = $helper.Handle
    } catch {
        $hwnd = [IntPtr]::Zero
    }

    if ($hwnd -ne [IntPtr]::Zero -and (Ensure-FluentDwmType)) {
        try {
            # DWMWA_USE_IMMERSIVE_DARK_MODE = 20
            $darkVal = if ($info.IsDark) { 1 } else { 0 }
            $null = [Chroxy.FluentDwm]::DwmSetWindowAttribute($hwnd, 20, [ref]$darkVal, 4)

            # DWMWA_WINDOW_CORNER_PREFERENCE = 33 (DWMWCP_ROUND = 2)
            $cornerVal = 2
            $null = [Chroxy.FluentDwm]::DwmSetWindowAttribute($hwnd, 33, [ref]$cornerVal, 4)

            if ($info.SupportsMica) {
                $margins = New-Object Chroxy.DWM_MARGINS
                $margins.cxLeftWidth = -1
                $margins.cxRightWidth = -1
                $margins.cyTopHeight = -1
                $margins.cyBottomHeight = -1
                $hrMargins = [Chroxy.FluentDwm]::DwmExtendFrameIntoClientArea($hwnd, [ref]$margins)

                # DWMWA_SYSTEMBACKDROP_TYPE = 38 (DWMSBT_MAINWINDOW = 2 = Mica)
                $backdropVal = 2
                $hrBackdrop = [Chroxy.FluentDwm]::DwmSetWindowAttribute($hwnd, 38, [ref]$backdropVal, 4)

                if ($hrMargins -eq 0 -and $hrBackdrop -eq 0) {
                    $hwndSrc = [System.Windows.Interop.HwndSource]::FromHwnd($hwnd)
                    if ($null -ne $hwndSrc -and $null -ne $hwndSrc.CompositionTarget) {
                        $hwndSrc.CompositionTarget.BackgroundColor = [System.Windows.Media.Colors]::Transparent
                    }
                    $micaApplied = $true
                }
            } else {
                try {
                    # DWMSBT_NONE = 1 (сбрасываем Mica, если прозрачность или High Contrast изменились в рантайме)
                    $noneBackdrop = 1
                    $null = [Chroxy.FluentDwm]::DwmSetWindowAttribute($hwnd, 38, [ref]$noneBackdrop, 4)
                    $zeroMargins = New-Object Chroxy.DWM_MARGINS
                    $zeroMargins.cxLeftWidth = 0
                    $zeroMargins.cxRightWidth = 0
                    $zeroMargins.cyTopHeight = 0
                    $zeroMargins.cyBottomHeight = 0
                    $null = [Chroxy.FluentDwm]::DwmExtendFrameIntoClientArea($hwnd, [ref]$zeroMargins)
                } catch {
                    $null = $_
                }
                $hwndSrc = [System.Windows.Interop.HwndSource]::FromHwnd($hwnd)
                if ($null -ne $hwndSrc -and $null -ne $hwndSrc.CompositionTarget) {
                    $fallbackHex = if ($info.IsDark) { '#FF202020' } else { '#FFF3F3F3' }
                    $hwndSrc.CompositionTarget.BackgroundColor = ConvertFrom-HexToMediaColor -Hex $fallbackHex
                }
            }
        } catch {
            $micaApplied = $false
        }
    }

    $null = Apply-FluentTheme -Window $Window -ForceDark $ForceDark -MicaActive $micaApplied
    return $micaApplied
}

function Get-ThemeBrush {
    param(
        [Parameter(Mandatory = $true)][string]$Key,
        [string]$FallbackHex = '#FF0F7B0F'
    )
    if ($null -ne $script:Window -and $script:Window.Resources.Contains($Key)) {
        return $script:Window.Resources[$Key]
    }
    return New-FrozenBrush -Hex $FallbackHex
}

function Register-FluentThemeListener {
    param(
        [Parameter(Mandatory = $true)]$Window,
        [scriptblock]$OnThemeChanged
    )
    Unregister-FluentThemeListener
    $script:ThemeChangedCallback = $OnThemeChanged
    $script:ThemeListenerWindow = $Window
    try {
        $handler = [Microsoft.Win32.UserPreferenceChangedEventHandler]{
            param($evtSender, $evtData)
            $null = $evtSender
            if ($evtData.Category -in @([Microsoft.Win32.UserPreferenceCategory]::General, [Microsoft.Win32.UserPreferenceCategory]::Color, [Microsoft.Win32.UserPreferenceCategory]::Accessibility)) {
                $win = $script:ThemeListenerWindow
                if ($null -ne $win) {
                    try {
                        $null = $win.Dispatcher.BeginInvoke([Action]{
                            $null = Enable-FluentWindowBackdrop -Window $script:ThemeListenerWindow
                            if ($null -ne $script:ThemeChangedCallback) {
                                & $script:ThemeChangedCallback
                            }
                        })
                    } catch {
                        $null = $_
                    }
                }
            }
        }
        [Microsoft.Win32.SystemEvents]::add_UserPreferenceChanged($handler)
        $script:FluentThemePreferenceHandler = $handler
    } catch {
        $script:FluentThemePreferenceHandler = $null
    }
}

function Unregister-FluentThemeListener {
    if ($null -ne $script:FluentThemePreferenceHandler) {
        try {
            [Microsoft.Win32.SystemEvents]::remove_UserPreferenceChanged($script:FluentThemePreferenceHandler)
        } catch {
            $null = $_
        }
        $script:FluentThemePreferenceHandler = $null
    }
    $script:ThemeChangedCallback = $null
    $script:ThemeListenerWindow = $null
}
