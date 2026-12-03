import SwiftUI
import AppKit

@main
struct ScrcpyDeskApp: App {
    @StateObject private var model = AppModel()
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        WindowGroup("Scrcpy Desk") {
            ContentView(model: model)
                .frame(minWidth: 880, idealWidth: 940, minHeight: 620, idealHeight: 900)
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
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    weak var model: AppModel?

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    /// 退出时别把 scrcpy 子进程留在后台
    func applicationWillTerminate(_ notification: Notification) {
        model?.stopScrcpy()
    }
}
