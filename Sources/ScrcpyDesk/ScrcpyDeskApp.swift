import SwiftUI
import AppKit

@main
struct ScrcpyDeskApp: App {
    @StateObject private var model = AppModel()
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        WindowGroup("Scrcpy Desk") {
            ContentView(model: model)
                .frame(minWidth: 1010, idealWidth: 1010, minHeight: 638, idealHeight: 638)
                // 探测结束（scanRunning true→false）后，延迟等识别机型完成，再自适应高度
                .onChange(of: model.scanRunning) { running in
                    guard !running else { return }
                    // 识别机型是异步的，等它完成后再量行数
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
                        delegate.fitWindowToRows(model)
                    }
                }
                .onAppear {
                    delegate.model = model
                    NSApp.activate(ignoringOtherApps: true)
                    // 自测用：带 --auto-launch 启动时自动点一次「启动投屏」
                    if CommandLine.arguments.contains("--reset-test") {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                            model.resetAll()
                        }
                        DispatchQueue.main.asyncAfter(deadline: .now() + 3.0) {
                            NSApp.terminate(nil)
                        }
                    }
                    if CommandLine.arguments.contains("--stop-test") {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) { model.startScrcpy() }
                        DispatchQueue.main.asyncAfter(deadline: .now() + 9.0) { model.stopScrcpy() }
                        DispatchQueue.main.asyncAfter(deadline: .now() + 13.0) {
                            model.append("自测：停止后 running=\(model.running)（应为 false）")
                        }
                    }
                    if CommandLine.arguments.contains("--asleep-test") {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
                            model.simulateAsleepThenRecover()
                        }
                    }
                    if CommandLine.arguments.contains("--scan-test") {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
                            model.startScan(reason: "启动自检：扫描局域网…")
                        }
                    }
                    if CommandLine.arguments.contains("--auto-launch") {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                            model.startScrcpy()
                        }
                    }
                }
        }
        .windowResizability(.contentMinSize)
        .commands {
            CommandGroup(replacing: .newItem) { }
        }
        .defaultSize(width: 1010, height: 638)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    weak var model: AppModel?

    /// 首次启动给一个 4:3 的初始窗口（之后用户自己调过尺寸就不再干预）
    func applicationDidFinishLaunching(_ notification: Notification) {
        // 重置 App 后把窗口也恢复成默认大小（否则窗口尺寸会被系统记住）
        NotificationCenter.default.addObserver(
            forName: .scrcpyDeskResetWindow, object: nil, queue: .main
        ) { _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                guard let win = NSApp.windows.first(where: { $0.isVisible && $0.canBecomeMain }) else { return }
                // 只改尺寸，**左上角钉死不动**（与 Windows 端 resizeWindowSize 一致）。
                // 不能直接用 setContentSize：它以窗口中心为锚，尺寸一变位置就跟着跳，
                // 用户看到的就是"重置完界面没变多少，窗口却挪了一下"。
                let target = win.frameRect(forContentRect: NSRect(x: 0, y: 0, width: 1010, height: 638))
                let f = win.frame
                win.setFrame(NSRect(x: f.minX, y: f.maxY - target.height,
                                    width: target.width, height: target.height),
                            display: true)
            }
        }
        // 隐藏标题栏文字（红绿灯右边那个），Dock 里的名字来自 Info.plist，不受影响
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
            for win in NSApp.windows where win.canBecomeMain {
                win.titleVisibility = .hidden
            }
        }
        let key = "didSetInitialWindow"
        guard !UserDefaults.standard.bool(forKey: key) else { return }
        UserDefaults.standard.set(true, forKey: key)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
            guard let win = NSApp.windows.first(where: { $0.isVisible && $0.canBecomeMain }) else { return }
            win.setContentSize(NSSize(width: 1010, height: 638))
            win.center()
        }
    }

    /// 探测结束后按设备行数调整窗口高度。
    ///
    /// ≤3 行：与原来完全一样 —— 回到默认高度（用户自己拉过尺寸也会被拉回来）。
    /// ≥4 行：**窗口外框永远不变**（照搬 Windows 端），右栏改为内部滚动、
    ///        日志框固定成「2 台时」的高度。详见 ContentView 的 fixedLogHeight。
    ///
    /// ⛔ 别再按行数增高窗口：时机一错位（数字逐拍、识别还在跑）窗口就停在错误高度，
    ///    投屏按钮和日志框会被挤出可视区 —— 这正是 Windows 端踩过的坑。
    func fitWindowToRows(_ model: AppModel) {
        guard model.mergedDevices.count <= 3 else { return }
        guard let win = NSApp.windows.first(where: { $0.isVisible && $0.canBecomeMain }) else { return }
        // 基准 = 初始窗口内容高度
        let base: CGFloat = 638
        let w = win.contentView?.bounds.width ?? 1010
        // 高度变化用动画平滑过渡（easeOut）
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.5
            ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.22, 1.0, 0.36, 1.0)
            win.animator().setContentSize(NSSize(width: w, height: base))
        }
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    /// 退出时别把 scrcpy 子进程留在后台
    func applicationWillTerminate(_ notification: Notification) {
        // 退出时彻底清理：停投屏 + 关 adb server（释放设备连接，避免和别的电脑抢设备）
        model?.shutdownAndKillServer()
    }
}
