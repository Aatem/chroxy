# Chroxy (Windows): автоподбор рабочего IKEv2-сервера через chroxy-core, проверка канала и аудит DNS/IPv6 (подключается из common.ps1).

function Select-BestWorkVpnHost {
    param(
        [string[]]$Candidates = $script:WorkVpnPool,
        [int]$TimeoutMs = 1500,
        [string[]]$PreferExcludeHosts = @()
    )
    $normCandidates = @($Candidates | ForEach-Object { Normalize-HostInput -Raw $_ } | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
    if ($normCandidates.Count -eq 0) {
        return [PSCustomObject]@{
            Results    = @()
            Ranked     = @()
            BestHost   = $null
            BestRttMs  = -1
            AliveCount = 0
            TotalCount = 0
        }
    }
    $coreRes = Invoke-CorePickWork -Hosts $normCandidates -ExcludeHosts $PreferExcludeHosts -TimeoutMs $TimeoutMs
    if ($null -eq $coreRes) {
        throw 'chroxy-core pick-work не вернул результат.'
    }

    $excludeSetCore = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($eh in $PreferExcludeHosts) {
        $nh = Normalize-HostInput -Raw $eh
        if (-not [string]::IsNullOrWhiteSpace($nh)) { [void]$excludeSetCore.Add($nh) }
    }
    $coreResults = New-Object 'System.Collections.Generic.List[object]'
    $byHost = @{}
    $idx = 0
    if ($coreRes.PSObject.Properties['results'] -and $null -ne $coreRes.results) {
        foreach ($r in $coreRes.results) {
            $row = [PSCustomObject]@{
                Host  = [string]$r.host
                Ip    = if ($r.PSObject.Properties['ip'] -and $null -ne $r.ip) { [string]$r.ip } else { '' }
                Alive = [bool]$r.alive
                RttMs = [int]$r.rtt_ms
                Index = $idx
            }
            [void]$coreResults.Add($row)
            if (-not $byHost.ContainsKey($row.Host)) { $byHost[$row.Host] = $row }
            $idx++
        }
    }
    $coreRanked = New-Object 'System.Collections.Generic.List[object]'
    if ($coreRes.PSObject.Properties['ranked_hosts'] -and $null -ne $coreRes.ranked_hosts) {
        foreach ($rh in $coreRes.ranked_hosts) {
            $hStr = [string]$rh
            $meta = if ($byHost.ContainsKey($hStr)) { $byHost[$hStr] } else { $null }
            [void]$coreRanked.Add([PSCustomObject]@{
                Host     = $hStr
                Ip       = if ($meta) { $meta.Ip } else { '' }
                RttMs    = if ($meta) { $meta.RttMs } else { -1 }
                Index    = if ($meta) { $meta.Index } else { 0 }
                Excluded = $excludeSetCore.Contains($hStr)
            })
        }
    }
    $bestH = if ($coreRes.PSObject.Properties['best_host'] -and -not [string]::IsNullOrWhiteSpace([string]$coreRes.best_host)) { [string]$coreRes.best_host } else { $null }
    return [PSCustomObject]@{
        Results    = @($coreResults.ToArray())
        Ranked     = @($coreRanked.ToArray())
        BestHost   = $bestH
        BestRttMs  = [int]$coreRes.best_rtt_ms
        AliveCount = [int]$coreRes.alive_count
        TotalCount = [int]$coreRes.total_count
    }
}

function Clear-WinDnsCache {
    try {
        if (Get-Command Clear-DnsClientCache -ErrorAction SilentlyContinue) {
            Clear-DnsClientCache -ErrorAction Stop
            return
        }
    } catch {
        $null = $_
    }
    try {
        $null = & ipconfig /flushdns 2>&1
    } catch {
        $null = $_
    }
}

function Test-WorkVpnAlive {
    param(
        [string]$HostName = '',
        [int]$Port = 443,
        [int]$TimeoutMs = 3000
    )
    if ([string]::IsNullOrWhiteSpace($HostName)) {
        return $true
    }
    try {
        $ips = @([System.Net.Dns]::GetHostAddresses($HostName) |
            Where-Object { $_.AddressFamily -eq [System.Net.Sockets.AddressFamily]::InterNetwork } |
            ForEach-Object { $_.IPAddressToString } |
            Where-Object { -not ($_ -like '198.19.*') })
        if ($ips.Count -eq 0) {
            return $false
        }
        $tcp = New-Object System.Net.Sockets.TcpClient
        try {
            $ar = $tcp.BeginConnect($ips[0], $Port, $null, $null)
            $ok = $ar.AsyncWaitHandle.WaitOne($TimeoutMs, $false)
            if ($ok -and $tcp.Connected) {
                $tcp.EndConnect($ar)
                return $true
            }
            return $false
        } finally {
            try { $tcp.Close() } catch { $null = $_ }
            try { $tcp.Dispose() } catch { $null = $_ }
        }
    } catch {
        return $false
    }
}

function Write-PublicNotification {
    param(
        [Parameter(Mandatory = $true)][string]$Title,
        [Parameter(Mandatory = $true)][string]$Text,
        [string]$Level = 'info',
        [string]$EventKey = ''
    )
    try {
        Ensure-WinVpnDirectories
        $obj = [ordered]@{
            id    = [System.Guid]::NewGuid().ToString('N')
            title = $Title
            text  = $Text
            level = $Level
            event = $EventKey
            ts    = (Get-Date -Format 'o')
        }
        $json = $obj | ConvertTo-Json -Compress
        $tmp = "$($script:PublicNotifyPath).tmp"
        Write-Utf8NoBom -Path $tmp -Content $json
        Move-Item -LiteralPath $tmp -Destination $script:PublicNotifyPath -Force
    } catch {
        $null = $_
    }
}

function Get-DnsAndIpv6Audit {
    $issues = New-Object 'System.Collections.Generic.List[string]'
    $hints = New-Object 'System.Collections.Generic.List[string]'
    $actionTags = New-Object 'System.Collections.Generic.List[string]'

    try {
        $v6Addrs = @(Get-NetIPAddress -AddressFamily IPv6 -ErrorAction SilentlyContinue | Where-Object {
            $_.InterfaceAlias -notin @('Loopback Pseudo-Interface 1', $script:TunInterfaceName, $script:WorkVpnName) -and
            [string]$_.AddressState -eq 'Preferred' -and
            ([string]$_.IPAddress) -notmatch '^(?i)(fe80|::1|fc|fd)'
        })
        if ($v6Addrs.Count -gt 0) {
            [void]$issues.Add('включён внешний IPv6 (может обходить правила)')
            [void]$hints.Add('IPv6: Панель управления -> Сеть и Интернет -> Изменение параметров адаптера -> Свойства сети -> снять «IP версии 6 (TCP/IPv6)».')
            if (-not $actionTags.Contains('network')) { [void]$actionTags.Add('network') }
        }
    } catch {
        $null = $_
    }

    try {
        $dnscache = Get-ItemProperty -Path 'HKLM:\SYSTEM\CurrentControlSet\Services\Dnscache\Parameters' -ErrorAction SilentlyContinue
        if ($null -ne $dnscache -and $dnscache.PSObject.Properties['EnableAutoDoh'] -and [int]$dnscache.EnableAutoDoh -eq 2) {
            [void]$issues.Add('включён системный DoH Windows')
            [void]$hints.Add('Windows DoH: Параметры -> Сеть и Интернет -> DNS-сервер -> отключить DNS через HTTPS.')
            if (-not $actionTags.Contains('network')) { [void]$actionTags.Add('network') }
        }
    } catch {
        $null = $_
    }

    $dohBrowsers = New-Object 'System.Collections.Generic.List[string]'
    $dohSeen = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::OrdinalIgnoreCase)

    $polChecks = @(
        @{ Path = 'HKLM:\SOFTWARE\Policies\Google\Chrome'; Name = 'Chrome' },
        @{ Path = 'HKCU:\SOFTWARE\Policies\Google\Chrome'; Name = 'Chrome' },
        @{ Path = 'HKLM:\SOFTWARE\Policies\Microsoft\Edge'; Name = 'Edge' },
        @{ Path = 'HKCU:\SOFTWARE\Policies\Microsoft\Edge'; Name = 'Edge' }
    )
    foreach ($pc in $polChecks) {
        try {
            if (Test-Path -LiteralPath $pc.Path) {
                $props = Get-ItemProperty -Path $pc.Path -ErrorAction SilentlyContinue
                if ($null -ne $props -and $props.PSObject.Properties['DnsOverHttpsMode']) {
                    $mode = ([string]$props.DnsOverHttpsMode).Trim().ToLowerInvariant()
                    if ($mode -in @('secure', 'automatic')) {
                        if ($dohSeen.Add($pc.Name)) { [void]$dohBrowsers.Add($pc.Name) }
                    }
                }
            }
        } catch {
            $null = $_
        }
    }

    if (-not [string]::IsNullOrWhiteSpace($env:LOCALAPPDATA)) {
        $localStates = @(
            @{ Path = (Join-Path $env:LOCALAPPDATA 'Google\Chrome\User Data\Local State'); Name = 'Chrome' },
            @{ Path = (Join-Path $env:LOCALAPPDATA 'Microsoft\Edge\User Data\Local State'); Name = 'Edge' }
        )
        foreach ($ls in $localStates) {
            try {
                if (Test-Path -LiteralPath $ls.Path) {
                    $raw = [System.IO.File]::ReadAllText($ls.Path, [System.Text.Encoding]::UTF8)
                    $st = $raw | ConvertFrom-Json
                    if ($null -ne $st -and $st.PSObject.Properties['dns_over_https'] -and $null -ne $st.dns_over_https) {
                        $m = ([string]$st.dns_over_https.mode).Trim().ToLowerInvariant()
                        if ($m -eq 'secure') {
                            if ($dohSeen.Add($ls.Name)) { [void]$dohBrowsers.Add($ls.Name) }
                        }
                    }
                }
            } catch {
                $null = $_
            }
        }
    }

    if (-not [string]::IsNullOrWhiteSpace($env:APPDATA)) {
        $ffRoot = Join-Path $env:APPDATA 'Mozilla\Firefox\Profiles'
        try {
            if (Test-Path -LiteralPath $ffRoot) {
                Get-ChildItem -Path $ffRoot -Directory -ErrorAction SilentlyContinue | ForEach-Object {
                    $prefsPath = Join-Path $_.FullName 'prefs.js'
                    if (Test-Path -LiteralPath $prefsPath) {
                        try {
                            $prefsTxt = [System.IO.File]::ReadAllText($prefsPath, [System.Text.Encoding]::UTF8)
                            if ($prefsTxt -match 'user_pref\("network\.trr\.mode",\s*[23]\)') {
                                if ($dohSeen.Add('Firefox')) { [void]$dohBrowsers.Add('Firefox') }
                            }
                        } catch {
                            $null = $_
                        }
                    }
                }
            }
        } catch {
            $null = $_
        }
    }

    if ($dohBrowsers.Count -gt 0) {
        [void]$issues.Add("включён DoH в браузере ($($dohBrowsers -join ', '))")
        if ($dohSeen.Contains('Chrome')) {
            [void]$hints.Add('Chrome: Настройки -> Конфиденциальность и безопасность -> Безопасность -> отключить «Использовать безопасный DNS».')
        }
        if ($dohSeen.Contains('Edge')) {
            [void]$hints.Add('Edge: Настройки -> Конфиденциальность, поиск и службы -> Безопасность -> отключить «Использовать безопасный DNS».')
        }
        if ($dohSeen.Contains('Firefox')) {
            [void]$hints.Add('Firefox: Настройки -> Приватность и защита -> DNS через HTTPS -> Отключено.')
        }
    }

    if ($issues.Count -eq 0) {
        return @{ State = 'ok'; Text = 'OK (без стороннего DoH и внешнего IPv6)'; Hint = ''; ActionTags = @() }
    }
    return @{ State = 'warn'; Text = ($issues.ToArray() -join ' · '); Hint = ($hints.ToArray() -join "`r`n"); ActionTags = @($actionTags.ToArray()) }
}

function Get-WorkVpnEapConfigXml {
    return @'
<EapHostConfig xmlns="http://www.microsoft.com/provisioning/EapHostConfig">
    <EapMethod>
        <Type xmlns="http://www.microsoft.com/provisioning/EapCommon">26</Type>
        <VendorId xmlns="http://www.microsoft.com/provisioning/EapCommon">0</VendorId>
        <VendorType xmlns="http://www.microsoft.com/provisioning/EapCommon">0</VendorType>
        <AuthorId xmlns="http://www.microsoft.com/provisioning/EapCommon">0</AuthorId>
    </EapMethod>
    <Config xmlns="http://www.microsoft.com/provisioning/EapHostConfig">
        <Eap xmlns="http://www.microsoft.com/provisioning/BaseEapConnectionPropertiesV1">
            <Type>26</Type>
            <EapType xmlns="http://www.microsoft.com/provisioning/MsChapV2ConnectionPropertiesV1">
                <UseWinLogonCredentials>false</UseWinLogonCredentials>
            </EapType>
        </Eap>
    </Config>
</EapHostConfig>
'@
}

function Get-WorkVpnEapUserCredentialsXml {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingUsernameAndPasswordParams', '', Justification = 'Builds EAPHost user credential XML for non-interactive RasDial.')]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingPlainTextForPassword', '', Justification = 'EAPHost XML schema requires plain password string to convert into binary BLOB.')]
    param(
        [Parameter(Mandatory = $true)][string]$Username,
        [Parameter(Mandatory = $true)][string]$Password,
        [string]$Domain = ''
    )
    $escUser = [System.Security.SecurityElement]::Escape($Username)
    $escPass = [System.Security.SecurityElement]::Escape($Password)
    $escDomain = [System.Security.SecurityElement]::Escape($Domain)
    return @"
<?xml version="1.0"?>
<EapHostUserCredentials xmlns="http://www.microsoft.com/provisioning/EapHostUserCredentials"
                        xmlns:eapCommon="http://www.microsoft.com/provisioning/EapCommon"
                        xmlns:baseEap="http://www.microsoft.com/provisioning/BaseEapMethodUserCredentials">
    <EapMethod>
        <eapCommon:Type>26</eapCommon:Type>
        <eapCommon:AuthorId>0</eapCommon:AuthorId>
    </EapMethod>
    <Credentials xmlns:eapUser="http://www.microsoft.com/provisioning/EapUserPropertiesV1"
                 xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance"
                 xmlns:baseEap="http://www.microsoft.com/provisioning/BaseEapUserPropertiesV1"
                 xmlns:MsChapV2="http://www.microsoft.com/provisioning/MsChapV2UserPropertiesV1">
        <baseEap:Eap>
            <baseEap:Type>26</baseEap:Type>
            <MsChapV2:EapType>
                <MsChapV2:Username>$escUser</MsChapV2:Username>
                <MsChapV2:Password>$escPass</MsChapV2:Password>
                <MsChapV2:LogonDomain>$escDomain</MsChapV2:LogonDomain>
            </MsChapV2:EapType>
        </baseEap:Eap>
    </Credentials>
</EapHostUserCredentials>
"@
}

function Initialize-WorkVpnRasDialer {
    if ($null -ne ('ChroxyRasDialer' -as [type])) {
        return
    }
    $csharpSource = @'
using System;
using System.ComponentModel;
using System.Reflection;
using System.Runtime.InteropServices;
using System.Text;

public static class ChroxyRasDialer
{
    [ComImport, Guid("2933BF80-7B36-11D2-B20E-00C04F983E60"), InterfaceType(ComInterfaceType.InterfaceIsDual)]
    private interface IXMLDOMNode
    {
    }

    public sealed class DialResult
    {
        public int ExitCode;
        public string Message;
    }

    [StructLayout(LayoutKind.Sequential, Pack = 4)]
    public struct RASEAPINFO
    {
        public uint dwSizeofEapInfo;
        public IntPtr pbEapInfo;
    }

    [StructLayout(LayoutKind.Sequential, Pack = 4)]
    public struct RASDEVSPECIFICINFO
    {
        public uint dwSize;
        public IntPtr pbDevSpecificInfo;
    }

    [StructLayout(LayoutKind.Sequential, Pack = 4)]
    public struct RASDIALEXTENSIONS
    {
        public uint dwSize;
        public uint dwfOptions;
        public IntPtr hwndParent;
        public IntPtr reserved;
        public IntPtr reserved1;
        public RASEAPINFO RasEapInfo;
        public int fSkipPppAuth;
        public RASDEVSPECIFICINFO RasDevSpecificInfo;
    }

    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode, Pack = 4)]
    public struct RASDIALPARAMSW
    {
        public uint dwSize;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 257)]
        public string szEntryName;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 129)]
        public string szPhoneNumber;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 129)]
        public string szCallbackNumber;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 257)]
        public string szUserName;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 257)]
        public string szPassword;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 16)]
        public string szDomain;
        public uint dwSubEntry;
        public IntPtr dwCallbackId;
        public uint dwIfIndex;
        public IntPtr szEncPassword;
    }

    [StructLayout(LayoutKind.Sequential)]
    public struct EAP_TYPE
    {
        public byte type;
        public uint dwVendorId;
        public uint dwVendorType;
    }

    [StructLayout(LayoutKind.Sequential)]
    public struct EAP_METHOD_TYPE
    {
        public EAP_TYPE eapType;
        public uint dwAuthorId;
    }

    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    public struct EAP_ERROR
    {
        public uint dwWinError;
        public EAP_METHOD_TYPE type;
        public uint dwReasonCode;
        public Guid rootCauseGuid;
        public Guid repairGuid;
        public Guid helpLinkGuid;
        public IntPtr pRootCauseString;
        public IntPtr pRepairString;
    }

    [DllImport("eappcfg.dll", CallingConvention = CallingConvention.Winapi)]
    private static extern uint EapHostPeerConfigXml2Blob(
        uint dwFlags,
        IntPtr pConfigDoc,
        out uint pdwSizeOfConfigOut,
        out IntPtr ppConfigOut,
        out EAP_METHOD_TYPE pEapMethodType,
        out IntPtr ppEapError
    );

    [DllImport("eappcfg.dll", CallingConvention = CallingConvention.Winapi)]
    private static extern uint EapHostPeerCredentialsXml2Blob(
        uint dwFlags,
        IntPtr pCredentialsDoc,
        uint dwSizeOfConfigIn,
        IntPtr pConfigIn,
        out uint pdwSizeofCredentialsOut,
        out IntPtr ppCredentialsOut,
        out EAP_METHOD_TYPE pEapMethodType,
        out IntPtr ppEapError
    );

    [DllImport("eappcfg.dll", CallingConvention = CallingConvention.Winapi)]
    private static extern void EapHostPeerFreeMemory(IntPtr pData);

    [DllImport("eappcfg.dll", CallingConvention = CallingConvention.Winapi)]
    private static extern void EapHostPeerFreeErrorMemory(IntPtr pEapError);

    [DllImport("rasapi32.dll", CharSet = CharSet.Unicode, CallingConvention = CallingConvention.Winapi)]
    private static extern uint RasDialW(
        ref RASDIALEXTENSIONS lpRasDialExtensions,
        string lpszPhonebook,
        ref RASDIALPARAMSW lpRasDialParams,
        uint dwNotifierType,
        IntPtr lpvNotifier,
        ref IntPtr lphRasConn
    );

    [DllImport("rasapi32.dll", CharSet = CharSet.Unicode, CallingConvention = CallingConvention.Winapi)]
    private static extern uint RasHangUpW(IntPtr hRasConn);

    [DllImport("rasapi32.dll", CharSet = CharSet.Unicode, CallingConvention = CallingConvention.Winapi)]
    private static extern uint RasGetErrorStringW(
        uint uErrorValue,
        StringBuilder lpszErrorString,
        uint cBufSize
    );

    private static object LoadMsXmlRoot(string xml, out object domDoc)
    {
        Type domType = Type.GetTypeFromProgID("MSXML2.DOMDocument.6.0");
        if (domType == null)
        {
            domType = Type.GetTypeFromProgID("MSXML2.DOMDocument.3.0");
        }
        if (domType == null)
        {
            throw new InvalidOperationException("MSXML2.DOMDocument ProgID is not available.");
        }
        domDoc = Activator.CreateInstance(domType);
        domType.InvokeMember("async", BindingFlags.SetProperty, null, domDoc, new object[] { false });
        object loaded = domType.InvokeMember("loadXML", BindingFlags.InvokeMethod, null, domDoc, new object[] { xml });
        if (!(loaded is bool) || !((bool)loaded))
        {
            throw new InvalidOperationException("Failed to parse EAP XML with MSXML2.DOMDocument.");
        }
        return domType.InvokeMember("documentElement", BindingFlags.GetProperty, null, domDoc, null);
    }

    private static IntPtr GetXmlDomNodePtr(object comObj)
    {
        if (comObj == null)
        {
            throw new ArgumentNullException("comObj");
        }
        return Marshal.GetComInterfaceForObject(comObj, typeof(IXMLDOMNode));
    }

    private static string FormatEapError(string stage, uint rc, IntPtr errPtr)
    {
        if (errPtr == IntPtr.Zero)
        {
            return string.Format("{0} failed (code {1}, 0x{1:X8})", stage, rc);
        }
        EAP_ERROR err = (EAP_ERROR)Marshal.PtrToStructure(errPtr, typeof(EAP_ERROR));
        string rootCause = err.pRootCauseString != IntPtr.Zero ? (Marshal.PtrToStringUni(err.pRootCauseString) ?? string.Empty).Trim() : string.Empty;
        string repair = err.pRepairString != IntPtr.Zero ? (Marshal.PtrToStringUni(err.pRepairString) ?? string.Empty).Trim() : string.Empty;
        StringBuilder sb = new StringBuilder();
        sb.AppendFormat("{0} failed (code {1}, winError {2}, reason 0x{3:X8})", stage, rc, err.dwWinError, err.dwReasonCode);
        if (!string.IsNullOrEmpty(rootCause))
        {
            sb.AppendFormat(": {0}", rootCause);
        }
        if (!string.IsNullOrEmpty(repair))
        {
            sb.AppendFormat(" | {0}", repair);
        }
        return sb.ToString();
    }

    private static void SafeReleaseCom(object obj)
    {
        if (obj != null && Marshal.IsComObject(obj))
        {
            try
            {
                Marshal.FinalReleaseComObject(obj);
            }
            catch
            {
            }
        }
    }

    private static string GetRasErrorText(uint code)
    {
        StringBuilder sb = new StringBuilder(512);
        if (RasGetErrorStringW(code, sb, (uint)sb.Capacity) == 0 && sb.Length > 0)
        {
            return sb.ToString();
        }
        return new Win32Exception((int)code).Message;
    }

    public static DialResult DialEap(
        string connectionName,
        string phonebookPath,
        string username,
        string password,
        string eapConfigXml,
        string eapCredsXml)
    {
        object cfgDom = null;
        object credDom = null;
        object cfgRoot = null;
        object credRoot = null;
        IntPtr cfgNode = IntPtr.Zero;
        IntPtr credNode = IntPtr.Zero;
        IntPtr cfgPtr = IntPtr.Zero;
        IntPtr credPtr = IntPtr.Zero;
        IntPtr errPtr = IntPtr.Zero;

        try
        {
            cfgRoot = LoadMsXmlRoot(eapConfigXml, out cfgDom);
            credRoot = LoadMsXmlRoot(eapCredsXml, out credDom);
            cfgNode = GetXmlDomNodePtr(cfgRoot);
            credNode = GetXmlDomNodePtr(credRoot);

            uint cfgSize = 0;
            EAP_METHOD_TYPE cfgMethod;
            uint rc = EapHostPeerConfigXml2Blob(0, cfgNode, out cfgSize, out cfgPtr, out cfgMethod, out errPtr);
            if (rc != 0)
            {
                return new DialResult
                {
                    ExitCode = (int)rc,
                    Message = FormatEapError("EapHostPeerConfigXml2Blob", rc, errPtr)
                };
            }
            if (errPtr != IntPtr.Zero)
            {
                EapHostPeerFreeErrorMemory(errPtr);
                errPtr = IntPtr.Zero;
            }

            uint credSize = 0;
            EAP_METHOD_TYPE credMethod;
            rc = EapHostPeerCredentialsXml2Blob(0, credNode, cfgSize, cfgPtr, out credSize, out credPtr, out credMethod, out errPtr);
            if (rc != 0)
            {
                return new DialResult
                {
                    ExitCode = (int)rc,
                    Message = FormatEapError("EapHostPeerCredentialsXml2Blob", rc, errPtr)
                };
            }

            RASDIALEXTENSIONS ext = new RASDIALEXTENSIONS();
            ext.dwSize = (uint)Marshal.SizeOf(typeof(RASDIALEXTENSIONS));
            ext.RasEapInfo.dwSizeofEapInfo = credSize;
            ext.RasEapInfo.pbEapInfo = credPtr;
            ext.fSkipPppAuth = 0;

            RASDIALPARAMSW dialParams = new RASDIALPARAMSW();
            dialParams.dwSize = (uint)Marshal.SizeOf(typeof(RASDIALPARAMSW));
            dialParams.szEntryName = connectionName ?? string.Empty;
            dialParams.szPhoneNumber = string.Empty;
            dialParams.szCallbackNumber = string.Empty;
            dialParams.szUserName = username ?? string.Empty;
            dialParams.szPassword = password ?? string.Empty;
            dialParams.szDomain = string.Empty;

            IntPtr hRasConn = IntPtr.Zero;
            string pbk = string.IsNullOrWhiteSpace(phonebookPath) ? null : phonebookPath;
            uint rasRc = RasDialW(ref ext, pbk, ref dialParams, 0, IntPtr.Zero, ref hRasConn);
            if (rasRc != 0)
            {
                if (hRasConn != IntPtr.Zero)
                {
                    RasHangUpW(hRasConn);
                }
                return new DialResult
                {
                    ExitCode = (int)rasRc,
                    Message = string.Format("Remote Access error {0} - {1}", rasRc, GetRasErrorText(rasRc))
                };
            }

            return new DialResult
            {
                ExitCode = 0,
                Message = "Connected"
            };
        }
        finally
        {
            if (credPtr != IntPtr.Zero)
            {
                EapHostPeerFreeMemory(credPtr);
            }
            if (cfgPtr != IntPtr.Zero)
            {
                EapHostPeerFreeMemory(cfgPtr);
            }
            if (errPtr != IntPtr.Zero)
            {
                EapHostPeerFreeErrorMemory(errPtr);
            }
            if (credNode != IntPtr.Zero)
            {
                Marshal.Release(credNode);
            }
            if (cfgNode != IntPtr.Zero)
            {
                Marshal.Release(cfgNode);
            }
            SafeReleaseCom(credRoot);
            SafeReleaseCom(credDom);
            SafeReleaseCom(cfgRoot);
            SafeReleaseCom(cfgDom);
        }
    }
}
'@
    Add-Type -TypeDefinition $csharpSource -Language CSharp
}

function Repair-WorkVpnRoute {
    param(
        [string]$ConnectionName = $script:WorkVpnName,
        [string]$Subnet = $script:WorkVpnSubnet,
        [int]$WaitMs = 4000
    )
    if ([string]::IsNullOrWhiteSpace($ConnectionName) -or [string]::IsNullOrWhiteSpace($Subnet)) {
        return $false
    }
    $ifIndex = $null
    $deadline = [DateTime]::UtcNow.AddMilliseconds([Math]::Max(0, $WaitMs))
    while ($true) {
        $existing = @(Get-NetRoute -AddressFamily IPv4 -DestinationPrefix $Subnet -ErrorAction SilentlyContinue |
            Where-Object { $_.InterfaceAlias -eq $ConnectionName })
        if ($existing.Count -gt 0) {
            return $true
        }
        $ipObj = Get-NetIPAddress -AddressFamily IPv4 -InterfaceAlias $ConnectionName -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($null -ne $ipObj) {
            $ifIndex = [int]$ipObj.InterfaceIndex
            break
        }
        $iface = Get-NetIPInterface -AddressFamily IPv4 -InterfaceAlias $ConnectionName -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($null -ne $iface) {
            $ifIndex = [int]$iface.ifIndex
        }
        if ([DateTime]::UtcNow -ge $deadline) {
            break
        }
        Start-Sleep -Milliseconds 250
    }
    if ($null -eq $ifIndex) {
        return $false
    }
    try {
        New-NetRoute `
            -DestinationPrefix $Subnet `
            -InterfaceIndex $ifIndex `
            -NextHop '0.0.0.0' `
            -RouteMetric 10 `
            -PolicyStore ActiveStore `
            -ErrorAction Stop | Out-Null
    } catch {
        $already = @(Get-NetRoute -AddressFamily IPv4 -DestinationPrefix $Subnet -InterfaceIndex $ifIndex -ErrorAction SilentlyContinue)
        if ($already.Count -eq 0) {
            $parts = $Subnet -split '/'
            if ($parts.Count -eq 2) {
                $prefixLen = 0
                if ([int]::TryParse($parts[1], [ref]$prefixLen) -and $prefixLen -ge 0 -and $prefixLen -le 32) {
                    $maskInt = if ($prefixLen -le 0) { 0L } elseif ($prefixLen -ge 32) { 0xFFFFFFFFL } else { (0xFFFFFFFFL -shl (32 - $prefixLen)) -band 0xFFFFFFFFL }
                    $maskStr = (@(
                        (($maskInt -shr 24) -band 0xFF),
                        (($maskInt -shr 16) -band 0xFF),
                        (($maskInt -shr 8) -band 0xFF),
                        ($maskInt -band 0xFF)
                    )) -join '.'
                    $null = & route.exe add $parts[0] mask $maskStr 0.0.0.0 IF $ifIndex metric 10 2>&1
                }
            }
        }
    }
    $final = @(Get-NetRoute -AddressFamily IPv4 -DestinationPrefix $Subnet -InterfaceIndex $ifIndex -ErrorAction SilentlyContinue)
    return ($final.Count -gt 0)
}

function Connect-WorkVpn {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingUsernameAndPasswordParams', '', Justification = 'Win32 EAPHost/RasDial requires credentials from DPAPI/GUI installer.')]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingPlainTextForPassword', '', Justification = 'Win32 EAPHost/RasDial requires plain password string to pass EAP BLOB in memory.')]
    param(
        [Parameter(Mandatory = $true)][string]$ConnectionName,
        [Parameter(Mandatory = $true)][string]$Username,
        [Parameter(Mandatory = $true)][string]$Password,
        [string]$PhonebookPath = (Get-PbkPath),
        [string]$Subnet = $script:WorkVpnSubnet
    )
    Initialize-WorkVpnRasDialer
    $cfgXml = Get-WorkVpnEapConfigXml
    $credXml = Get-WorkVpnEapUserCredentialsXml -Username $Username -Password $Password
    $res = [ChroxyRasDialer]::DialEap($ConnectionName, $PhonebookPath, $Username, $Password, $cfgXml, $credXml)
    if ([int]$res.ExitCode -eq 0 -and -not [string]::IsNullOrWhiteSpace($Subnet)) {
        $null = Repair-WorkVpnRoute -ConnectionName $ConnectionName -Subnet $Subnet -WaitMs 4000
    }
    return [PSCustomObject]@{
        ExitCode = [int]$res.ExitCode
        Output   = [string]$res.Message
    }
}
