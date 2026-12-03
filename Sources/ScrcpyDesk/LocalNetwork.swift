import Foundation

/// 本机局域网信息（用于扫描手机新 IP）
enum LocalNetwork {
    /// 拿本机主网卡 IPv4，比如 192.168.1.20
    static func primaryIPv4() -> String? {
        let candidates = ["en0", "en1", "en2", "en3"]
        for iface in candidates {
            let r = Shell.run("/usr/sbin/ipconfig", ["getifaddr", iface], timeout: 3)
            let ip = r.output.trimmingCharacters(in: .whitespacesAndNewlines)
            if r.ok, !ip.isEmpty, isPrivate(ip) { return ip }
        }
        // 兜底：看默认路由走哪个网卡
        let r = Shell.run("/sbin/route", ["-n", "get", "default"], timeout: 3)
        for line in r.output.split(separator: "\n") where line.contains("interface:") {
            let iface = line.split(separator: ":").last?.trimmingCharacters(in: .whitespaces) ?? ""
            guard !iface.isEmpty else { continue }
            let r2 = Shell.run("/usr/sbin/ipconfig", ["getifaddr", iface], timeout: 3)
            let ip = r2.output.trimmingCharacters(in: .whitespacesAndNewlines)
            if r2.ok, !ip.isEmpty, isPrivate(ip) { return ip }
        }
        return nil
    }

    /// 192.168.1.20 -> 192.168.1
    static func subnetPrefix(of ip: String) -> String? {
        let parts = ip.split(separator: ".")
        guard parts.count == 4 else { return nil }
        return parts.dropLast().joined(separator: ".")
    }

    private static func isPrivate(_ ip: String) -> Bool {
        ip.hasPrefix("192.168.") || ip.hasPrefix("10.") ||
        (ip.hasPrefix("172.") && (16...31).contains(Int(ip.split(separator: ".")[1]) ?? 0))
    }

    /// TCP 端口探测：直接用 socket + 非阻塞 connect + poll，比起 nc 进程快一个数量级
    static func portOpen(_ host: String, _ port: Int, timeoutMS: Int32 = 400) -> Bool {
        var addr = sockaddr_in()
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = UInt16(port).bigEndian
        guard inet_pton(AF_INET, host, &addr.sin_addr) == 1 else { return false }

        let fd = socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else { return false }
        defer { close(fd) }

        _ = fcntl(fd, F_SETFL, fcntl(fd, F_GETFL, 0) | O_NONBLOCK)

        let rc = withUnsafePointer(to: &addr) { p -> Int32 in
            p.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
                connect(fd, sa, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        if rc == 0 { return true }
        guard errno == EINPROGRESS else { return false }

        var pfd = pollfd(fd: fd, events: Int16(POLLOUT), revents: 0)
        guard poll(&pfd, 1, timeoutMS) > 0 else { return false }

        var err: Int32 = 0
        var len = socklen_t(MemoryLayout<Int32>.size)
        guard getsockopt(fd, SOL_SOCKET, SO_ERROR, &err, &len) == 0 else { return false }
        return err == 0
    }
}
