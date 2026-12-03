import Foundation

/// 子进程执行封装：带超时、合并 stdout/stderr
enum Shell {
    struct Result {
        let status: Int32
        let output: String
        var ok: Bool { status == 0 }
    }

    @discardableResult
    static func run(_ executable: String, _ arguments: [String], timeout: TimeInterval = 20) -> Result {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: executable)
        p.arguments = arguments
        p.environment = Tools.env

        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = pipe

        let lock = NSLock()
        var buffer = Data()
        pipe.fileHandleForReading.readabilityHandler = { handle in
            let chunk = handle.availableData
            if chunk.isEmpty {
                handle.readabilityHandler = nil
                return
            }
            lock.lock(); buffer.append(chunk); lock.unlock()
        }

        do {
            try p.run()
        } catch {
            pipe.fileHandleForReading.readabilityHandler = nil
            return Result(status: -1, output: "启动失败: \(error.localizedDescription)")
        }

        let done = DispatchSemaphore(value: 0)
        p.terminationHandler = { _ in done.signal() }

        if done.wait(timeout: .now() + timeout) == .timedOut {
            p.terminate()
            _ = done.wait(timeout: .now() + 2)
            if p.isRunning { kill(p.processIdentifier, SIGKILL) }
            pipe.fileHandleForReading.readabilityHandler = nil
            return Result(status: 124, output: "命令超时（\(Int(timeout)) 秒）：\(executable) \(arguments.joined(separator: " "))")
        }

        pipe.fileHandleForReading.readabilityHandler = nil
        if let rest = try? pipe.fileHandleForReading.readToEnd() {
            lock.lock(); buffer.append(rest); lock.unlock()
        }
        lock.lock()
        let text = String(data: buffer, encoding: .utf8) ?? ""
        lock.unlock()
        return Result(status: p.terminationStatus, output: text)
    }
}

/// 长期运行的进程（scrcpy），按行回调输出
final class StreamingProcess {
    private let process = Process()
    private let pipe = Pipe()
    private var lineBuffer = ""

    var onLine: ((String) -> Void)?
    var onExit: ((Int32) -> Void)?

    var isRunning: Bool { process.isRunning }

    func start(_ executable: String, _ arguments: [String]) {
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.environment = Tools.env

        process.standardOutput = pipe
        process.standardError = pipe

        pipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let chunk = handle.availableData
            if chunk.isEmpty {
                handle.readabilityHandler = nil
                return
            }
            guard let text = String(data: chunk, encoding: .utf8) else { return }
            guard let self else { return }
            self.lineBuffer += text
            while let idx = self.lineBuffer.firstIndex(of: "\n") {
                let line = String(self.lineBuffer[..<idx])
                self.lineBuffer.removeSubrange(...idx)
                self.onLine?(line)
            }
        }

        // 注意：这里必须强引用 self。否则 AppModel 一置空 scrcpyProc，
        // 对象就被释放，进程退出回调永远不会触发，界面会卡在「投屏中」。
        process.terminationHandler = { p in
            self.pipe.fileHandleForReading.readabilityHandler = nil
            self.onExit?(p.terminationStatus)
        }

        do {
            try process.run()
        } catch {
            onLine?("启动失败: \(error.localizedDescription)")
            onExit?(-1)
        }
    }

    func stop() {
        guard process.isRunning else { return }
        process.terminate()
    }

    /// 兜底：SIGTERM 没反应时强杀
    func forceKill() {
        guard process.isRunning else { return }
        kill(process.processIdentifier, SIGKILL)
    }
}
