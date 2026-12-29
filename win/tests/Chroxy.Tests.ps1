# Pester-тесты Windows-клиента Chroxy (запуск на macOS/Linux/Windows через pwsh)

BeforeDiscovery {
    $script:TestsDir = $PSScriptRoot
    $script:WinDir = Split-Path -Parent $script:TestsDir
    $script:ScriptsDir = Join-Path $script:WinDir 'scripts'
    $script:ChroxyDir = Split-Path -Parent $script:WinDir
    $script:SharedTestsDir = Join-Path (Join-Path $script:ChroxyDir 'shared') 'tests'

    $script:AllScriptFiles = @(
        Get-ChildItem -Path $script:ScriptsDir -Filter '*.ps1' |
            Sort-Object Name |
            ForEach-Object { @{ Name = $_.Name; FullName = $_.FullName } }
    )

    $script:HumanizeCases = @(
        [System.IO.File]::ReadAllText((Join-Path $script:SharedTestsDir 'humanize-error-cases.json'), [System.Text.Encoding]::UTF8) |
            ConvertFrom-Json |
            ForEach-Object {
                @{
                    Name            = [string]$_.name
                    InputText       = [string]$_.input
                    ExpectedRule    = [string]$_.expected_rule
                    ExpectedMessage = [string]$_.expected_message
                }
            }
    )

    $routeDoc = [System.IO.File]::ReadAllText((Join-Path $script:SharedTestsDir 'route-test-cases.json'), [System.Text.Encoding]::UTF8) | ConvertFrom-Json
    $script:RouteListsRaw = $routeDoc.lists
    $script:RouteCases = @(
        $routeDoc.cases | ForEach-Object {
            @{
                Name                  = [string]$_.name
                Domain                = [string]$_.domain
                Mode                  = [string]$_.mode
                ExpectedDomain        = if ($_.PSObject.Properties['expected_domain']) { [string]$_.expected_domain } else { '' }
                ExpectedKind          = [string]$_.expected_kind
                ExpectedService       = if ($_.PSObject.Properties['expected_service']) { [string]$_.expected_service } else { '' }
                ExpectedOutbound      = [string]$_.expected_outbound
                ExpectedTitleContains = if ($_.PSObject.Properties['expected_title_contains']) { [string]$_.expected_title_contains } else { '' }
            }
        }
    )

    $script:HasCoreBin = (-not [string]::IsNullOrWhiteSpace($env:CHROXY_CORE_BIN)) -and (Test-Path -LiteralPath $env:CHROXY_CORE_BIN -PathType Leaf)
}

BeforeAll {
    $script:TestsDir = $PSScriptRoot
    $script:WinDir = Split-Path -Parent $script:TestsDir
    $script:ScriptsDir = Join-Path $script:WinDir 'scripts'
    $script:ChroxyDir = Split-Path -Parent $script:WinDir
    $script:SharedTestsDir = Join-Path (Join-Path $script:ChroxyDir 'shared') 'tests'
    $script:SavedCoreBinEnv = $env:CHROXY_CORE_BIN

    # На macOS/Linux Windows-командлеты DNS/Firewall отсутствуют — объявляем заглушки для Mock
    if (-not (Get-Command Get-DnsClientNrptRule -ErrorAction SilentlyContinue)) {
        function global:Get-DnsClientNrptRule { return @() }
    }
    if (-not (Get-Command Get-NetFirewallRule -ErrorAction SilentlyContinue)) {
        function global:Get-NetFirewallRule {
            param([string]$Group = '')
            $null = $Group
            return @()
        }
    }

    . (Join-Path $script:ScriptsDir 'common.ps1')

    $routeDoc = [System.IO.File]::ReadAllText((Join-Path $script:SharedTestsDir 'route-test-cases.json'), [System.Text.Encoding]::UTF8) | ConvertFrom-Json
    $script:RouteFixtureLists = $routeDoc.lists
    $script:RouteFixtureSettings = $routeDoc.settings
}

AfterAll {
    if ($null -eq $script:SavedCoreBinEnv) {
        Remove-Item Env:CHROXY_CORE_BIN -ErrorAction SilentlyContinue
    } else {
        $env:CHROXY_CORE_BIN = $script:SavedCoreBinEnv
    }
}

Describe 'Статический анализ, AST, совместимость PS 5.1 и PSScriptAnalyzer' {
    It 'разбирается AST без ошибок парсинга: <Name>' -ForEach $script:AllScriptFiles {
        $tokens = $null
        $errors = $null
        $null = [System.Management.Automation.Language.Parser]::ParseFile($FullName, [ref]$tokens, [ref]$errors)
        $errors | Should -HaveCount 0
    }

    It 'не содержит запрещённого синтаксиса PowerShell 7 (-AsHashtable, ??, &&, ||, ? :): <Name>' -ForEach $script:AllScriptFiles {
        $tokens = $null
        $errors = $null
        $ast = [System.Management.Automation.Language.Parser]::ParseFile($FullName, [ref]$tokens, [ref]$errors)
        $errors | Should -HaveCount 0

        $chains = @($ast.FindAll({ param($n) $n -is [System.Management.Automation.Language.PipelineChainAst] }, $true))
        $chains | Should -HaveCount 0 -Because 'операторы && и || не поддерживаются в PowerShell 5.1'

        $ternaries = @($ast.FindAll({ param($n) $n -is [System.Management.Automation.Language.TernaryExpressionAst] }, $true))
        $ternaries | Should -HaveCount 0 -Because 'тернарный оператор ? : не поддерживается в PowerShell 5.1'

        $nullCoalesce = @($ast.FindAll({
            param($n)
            ($n -is [System.Management.Automation.Language.BinaryExpressionAst]) -and
            ($n.Operator -in @(
                [System.Management.Automation.Language.TokenKind]::QuestionQuestion,
                [System.Management.Automation.Language.TokenKind]::QuestionQuestionEquals
            ))
        }, $true))
        $nullCoalesce | Should -HaveCount 0 -Because 'операторы ?? и ??= не поддерживаются в PowerShell 5.1'

        $asHashParams = @($ast.FindAll({
            param($n)
            ($n -is [System.Management.Automation.Language.CommandParameterAst]) -and
            ($n.ParameterName -ieq 'AsHashtable')
        }, $true))
        $asHashParams | Should -HaveCount 0 -Because '-AsHashtable не поддерживается в PowerShell 5.1'
    }

    It 'не содержит BOM и CRLF в Git: <Name>' -ForEach $script:AllScriptFiles {
        $bytes = [System.IO.File]::ReadAllBytes($FullName)
        $hasBom = ($bytes.Length -ge 3 -and $bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF)
        $hasBom | Should -BeFalse -Because 'в Git все .ps1 должны быть UTF-8 без BOM'
        ($bytes -contains [byte]0x0D) | Should -BeFalse -Because 'в Git все .ps1 должны использовать LF'
    }

    It 'содержит согласованные уникальные x:Name в xaml-layout.ps1, ControlTemplate и $window.FindName() в gui*.ps1' {
        $xamlScript = [System.IO.File]::ReadAllText((Join-Path $script:ScriptsDir 'xaml-layout.ps1'), [System.Text.Encoding]::UTF8)
        $m = [regex]::Match($xamlScript, "\`$xamlText\s*=\s*@'\r?\n(.*?)\r?\n'@", [System.Text.RegularExpressions.RegexOptions]::Singleline)
        $m.Success | Should -BeTrue
        [xml]$xamlXml = $m.Groups[1].Value

        $xNs = 'http://schemas.microsoft.com/winfx/2006/xaml'
        $wpfNs = 'http://schemas.microsoft.com/winfx/2006/xaml/presentation'
        $xNames = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::Ordinal)

        $collectNames = {
            param($el, [bool]$inTemplate)
            $isTmpl = $inTemplate -or ($el.LocalName -eq 'ControlTemplate' -and $el.NamespaceURI -eq $wpfNs)
            $nm = $el.GetAttribute('Name', $xNs)
            if (-not [string]::IsNullOrWhiteSpace($nm) -and -not $isTmpl) {
                $added = $xNames.Add($nm)
                $added | Should -BeTrue -Because "дубликат x:Name='$nm' вне ControlTemplate в xaml-layout.ps1"
            }
            foreach ($child in $el.ChildNodes) {
                if ($child.NodeType -eq [System.Xml.XmlNodeType]::Element) {
                    & $collectNames $child $isTmpl
                }
            }
        }
        & $collectNames $xamlXml.DocumentElement $false

        $nsMgr = New-Object System.Xml.XmlNamespaceManager($xamlXml.NameTable)
        $nsMgr.AddNamespace('wpf', $wpfNs)
        $nsMgr.AddNamespace('x', $xNs)
        foreach ($tmpl in $xamlXml.SelectNodes('//wpf:ControlTemplate', $nsMgr)) {
            $tt = $tmpl.GetAttribute('TargetType')
            if ($tt -in @('TextBox', 'PasswordBox')) {
                $hosts = @($tmpl.SelectNodes('.//wpf:ScrollViewer[@x:Name="PART_ContentHost"]', $nsMgr))
                $hosts.Count | Should -BeGreaterThan 0 -Because "$tt ControlTemplate должен содержать PART_ContentHost"
            } elseif ($tt -eq 'TabControl') {
                $panels = @($tmpl.SelectNodes('.//wpf:TabPanel[@IsItemsHost="True"]', $nsMgr))
                $panels.Count | Should -BeGreaterThan 0 -Because 'TabControl ControlTemplate должен содержать TabPanel IsItemsHost="True"'
            }
        }

        $guiBundleText = (Get-ChildItem -Path $script:ScriptsDir -Filter 'gui*.ps1' | ForEach-Object {
            [System.IO.File]::ReadAllText($_.FullName, [System.Text.Encoding]::UTF8)
        }) -join "`n"
        $findNames = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::Ordinal)
        $findMatches = [regex]::Matches($guiBundleText, "\`$window\.FindName\('([^']+)'\)")
        $findMatches.Count | Should -BeGreaterThan 30
        foreach ($fm in $findMatches) {
            $targetName = $fm.Groups[1].Value
            [void]$findNames.Add($targetName)
            $xNames.Contains($targetName) | Should -BeTrue -Because "FindName('$targetName') должен существовать в xaml-layout.ps1"
        }

        $requiredControls = @(
            'ChkTrayIcon', 'ChkAdsBlock', 'BtnTestRoute', 'BannerRoute', 'TxtRouteResult',
            'BtnExportDiag', 'CmbActiveNode', 'BtnSwitchNode', 'BtnPingNodes',
            'ChkWorkAutoHost', 'LblWorkHost', 'BtnPickWorkHost', 'TxtWorkHostInfo',
            'DotChk7', 'TxtChk7', 'BtnExportProfile', 'BtnImportProfile', 'TxtVersion',
            'RowAiNodeControl', 'CmbActiveAiNode', 'BtnSwitchAiNode', 'BtnPingAiNodes',
            'BannerDnsHint', 'TxtDnsHint', 'BtnLoadAiNodes', 'BtnRestartAll', 'ImgAppIcon',
            'BtnBulbaSub', 'BtnTogglePass', 'ChkAiAllAuto', 'ChkAiAllKs', 'ChkAiAuto_gemini',
            'CmbAiGroup', 'BtnPickCleanGoogleRow', 'BannerAiHint', 'BtnPickCleanGoogle',
            'BtnPickCleanClaude', 'BtnPickCleanChatGpt', 'BtnPickCleanCursor',
            'BtnPickCleanPerplexity', 'BtnPickCleanAllAi', 'BtnExportTemplate',
            'TxtSubUrlHint', 'BtnPasteWorkUser', 'BtnPasteWorkPass',
            'RowVpnNodeControl', 'BtnOpenNetSettings',
            'GlyphOverall', 'GlyphChk1', 'GlyphChk7', 'DotRouteIcon', 'GlyphRouteIcon', 'TxtListsEmpty',
            'PopupInfoHint', 'TxtHintTitle', 'TxtHintBody'
        )
        foreach ($req in $requiredControls) {
            $findNames.Contains($req) | Should -BeTrue -Because "обязательный контрол '$req' должен подключаться через FindName"
        }
    }

    It 'подключает SSOT generated-spec.ps1 и core-bridge.ps1, без хардкодов версий' {
        $script:WinVpnVersion | Should -Not -BeNullOrEmpty
        $script:SingBoxVersion | Should -Not -BeNullOrEmpty
        $script:ChroxyCoreExe | Should -BeLike '*chroxy-core.exe'

        foreach ($fname in @('build-config.ps1', 'gui-worker.ps1', 'ai-probes.ps1')) {
            $txt = [System.IO.File]::ReadAllText((Join-Path $script:ScriptsDir $fname), [System.Text.Encoding]::UTF8)
            $txt | Should -Not -Match "sing-box/1\.14\."
        }
        $commonTxt = [System.IO.File]::ReadAllText((Join-Path $script:ScriptsDir 'common.ps1'), [System.Text.Encoding]::UTF8)
        $commonTxt | Should -Not -Match "Chroxy/1\.2"
        $commonTxt | Should -Match "generated-spec\.ps1"
        $commonTxt | Should -Match "core-bridge\.ps1"
        $commonTxt | Should -Match "lists-io\.ps1"

        $installTxt = [System.IO.File]::ReadAllText((Join-Path $script:ScriptsDir 'install.ps1'), [System.Text.Encoding]::UTF8)
        $installTxt | Should -Not -Match '\$copiedBundleRules'
        $installTxt | Should -Match '\$copiedRulesCount'

        $workerTxt = [System.IO.File]::ReadAllText((Join-Path $script:ScriptsDir 'gui-worker.ps1'), [System.Text.Encoding]::UTF8)
        $workerTxt | Should -Match 'function Invoke-WorkerDiagnostics'
        $workerTxt | Should -Match 'function Invoke-WorkerAiStatus'
        $workerTxt | Should -Match 'function Invoke-WorkerAutoPickAi'
        $workerTxt | Should -Match 'function Invoke-WorkerLoadSub'
        $workerTxt | Should -Not -Match 'function Invoke-PickCleanAiNode'
    }

    It 'соответствует официальным гайдлайнам Windows 11 / Fluent 2 (gui-theme.ps1 и xaml-layout.ps1)' {
        $themePath = Join-Path $script:ScriptsDir 'gui-theme.ps1'
        Test-Path -LiteralPath $themePath | Should -BeTrue
        $themeTxt = [System.IO.File]::ReadAllText($themePath, [System.Text.Encoding]::UTF8)
        $themeTxt | Should -Match 'function Get-WindowsThemeInfo'
        $themeTxt | Should -Match 'function Apply-FluentTheme'
        $themeTxt | Should -Match 'function Enable-FluentWindowBackdrop'
        $themeTxt | Should -Match 'function Get-ThemeBrush'
        $themeTxt | Should -Match 'DwmSetWindowAttribute'

        . $themePath
        $info = Get-WindowsThemeInfo
        $null -ne $info | Should -BeTrue
        $info.AccentRgb.Count | Should -Be 3
        $lightPal = Get-AccessibleAccentPalette -BaseRgb @(0, 120, 212) -IsDark $false
        $darkPal = Get-AccessibleAccentPalette -BaseRgb @(0, 120, 212) -IsDark $true
        $lightPal.Default | Should -Match '^#[0-9A-F]{8}$'
        $darkPal.Default | Should -Match '^#[0-9A-F]{8}$'

        $xamlTxt = [System.IO.File]::ReadAllText((Join-Path $script:ScriptsDir 'xaml-layout.ps1'), [System.Text.Encoding]::UTF8)
        $xamlTxt | Should -Match 'Segoe UI Variable'
        $xamlTxt | Should -Match 'SolidBackgroundFillColorBaseBrush'
        $xamlTxt | Should -Match 'CardBackgroundFillColorDefaultBrush'
        $xamlTxt | Should -Match 'AccentFillColorDefaultBrush'
        $xamlTxt | Should -Match 'ControlElevationBorderBrush'
        $xamlTxt | Should -Match 'SystemFillColorOnStatusBrush'
        $themeTxt | Should -Match 'ControlElevationBorderBrush'
        $themeTxt | Should -Match 'SystemFillColorOnStatusBrush'
        $xamlTxt | Should -Match 'AutomationProperties\.Name='
        $xamlTxt | Should -Match 'PART_EditableTextBox'
        $xamlTxt | Should -Match 'Trigger Property="IsIndeterminate" Value="True"'
        $xamlTxt | Should -Match 'IndeterminateStoryboard'
        $xamlTxt | Should -Match 'Foreground="\{TemplateBinding Foreground\}"'
        $xamlTxt | Should -Not -Match 'CornerRadius="15"|CornerRadius="18"'
        $xamlTxt | Should -Not -Match 'FontSize="11\.5"|FontSize="12\.5"|FontSize="13(\.5)?"'
        $xamlTxt | Should -Not -Match '#F8FAFC|#0F172A|#2563EB'

        $setupEventsTxt = [System.IO.File]::ReadAllText((Join-Path $script:ScriptsDir 'gui-events-setup.ps1'), [System.Text.Encoding]::UTF8)
        $setupEventsTxt | Should -Match '\$script:ChkAiDedicated\.Add_Checked\(\{\s*if \(\$script:UpdatingAiToggles\) \{ return \}'
        $setupEventsTxt | Should -Match '\$script:ChkAiDedicated\.Add_Unchecked\(\{\s*if \(\$script:UpdatingAiToggles\) \{ return \}'
    }

    It 'возвращает согласованную структуру аудита DNS/IPv6 с ActionTags в Get-DnsAndIpv6Audit' {
        $audit = Get-DnsAndIpv6Audit
        $audit | Should -Not -BeNullOrEmpty
        $audit.ContainsKey('State') | Should -BeTrue
        $audit.ContainsKey('Text') | Should -BeTrue
        $audit.ContainsKey('Hint') | Should -BeTrue
        $audit.ContainsKey('ActionTags') | Should -BeTrue
        @($audit.ActionTags).Count | Should -BeGreaterOrEqual 0
    }
}

Describe 'core-bridge.ps1 (ConvertFrom-SubscriptionAny) — золотые фикстуры через chroxy-core' -Skip:(-not $script:HasCoreBin) {
    It 'разбирает sub-mixed.txt в полном соответствии с expected-sub-mixed.json' {
        $raw = [System.IO.File]::ReadAllText((Join-Path $script:SharedTestsDir 'sub-mixed.txt'), [System.Text.Encoding]::UTF8)
        $exp = [System.IO.File]::ReadAllText((Join-Path $script:SharedTestsDir 'expected-sub-mixed.json'), [System.Text.Encoding]::UTF8) | ConvertFrom-Json

        $res = ConvertFrom-SubscriptionAny -RawText $raw
        $outbounds = @($res.Outbounds)
        $outbounds | Should -HaveCount $exp.outbounds.Count

        $tags = @($outbounds | ForEach-Object { [string]$_['tag'] })
        $tags | Should -Be @($exp.tags)
        @($res.FilteredTags) | Should -Be @($exp.filtered_tags)

        # + в pbk сохранён без порчи в пробел
        $outbounds[0]['tls']['reality']['public_key'] | Should -BeExactly 'ERERERERERERERERERER+ERERERERERERERERERERE'
        $outbounds[0]['tls']['reality']['short_id'] | Should -BeExactly 'abcd'
        $outbounds[0]['flow'] | Should -BeExactly 'xtls-rprx-vision'

        # VMess + ws path с +
        $outbounds[1]['type'] | Should -BeExactly 'vmess'
        $outbounds[1]['transport']['path'] | Should -BeExactly '/vm+ws'
        @($outbounds[1]['tls']['alpn']) | Should -Be @('h2', 'http/1.1')

        # Trojan: insecure=TRUE (регистронезависимо) + пароль с + + gRPC
        $outbounds[2]['password'] | Should -BeExactly 'tr+pass'
        $outbounds[2]['tls']['insecure'] | Should -BeTrue
        $outbounds[2]['transport']['type'] | Should -BeExactly 'grpc'
        $outbounds[2]['transport']['service_name'] | Should -BeExactly 'trGrpc'

        # Shadowsocks SIP002 и Legacy
        $outbounds[3]['method'] | Should -BeExactly 'aes-256-gcm'
        $outbounds[4]['method'] | Should -BeExactly 'chacha20-ietf-poly1305'

        # Hy2 с obfs-password (с +) и allowInsecure=1
        $outbounds[5]['tls']['insecure'] | Should -BeTrue
        $outbounds[5]['obfs']['password'] | Should -BeExactly 'obfs+secret+1'
        @($outbounds[5]['tls']['alpn']) | Should -Be @('h3')

        # Hy2 с пустым obfs-password -> без секции obfs
        $outbounds[6].Contains('obfs') | Should -BeFalse

        # VLESS без порта -> дефолт 443 и + в path
        $outbounds[7]['server_port'] | Should -Be 443
        $outbounds[7]['transport']['path'] | Should -BeExactly '/vless+ws'

        # Коллизия зарезервированного тега AI-GEMINI -> AI-GEMINI (2) и peer -> server_name
        $outbounds[8]['tag'] | Should -BeExactly 'AI-GEMINI (2)'
        $outbounds[8]['tls']['server_name'] | Should -BeExactly 'peer.example.net'
    }

    It 'разбирает sub-clash.yaml (вложенные block-list, h2-opts, flow-map, VPN-auto) по expected-sub-clash.json' {
        $raw = [System.IO.File]::ReadAllText((Join-Path $script:SharedTestsDir 'sub-clash.yaml'), [System.Text.Encoding]::UTF8)
        $exp = [System.IO.File]::ReadAllText((Join-Path $script:SharedTestsDir 'expected-sub-clash.json'), [System.Text.Encoding]::UTF8) | ConvertFrom-Json

        $res = ConvertFrom-SubscriptionAny -RawText $raw
        $outbounds = @($res.Outbounds)
        $outbounds | Should -HaveCount $exp.outbounds.Count

        $tags = @($outbounds | ForEach-Object { [string]$_['tag'] })
        $tags | Should -Be @($exp.tags)
        @($res.FilteredTags) | Should -Be @($exp.filtered_tags)

        # Вложенный block-list alpn не сломал разбор reality-opts
        @($outbounds[0]['tls']['alpn']) | Should -Be @('h2', 'http/1.1')
        $outbounds[0]['tls']['reality']['public_key'] | Should -BeExactly 'ERERERERERERERERERERERERERERERERERERERERERE'
        $outbounds[0]['tls']['reality']['short_id'] | Should -BeExactly 'a1b2'

        # WS с + в path
        $outbounds[1]['transport']['path'] | Should -BeExactly '/ws+uk'
        $outbounds[1]['transport']['headers']['Host'] | Should -BeExactly 'uk-ws.example.net'

        # Hy2 YAML с alpn и obfs
        $outbounds[2]['tls']['insecure'] | Should -BeTrue
        @($outbounds[2]['tls']['alpn']) | Should -Be @('h3')
        $outbounds[2]['obfs']['password'] | Should -BeExactly 'sal+pass'

        # VMess H2 YAML с вложенным h2-opts.host block-list и alpn
        @($outbounds[3]['tls']['alpn']) | Should -Be @('h2')
        $outbounds[3]['transport']['type'] | Should -BeExactly 'http'
        $outbounds[3]['transport']['path'] | Should -BeExactly '/h2path'
        @($outbounds[3]['transport']['host']) | Should -Be @('h2-nl.example.net', 'h2-nl-alt.example.net')

        # Flow-map Trojan + gRPC
        $outbounds[4]['type'] | Should -BeExactly 'trojan'
        $outbounds[4]['transport']['service_name'] | Should -BeExactly 'fiGrpc'

        # Зарезервированный тег VPN-auto -> VPN-auto (2)
        $outbounds[5]['tag'] | Should -BeExactly 'VPN-auto (2)'
    }

    It 'разбирает base64-подписку sub-base64.txt' {
        $raw = [System.IO.File]::ReadAllText((Join-Path $script:SharedTestsDir 'sub-base64.txt'), [System.Text.Encoding]::UTF8)
        $res = ConvertFrom-SubscriptionAny -RawText $raw
        $res.Outbounds.Count | Should -BeGreaterThan 0
    }
}

Describe 'core-bridge.ps1 (Format-HumanError) — золотые кейсы через chroxy-core' -Skip:(-not $script:HasCoreBin) {
    It 'форматирует кейс <Name>' -ForEach $script:HumanizeCases {
        $got = Format-HumanError -RawMessage $InputText
        $got | Should -BeExactly $ExpectedMessage
    }
}

Describe 'Test-DomainRoute — золотые кейсы и per-service метки через chroxy-core' -Skip:(-not $script:HasCoreBin) {
    It 'маршрутизирует <Name> (<Domain>, режим <Mode>)' -ForEach $script:RouteCases {
        $st = @{
            mode            = $Mode
            global_vpn_mode = ($Mode -eq 'global')
        }
        if ($null -ne $script:RouteFixtureSettings) {
            foreach ($prop in $script:RouteFixtureSettings.PSObject.Properties) {
                $st[$prop.Name] = $prop.Value
            }
        }
        $res = Test-DomainRoute -RawInput $Domain -Settings $st -Lists $script:RouteFixtureLists -SkipDns
        if (-not [string]::IsNullOrWhiteSpace($ExpectedDomain)) {
            $res.Domain | Should -BeExactly $ExpectedDomain
        }
        $res.Kind | Should -BeExactly $ExpectedKind
        $res.Outbound | Should -BeExactly $ExpectedOutbound
        if (-not [string]::IsNullOrWhiteSpace($ExpectedService)) {
            $res.Service | Should -BeExactly $ExpectedService
        }
        if (-not [string]::IsNullOrWhiteSpace($ExpectedTitleContains)) {
            $res.Title | Should -Match ([regex]::Escape($ExpectedTitleContains))
        }
    }
}

Describe 'Test-AiLockActive, Select-TopVpnNodes, алиасы ИИ и fail-fast core-bridge' {
    It 'возвращает true для CIDR-less сервисов (chatgpt/cursor/perplexity) при наличии NRPT и отсутствии FW-правил' {
        Mock Get-DnsClientNrptRule {
            return @([PSCustomObject]@{ DisplayName = $script:AiLockTag; Comment = $script:AiLockTag })
        }
        Mock Get-NetFirewallRule { return @() }

        $settingsChatGptOnly = @{
            ai_killswitch_enabled = $false
            ai_dedicated_enabled  = $true
            ai_services           = @{
                claude     = @{ auto = $true; killswitch = $false }
                chatgpt    = @{ auto = $true; killswitch = $true }
                gemini     = @{ auto = $true; killswitch = $false }
                cursor     = @{ auto = $true; killswitch = $true }
                perplexity = @{ auto = $true; killswitch = $true }
            }
        }
        (Test-AiLockActive -Settings $settingsChatGptOnly) | Should -BeTrue
    }

    It 'возвращает false для сервисов с CIDR (claude / global), если FW-правил нет' {
        Mock Get-DnsClientNrptRule {
            return @([PSCustomObject]@{ DisplayName = $script:AiLockTag; Comment = $script:AiLockTag })
        }
        Mock Get-NetFirewallRule { return @() }

        $settingsClaude = @{
            ai_killswitch_enabled = $false
            ai_dedicated_enabled  = $true
            ai_services           = @{
                claude = @{ auto = $true; killswitch = $true }
            }
        }
        (Test-AiLockActive -Settings $settingsClaude) | Should -BeFalse

        $settingsGlobal = @{ ai_killswitch_enabled = $true }
        (Test-AiLockActive -Settings $settingsGlobal) | Should -BeFalse
    }

    It 'возвращает true при наличии NRPT и FW-правил и false при отсутствии NRPT' {
        Mock Get-DnsClientNrptRule {
            return @([PSCustomObject]@{ DisplayName = $script:AiLockTag; Comment = $script:AiLockTag })
        }
        Mock Get-NetFirewallRule {
            return @([PSCustomObject]@{ DisplayName = "$($script:AiLockTag)-IPv4" })
        }
        (Test-AiLockActive -Settings @{ ai_killswitch_enabled = $true }) | Should -BeTrue

        Mock Get-DnsClientNrptRule { return @() }
        (Test-AiLockActive -Settings @{ ai_killswitch_enabled = $true }) | Should -BeFalse
    }

    It 'содержит чистый список IPv6 CIDR для claude без Google/Antigravity /128' {
        $claudeSvc = $script:AiServices | Where-Object { $_.Id -eq 'claude' } | Select-Object -First 1
        $claudeSvc | Should -Not -BeNullOrEmpty
        @($claudeSvc.CidrsV6) | Should -Be @('2607:6bc0::/48')
    }

    It 'отсекает RU, YouTube, служебные баннеры и зарезервированные теги в топ-5 узлах трея' -Skip:(-not $script:HasCoreBin) {
        $payload = @{
            proxies = @{
                'VPN'           = @{
                    now = 'VPN-auto'
                    all = @(
                        'VPN-auto', 'AI-GEMINI',
                        '🇷🇺 RU Москва', 'Россия 1', 'YouTube Only 1', 'Info: traffic 100GB',
                        '🇺🇸 США 1', '🇩🇪 Германия 1', '🇳🇱 Нидерланды 1', '🇫🇮 Финляндия 1', '🇬🇧 Лондон 1', '🇯🇵 Токио 1'
                    )
                }
                'VPN-auto'      = @{ now = '🇫🇮 Финляндия 1' }
                '🇷🇺 RU Москва'  = @{ history = @(@{ delay = 10 }) }
                'Россия 1'      = @{ history = @(@{ delay = 12 }) }
                'YouTube Only 1' = @{ history = @(@{ delay = 15 }) }
                'Info: traffic 100GB' = @{ history = @(@{ delay = 5 }) }
                '🇫🇮 Финляндия 1' = @{ history = @(@{ delay = 35 }) }
                '🇳🇱 Нидерланды 1' = @{ history = @(@{ delay = 45 }) }
                '🇩🇪 Германия 1'   = @{ history = @(@{ delay = 55 }) }
                '🇬🇧 Лондон 1'     = @{ history = @(@{ delay = 70 }) }
                '🇺🇸 США 1'        = @{ history = @(@{ delay = 120 }) }
                '🇯🇵 Токио 1'      = @{ history = @(@{ delay = 180 }) }
            }
        }
        $sum = Select-TopVpnNodes -AllProxies $payload -Limit 5 -Group 'VPN'
        $sum.ActiveTag | Should -BeExactly 'VPN-auto'
        $sum.ActiveLabel | Should -BeExactly 'Авто · 🇫🇮 Финляндия 1'
        $sum.TopNodes | Should -HaveCount 5
        $topTags = @($sum.TopNodes | ForEach-Object { $_.tag })
        $topTags | Should -Be @('🇫🇮 Финляндия 1', '🇳🇱 Нидерланды 1', '🇩🇪 Германия 1', '🇬🇧 Лондон 1', '🇺🇸 США 1')
        $topTags | Should -Not -Contain '🇷🇺 RU Москва'
        $topTags | Should -Not -Contain 'YouTube Only 1'
        $topTags | Should -Not -Contain 'AI-GEMINI'
    }

    It 'валидирует IPv4 CIDR, нормализует пул хостов IKEv2 и читает work_vpn_* из настроек' {
        (Test-ValidIpv4Cidr -Cidr '10.10.0.0/16') | Should -BeTrue
        (Format-Ipv4Cidr -Cidr '10.10.12.34/16') | Should -BeExactly '10.10.0.0/16'
        (Test-ValidIpv4Cidr -Cidr 'not-a-cidr') | Should -BeFalse
        (Test-ValidIpv4Cidr -Cidr '2001:db8::/32') | Should -BeFalse

        $pool = @(Split-WorkHostPool -RawPool 'https://VPN1.example.com/path, vpn2.example.com; vpn1.example.com invalid_host')
        $pool | Should -Be @('vpn1.example.com', 'vpn2.example.com')

        $wSettings = [PSCustomObject]@{
            work_vpn_host       = 'vpn2.example.com'
            work_vpn_pool       = @('vpn1.example.com', 'vpn2.example.com')
            work_vpn_subnet     = '172.16.5.9/16'
            work_vpn_check_host = 'https://Intranet.Example.COM/health'
        }
        (Get-WorkVpnHost -Settings $wSettings) | Should -BeExactly 'vpn2.example.com'
        @(Get-WorkVpnPool -Settings $wSettings) | Should -Be @('vpn1.example.com', 'vpn2.example.com')
        (Get-WorkVpnSubnet -Settings $wSettings) | Should -BeExactly '172.16.0.0/16'
        (Get-WorkVpnCheckHost -Settings $wSettings) | Should -BeExactly 'intranet.example.com'
    }

    It 'распознаёт все алиасы ИИ-сервисов' {
        (Resolve-AiServiceAlias -Service 'ai-claude').Id | Should -BeExactly 'claude'
        (Resolve-AiServiceAlias -Service 'anthropic').Id | Should -BeExactly 'claude'
        (Resolve-AiServiceAlias -Service 'openai').Id | Should -BeExactly 'chatgpt'
        (Resolve-AiServiceAlias -Service 'ai-chatgpt').Id | Should -BeExactly 'chatgpt'
        (Resolve-AiServiceAlias -Service 'antigravity').Id | Should -BeExactly 'gemini'
        (Resolve-AiServiceAlias -Service 'google').Id | Should -BeExactly 'gemini'
        (Resolve-AiServiceAlias -Service 'ai-cursor').Id | Should -BeExactly 'cursor'
        (Resolve-AiServiceAlias -Service 'ai-perplexity').Id | Should -BeExactly 'perplexity'
    }

    It 'корректно экранирует аргументы командной строки Windows PS 5.1 в Format-CoreProcessArguments' {
        $formatted = Format-CoreProcessArguments -Arguments @('route-test', '--domain', 'example.com', '--note', 'a b "c" d\', '')
        $formatted | Should -BeExactly 'route-test --domain example.com --note "a b \"c\" d\\" ""'
    }

    It 'бросает ошибку fail-fast при отсутствии chroxy-core, но Format-HumanError деградирует безопасно' {
        Mock Find-ChroxyCore { return $null }
        { Invoke-ChroxyCore -Arguments @('version') } | Should -Throw '*chroxy-core*'
        { ConvertFrom-SubscriptionAny -RawText 'vless://11111111-1111-1111-1111-111111111111@198.51.100.1:443#Test' } | Should -Throw '*chroxy-core*'
        (Format-HumanError -RawMessage 'Некоторая ошибка') | Should -BeExactly 'Некоторая ошибка'
        (Format-HumanError -RawMessage '' -HttpStatus 403) | Should -BeExactly 'Доступ отклонён сервером (HTTP 403).'
    }
}

Describe 'Интеграция core-bridge.ps1 с chroxy-core' -Skip:(-not $script:HasCoreBin) {
    It 'находит бинарник через CHROXY_CORE_BIN и возвращает версию' {
        $bin = Find-ChroxyCore
        $bin | Should -BeExactly $env:CHROXY_CORE_BIN
        $ver = Invoke-ChroxyCore -Arguments @('version')
        $ver.app_name | Should -BeExactly 'Chroxy'
        $ver.app_version | Should -BeExactly $script:WinVpnVersion
        $ver.sing_box_version | Should -BeExactly $script:SingBoxVersion
    }

    It 'разбирает sub-mixed.txt и sub-clash.yaml через Invoke-CoreParseSub и ConvertFrom-SubscriptionAny' {
        $rawMixed = [System.IO.File]::ReadAllText((Join-Path $script:SharedTestsDir 'sub-mixed.txt'), [System.Text.Encoding]::UTF8)
        $expMixed = [System.IO.File]::ReadAllText((Join-Path $script:SharedTestsDir 'expected-sub-mixed.json'), [System.Text.Encoding]::UTF8) | ConvertFrom-Json
        $resMixed = ConvertFrom-SubscriptionAny -RawText $rawMixed
        @($resMixed.Outbounds | ForEach-Object { $_['tag'] }) | Should -Be @($expMixed.tags)
        $resMixed.Outbounds[0]['tls']['reality']['public_key'] | Should -BeExactly 'ERERERERERERERERERER+ERERERERERERERERERERE'

        $rawClash = [System.IO.File]::ReadAllText((Join-Path $script:SharedTestsDir 'sub-clash.yaml'), [System.Text.Encoding]::UTF8)
        $expClash = [System.IO.File]::ReadAllText((Join-Path $script:SharedTestsDir 'expected-sub-clash.json'), [System.Text.Encoding]::UTF8) | ConvertFrom-Json
        $resClash = ConvertFrom-SubscriptionAny -RawText $rawClash
        @($resClash.Outbounds | ForEach-Object { $_['tag'] }) | Should -Be @($expClash.tags)
        @($resClash.Outbounds[0]['tls']['alpn']) | Should -Be @('h2', 'http/1.1')
    }

    It 'проходит humanize-error, route-test и filter-top-nodes через chroxy-core' {
        $he = Format-HumanError -RawMessage 'rasdial Chroxy-Work завершился с кодом 691'
        $he | Should -BeExactly 'Неверный логин или пароль рабочего VPN (код 691).'

        $rt = Test-DomainRoute -RawInput 'https://API.ANTHROPIC.COM/v1/messages' -Settings @{ mode = 'smart' } -Lists $script:RouteFixtureLists -SkipDns
        $rt.Domain | Should -BeExactly 'api.anthropic.com'
        $rt.Kind | Should -BeExactly 'ai'
        $rt.Service | Should -BeExactly 'claude'
        $rt.Outbound | Should -BeExactly 'AI-CLAUDE'
        $rt.Title | Should -Match 'Claude'

        $top = Invoke-CoreFilterTopNodes -Payload @{
            proxies = @{
                'VPN'         = @{ now = 'VPN-auto'; all = @('VPN-auto', '🇷🇺 RU 1', 'YouTube 1', '🇺🇸 US 1', '🇳🇱 NL 1') }
                'VPN-auto'    = @{ now = '🇳🇱 NL 1' }
                '🇳🇱 NL 1'     = @{ history = @(@{ delay = 40 }) }
                '🇺🇸 US 1'     = @{ history = @(@{ delay = 90 }) }
            }
        } -Limit 5 -Group 'VPN'
        @($top.nodes | ForEach-Object { $_.tag }) | Should -Be @('🇳🇱 NL 1', '🇺🇸 US 1')
    }

    It 'нормализует профиль без секретов через Invoke-CoreProfileNormalize' {
        $rawProfile = @{
            settings = @{
                ai_node     = 'vless://secret-uuid@203.0.113.10:443#Secret'
                ai_services = @{
                    claude = @{ auto = $false; node = 'vless://secret@203.0.113.10:443#C'; killswitch = $true }
                }
            }
            lists    = @{
                direct = @('https://Gosuslugi.ru/lk', 'gosuslugi.ru')
                apps   = @('steam.exe')
            }
        } | ConvertTo-Json -Depth 6
        $norm = Invoke-CoreProfileNormalize -RawJson $rawProfile -AsTemplate
        $norm.is_template | Should -BeTrue
        $norm.settings.ai_node | Should -BeExactly ''
        $norm.settings.ai_services.claude.node | Should -BeExactly ''
        @($norm.lists.direct) | Should -Be @('gosuslugi.ru')
    }

    It 'собирает Windows-конфиг sing-box через Invoke-CoreBuildConfig' {
        $rawMixed = [System.IO.File]::ReadAllText((Join-Path $script:SharedTestsDir 'sub-mixed.txt'), [System.Text.Encoding]::UTF8)
        $req = [ordered]@{
            platform         = 'windows'
            raw_subscription = $rawMixed
            settings         = [ordered]@{
                work_vpn_enabled      = $true
                work_vpn_auto_host    = $true
                work_vpn_host         = 'vpn1.example.com'
                work_vpn_pool         = @('vpn1.example.com', 'vpn2.example.com')
                work_vpn_subnet       = '10.10.0.0/16'
                work_vpn_check_host   = 'intranet.example.com'
                resolve_work_hosts    = $false
                ai_killswitch_enabled = $true
                ads_block_enabled     = $false
                global_vpn_mode       = $false
                strict_route          = $true
                clash_secret          = 'test-clash-local'
            }
            lists            = [ordered]@{
                direct_domains = @('gosuslugi.ru')
                vpn_domains    = @('example.org')
                work_domains   = @('corp.example.com')
                ai_domains     = @('claude.ai')
                direct_apps    = @('steam.exe')
            }
            available_rules  = @('ru-only', 'ai', 'ru-blocked-all')
            rules_dir        = 'C:/ProgramData/Chroxy/rules'
        }
        $built = Invoke-CoreBuildConfig -Request $req -Meta
        $built.summary.platform | Should -BeExactly 'windows'
        $built.summary.total_nodes | Should -Be 11
        $built.summary.auto_nodes | Should -Be 9
        $built.summary.ai_kill_switch | Should -BeTrue
        $built.config.inbounds[0].interface_name | Should -BeExactly 'chroxy-tun'
        $built.config.route.final | Should -BeExactly 'direct-out'
    }

    It 'выполняет clash-groups, sanitize-diag и load-sub --file через chroxy-core и Set-SettingProperty' {
        $clashPayload = @{
            proxies = @{
                'VPN'            = @{ now = 'VPN-auto'; all = @('VPN-auto', 'DE-1', 'NL-1') }
                'VPN-auto'       = @{ now = 'NL-1'; history = @(@{ delay = 31 }) }
                'DE-1'           = @{ history = @(@{ delay = 75 }) }
                'NL-1'           = @{ history = @(@{ delay = 31 }) }
                'AI-GEMINI'      = @{ now = 'AI-GEMINI-auto'; all = @('AI-GEMINI-auto', 'US-1') }
                'AI-GEMINI-auto' = @{ now = 'US-1' }
                'AI-CLAUDE'      = @{ now = 'AI Claude Direct'; all = @('VPN-auto', 'AI Claude Direct', 'DE-1') }
                'US-1'           = @{ history = @(@{ delay = 90 }) }
            }
        }
        $grp = Invoke-CoreClashGroups -Payload $clashPayload
        $grp.node_desc | Should -BeExactly 'NL-1 · 31 мс'
        $grp.active_vpn_tag | Should -BeExactly 'VPN-auto'
        @($grp.vpn_nodes | ForEach-Object { $_.tag }) | Should -Be @('VPN-auto', 'NL-1', 'DE-1')
        @($grp.ai_groups) | Should -HaveCount 2
        @($grp.custom_ai_active_parts) | Should -Be @('Claude: AI Claude Direct')

        $rawLog = 'vless://u@1.2.3.4:443#t Bearer tok999 https://private.example.invalid/s https://github.com/a/b'
        $cleanLog = Invoke-CoreSanitizeDiag -Text $rawLog
        $cleanLog | Should -Match '<URI_СКРЫТ>'
        $cleanLog | Should -Match 'Bearer <СЕКРЕТ_СКРЫТ>'
        $cleanLog | Should -Match '<URL_СКРЫТ>'
        $cleanLog | Should -Match 'https://github\.com/a/b'
        $cleanLog | Should -Not -Match 'tok999'
        $cleanLog | Should -Not -Match 'private\.example\.invalid'

        # Fail-closed fallback: при недоступном chroxy-core секреты всё равно не должны утечь
        $savedCoreEnv = $env:CHROXY_CORE_BIN
        $savedCorePath = $script:ChroxyCoreExe
        try {
            $env:CHROXY_CORE_BIN = '/nonexistent/chroxy-core-missing'
            $script:ChroxyCoreExe = '/nonexistent/chroxy-core-missing'
            $fallbackClean = Invoke-CoreSanitizeDiag -Text $rawLog
            $fallbackClean | Should -Match '<URI_СКРЫТ>'
            $fallbackClean | Should -Match 'Bearer <СЕКРЕТ_СКРЫТ>'
            $fallbackClean | Should -Match '<URL_СКРЫТ>'
            $fallbackClean | Should -Not -Match 'tok999'
            $fallbackClean | Should -Not -Match 'private\.example\.invalid'
        } finally {
            $env:CHROXY_CORE_BIN = $savedCoreEnv
            $script:ChroxyCoreExe = $savedCorePath
        }

        # clash-groups: ручной узел VPN и отказ на невалидном ответе без proxies
        $manualClash = @{
            proxies = @{
                'VPN'       = @{ now = 'DE-Manual'; all = @('VPN-auto', 'DE-Manual', 'NL-Fast') }
                'VPN-auto'  = @{ now = 'NL-Fast'; history = @(@{ delay = 25 }) }
                'DE-Manual' = @{ history = @(@{ delay = 95 }) }
                'NL-Fast'   = @{ history = @(@{ delay = 25 }) }
            }
        }
        $mGrp = Invoke-CoreClashGroups -Payload $manualClash
        $mGrp.node_desc | Should -BeExactly 'DE-Manual · 95 мс'
        $mGrp.vpn_nodes[0].label | Should -BeExactly 'Автовыбор (быстрый) — NL-Fast'
        { Invoke-CoreClashGroups -Payload @{ message = 'unauthorized' } } | Should -Throw

        $loaded = Invoke-CoreLoadSub -FilePath (Join-Path $script:SharedTestsDir 'sub-mixed.txt') -IncludeRaw
        $loaded.from_cache | Should -BeFalse
        @($loaded.tags).Count | Should -BeGreaterThan 3
        $loaded.raw_subscription | Should -Not -BeNullOrEmpty

        $stObj = [PSCustomObject]@{ existing = 1 }
        Set-SettingProperty -SettingsObject $stObj -Name 'existing' -Value 2
        Set-SettingProperty -SettingsObject $stObj -Name 'added_key' -Value 'ok'
        $stObj.existing | Should -Be 2
        $stObj.added_key | Should -BeExactly 'ok'
    }

    It 'добавляет и удаляет домены и программы через lists-io.ps1 во временном каталоге' {
        $tmpRoot = Join-Path ([System.IO.Path]::GetTempPath()) ('chroxy-lists-test-' + [System.Guid]::NewGuid().ToString('N'))
        $origRoot = $script:WinVpnRoot
        $origLists = $script:WinVpnLists
        $origDirs = @{
            Bin    = $script:WinVpnBin
            Scr    = $script:WinVpnScripts
            Rules  = $script:WinVpnRules
            Logs   = $script:WinVpnLogs
            Assets = $script:WinVpnAssets
        }
        try {
            $script:WinVpnRoot = $tmpRoot
            $script:WinVpnLists = Join-Path $tmpRoot 'lists'
            $script:WinVpnBin = Join-Path $tmpRoot 'bin'
            $script:WinVpnScripts = Join-Path $tmpRoot 'scripts'
            $script:WinVpnRules = Join-Path $tmpRoot 'rules'
            $script:WinVpnLogs = Join-Path $tmpRoot 'logs'
            $script:WinVpnAssets = Join-Path $tmpRoot 'assets'

            $addDom = Add-DomainToUserList -ListKey 'vpn' -RawInput 'https://Example.ORG/path'
            $addDom.Added | Should -BeTrue
            $addDom.Domain | Should -BeExactly 'example.org'
            @(Read-DomainList -Path (Get-ListPathByKey -ListKey 'vpn')) | Should -Be @('example.org')
            (Add-DomainToUserList -ListKey 'vpn' -RawInput 'example.org').Added | Should -BeFalse
            (Remove-DomainFromUserList -ListKey 'vpn' -Domain 'example.org') | Should -BeTrue
            @(Read-DomainList -Path (Get-ListPathByKey -ListKey 'vpn')) | Should -HaveCount 0
            (Remove-DomainFromUserList -ListKey 'vpn' -Domain '...') | Should -BeFalse

            $addApp = Add-AppToUserList -RawInput 'C:\Games\Steam'
            $addApp.Added | Should -BeTrue
            $addApp.App | Should -BeExactly 'steam.exe'
            @(Read-AppList -Path (Get-ListPathByKey -ListKey 'apps')) | Should -Be @('steam.exe')
            (Remove-AppFromUserList -AppName 'steam') | Should -BeTrue
            @(Read-AppList -Path (Get-ListPathByKey -ListKey 'apps')) | Should -HaveCount 0
            (Remove-AppFromUserList -AppName '   ') | Should -BeFalse

            # Удаление из fallback-каталога при ещё не инициализированном $WinVpnLists
            $fbDir = Join-Path $tmpRoot 'fallback-lists'
            New-Item -ItemType Directory -Path $fbDir -Force | Out-Null
            Set-Content -LiteralPath (Join-Path $fbDir 'work-domains.txt') -Value "example.work`r`nkeep.work" -Encoding UTF8
            Set-Content -LiteralPath (Join-Path $fbDir 'direct-apps.txt') -Value "game.exe`r`nkeep.exe" -Encoding UTF8
            Remove-Item -LiteralPath (Get-ListPathByKey -ListKey 'work') -Force -ErrorAction SilentlyContinue
            Remove-Item -LiteralPath (Get-ListPathByKey -ListKey 'apps') -Force -ErrorAction SilentlyContinue
            (Remove-DomainFromUserList -ListKey 'work' -Domain 'example.work' -FallbackListsDir $fbDir) | Should -BeTrue
            @(Read-DomainList -Path (Get-ListPathByKey -ListKey 'work')) | Should -Be @('keep.work')
            (Remove-AppFromUserList -AppName 'game.exe' -FallbackListsDir $fbDir) | Should -BeTrue
            @(Read-AppList -Path (Get-ListPathByKey -ListKey 'apps')) | Should -Be @('keep.exe')
        } finally {
            $script:WinVpnRoot = $origRoot
            $script:WinVpnLists = $origLists
            $script:WinVpnBin = $origDirs.Bin
            $script:WinVpnScripts = $origDirs.Scr
            $script:WinVpnRules = $origDirs.Rules
            $script:WinVpnLogs = $origDirs.Logs
            $script:WinVpnAssets = $origDirs.Assets
            if (Test-Path -LiteralPath $tmpRoot) {
                Remove-Item -LiteralPath $tmpRoot -Recurse -Force -ErrorAction SilentlyContinue
            }
        }
    }

    It 'настраивает кэширование учётных данных в setup-ikev2.ps1 во избежание ошибки 703' {
        $ikePath = Join-Path $script:ScriptsDir 'setup-ikev2.ps1'
        $ikeTxt = [System.IO.File]::ReadAllText($ikePath, [System.Text.Encoding]::UTF8)
        $ikeTxt | Should -Match '-RememberCredential:\$true'
        $ikeTxt | Should -Match "'UseRasCredentials'\s*=\s*'1'"
        $ikeTxt | Should -Match "'CacheCredentials'\s*=\s*'1'"
    }

    It 'строит валидный EAP-MSCHAPv2 XML и экранирует спецсимволы в пароле' {
        [xml]$cfgXml = Get-WorkVpnEapConfigXml
        $cfgXml.EapHostConfig.EapMethod.Type.'#text' | Should -Be '26'
        $cfgXml.EapHostConfig.Config.Eap.Type | Should -Be '26'
        $cfgXml.EapHostConfig.Config.Eap.EapType.UseWinLogonCredentials | Should -Be 'false'

        [xml]$credXml = Get-WorkVpnEapUserCredentialsXml -Username 'u&<1>' -Password 'p"''>2'
        $credXml.EapHostUserCredentials.EapMethod.Type | Should -Be '26'
        $credXml.EapHostUserCredentials.Credentials.Eap.Type | Should -Be '26'
        $credXml.EapHostUserCredentials.Credentials.Eap.EapType.Username | Should -Be 'u&<1>'
        $credXml.EapHostUserCredentials.Credentials.Eap.EapType.Password | Should -Be 'p"''>2'
    }

    It 'использует Connect-WorkVpn вместо неинтерактивного & rasdial в setup-ikev2.ps1 и watchdog.ps1' {
        foreach ($name in @('setup-ikev2.ps1', 'watchdog.ps1')) {
            $txt = [System.IO.File]::ReadAllText((Join-Path $script:ScriptsDir $name), [System.Text.Encoding]::UTF8)
            $txt | Should -Match 'Connect-WorkVpn'
            $txt | Should -Not -Match '&\s*rasdial'
        }
    }

    It 'восстанавливает маршрут подсети через Repair-WorkVpnRoute при подключении и в watchdog.ps1' {
        $workTxt = [System.IO.File]::ReadAllText((Join-Path $script:ScriptsDir 'work-ikev2.ps1'), [System.Text.Encoding]::UTF8)
        $workTxt | Should -Match 'function Repair-WorkVpnRoute'
        $workTxt | Should -Match 'Repair-WorkVpnRoute\s+-ConnectionName'

        $setupTxt = [System.IO.File]::ReadAllText((Join-Path $script:ScriptsDir 'setup-ikev2.ps1'), [System.Text.Encoding]::UTF8)
        $setupMatches = [regex]::Matches($setupTxt, 'Connect-WorkVpn\b[^\r\n]+')
        $setupMatches.Count | Should -BeGreaterOrEqual 2
        foreach ($m in $setupMatches) {
            $m.Value | Should -Match '-Subnet\s+\$Subnet'
        }

        $wdTxt = [System.IO.File]::ReadAllText((Join-Path $script:ScriptsDir 'watchdog.ps1'), [System.Text.Encoding]::UTF8)
        $wdTxt | Should -Match 'Repair-WorkVpnRoute'
        $wdTxt | Should -Match 'Connect-WorkVpn\b[^\r\n]+-Subnet\s+\$(?:workSubnet|script:WorkVpnSubnet)'
    }

    It 'компилирует Win32 ChroxyRasDialer и соблюдает выравнивание pshpack4.h (64-bit)' {
        Initialize-WorkVpnRasDialer
        ('ChroxyRasDialer' -as [type]) | Should -Not -BeNullOrEmpty
        if ([IntPtr]::Size -eq 8) {
            [System.Runtime.InteropServices.Marshal]::SizeOf([type]'ChroxyRasDialer+RASDIALPARAMSW') | Should -Be 2120
            [System.Runtime.InteropServices.Marshal]::SizeOf([type]'ChroxyRasDialer+RASDIALEXTENSIONS') | Should -Be 60
            [System.Runtime.InteropServices.Marshal]::SizeOf([type]'ChroxyRasDialer+RASEAPINFO') | Should -Be 12
            [System.Runtime.InteropServices.Marshal]::SizeOf([type]'ChroxyRasDialer+EAP_METHOD_TYPE') | Should -Be 16
            [System.Runtime.InteropServices.Marshal]::SizeOf([type]'ChroxyRasDialer+EAP_ERROR') | Should -Be 88
        }
    }

    It 'синхронизирует подсказки UiHints между spec.json и Tag="hint:*" в xaml-layout.ps1' {
        $script:UiHints.Count | Should -BeGreaterOrEqual 18
        foreach ($entry in $script:UiHints.GetEnumerator()) {
            ([string]$entry.Value.Title).Trim() | Should -Not -BeNullOrEmpty
            ([string]$entry.Value.Body).Trim() | Should -Not -BeNullOrEmpty
        }

        $xamlTxt = [System.IO.File]::ReadAllText((Join-Path $script:ScriptsDir 'xaml-layout.ps1'), [System.Text.Encoding]::UTF8)
        $tagMatches = [regex]::Matches($xamlTxt, 'Tag="hint:([a-z0-9_]+)"')
        $tagMatches.Count | Should -BeGreaterOrEqual 18

        $usedHintKeys = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::Ordinal)
        foreach ($m in $tagMatches) {
            $k = $m.Groups[1].Value
            $script:UiHints.Contains($k) | Should -BeTrue -Because "подсказка '$k' из xaml-layout.ps1 должна существовать в UiHints"
            [void]$usedHintKeys.Add($k)
        }
        $usedHintKeys.Count | Should -Be $script:UiHints.Count
    }

    It 'выбирает безопасный временный каталог через Get-ChroxyTempRoot без использования $env:TEMP' {
        $tmpRoot = Join-Path ([System.IO.Path]::GetTempPath()) ('chroxy-tmp-test-' + [System.Guid]::NewGuid().ToString('N'))
        $origRoot = $script:WinVpnRoot
        try {
            $script:WinVpnRoot = $tmpRoot
            $resolved = Get-ChroxyTempRoot
            $expected = [System.IO.Path]::Combine($tmpRoot, 'tmp')
            $resolved | Should -BeExactly $expected
            [System.IO.Directory]::Exists($expected) | Should -BeTrue
            (Test-WritableDirectory -Path $expected) | Should -BeTrue
        } finally {
            $script:WinVpnRoot = $origRoot
            if ([System.IO.Directory]::Exists($tmpRoot)) {
                [System.IO.Directory]::Delete($tmpRoot, $true)
            }
        }
    }

    It 'не обращается к $env:TEMP напрямую и чинит TEMP в install.ps1, gui.ps1 и lists-io.ps1' {
        $installTxt = [System.IO.File]::ReadAllText((Join-Path $script:ScriptsDir 'install.ps1'), [System.Text.Encoding]::UTF8)
        $installTxt | Should -Not -Match '\$env:TEMP\b'
        $installTxt | Should -Match 'Get-ChroxyTempRoot'
        $installTxt | Should -Match 'Repair-ProcessTempEnv'
        $installTxt | Should -Match '\[System\.IO\.Directory\]::CreateDirectory'

        $guiTxt = [System.IO.File]::ReadAllText((Join-Path $script:ScriptsDir 'gui.ps1'), [System.Text.Encoding]::UTF8)
        $guiTxt | Should -Match 'Repair-ProcessTempEnv'

        $listsTxt = [System.IO.File]::ReadAllText((Join-Path $script:ScriptsDir 'lists-io.ps1'), [System.Text.Encoding]::UTF8)
        $listsTxt | Should -Match 'Get-ChroxyTempRoot'
        $listsTxt | Should -Not -Match '\[System\.IO\.Path\]::GetTempPath\(\)'
    }
}
