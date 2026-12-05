import Foundation
import IOKit

/// 直接问系统：这台手机此刻在不在 USB 总线上。
///
/// 用来区分两种"投屏突然断了"：
/// - 总线上也没有 → 线材/接口/手机 USB 口断了（物理问题）
/// - 总线上还有，但 adb 列表里没了 → adbd 或 adb server 掉了（软件问题）
enum USBProbe {
    /// 按 USB 序列号（通常就是手机的 SN）判断设备是否插在总线上
    static func isOnBus(serial: String) -> Bool {
        guard !serial.isEmpty else { return false }
        var iter: io_iterator_t = 0
        let matching = IOServiceMatching("IOUSBHostDevice")
        guard IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iter) == KERN_SUCCESS else {
            return false
        }
        defer { IOObjectRelease(iter) }

        while case let entry = IOIteratorNext(iter), entry != 0 {
            defer { IOObjectRelease(entry) }
            let key = "USB Serial Number" as CFString
            if let value = IORegistryEntryCreateCFProperty(entry, key, kCFAllocatorDefault, 0)?
                .takeRetainedValue() as? String,
               value == serial {
                return true
            }
        }
        return false
    }

    /// 总线上是否存在任意一台与给定 SN 前缀一致的设备（拿不到完整 SN 时兜底）
    static func hasAny(withSerialPrefix prefix: String) -> Bool {
        guard !prefix.isEmpty else { return false }
        var iter: io_iterator_t = 0
        let matching = IOServiceMatching("IOUSBHostDevice")
        guard IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iter) == KERN_SUCCESS else {
            return false
        }
        defer { IOObjectRelease(iter) }
        while case let entry = IOIteratorNext(iter), entry != 0 {
            defer { IOObjectRelease(entry) }
            let key = "USB Serial Number" as CFString
            if let value = IORegistryEntryCreateCFProperty(entry, key, kCFAllocatorDefault, 0)?
                .takeRetainedValue() as? String,
               value.hasPrefix(prefix) {
                return true
            }
        }
        return false
    }
}