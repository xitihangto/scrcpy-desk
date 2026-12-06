import SwiftUI
import AppKit

/// 快捷操作工具条：独立置顶小窗，按钮直接给手机发按键。
/// 无 header，全部按钮平铺。
///   - 横排：[返回][桌面][最近][旋转][音量+][音量-] │ [⇄][×]
///   - 竖排：[×][⇄] ─ [返回]...
struct ToolbarPanel: View {
    @ObservedObject var model: AppModel
    var onSizeChange: (() -> Void)? = nil

    private var btnSide: CGFloat { model.toolbarVertical ? 32 : 30 }
    private var gap: CGFloat { 9 }
    private var pad: CGFloat { 10 }

    var body: some View {
        Group {
            if model.toolbarVertical { verticalBody } else { horizontalBody }
        }
        .padding(pad)
        .background(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(ToolbarTheme.bg)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .strokeBorder(ToolbarTheme.border, lineWidth: 0.8)
        )
        .onChange(of: model.toolbarVertical) { _ in
            TooltipCenter.shared.vertical = model.toolbarVertical
            DispatchQueue.main.async { onSizeChange?() }
        }
        .onAppear { TooltipCenter.shared.vertical = model.toolbarVertical }
    }

    private var androidButtons: [ToolbarAction] {
        [
            ToolbarAction(icon: "arrow.turn.down.left", help: "返回（Alt+B）", code: 4),
            ToolbarAction(icon: "house", help: "回到桌面（Alt+H）", code: 3),
            ToolbarAction(icon: "square.stack.3d.up", help: "最近任务（Alt+S）", code: 187),
            ToolbarAction(icon: "rotate.right", help: "旋转屏幕（Alt+← / →）", code: nil),
            ToolbarAction(icon: "speaker.plus", help: "音量加（Alt+↑）", code: 24),
            ToolbarAction(icon: "speaker.minus", help: "音量减（Alt+↓）", code: 25),
        ]
    }

    private var horizontalBody: some View {
        HStack(spacing: gap) {
            gripHandle
            ForEach(androidButtons) { a in opButton(a) }
            Rectangle().fill(ToolbarTheme.divider)
                .frame(width: 1, height: btnSide * 0.7)
                .padding(.horizontal, 2)
            specialButton(icon: "rectangle.split.1x2", help: "切换为竖排",
                          tint: ToolbarTheme.sysGreen) { model.toolbarVertical = true }
            specialButton(icon: "xmark", help: "隐藏工具条",
                          tint: ToolbarTheme.sysPink) { model.toolbarVisible = false }
        }
    }

    private var verticalBody: some View {
        VStack(spacing: gap) {
            gripHandle
            specialButton(icon: "xmark", help: "隐藏工具条",
                          tint: ToolbarTheme.sysPink) { model.toolbarVisible = false }
            specialButton(icon: "rectangle.split.2x1", help: "切换为横排",
                          tint: ToolbarTheme.sysGreen) { model.toolbarVertical = false }
            Rectangle().fill(ToolbarTheme.divider)
                .frame(width: btnSide * 0.7, height: 1)
                .padding(.vertical, 1)
            ForEach(androidButtons) { a in opButton(a) }
        }
    }

    /// 抓手图标：只做视觉提示（真正的拖动由窗口背景接管），点击无动作
    private var gripHandle: some View {
        Image(systemName: "arrow.up.and.down.and.arrow.left.and.right")
            .font(.system(size: 12, weight: .medium))
            .frame(width: btnSide, height: btnSide)
            .foregroundStyle(ToolbarTheme.fgMuted)
    }

    private func opButton(_ a: ToolbarAction) -> some View {
        Button {
            if let c = a.code { model.sendKey(c, name: a.help) } else { model.toggleRotation() }
        } label: {
            Image(systemName: a.icon)
                .font(.system(size: 13, weight: .medium))
                .frame(width: btnSide, height: btnSide)
                .foregroundStyle(ToolbarTheme.fg)
        }
        .buttonStyle(ToolbarButtonStyle())
        // 气泡改由外层 TooltipWindow 处理，见 HoverReporter
        .onHover { inside in
            TooltipCenter.shared.hover(inside ? a.help : nil)
        }
        .background(AnchorReporter(help: a.help))
    }

    private func specialButton(icon: String, help: String, tint: Color,
                               action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 12.5, weight: .semibold))
                .frame(width: btnSide, height: btnSide)
                .foregroundStyle(tint)
        }
        .buttonStyle(ToolbarButtonStyle())
        .onHover { inside in
            TooltipCenter.shared.hover(inside ? help : nil)
        }
        .background(AnchorReporter(help: help))
    }
}

struct ToolbarAction: Identifiable {
    var id: String { help }
    let icon: String
    let help: String
    let code: Int?
}

// MARK: - 颜色（实际色值，不用蒙层；特殊键用系统语义色）

enum ToolbarTheme {
    static let bg = Color(red: 0.975, green: 0.972, blue: 0.965)
    static let border = Color.black.opacity(0.10)
    static let divider = Color.black.opacity(0.10)
    static let fg = Color(red: 0.20, green: 0.21, blue: 0.23)
    static let fgMuted = Color(red: 0.53, green: 0.54, blue: 0.57)
    static let hoverBg = Color(red: 0.90, green: 0.91, blue: 0.93)
    /// 按钮常驻淡背景
    static let btnBg  = Color(red: 0.925, green: 0.925, blue: 0.935)
    /// 按下略深
    static let pressBg = Color(red: 0.855, green: 0.858, blue: 0.875)
    /// hover 描边：深灰 60%
    static let hoverBorder = Color(red: 0.35, green: 0.36, blue: 0.39).opacity(0.60)

    // 特殊键：系统语义色（不是高饱和直接色值）
    static let sysGreen = Color(nsColor: .systemGreen)
    static let sysPink  = Color(nsColor: .systemPink)

    // 气泡：浅底黑字 + 细边框
    static let tipBg = Color(red: 0.985, green: 0.985, blue: 0.99)
    static let tipFg = Color(red: 0.16, green: 0.17, blue: 0.19)
    static let tipBorder = Color.black.opacity(0.12)
}

// MARK: - 按钮样式

private struct ToolbarButtonStyle: ButtonStyle {
    @State private var hover = false
    func makeBody(configuration: Configuration) -> some View {
        let bg: Color = configuration.isPressed
            ? ToolbarTheme.pressBg
            : ToolbarTheme.btnBg
        return configuration.label
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous).fill(bg)
            )
            .overlay(
                // hover 时出现深灰描边（60% 透明度），不改底色以免遮住图标
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(ToolbarTheme.hoverBorder, lineWidth: 1)
                    .opacity(hover ? 1 : 0)
            )
            .onHover { hover = $0 }
    }
}

// MARK: - 集中式冒泡（独立无边框窗口，永不被裁剪）

/// 记录每个按钮在其窗口坐标里的位置，供 TooltipCenter 定位
struct HoverFrameReader: NSViewRepresentable {
    let id: String
    func makeNSView(context: Context) -> NSView {
        let v = TrackingView()
        v.identifier = NSUserInterfaceItemIdentifier(id)
        return v
    }
    func updateNSView(_ nsView: NSView, context: Context) {}

    final class TrackingView: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            NotificationCenter.default.post(name: .hoverFrameMaybeChanged, object: nil)
        }
        override func layout() {
            super.layout()
            NotificationCenter.default.post(name: .hoverFrameMaybeChanged, object: nil)
        }
    }
}

extension Notification.Name {
    static let hoverFrameMaybeChanged = Notification.Name("hoverFrameMaybeChanged")
}

/// 记录按钮在屏幕上的矩形，供 TooltipCenter 精确避让
struct AnchorReporter: NSViewRepresentable {
    let help: String
    func makeNSView(context: Context) -> NSView {
        let v = ReporterView()
        v.help = help
        return v
    }
    func updateNSView(_ nsView: NSView, context: Context) {
        (nsView as? ReporterView)?.help = help
    }

    final class ReporterView: NSView {
        var help = ""
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            TooltipCenter.shared.register(help: help, view: self)
        }
        override func layout() {
            super.layout()
            TooltipCenter.shared.register(help: help, view: self)
        }
    }
}

/// 单例：管理一个浮在所有窗口上层的 tooltip 小窗
final class TooltipCenter {
    static let shared = TooltipCenter()

    private var win: NSWindow?
    private var label: NSTextField?
    private var hideWork: DispatchWorkItem?
    private var anchors: [String: NSView] = [:]
    private var current: String?
    /// 工具条是否竖排（决定气泡放右侧还是上方）
    var vertical: Bool = false

    func register(help: String, view: NSView) {
        anchors[help] = view
    }

    func hover(_ text: String?) {
        guard let text, !text.isEmpty else { hide(); return }
        current = text
        show(text)
    }

    private func show(_ text: String) {
        hideWork?.cancel()

        // 取锚点视图的屏幕矩形
        guard let v = anchors[text], let win0 = v.window else { hide(); return }
        let rectInWindow = v.convert(v.bounds, to: nil)
        let r = win0.convertToScreen(rectInWindow)
        guard let screen = win0.screen ?? NSScreen.main else { return }

        ensureWindow()
        label?.stringValue = text
        label?.sizeToFit()
        let textW = (label?.fittingSize.width ?? 40) + 14
        let textH: CGFloat = 21
        let gap: CGFloat = 9          // 气泡与按钮之间的净空隙

        let vf = screen.visibleFrame
        var x: CGFloat
        var y: CGFloat
        if vertical {
            // 竖排：气泡放到按钮【右侧】，与工具条完全错开
            x = r.maxX + gap
            y = r.midY - textH / 2
            // 右边放不下 → 改放左侧
            if x + textW > vf.maxX {
                x = max(vf.minX + 4, r.minX - textW - gap)
            }
        } else {
            // 横排：气泡放到按钮【上方】
            x = r.midX - textW / 2
            y = r.maxY + gap
        }
        if y + textH > vf.maxY { y = r.minY - textH - gap }
        if y < vf.minY + 4 { y = vf.minY + 4 }
        x = max(vf.minX + 4, min(x, vf.maxX - textW - 4))

        win?.setFrame(NSRect(x: x, y: y, width: textW, height: textH), display: true)
        win?.orderFrontRegardless()
    }

    private func ensureWindow() {
        if win != nil { return }
        let w = NSWindow(contentRect: .init(x: 0, y: 0, width: 100, height: 21),
                         styleMask: [.borderless], backing: .buffered, defer: false)
        w.isOpaque = false
        w.backgroundColor = .clear
        // 必须比工具条(popUpMenu)更高，否则气泡会被工具条压住
        w.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.popUpMenuWindow)) + 1)
        w.ignoresMouseEvents = true
        w.hasShadow = true
        w.collectionBehavior = [.canJoinAllSpaces, .stationary]
        let tf = NSTextField(labelWithString: "")
        tf.font = .systemFont(ofSize: 10.5, weight: .medium)
        tf.textColor = NSColor(calibratedRed: 0.16, green: 0.17, blue: 0.19, alpha: 1)
        tf.alignment = .center
        let container = NSView()
        container.wantsLayer = true
        container.layer?.backgroundColor = NSColor(calibratedRed: 0.985, green: 0.985, blue: 0.99, alpha: 1).cgColor
        container.layer?.cornerRadius = 6
        container.layer?.borderWidth = 0.8
        container.layer?.borderColor = NSColor.black.withAlphaComponent(0.14).cgColor
        tf.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(tf)
        NSLayoutConstraint.activate([
            tf.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 7),
            tf.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -7),
            tf.centerYAnchor.constraint(equalTo: container.centerYAnchor),
        ])
        w.contentView = container
        win = w
        label = tf
    }

    /// 立即隐藏（无延迟），拖动等场景用
    func dismissNow() {
        current = nil
        hideWork?.cancel()
        win?.orderOut(nil)
    }

    func hide() {
        current = nil
        hideWork?.cancel()
        let w = DispatchWorkItem { [weak self] in self?.win?.orderOut(nil) }
        hideWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.02, execute: w)
    }
}

// MARK: - 窗口控制器

final class ToolbarWindowController {
    private var panel: NSPanel?
    private var hosting: DragHostingView<ToolbarPanel>?

    func show(model: AppModel) {
        if panel == nil {
            let p = ToolbarPanelWindow(
                contentRect: NSRect(x: 0, y: 0, width: 260, height: 66),
                styleMask: [.titled, .fullSizeContentView],
                backing: .buffered, defer: false
            )
            p.titleVisibility = .hidden
            p.titlebarAppearsTransparent = true
            // 直接用系统"背景拖动"：把 SwiftUI 内容放在一个透明 backdrop 上层，
            // 空白处的点击会落到 backdrop（可被 performDrag 处理）
            p.isMovableByWindowBackground = false
            p.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.popUpMenuWindow)))
            p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
            p.isOpaque = false
            p.backgroundColor = .clear
            p.hasShadow = true
            p.standardWindowButton(.closeButton)?.isHidden = true
            p.standardWindowButton(.miniaturizeButton)?.isHidden = true
            p.standardWindowButton(.zoomButton)?.isHidden = true
            panel = p
        }
        if let p = panel {
            // 恢复上次拖动后的位置
            var restored = false
            if let saved = UserDefaults.standard.string(forKey: "toolbarOrigin"),
               let pt = parsePoint(saved), isPointVisible(pt) {
                p.setFrameTopLeftPoint(pt)
                restored = true
            }
            if !restored, let main = NSApp.windows.first(where: { $0.canBecomeMain && $0.isVisible }) {
                // 首次：放在主窗口右侧、顶部对齐（沿用上一稿的位置）
                let f = main.frame
                var x = f.maxX + 10
                // 防止越出屏幕右缘：如果右边放不下，就贴到主窗口内侧右侧
                if let scr = NSScreen.main {
                    if x + 320 > scr.visibleFrame.maxX {
                        x = max(scr.visibleFrame.minX + 8, scr.visibleFrame.maxX - 320)
                    }
                }
                p.setFrameTopLeftPoint(NSPoint(x: x, y: f.maxY))
            }
        }
        let view = ToolbarPanel(model: model, onSizeChange: { [weak self] in
            DispatchQueue.main.async { self?.fitToContent() }
        })
        if let h = hosting {
            h.rootView = view
        } else {
            let h = DragHostingView(rootView: view)
            h.translatesAutoresizingMaskIntoConstraints = true
            h.autoresizingMask = [.width, .height]
            h.frame = panel?.contentView?.bounds ?? .zero
            hosting = h
            panel?.contentView?.addSubview(h)
        }
        hosting?.frame = panel?.contentView?.bounds ?? .zero
        fitToContent()
        panel?.orderFrontRegardless()
        panel?.makeKey()
    }

    /// 判断某个屏幕坐标点是否落在任一屏幕的可视范围内
    private func isPointVisible(_ pt: NSPoint) -> Bool {
        NSScreen.screens.contains { $0.visibleFrame.contains(pt) }
    }

    func fitToContent() {
        guard let panel, let hosting else { return }
        hosting.layoutSubtreeIfNeeded()
        let size = hosting.fittingSize
        guard size.width > 1, size.height > 1 else { return }
        var f = panel.frame
        let topLeft = NSPoint(x: f.minX, y: f.maxY)
        f.size = size
        panel.setFrame(f, display: true)
        panel.setFrameTopLeftPoint(topLeft)
    }

    func hide() {
        saveOrigin()
        panel?.orderOut(nil)
    }

    private func saveOrigin() {
        guard let p = panel else { return }
        let pt = NSPoint(x: p.frame.minX, y: p.frame.maxY)
        UserDefaults.standard.set("\(pt.x),\(pt.y)", forKey: "toolbarOrigin")
    }

    private func parsePoint(_ s: String) -> NSPoint? {
        let parts = s.split(separator: ",")
        guard parts.count == 2,
              let x = Double(parts[0]), let y = Double(parts[1]) else { return nil }
        return NSPoint(x: x, y: y)
    }
}




/// 自定义 NSPanel：允许成为 key window（这样 isMovableByWindowBackground 才生效，
/// 空白处按下即可拖动，不用先点一次）
final class ToolbarPanelWindow: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}


/// 自定义 hosting：自己接管拖动。
/// mouseDown 时若命中的不是按钮（即空白区），就对窗口执行 performDrag。
/// 关键：窗口必须先成为 key（canBecomeKey 已设为 true，show() 里也调了 makeKey）。
final class DragHostingView<Content: View>: NSHostingView<Content> {
    override func mouseDown(with event: NSEvent) {
        // 命中的是某个具体控件（按钮）→ 交给 SwiftUI 正常处理
        let p = convert(event.locationInWindow, from: nil)
        if let hit = hitTest(p), hit !== self {
            super.mouseDown(with: event)
            return
        }
        // 空白处 → 拖动窗口
        if let w = window {
            w.performDrag(with: event)
        }
    }
}
