import Foundation
import AppKit

/// 1 号卡「系统信息」要显示的两项静态信息（2026-12-15 用户定）。
///
/// ⚠️ **全程只读本机、零开销、不起任何外部进程** —— 用户明确否掉了「起外部命令查系统」这条路
/// （太吃性能、不是完全安全），所以这里只用系统自带的接口。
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

    /// 主显示器，例如 `显示器 2560×1440 @ 120Hz`。
    ///
    /// 用**物理像素**（frame × backingScaleFactor），不是逻辑点 —— 投屏时关心的是真实分辨率。
    /// 刷新率读不到就不显示后半段。
    static let display: String = {
        guard let s = NSScreen.main else { return "显示器 读取失败" }
        let scale = s.backingScaleFactor
        let w = Int((s.frame.width * scale).rounded())
        let h = Int((s.frame.height * scale).rounded())
        // ⚠️ AppKit 没有 NSDeviceDescriptionKey.refreshRate 这个常量（编译会报错）。
        // 刷新率走 CoreGraphics：先拿屏幕对应的显示器 ID，再问当前显示模式。
        var hz: Double = 0
        if let num = s.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber,
           let mode = CGDisplayCopyDisplayMode(CGDirectDisplayID(num.uint32Value)) {
            hz = mode.refreshRate
        }
        if hz > 1 {
            return "显示器 \(w)×\(h) @ \(Int(hz.rounded()))Hz"
        }
        return "显示器 \(w)×\(h)"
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
