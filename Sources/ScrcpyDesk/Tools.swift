import Foundation

/// 应用内所有外部二进制的路径与运行环境
enum Tools {
    /// .app/Contents/Resources/bin（打包后）；开发时回落到仓库 vendor/bin
    static var binDir: URL {
        if let res = Bundle.main.resourceURL {
            let p = res.appendingPathComponent("bin", isDirectory: true)
            if FileManager.default.fileExists(atPath: p.path) { return p }
        }
        return URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            .appendingPathComponent("vendor/bin", isDirectory: true)
    }

    static var adb: String { binDir.appendingPathComponent("adb").path }
    static var scrcpy: String { binDir.appendingPathComponent("scrcpy").path }
    static var server: String { binDir.appendingPathComponent("scrcpy-server").path }

    /// 投屏窗口图标：scrcpy 支持 SCRCPY_ICON_PATH（PNG），指过去就顶掉默认的安卓机器人
    static var icon: String? {
        let res = (Bundle.main.resourceURL ?? URL(fileURLWithPath: "."))
            .appendingPathComponent("icon.png")
        return FileManager.default.fileExists(atPath: res.path) ? res.path : nil
    }

    /// scrcpy 认 ADB 与 SCRCPY_SERVER_PATH 两个环境变量，这样就不依赖 PATH
    static var env: [String: String] {
        var e = ProcessInfo.processInfo.environment
        e["ADB"] = adb
        e["SCRCPY_SERVER_PATH"] = server
        e["PATH"] = binDir.path + ":" + (e["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin")
        if let icon { e["SCRCPY_ICON_PATH"] = icon }
        return e
    }

    static var isReady: Bool {
        FileManager.default.isExecutableFile(atPath: adb)
            && FileManager.default.isExecutableFile(atPath: scrcpy)
    }

    /// scrcpy 版本号（用于界面角标）
    static func scrcpyVersion() -> String {
        let r = Shell.run(scrcpy, ["--version"], timeout: 8)
        // 首行形如 "scrcpy 3.3.3 <https://github.com/Genymobile/scrcpy>"
        for line in r.output.split(separator: "\n") where line.hasPrefix("scrcpy ") {
            let parts = line.split(separator: " ")
            if parts.count >= 2 { return String(parts[1]) }
        }
        return "?"
    }
}

enum Paths {
    /// ~/Library/Application Support/ScrcpyDesk
    static var support: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let dir = base.appendingPathComponent("ScrcpyDesk", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    /// ~/Library/Logs/ScrcpyDesk/debug.log —— 隐式调试日志（不进界面）
    static var debugLog: URL {
        let base = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask)[0]
        let dir = base.appendingPathComponent("Logs/ScrcpyDesk", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("debug.log")
    }

    static var deviceFile: URL { support.appendingPathComponent("device.json") }
    static var settingsFile: URL { support.appendingPathComponent("settings.json") }
    /// 已确认的僵尸 /24 前缀（如 "172.19.0"）。唯一落盘的"环境特征"，重置 App 时随目录删除。
    static var zombieFile: URL { support.appendingPathComponent("zombie_prefixes.json") }

    /// 连目录一起删掉，模拟"从没安装过"
    static func nukeSupportDir() {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.removeItem(at: base.appendingPathComponent("ScrcpyDesk", isDirectory: true))
    }

    /// 删掉系统的窗口状态缓存（窗口大小/位置就存在这里）
    static func nukeSavedState(bundleID: String) {
        let base = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask)[0]
        try? FileManager.default.removeItem(
            at: base.appendingPathComponent("Saved Application State/\(bundleID).savedState", isDirectory: true))
    }
}
