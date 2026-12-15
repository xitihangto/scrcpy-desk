import Foundation

/// 1 号卡「系统信息」要显示的静态信息（2026-12-15 用户定）。
///
/// ⚠️ **全程只读本机、零开销、不起任何外部进程** —— 用户明确否掉了「起外部命令查系统」这条路
/// （太吃性能、不是完全安全），所以这里只用系统自带的接口。
///
/// ⛔ 2026-12-15 用户定：第四行已从「显示器分辨率」改成「当前在线设备数量」，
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

    /// App 版本号（与 win 的 `appVersion` 同一口径，日志第一行用）。
    static let appVersion: String = {
        (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "0.1.0"
    }()

    /// 芯片的展示名（2026-12-16 用户定：日志第一行向 win 靠齐）。
    ///
    /// win 那行是 `Scrcpy Desk 0.3.2 启动（arm64）` —— 括号里甩的是 arch 代号。
    /// mac 侧改成用户看得懂的词：`启动（macOS Apple silicon）` / `启动（macOS Intel）`。
    ///
    /// ⚠️ 构建脚本按架构分别出包（`scripts/build.sh --arch arm64|x86_64`），
    /// 所以**编译期判断就等于运行时真实架构**，不需要起外部命令查。
    static let archLabel: String = {
        #if arch(arm64)
        return "Apple silicon"
        #else
        return "Intel"
        #endif
    }()
}
