import Foundation

/// 本机局域网信息（用于扫描手机新 IP）
enum LocalNetwork {
    struct LanIface {
        let name: String
        let ip: String
        let broadcast: Bool
    }

    /// 枚举真实的局域网 IPv4 网卡。
    /// 虚拟网络一律排除：utun / Tailscale / WireGuard / OpenVPN 都是 IFF_POINTOPOINT，
    /// 再叠加地址过滤（169.254 链路本地、100.64/10 CGNAT）。
    /// 虚拟网卡名字前缀：虚拟机 NAT、桥接、隧道、AirDrop 之类，一律不参与扫描
    private static let virtualPrefixes = ["vmenet", "vmnet", "vboxnet", "vnic", "feth", "docker",
                                          "bridge", "tap", "tun", "gif", "stf", "p2p", "ap",
                                          "awdl", "llw", "anpi", "utun"]

    /// 常见虚拟化产品的默认网段：即使网卡名字认不出来，也把这些 /24 拒掉
    /// （UTM/QEMU 用户态、VirtualBox host-only、Docker bridge、QEMU 默认）
    private static let virtualSubnets: Set<String> = [
        "192.168.64", "192.168.56", "192.168.99", "10.0.2", "172.17", "172.18"
    ]

    /// 默认路由所在的网卡（主网卡）。它的网段必须始终可扫——
    /// 万一用户的真实 Wi-Fi 恰好就是 192.168.64.x，也不能因为"长得像 VM 网段"就拒掉。
    private static var primaryIfaceCache: String? = nil

    static func primaryInterface() -> String {
        if let c = primaryIfaceCache { return c }
        let r = Shell.run("/sbin/route", ["-n", "get", "default"], timeout: 3)
        var name = ""
        for line in r.output.split(separator: "\n") where line.contains("interface:") {
            name = line.split(separator: ":").last?.trimmingCharacters(in: .whitespaces) ?? ""
        }
        primaryIfaceCache = name
        return name
    }

    static func isVirtualInterface(_ name: String) -> Bool {
        virtualPrefixes.contains { name.hasPrefix($0) }
    }

    /// 真实硬件网口的白名单（只算这份名单里的接口）
    /// 用 networksetup -listallhardwareports 枚举，虚拟网卡不会被列进去
    private static var hardwarePortCache: Set<String>? = nil

    static func hardwarePorts() -> Set<String> {
        if let cache = hardwarePortCache { return cache }
        let r = Shell.run("/usr/sbin/networksetup", ["-listallhardwareports"], timeout: 3)
        var set = Set<String>()
        for line in r.output.split(separator: "\n") {
            let t = line.trimmingCharacters(in: .whitespaces)
            guard t.hasPrefix("Device:") else { continue }
            let name = t.dropFirst("Device:".count).trimmingCharacters(in: .whitespaces)
            if !name.isEmpty { set.insert(name) }
        }
        hardwarePortCache = set
        return set
    }

    /// 允许扫描的接口：硬件白名单 ∩ 非虚拟前缀
    static func isScannableInterface(_ name: String) -> Bool {
        if isVirtualInterface(name) { return false }
        let hw = hardwarePorts()
        if hw.isEmpty { return name.hasPrefix("en") }   // 命令失败时的兜底
        return hw.contains(name)
    }

    static func lanIPv4s() -> [LanIface] {
        var out: [LanIface] = []
        var ifaddrPtr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddrPtr) == 0, let first = ifaddrPtr else { return [] }
        defer { freeifaddrs(first) }

        var cursor: UnsafeMutablePointer<ifaddrs>? = first
        while let p = cursor {
            let ifa = p.pointee
            defer { cursor = ifa.ifa_next }
            guard let sa = ifa.ifa_addr, sa.pointee.sa_family == UInt8(AF_INET) else { continue }
            let flags = Int32(bitPattern: ifa.ifa_flags)
            if flags & IFF_LOOPBACK != 0 { continue }
            if flags & IFF_POINTOPOINT != 0 { continue }      // VPN / Tailscale / ppp
            if flags & IFF_UP == 0 { continue }

            var sin = sa.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { $0.pointee }
            var buf = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
            guard inet_ntop(AF_INET, &sin.sin_addr, &buf, socklen_t(INET_ADDRSTRLEN)) != nil else { continue }
            let ip = String(cString: buf)
            guard isLanAddress(ip) else { continue }
            let ifName = String(cString: ifa.ifa_name)
            guard isScannableInterface(ifName) else { continue }        // 只认硬件网口
            // 虚拟网段黑名单只对"非主网卡"生效；主网卡无论什么网段都要能扫
            if ifName != primaryInterface(),
               let prefix = subnetPrefix(of: ip), virtualSubnets.contains(prefix) { continue }
            out.append(LanIface(name: String(cString: ifa.ifa_name),
                                ip: ip,
                                broadcast: flags & IFF_BROADCAST != 0))
        }

        // 有线/无线网卡优先，且优先带广播能力的（真实二层网络）
        return out.sorted { a, b in
            if a.broadcast != b.broadcast { return a.broadcast }
            let ae = a.name.hasPrefix("en"), be = b.name.hasPrefix("en")
            if ae != be { return ae }
            return a.name < b.name
        }
    }

    /// 被排除掉的点对点网卡（VPN / Tailscale），仅用于日志
    static func skippedVirtualInterfaces() -> [String] {
        var names: [String] = []
        var ifaddrPtr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddrPtr) == 0, let first = ifaddrPtr else { return [] }
        defer { freeifaddrs(first) }
        var cursor: UnsafeMutablePointer<ifaddrs>? = first
        while let p = cursor {
            let ifa = p.pointee
            defer { cursor = ifa.ifa_next }
            guard let sa = ifa.ifa_addr, sa.pointee.sa_family == UInt8(AF_INET) else { continue }
            let flags = Int32(bitPattern: ifa.ifa_flags)
            guard flags & IFF_POINTOPOINT != 0, flags & IFF_UP != 0 else { continue }
            names.append(String(cString: ifa.ifa_name))
        }
        return Array(Set(names)).sorted()
    }

    /// 主网卡 IPv4（USB 探测、网段比较用）。绝不返回虚拟网卡地址。
    static func primaryIPv4() -> String? {
        lanIPv4s().first?.ip
    }

    /// 扫描目标：上次记录的 /24 最优先，然后是各真实局域网网卡；最多 3 块
    static func scanPrefixes(recordIP: String?) -> [(prefix: String, label: String, bind: String)] {
        // 关键：只扫真实网卡所在的网段。记录里的 IP 只用来「排序」，
        // 绝不因为记录写着 192.168.5.x 就去扫一个我们根本不在的网段
        // （那种流量会被 VPN 接走，探测全变"端口开着"，还会拖死 adb）。
        var items: [(prefix: String, label: String, bind: String)] = []
        for iface in lanIPv4s() {
            guard let p = subnetPrefix(of: iface.ip) else { continue }
            if items.contains(where: { $0.prefix == p }) { continue }
            items.append((p, "\(iface.name) \(p).0/24", iface.ip))
        }
        guard let rec = recordIP, let rp = subnetPrefix(of: rec) else { return items }
        if let idx = items.firstIndex(where: { $0.prefix == rp }) {
            let hit = items.remove(at: idx)
            items.insert((hit.prefix, "记录 \(hit.prefix).0/24（\(hit.label)）", hit.bind), at: 0)
        }
        return Array(items.prefix(3))
    }

    /// 192.168.1.20 -> 192.168.1
    static func subnetPrefix(of ip: String) -> String? {
        let parts = ip.split(separator: ".")
        guard parts.count == 4 else { return nil }
        return parts.dropLast().joined(separator: ".")
    }

    /// 值得投屏/扫描的局域网地址；排除 169.254 链路本地与 100.64/10（CGNAT / Tailscale）
    static func isLanAddress(_ ip: String) -> Bool {
        if ip.hasPrefix("169.254.") { return false }
        let parts = ip.split(separator: ".").compactMap { Int($0) }
        guard parts.count == 4 else { return false }
        if parts[0] == 100 && (64...127).contains(parts[1]) { return false }
        if parts[0] == 192 && parts[1] == 168 { return true }
        if parts[0] == 10 { return true }
        if parts[0] == 172 && (16...31).contains(parts[1]) { return true }
        return false
    }

    /// TCP 端口探测：直接用 socket + 非阻塞 connect + poll，比起 nc 进程快一个数量级
    static func portOpen(_ host: String, _ port: Int, timeoutMS: Int32 = 400,
                         bindTo localAddress: String? = nil) -> Bool {
        var addr = sockaddr_in()
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = UInt16(port).bigEndian
        guard inet_pton(AF_INET, host, &addr.sin_addr) == 1 else { return false }

        let fd = socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else { return false }
        defer { close(fd) }

        // 绑定到指定网卡的源地址：否则 VPN 可能把这些网段的流量接走，
        // 出现"整段端口都开着"的假象
        if let src = localAddress, !src.isEmpty {
            var local = sockaddr_in()
            local.sin_family = sa_family_t(AF_INET)
            local.sin_port = 0
            if inet_pton(AF_INET, src, &local.sin_addr) == 1 {
                _ = withUnsafePointer(to: &local) { p -> Int32 in
                    p.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
                        bind(fd, sa, socklen_t(MemoryLayout<sockaddr_in>.size))
                    }
                }
            }
        }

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
