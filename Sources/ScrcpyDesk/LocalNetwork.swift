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

    /// ⚠️ 实验开关（2026-12-10）：临时放行虚拟网卡，用来复现"僵尸网段"问题。
    /// 真删掉这里会导致 VPN/虚拟机网段把扫描污染掉，实验完必须改回 false。
    static let bypassVirtualFilter = false

    static func isVirtualInterface(_ name: String) -> Bool {
        if bypassVirtualFilter { return false }
        return virtualPrefixes.contains { name.hasPrefix($0) }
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

    /// 测试开关：`--allow-virtual-nic` 只给"在虚拟机里验证"用。
    ///
    /// 为什么需要它：客户机自己的网卡就是虚拟网卡（virtio），不放行的话虚拟机里永远扫不到设备。
    /// 为什么正式版绝不放行：虚拟网卡上不可能有值得投屏的真机，排除它是产品原则；
    /// 开发者手头没有真实 Windows 机器，只能用虚拟机测，这只是权宜手段。
    /// 正式构建不得携带该参数。
    static var allowVirtualNIC: Bool {
        ProcessInfo.processInfo.arguments.contains("--allow-virtual-nic")
    }

    /// 允许扫描的接口：硬件白名单 ∩ 非虚拟前缀
    static func isScannableInterface(_ name: String) -> Bool {
        if allowVirtualNIC || bypassVirtualFilter { return true }   // 实验：放行虚拟网卡
        if isVirtualInterface(name) { return false }
        let hw = hardwarePorts()
        if hw.isEmpty { return name.hasPrefix("en") }   // 命令失败时的兜底
        return hw.contains(name)
    }

    /// 从 ifaddrs 的 netmask 算出前缀长度（只处理 IPv4）
    private static func prefixLength(_ maskPtr: UnsafeMutablePointer<sockaddr>?) -> Int {
        guard let m = maskPtr, m.pointee.sa_family == UInt8(AF_INET) else { return 0 }
        var sin = m.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { $0.pointee }
        let bits = UInt32(bigEndian: sin.sin_addr.s_addr)
        var len = 0
        var v = bits
        while v & 0x8000_0000 != 0 { len += 1; v <<= 1 }
        return len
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
            // ⚠️ 实验模式（bypassVirtualFilter=true）下，除 loopback 外全部放行：
            // 含 POINTOPOINT（VPN/Tailscale 隧道）、未启用的网卡也一并放行。
            if flags & IFF_LOOPBACK != 0 { continue }
            if !bypassVirtualFilter && !allowVirtualNIC {
                if flags & IFF_POINTOPOINT != 0 { continue }      // VPN / Tailscale / ppp
                if flags & IFF_UP == 0 { continue }
            }

            var sin = sa.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { $0.pointee }
            var buf = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
            guard inet_ntop(AF_INET, &sin.sin_addr, &buf, socklen_t(INET_ADDRSTRLEN)) != nil else { continue }
            let ip = String(cString: buf)
            guard isLanAddress(ip) else { continue }
            let ifName = String(cString: ifa.ifa_name)
            guard isScannableInterface(ifName) else { continue }        // 只认硬件网口

            // 只接受 /24 及更小的网段（/24 ~ /30）。
            // 大网段（/23 及更宽，如 /16、/8）既扫不动、也几乎不是家用/小办公网络，一律屏蔽。
            // 注意：/30 这类小网段（如 VPN 的 utun）实际会按 IP 前三段扫整个 /24，
            // 这样才不会漏掉"地址是 /30、实际劫持整个 /24"的僵尸网段。
            let plen = prefixLength(ifa.ifa_netmask)
            guard plen >= 24 else { continue }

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
        return bypassVirtualFilter ? items : Array(items.prefix(3))
    }

    /// 192.168.1.20 -> 192.168.1
    static func subnetPrefix(of ip: String) -> String? {
        let parts = ip.split(separator: ".")
        guard parts.count == 4 else { return nil }
        return parts.dropLast().joined(separator: ".")
    }

    /// 值得投屏/扫描的局域网地址；排除 169.254 链路本地与 100.64/10（CGNAT / Tailscale）
    static func isLanAddress(_ ip: String) -> Bool {
        // 只排除 169.254（链路本地：DHCP 失败时的自分配地址，永远不可能是真实局域网）。
        // 10.x / 100.64-127.x 一律放行 —— 它们经常就是真实网段：
        //   公司/校园网常用 10.x；部分宽带、校园网用 100.64/10（CGNAT）。
        // 宁可多扫一轮，也不能因为"看起来像运营商大内网"就整个跳过真实网络。
        if ip.hasPrefix("169.254.") { return false }
        let parts = ip.split(separator: ".").compactMap { Int($0) }
        guard parts.count == 4 else { return false }
        if parts[0] == 192 && parts[1] == 168 { return true }
        if parts[0] == 10 { return true }
        if parts[0] == 100 && (64...127).contains(parts[1]) { return true }   // CGNAT / 大内网也放过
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
