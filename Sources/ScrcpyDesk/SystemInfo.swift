import Foundation

/// 1 号卡「系统信息」要显示的静态信息（2026-12-15 用户定）。
///
/// ⚠️ **全程只读本机、零开销、不起任何外部进程** —— 用户明确否掉了「起外部命令查系统」这条路
/// （太吃性能、不是完全安全），所以这里只用系统自带的接口。
///
/// ⛔ 2026-12-15 用户定：第四行已从「显示器分辨率」改成「当前已连接设备数量」，
/// 分辨率 / 刷新率相关代码**整块删除**（含 AppKit、CoreGraphics 依赖），不留残留。
enum SystemInfo {

    /// 系统版本，例如 `macOS 27 Golden Gate 27.2.1`。
    ///
    /// 代号（Sequoia / Tahoe / Golden Gate…）系统没有公开接口给，
    /// 只能查表 —— **表里没有就不显示代号**，只给「macOS 27.2.1」，绝不瞎编。
    static let osVersion: String = {
        let name = "macOS"
        var version = ""
        if let d = NSDictionary(contentsOfFile: "/System/Library/CoreServices/SystemVersion.plist") {
            version = (d["ProductUserVisibleVersion"] as? String)
                ?? (d["ProductVersion"] as? String) ?? ""
        }
        if version.isEmpty {
            let v = ProcessInfo.processInfo.operatingSystemVersion
            version = "\(v.majorVersion).\(v.minorVersion).\(v.patchVersion)"
        }
        let major = Int(version.split(separator: ".").first.map(String.init) ?? "") ?? 0
        if let code = codenames[major] {
            return "\(name) \(major) \(code) \(version)"
        }
        return "\(name) \(version)"
    }()

    /// macOS 主版本号 → 代号。
    /// ⚠️ 表里没有的版本**不显示代号**（宁可少一个词，也不编一个错的）。
    private static let codenames: [Int: String] = [
        13: "Ventura",
        14: "Sonoma",
        15: "Sequoia",
        26: "Tahoe",
        27: "Golden Gate",
    ]
}
