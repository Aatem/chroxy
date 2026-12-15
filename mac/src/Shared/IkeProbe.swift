import Foundation
import Darwin

public enum IkeProbe {
    public static func resolveHostIPv4Sync(_ host: String) -> [String] {
        var hints = addrinfo()
        hints.ai_family = AF_INET
        hints.ai_socktype = SOCK_DGRAM
        var resPtr: UnsafeMutablePointer<addrinfo>?
        let rc = getaddrinfo(host, nil, &hints, &resPtr)
        guard rc == 0, let first = resPtr else { return [] }
        defer { freeaddrinfo(resPtr) }
        var seen = Set<String>()
        var ips: [String] = []
        var cur: UnsafeMutablePointer<addrinfo>? = first
        while let node = cur {
            if let sa = node.pointee.ai_addr, node.pointee.ai_family == AF_INET {
                var sin = sockaddr_in()
                memcpy(&sin, sa, MemoryLayout<sockaddr_in>.size)
                var buf = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
                if inet_ntop(AF_INET, &sin.sin_addr, &buf, socklen_t(INET_ADDRSTRLEN)) != nil {
                    let ip = String(cString: buf)
                    if !ip.hasPrefix("198.19.") && !seen.contains(ip) {
                        seen.insert(ip)
                        ips.append(ip)
                    }
                }
            }
            cur = node.pointee.ai_next
        }
        return ips.sorted()
    }

    public static func selectBestWorkVpnHost(
        candidates: [String] = MacVPNConst.workVpnPool,
        timeoutMs: Int = 1500,
        preferExcludeHosts: [String] = []
    ) -> WorkPickResult {
        do {
            return try CoreBridge.pickWorkStrict(timeoutMs: timeoutMs, hosts: candidates, exclude: preferExcludeHosts)
        } catch {
            MacVPNHelpers.appendLog("IkeProbe pick-work error (chroxy-core): \(error.localizedDescription)")
            return WorkPickResult(
                results: [],
                ranked_hosts: [],
                best_host: nil,
                best_rtt_ms: -1,
                alive_count: 0,
                total_count: candidates.count
            )
        }
    }

    public static func testTcpConnect(host: String, port: UInt16 = 443, timeoutMs: Int = 3500) -> (ok: Bool, ip: String, err: String?) {
        let ips = resolveHostIPv4Sync(host)
        guard let ip = ips.first else {
            return (false, "", "DNS не вернул IPv4 для \(host)")
        }
        let fd = Darwin.socket(AF_INET, SOCK_STREAM, IPPROTO_TCP)
        guard fd >= 0 else {
            return (false, ip, "Не удалось создать сокет")
        }
        defer { Darwin.close(fd) }

        let flags = Darwin.fcntl(fd, F_GETFL, 0)
        _ = Darwin.fcntl(fd, F_SETFL, flags | O_NONBLOCK)

        var sin = sockaddr_in()
        sin.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        sin.sin_family = sa_family_t(AF_INET)
        sin.sin_port = port.bigEndian
        _ = ip.withCString { inet_pton(AF_INET, $0, &sin.sin_addr) }

        let crc = withUnsafePointer(to: &sin) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { saPtr in
                Darwin.connect(fd, saPtr, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        if crc == 0 {
            return (true, ip, nil)
        }
        if errno != EINPROGRESS {
            return (false, ip, String(cString: strerror(errno)))
        }
        var pfd = pollfd(fd: fd, events: Int16(POLLOUT), revents: 0)
        let prc = Darwin.poll(&pfd, 1, Int32(timeoutMs))
        if prc <= 0 {
            return (false, ip, "\(ip):\(port) не ответил за \(timeoutMs / 1000) с")
        }
        var soErr: Int32 = 0
        var soLen = socklen_t(MemoryLayout<Int32>.size)
        getsockopt(fd, SOL_SOCKET, SO_ERROR, &soErr, &soLen)
        if soErr == 0 {
            return (true, ip, nil)
        }
        return (false, ip, String(cString: strerror(soErr)))
    }
}
