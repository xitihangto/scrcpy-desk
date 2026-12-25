import SwiftUI
import AppKit

// MARK: - 视觉主题（淡雅 + 水晶玻璃）

enum Theme {
    static let accent = Color(red: 0.36, green: 0.42, blue: 0.95)
    static let mint   = Color(red: 0.16, green: 0.68, blue: 0.52)
    static let amber  = Color(red: 0.92, green: 0.60, blue: 0.20)
    static let amberDeep = Color(red: 0.60, green: 0.38, blue: 0.03)
    static let violet = Color(red: 0.55, green: 0.47, blue: 0.94)
    static let violetDeep = Color(red: 0.42, green: 0.33, blue: 0.82)
    static let rose   = Color(red: 0.88, green: 0.36, blue: 0.44)
    // ==== 左栏卡片配色：iOS 系统色（取自 ios-system-colors.html）====
    static let teal       = Color(red: 0.102, green: 0.424, blue: 0.478)   // #1A6C7A
    static let mintBright = Color(red: 0.263, green: 0.804, blue: 0.769)   // #43CDC4
    static let purpleSys  = Color(red: 0.420, green: 0.184, blue: 0.537)   // #6B2F89
    static let indigoSys  = Color(red: 0.396, green: 0.412, blue: 0.863)   // #6569DC
    static let greenDeep  = Color(red: 0.110, green: 0.478, blue: 0.204)   // #1C7A34
    static let greenBright = Color(red: 0.329, green: 0.804, blue: 0.420)  // #54CD6B
    static let pinkDeep   = Color(red: 0.620, green: 0.094, blue: 0.192)   // #9E1831
    static let pinkBright = Color(red: 1.000, green: 0.310, blue: 0.400)   // #FF4F66

    static let pink   = Color(red: 0.97, green: 0.58, blue: 0.80)   // 淡粉
    static let plum   = Color.white.opacity(0.92)                    // 实色卡片上的次级描边色
    static let ink    = Color.white                                  // 实色卡片上的主文字色
    static let ok     = Color(red: 0.17, green: 0.68, blue: 0.44)
    static let warn   = Color(red: 0.92, green: 0.60, blue: 0.20)
    static let bad    = Color(red: 0.87, green: 0.32, blue: 0.34)
    // 设备栏左栏占位图标（B = SF Symbols circle.slash）的深灰：接近黑、非纯黑（与 win #3A3A3C 对齐）
    static let offlinePlaceholder = Color(red: 0.227, green: 0.227, blue: 0.235)
    static let hairline = Color.primary.opacity(0.07)
}

/// 水晶玻璃面板：材质 + 淡色渐变 + 高光描边
struct GlassPanel<Content: View>: View {
    var tint: Color = .clear
    var tint2: Color? = nil          // 第二停靠色（双色渐变）
    var radius: CGFloat = 12.5
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(14)
            .background {
                ZStack {
                    RoundedRectangle(cornerRadius: radius, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [tint, tint2 ?? tint],
                                startPoint: .topLeading, endPoint: .bottomTrailing
                            )
                        )
                    RoundedRectangle(cornerRadius: radius, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.28), lineWidth: 1)
                }
            }
            .environment(\.colorScheme, .dark)          // 实色渐变底上用深色环境，.primary/.secondary 自动转白
            .shadow(color: Color.black.opacity(0.09), radius: 5, y: 2)
    }
}

struct Chip: View {
    let text: String
    var tint: Color = .secondary
    var filled: Bool = true          // false = 只有文字，不带胶囊底框

    var body: some View {
        if filled {
            label
                .padding(.horizontal, 7)
                .padding(.vertical, 2.5)
                .background(
                    LinearGradient(colors: [tint.opacity(0.26), tint.opacity(0.10)],
                                   startPoint: .top, endPoint: .bottom)
                )
                .clipShape(Capsule())
                .overlay(Capsule().strokeBorder(tint.opacity(0.18), lineWidth: 0.5))
        } else {
            label.padding(.leading, 2)
        }
    }

    private var label: some View {
        Text(text)
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(tint)
    }
}

struct StatusDot: View {
    let color: Color
    var body: some View {
        Circle()
            .fill(color)
            .frame(width: 7, height: 7)
            .overlay(Circle().strokeBorder(color.opacity(0.25), lineWidth: 3))
    }
}

/// 鼠标悬停时整体外扩 1px 再弹回（按实际宽度换算缩放比例，不同尺寸按钮观感一致）
struct HoverPop: ViewModifier {
    @Environment(\.isEnabled) private var isEnabled
    @State private var hovering = false
    @State private var width: CGFloat = 120

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            .scaleEffect(hovering && isEnabled ? 1 + 2 / max(width, 1) : 1)
            .animation(.spring(response: 0.26, dampingFraction: 0.5), value: hovering)
            .onHover { inside in hovering = inside }
    }
}

extension View {
    /// 悬停 1px 外扩（弹回带过冲）
    func hoverPop() -> some View { modifier(HoverPop()) }
}

struct PillButtonStyle: ButtonStyle {
    enum Kind { case primary, normal, danger }
    var kind: Kind = .normal
    var compact = false

    func makeBody(configuration: Configuration) -> some View {
        PillBody(configuration: configuration, kind: kind, compact: compact)
    }

    /// 单独抽成 View，是为了能持有 @State：按钮样式结构体自己不能存状态，
    /// 而 hover 缩放需要状态
    private struct PillBody: View {
        let configuration: ButtonStyleConfiguration
        let kind: Kind
        let compact: Bool

        @Environment(\.isEnabled) private var isEnabled
        @State private var hovering = false

        var body: some View {
            configuration.label
                .font(.system(size: compact ? 11.5 : 12.5, weight: .semibold))
                .padding(.horizontal, compact ? 9 : 12)
                .padding(.vertical, compact ? 5 : 7)
                .background(
                    LinearGradient(colors: bgColors(pressed: configuration.isPressed),
                                   startPoint: .top, endPoint: .bottom)
                )
                .foregroundStyle(fg)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(border, lineWidth: 1)
                )
                .saturation(isEnabled ? 1 : 0)
                .onHover { inside in
                    // 只在鼠标进出时切换；动画交给 hoverPop 的长响应曲线，避免抖动
                    hovering = inside
                }
                .hoverPop()                       // 悬停外扩 1px
                .allowsHitTesting(isEnabled)
        }

        private func bgColors(pressed: Bool) -> [Color] {
            if !isEnabled {
                return [Color.white.opacity(0.52), Color.white.opacity(0.40)]   // 禁用：灰底再实一档
            }
            switch kind {
            case .primary, .normal, .danger:
                return [Color.white.opacity(pressed ? 0.80 : 0.94),
                        Color.white.opacity(pressed ? 0.66 : 0.86)]
            }
        }
        private var fg: Color {
            if !isEnabled { return Color.black.opacity(0.70) }                  // 禁用：深灰字（接近正常按钮，靠底色区分）
            switch kind {
            case .primary, .normal: return Color.black.opacity(0.86)
            case .danger:  return Theme.bad
            }
        }
        private var border: Color {
            if !isEnabled { return Color.black.opacity(0.04) }
            switch kind {
            case .primary, .normal:
                return Color.black.opacity(hovering ? 0.24 : 0.06)   // hover 时明显一档
            case .danger:
                return Theme.bad.opacity(hovering ? 0.55 : 0.22)
            }
        }
    }
}

struct LaunchButtonStyle: ButtonStyle {
    var enabled: Bool = true
    func makeBody(configuration: Configuration) -> some View {
        LaunchBody(configuration: configuration, enabled: enabled)
    }

    private struct LaunchBody: View {
        let configuration: ButtonStyleConfiguration
        let enabled: Bool

        @State private var hovering = false

        var body: some View {
            configuration.label
                .font(.system(size: 13.5, weight: .bold))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 11)
                .background(
                    ZStack {
                        LinearGradient(colors: [Theme.accent, Theme.accent.opacity(0.80)],
                                       startPoint: .top, endPoint: .bottom)
                        // 悬停：整体略微压暗（备选方案，与提亮版对比手感）
                        Color.black.opacity(hovering && enabled ? 0.12 : 0)
                    }
                )
                .foregroundStyle(Color.white.opacity(hovering && enabled ? 1.0 : 0.95))
                .clipShape(RoundedRectangle(cornerRadius: 9.5, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 9.5, style: .continuous)
                        .strokeBorder(
                            LinearGradient(colors: [Color.white.opacity(0.55), Color.white.opacity(0.10)],
                                           startPoint: .top, endPoint: .bottom),
                            lineWidth: 1
                        )
                )
                .shadow(color: Theme.accent.opacity(enabled ? (hovering ? 0.34 : 0.30) : 0),
                        radius: hovering ? 13 : 12, y: 4)
                .opacity(configuration.isPressed ? 0.85 : (enabled ? 1 : 0.42))
                .animation(.easeOut(duration: 0.14), value: hovering)
                .onHover { inside in hovering = inside }
        }
    }
}

// MARK: - 液态玻璃分段控件（iOS 26 风格选中块 + 滑动动效）

struct SegItem: Identifiable {
    let id: String
    let label: String
}

/// 透明玻璃片：几乎无填充，靠折射高光、亮棱边、1px 扩散阴影立起来
struct GlassPill: View {
    var radius: CGFloat = 8

    var body: some View {
        RoundedRectangle(cornerRadius: radius, style: .continuous)
            .fill(
                LinearGradient(
                    colors: [Color.white.opacity(0.13), Color.white.opacity(0.02)],
                    startPoint: .topLeading, endPoint: .bottomTrailing
                )
            )
            .overlay(
                // 斜向折射高光
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(
                        LinearGradient(
                            stops: [
                                .init(color: Color.white.opacity(0.30), location: 0.00),
                                .init(color: Color.white.opacity(0.06), location: 0.26),
                                .init(color: Color.white.opacity(0.00), location: 0.60),
                                .init(color: Color.white.opacity(0.12), location: 1.00)
                            ],
                            startPoint: .topLeading, endPoint: .bottomTrailing
                        )
                    )
            )
            .overlay(
                // 棱边：上亮下暗
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(
                        LinearGradient(
                            colors: [Color.white.opacity(0.95), Color.white.opacity(0.34)],
                            startPoint: .top, endPoint: .bottom
                        ),
                        lineWidth: 1.0
                    )
            )
            .overlay(
                // 底缘内阴影：玻璃厚度
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(
                        LinearGradient(
                            stops: [
                                .init(color: Color.clear, location: 0.55),
                                .init(color: Color.black.opacity(0.04), location: 1.0)
                            ],
                            startPoint: .top, endPoint: .bottom
                        )
                    )
                    .padding(1)
                    .allowsHitTesting(false)
            )
            // 1px 扩散阴影：用「描边 + 模糊」做成只在外侧的晕，避免透进玻璃片内部
            .background(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(Color.black.opacity(0.20), lineWidth: 2.0)
                    .blur(radius: 1.3)
                    .padding(-1)
            )
    }
}

struct GlassSegmented: View {
    let items: [SegItem]
    @Binding var selection: String

    @State private var bounce: CGFloat = 1

    private let pad: CGFloat = 2
    private let gap: CGFloat = 2
    private let overhang: CGFloat = 1.5     // 玻璃片比内框外扩，压到轨道外侧
    private let barHeight: CGFloat = 24

    var body: some View {
        GeometryReader { geo in
            let n = max(items.count, 1)
            let usable = geo.size.width - pad * 2
            let w = (usable - gap * CGFloat(n - 1)) / CGFloat(n)
            let idx = items.firstIndex { $0.id == selection } ?? 0

            ZStack(alignment: .topLeading) {
                // 轨道
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(.ultraThinMaterial)
                    .overlay(
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .fill(
                                LinearGradient(
                                    colors: [Color.black.opacity(0.035), Color.black.opacity(0.11)],
                                    startPoint: .top, endPoint: .bottom
                                )
                            )
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .strokeBorder(
                                LinearGradient(
                                    colors: [Color.white.opacity(0.55), Color.white.opacity(0.12)],
                                    startPoint: .top, endPoint: .bottom
                                ),
                                lineWidth: 0.8
                            )
                    )

                // 玻璃片：比轨道高一圈，落在轨道外沿
                // 位移单独挂动画（不包进 withAnimation）：否则文字的字重切换会被
                // 卷进事务里拖到动画末尾才重绘（从左往右选时旧档位会先变灰、最后才突然变细）。
                GlassPill(radius: 8)
                    .frame(width: w + overhang * 2, height: barHeight + overhang * 2)
                    .offset(x: pad + CGFloat(idx) * (w + gap) - overhang, y: -overhang)
                    .scaleEffect(bounce)
                    .animation(.spring(response: 0.32, dampingFraction: 0.72), value: idx)

                // 文字：字重/颜色随点击立即切换（与 win 一致），不参与滑动动画
                HStack(spacing: gap) {
                    ForEach(items) { item in
                        let isOn = item.id == selection
                        Text(item.label)
                            .font(.system(size: 11, weight: isOn ? .semibold : .regular))
                            .foregroundStyle(isOn ? Theme.accent : Color.secondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                            .frame(maxWidth: .infinity)
                            .contentShape(Rectangle())
                            .onTapGesture { select(item.id) }
                    }
                }
                .padding(.horizontal, pad)
                .frame(width: geo.size.width, height: barHeight)
            }
        }
        .frame(height: barHeight)
        .onAppear {
            // 调试用：--bounce-demo 时自动在「中间项 ↔ 最后一项」之间来回切，方便录屏判断回弹幅度
            guard CommandLine.arguments.contains("--bounce-demo") else { return }
            guard items.count > 2 else { return }
            var flip = false
            Timer.scheduledTimer(withTimeInterval: 1.6, repeats: true) { _ in
                flip.toggle()
                let target = flip ? items[items.count - 1].id : items[1].id
                select(target)
            }
        }
    }

    private func isEdge(_ id: String) -> Bool {
        id == items.first?.id || id == items.last?.id
    }

    /// 位移和缩放拆成两个事务：
    /// - 位移：边缘用近乎临界阻尼（不过冲），中间保留弹性
    /// - 缩放：单独一次 withAnimation，且下一帧再触发，避免被位移事务覆盖
    private func select(_ id: String) {
        guard id != selection else { return }
        let edge = isEdge(id)

        // 直接改 selection，不包 withAnimation：文字的选中/未选中样式（字重、颜色）
        // 立刻同步切换；玻璃片的位移动画由它自己的 .animation(..., value: idx) 负责。
        selection = id

        DispatchQueue.main.async {
            withAnimation(.spring(response: 0.20, dampingFraction: 0.78)) {
                bounce = edge ? 1.06 : 1.08
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
                withAnimation(.spring(response: 0.26, dampingFraction: 0.72)) { bounce = 1.0 }
            }
        }
    }
}

// MARK: - 右侧分组与行

struct SettingGroup<Content: View>: View {
    let title: String
    var fill: Bool = false
    var crisp: Bool = false          // true = 不要外发光，改一像素深灰硬边
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.system(size: 10.5, weight: .bold))
                .tracking(0.6)
                .foregroundStyle(.secondary)
                .padding(.leading, 4)
            VStack(spacing: 0) { content }
                .background {
                    ZStack {
                        RoundedRectangle(cornerRadius: 11, style: .continuous).fill(.ultraThinMaterial)
                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .fill(
                                LinearGradient(colors: [Color.white.opacity(0.30), Color.white.opacity(0.10)],
                                               startPoint: .top, endPoint: .bottom)
                            )
                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.42), lineWidth: 1)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .strokeBorder(Color.black.opacity(crisp ? 0.16 : 0.05),
                                      lineWidth: crisp ? 1.0 : 0.5)
                )
                .shadow(color: .black.opacity(crisp ? 0.05 : 0.05),
                        radius: crisp ? 1.5 : 8, y: crisp ? 0.5 : 3)
                .frame(maxHeight: fill ? .infinity : nil)
        }
        .frame(maxHeight: fill ? .infinity : nil)
    }
}

struct RowDivider: View {
    var inset: CGFloat = 40
    var body: some View {
        Rectangle()
            .fill(Theme.hairline)
            .frame(height: 1)
            .padding(.leading, inset)
    }
}

struct InfoRow<Trailing: View>: View {
    let icon: String
    var tint: Color = Theme.accent
    let title: String
    var value: String = ""
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(spacing: 9) {
            Image(systemName: icon)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 20)
            Text(title)
                .font(.system(size: 12.5))
            Spacer(minLength: 6)
            if !value.isEmpty {
                Text(verbatim: value)
                    .font(.system(size: 11.5, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
                    .lineLimit(1)
            }
            trailing
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }
}

extension InfoRow where Trailing == EmptyView {
    init(icon: String, tint: Color = Theme.accent, title: String, value: String = "") {
        self.init(icon: icon, tint: tint, title: title, value: value) { EmptyView() }
    }
}

// MARK: - 主界面

struct ContentView: View {
    @ObservedObject var model: AppModel
    @State private var showResetConfirm = false
    @State private var showShortcuts = false
    @State private var brandIconHovering = false

    // MARK: 右栏 ≥4 行布局（照搬 Windows 端 applyRightLayout）
    //
    // 两条基准，别混（与 Windows 端同名同义）：
    //   scrollRows  —— 到第几行才开始内部滚动。1~3 台是常规用法，日志框弹性撑满；
    //                  4 台起是「极客玩法」，窗口外框不动、右栏内部滚动。
    //   logBaseRows —— ≥4 行时日志框固定成「第几台时的高度」。定为 2 = 用户实测拍板
    //                  （2 台时的日志框高度最舒服；1 台略偏高、3 台略偏低）。
    //
    // ⛔ 三条已经踩过的坑，别再犯：
    //   ① ≤3 行必须一个像素都不变 —— 所有新逻辑都挂在 `count > scrollRows` 后面。
    //   ② 行高不许写死。Windows 端 .row 是固定 50px，mac 的行是自然撑开的
    //      （有没有副标题、有没有「选用」按钮都会变），必须现场量。
    //   ③ 日志框顶部要量在**滚动内容的坐标系**里（.named("rightContent")），
    //      不能量视口相对位置 —— 右栏一滚就变小，下一帧日志框就会越滚越高。
    private static let scrollRows = 3
    private static let logBaseRows = 2
    /// 右栏内容底部留白。⚠️ 已经从「滚动内容里的 .padding」挪成「滚动容器**外面**的吸底块」，
    /// 内容里的 .padding(.bottom) 现在必须是 0 —— 两处相加仍是 15pt，≤3 行逐像素不变。
    private static let rightPadBottom: CGFloat = 15
    /// 行高还没量到时的兜底（只用于「某一行还没量完」的那一帧）。实测自然行高约 40pt。
    private static let rowHeightGuess: CGFloat = 40

    /// 右栏滚动视口高度（ThinScroll 量出来的）
    @State private var rightViewport: CGFloat = 0
    /// 日志框顶部在右栏**滚动内容**里的偏移（与滚动量无关）
    @State private var logTop: CGFloat = 0
    /// 每条设备行的实际高度（下标 → 高度）。mac 行高不固定，只能现场量。
    @State private var rowHeights: [Int: CGFloat] = [:]
    /// 右栏当前滚动量（只用来决定工具栏要不要投影）
    @State private var rightScrollOffset: CGFloat = 0
    /// 窗口真实标题栏高度（由 TitlebarProbe 现场量，别写死 32）。
    /// 同一个系统上，新 SDK 编译的包与旧 SDK 编译的包标题栏高度/分隔线就不一样，
    /// 详见 body 里标题栏 overlay 的注释。
    @State private var titlebarHeight: CGFloat = 32

    private let sizeLabels = ["原生", "1920", "1600", "1280", "1024"]
    private let sizeValues = ["0", "1920", "1600", "1280", "1024"]
    private let rates = AppModel.bitrateOptions       // 投屏 20M 足够，再高没意义
    private let fpsLabels = ["不限", "60", "30"]
    private let fpsValues = ["0", "60", "30"]

    var body: some View {
        HStack(spacing: 0) {
            sidebar
                .frame(width: 260)
            Rectangle()
                .fill(Theme.hairline)
                .frame(width: 1)
            main
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(background)
        // 「已选」胶囊的冒泡用它量位置（`PickedBody` 里 `.frame(in: .named("appRoot"))`）。
        .coordinateSpace(name: "appRoot")
        // 自愈期间的「全局点击拦截」（2026-12-13 用户定）：
        // 不是按钮内部判断后 return —— 而是盖一层透明遮罩，**任何点击根本到不了按钮**，
        // 所以不会执行任何代码、不会弹窗、不会开面板。只在日志里回一句黄三角提示。
        // 标题栏（红绿灯）不盖，窗口本身照常可拖动/关闭。
        .overlay {
            if model.isHealingNow && !model.vpnWarnShown {
                Color.clear
                    .contentShape(Rectangle())
                    .onTapGesture { model.noteHealingBlocked() }
            }
        }
        .overlay(alignment: .top) {
            // 标题栏（红绿灯那一行）统一底色，并在下方画一条分割线。
            // ⚠️ 高度必须用窗口量出来的真实标题栏高度，别写死 32：
            //    用旧 SDK（macOS 15）编译的发布包在 macOS 26/27 上走「兼容外观」，
            //    标题栏更矮且系统自己画一条分隔线；写死 32 就会露出「系统线 + 空隙 + 自绘线」
            //    两条横线（v1.2.1 CI 发布包实测）。
            VStack(spacing: 0) {
                Color(nsColor: .windowBackgroundColor)
                    .frame(height: titlebarHeight)
                if titlebarHeight > 0 {
                    Rectangle().fill(Theme.hairline).frame(height: 1)
                }
                Spacer(minLength: 0)
            }
            .ignoresSafeArea(edges: .top)
            .allowsHitTesting(false)
        }
        // 量真实标题栏高度（并关掉系统自带的分隔线，避免和自绘的叠成两条）
        .background(TitlebarProbe { titlebarHeight = $0 })
        // ⚠️ 「已选」胶囊的冒泡**必须画在最后**（最外层）——
        // 画在胶囊身上会被设备栏卡片的圆角裁剪和滚动容器截断。详见 PickedTipLayer。
        .overlay(alignment: .topLeading) { PickedTipLayer() }
        // 僵死修复弹窗（别人的 server）。⚠️ 必须排在自愈遮罩那个 overlay **之后** —— 后加的在上层，
        // 否则自愈期间会被遮罩吞掉、点了没反应（win 端同一个坑：.modal z-index 50 < .heal-mask 9999）。
        .overlay { if model.stuckDialogShown && !model.vpnWarnShown { StuckOverlay(model: model) } }
        // VPN 干扰局域网探测提示（2026-12-24 用户定）：最高优先级，排在最后（最上层），压掉 stuck / 自愈遮罩。
        .overlay { if model.vpnWarnShown { VpnWarnOverlay(model: model) } }
        .onChange(of: model.vpnWarnShown) { _, shown in
            if shown {
                showShortcuts = false
                showResetConfirm = false
            }
        }
        // ⚠️ 「已复制」冒泡**不再画在这里**（2026-12-16 用户定）：改成贴在「复制命令」按钮
        //    正下方、水平居中、间距 4px —— 见 StuckDialog.swift 里按钮上的 overlay。
        // 与「快捷操作」互斥（2026-12-16 用户定）：僵死弹窗一出，快捷操作直接关掉，
        // ⛔ 不做叠加 —— 两层模糊既费资源、也没必要（快捷操作那层不重要）。
        .onChange(of: model.stuckDialogShown) { _, shown in
            if shown { showShortcuts = false }
        }
        .sheet(isPresented: $showShortcuts) {
            ShortcutsSheet(model: model, isPresented: $showShortcuts)
        }
        .alert("重置 Scrcpy Desk？", isPresented: $showResetConfirm) {
            Button("取消", role: .cancel) { }
            Button("重置", role: .destructive) { model.resetAll() }
        } message: {
            Text("会断开所有连接，并清空记住的手机 IP、机型缓存、画质设置和日志。\n重置后不会自动探测，点「开始探测」或重启 App 才会重新开始。此操作不可撤销。")
        }
    }

    // 淡淡的背景渐变，让玻璃面板有东西可折射
    private var background: some View {
        ZStack {
            Color(nsColor: .windowBackgroundColor)
            LinearGradient(
                colors: [Theme.accent.opacity(0.07), Theme.mint.opacity(0.05), Color.clear],
                startPoint: .topLeading, endPoint: .bottomTrailing
            )
        }
        .ignoresSafeArea()
    }

    private func report(_ name: String, content: CGFloat, viewport: CGFloat) {
        guard model.isDemo || ProcessInfo.processInfo.arguments.contains("--measure") else { return }
        let scrollable = content > viewport + 1
        model.append(String(format: "📐 %@ 视口 %.0fpt / 内容 %.0fpt → %@",
                            name, viewport, content, scrollable ? "需要滚动" : "一屏放得下"))
    }

    // MARK: 左栏

    private var sidebar: some View {
        ThinScroll(fillViewport: true, onLayout: { viewport, content in
            report("左栏", content: content, viewport: viewport)
        }) {
            VStack(alignment: .leading, spacing: 10) {
                brand
                statusCard
                detectCard
                qualityCard
                aboutCard
                sidebarActions
                hintCard
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(
            LinearGradient(colors: [Color.white.opacity(0.22), Color.white.opacity(0.06)],
                           startPoint: .top, endPoint: .bottom)
        )
    }

    /// 左上角品牌图标：直接用 app 自己的图标，无渐变底，一圈细黑边；
    /// 鼠标移入/移出时内部图案做弹性缩放
    private var brandIcon: some View {
        let icon = NSImage(named: NSImage.applicationIconName) ?? NSImage()
        return Image(nsImage: icon)
            .resizable()
            .interpolation(.high)
            .scaledToFit()
            .frame(width: 30, height: 30)
            .scaleEffect(brandIconHovering ? 1.16 : 1.0)
            .background(Color.white)                       // 纯白底，盖掉图标圆角外的透明区
            .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
            .onHover { inside in
                withAnimation(.spring(response: 0.3, dampingFraction: 0.55)) {
                    brandIconHovering = inside
                }
            }
    }

    private var brand: some View {
        HStack(spacing: 9) {
            brandIcon
            HStack(spacing: 6) {
                Text("Scrcpy Desk")
                    .font(.system(size: 13.5, weight: .bold))
                    .fixedSize()
                Text("安卓投屏")
                    .font(.system(size: 8.5, weight: .semibold))
                    .tracking(0.4)
                    .foregroundStyle(.white)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 2)
                    .background(
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .fill(Color.black)
                    )
            }
            Spacer()
        }
    }

    /// 1 号卡：系统信息（2026-12-15 用户定的文案大洗盘）。
    ///
    /// 原来这里叫「即将投屏的设备」，显示设备名 / 型号 / SN / Android / 地址 ——
    /// 设备名和序列号与 2 号卡重复，型号与 Android 版本在设备栏已有完整信息。
    /// 用户定：**2 号卡只做摘要，不重复太多信息反而更好**，所以 1 号卡改成纯系统信息。
    ///
    /// 四行恒定（不随选没选设备跳变）：
    ///   ① 「系统信息」+「重新探测」按钮（无圆点）
    ///   ② 系统版本
    ///   ③ 圆点 + adb server 状态（绿 / 橙黄 / 红）
    ///   ④ 当前在线设备数量（2026-12-15 用户定：原「显示器」已删）
    ///
    /// ⚠️ 第 ②③④ 行统一加粗 600（用户看了真 app 截图后定的节奏）。
    /// ⚠️ 颜色分两组（2026-12-15 用户定）：第一行 = 0.95（最白），
    ///    第二~四行 = 0.88（较淡）。改这两组时别混。
    private var statusCard: some View {
        GlassPanel(tint: Theme.teal, tint2: Theme.mintBright) {
            VStack(alignment: .leading, spacing: 8) {
                // ① 标题行：无圆点，纯「系统信息」四个字 + 重新探测按钮
                HStack(spacing: 6) {
                    // ⚠️ 颜色（2026-12-15 用户定）：第一行与第二~四行是**两组** ——
                    //    第一组最白（0.95），第二组较淡（0.88）。改这两组时别混。
                    Text("系统信息")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(Color.white.opacity(0.95))
                    Spacer()
                    Button {
                        // 僵死期间「重新探测」必然失败 → 临时变成「尝试恢复」，点了重开修复弹窗。
                        // 恢复后自动还原成「重新探测」与原功能（2026-12-16 用户定）。
                        if model.isForeignStuck { model.reopenStuckDialog() } else { model.runDetect() }
                    } label: {
                        HStack(spacing: 3) {
                            // 图标不变（用户只要求改文字 + 红字），两端保持一致
                            Image(systemName: "arrow.clockwise")
                            Text(model.isForeignStuck ? "尝试恢复" : "重新探测")
                        }
                            .font(.system(size: 10, weight: .semibold))
                            .padding(.vertical, 4)
                            .padding(.horizontal, 8)
                            // 僵死期间用**偏粉的系统红**（macOS systemPink dark 值 #FF375F），
                            // 不用纯红 —— 用户 2026-12-16 定：红色为主、偏粉。
                            .foregroundStyle(model.isForeignStuck
                                             ? Color(red: 1.0, green: 0x37 / 255.0, blue: 0x5F / 255.0)
                                             : Color.black.opacity(0.85))
                            .background(
                                LinearGradient(colors: [Color.white.opacity(0.96), Color.white.opacity(0.88)],
                                               startPoint: .top, endPoint: .bottom)
                            )
                            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                            .hoverPop()
                            .overlay(
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .strokeBorder(Theme.plum.opacity(0.26), lineWidth: 0.8)
                            )
                    }
                    .buttonStyle(.plain)
                    // 投屏中僵死：按钮禁用（沿用 2026-12-16 定的「投屏中不弹窗、不让用户误点掐断画面」）
                    .disabled(model.busy || model.scanRunning || (model.isForeignStuck && model.running))
                }

                // ② 系统版本（第二组：0.88）
                Text(SystemInfo.osVersion)
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(Color.white.opacity(0.88))
                    .lineLimit(1)
                    .truncationMode(.tail)

                // ③ adb server 状态：圆点颜色即状态
                //   绿 = 正常 / 橙黄 = 真自愈中 / 红 = 失去响应（app 修不了，要用户自己处理）
                // ⚠️ 2026-12-16 用户定：**不再做成可点入口** —— 这一行文字太小、点击目标太难点中，
                //    也不宜为它加高。改成纯文字提示 + 上箭头，指向右上角的「尝试恢复」按钮。
                HStack(spacing: 6) {
                    StatusDot(color: adbDotColor)
                    Text(model.isForeignStuck ? "adb server · 无响应，点击按钮解决 ↑" : model.adbServerState.label)
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(Color.white.opacity(0.88))
                        .lineLimit(1)
                        .truncationMode(.tail)
                }

                // ④ 当前在线设备数量（第二组：0.88）
                // 2026-12-15 用户定：这一行原是「显示器分辨率」，改成在线设备数量。
                // 判据：识别阶段（初始化 / 重新探测等同对待）显示扫描的 N；
                //       上屏阶段以上屏为准（设备栏画出了 USB / WiFi 图标才算，离线行不算）。
                // 文案「共 x 台」是为了让这一行不短于第二行（纯美观，计数口径不变）。
                // 定版（2026-12-15）：数字两边各留一个半角空格 —— 「共 1 台」。
                Text("当前已探测在线设备数量：共 \(model.statusDeviceCount) 台")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(Color.white.opacity(0.88))
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
        }
    }

    /// adb server 圆点颜色（用户定的三态语义，见 ADBServerState）。
    /// 「恢复中」用左下角提示那个橙黄（Theme.warn），**不用纯黄**。
    private var adbDotColor: Color {
        switch model.adbServerState {
        case .ok: return Theme.ok
        case .healing: return Theme.warn
        case .stuck: return Theme.bad
        }
    }

    /// 2 号卡：投屏方式（2026-12-15 用户定的改版）。
    /// 原来这里叫「USB 插线探测」，靠一个「已插入」胶囊 + 显示**第一台** USB 设备 ——
    /// 同时插两台以上 USB 时永远只显示一台，信息不准。彻底换成投屏方式开关。
    ///
    /// ⚠️ **恒定三行，不许出现第四行**（2026-12-15 用户定）：
    /// ① 当前投屏方式（开关靠右） ② 设备信息 / 兜底提示 ③ 支持方式 / 未选择。
    /// 字体沿用上一版卡片的设置（正文 10.5、序列号 9.5 等宽）。
    private var detectCard: some View {
        GlassPanel(tint: Theme.purpleSys, tint2: Theme.indigoSys) {
            VStack(alignment: .leading, spacing: 8) {
                // 第一行：当前投屏方式 + 开关（靠右）
                HStack(spacing: 6) {
                    Text("当前投屏方式：\(model.linkMode.label)")
                        .font(.system(size: 10.5))
                        .foregroundStyle(Color.white.opacity(0.88))
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    LinkModeSwitch(mode: model.linkMode) {
                        model.toggleLinkMode()
                    }
                }

                // 第二行：选中设备的「名字 + 序列号 / IP」；没选就兜底提示。
                // 取**当前开关所在那条链路**的设备（拨在 USB 就显示 USB 那条，拨在无线就显示无线那条），
                // 免得开关和显示的地址对不上。
                // 两种排版（2026-12-15 用户定）：
                // · 有线 —— 名字优先，序列号先让位截断；名字自己都放不下才截名字。
                // · 无线 —— IP **右对齐优先**（各设备 IP 长短不一，保证末位数字对齐），
                //          且去掉冒号端口号；剩下的空间给名字，名字截断。
                if let row = model.selectedRow {
                    let d = model.linkMode == .usb
                        ? (row.usb ?? row.wireless ?? row.primary)
                        : (row.wireless ?? row.usb ?? row.primary)
                    if d.isUSB {
                        HStack(spacing: 4) {
                            Text(model.displayName(for: d))
                                .font(.system(size: 10.5, weight: .medium))
                                .lineLimit(1)
                                .truncationMode(.tail)
                                .layoutPriority(1)      // 名字优先：序列号先被压缩
                            Text(verbatim: d.serial)
                                .font(.system(size: 9.5, design: .monospaced))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .truncationMode(.tail)
                            Spacer(minLength: 0)
                        }
                    } else {
                        // 无线（2026-12-15 用户定）：**默认都左对齐**（名字 + IP 紧挨着，一行放得下就这样）；
                        // 只有一行放不下、要截断了，才退到「IP 右对齐 + 名字截断」。
                        // 用 ViewThatFits：它按候选顺序量理想宽度，第一个放得下就用它，放不下才试下一个。
                        // ⚠️ 候选 ① 里的两个 Text 必须 fixedSize（拿完整宽度去比），
                        //    否则它自己就先被压缩了，永远判成「放得下」。
                        let ip = displayAddr(d.serial)   // 去掉冒号端口号
                        ViewThatFits(in: .horizontal) {
                            // ① 放得下：名字 + IP 都完整显示，左对齐
                            HStack(spacing: 4) {
                                Text(model.displayName(for: d))
                                    .font(.system(size: 10.5, weight: .medium))
                                    .lineLimit(1)
                                    .fixedSize(horizontal: true, vertical: false)
                                Text(verbatim: ip)
                                    .font(.system(size: 9.5, design: .monospaced))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                    .fixedSize(horizontal: true, vertical: false)
                            }
                            // ② 放不下：IP 靠右优先（末位数字对齐），名字吃掉剩余空间并截断
                            HStack(spacing: 4) {
                                Text(model.displayName(for: d))
                                    .font(.system(size: 10.5, weight: .medium))
                                    .lineLimit(1)
                                    .truncationMode(.tail)
                                Spacer(minLength: 0)
                                Text(verbatim: ip)
                                    .font(.system(size: 9.5, design: .monospaced))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                    .layoutPriority(1)
                            }
                        }
                    }
                } else {
                    Text("请在右侧设备栏选择投屏设备")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(Color.white.opacity(0.82))
                        .lineLimit(1)
                        .truncationMode(.tail)
                }

                // 第三行：这一行**恒定显示**（没选设备时是「当前未选择设备」）——
                // 卡片高度不能因为选没选设备而跳变。
                if model.selectedLinkSupport == .none {
                    Text("当前未选择设备")
                        .font(.system(size: 10.5))
                        .foregroundStyle(Color.white.opacity(0.82))
                        .lineLimit(1)
                        .truncationMode(.tail)
                } else {
                    Text("当前设备支持投屏方式：\(model.selectedLinkSupport.label)")
                        .font(.system(size: 10.5))
                        .foregroundStyle(Color.white.opacity(0.88))
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
            }
        }
    }

    /// 投屏方式开关：圆角最大化的胶囊 + 一个会左右滑动的圆形滑块。
    ///
    /// 左 = USB 插头（有线），右 = WiFi（无线）。**滑块在图标的下方图层**，不遮挡图标；
    /// 滑块停在哪一侧，图标就代表当前投屏方式。
    /// 光源在左上角 → 胶囊内阴影、圆点投影都落在右下。
    ///
    /// 几何（2026-12-15 用户定）：
    /// · 胶囊宽 = 两个圆的直径 **再多 6px**（trackW = 2 × knob + 6）；
    /// · 圆停在最边上时，距胶囊左右边缘**各留 2px**（inset = 2，与上下边距一致；2026-12-19 用户反馈左右 1px 太贴边）；
    /// · 图标与圆心**用同一个偏移量**（travel），所以胶囊再宽图标也照样在圆内居中。
    private struct LinkModeSwitch: View {
        let mode: LinkMode
        let action: () -> Void
        @State private var knobOffset: CGFloat = 0

        private let knob: CGFloat = 20
        private let inset: CGFloat = 2          // 圆距胶囊左右边缘的间距（与上下边距 2px 一致）
        private var trackW: CGFloat { knob * 2 + 6 }
        private let trackH: CGFloat = 24
        /// 圆心离胶囊中心的距离：半个胶囊宽 − 半个圆 − 2px 边距
        private var travel: CGFloat { trackW / 2 - knob / 2 - inset }

        var body: some View {
            ZStack {
                // 轨道底
                Capsule()
                    .fill(Color.black.opacity(0.28))
                // 内阴影（光源左上 → 暗部落在右下内沿）
                Capsule()
                    .strokeBorder(
                        LinearGradient(colors: [Color.black.opacity(0.10), Color.black.opacity(0.42)],
                                       startPoint: .topLeading, endPoint: .bottomTrailing),
                        lineWidth: 2.5
                    )
                    .blur(radius: 1.6)
                    .clipShape(Capsule())

                // 圆形滑块：**在图标下方**，不遮挡图标
                Circle()
                    .fill(LinearGradient(colors: [Color.white.opacity(0.96), Color.white.opacity(0.80)],
                                         startPoint: .topLeading, endPoint: .bottomTrailing))
                    .frame(width: knob, height: knob)
                    .shadow(color: Color.black.opacity(0.35), radius: 2.5, x: 1.5, y: 1.5)
                    .offset(x: knobOffset)
                    .animation(.spring(response: 0.26, dampingFraction: 0.78), value: knobOffset)

                // 两侧图标（在上层）。2026-12-18 用户定：
                // 选中侧图标保留各自原色（USB 琥珀 / WiFi 蓝紫），未选中侧图标用 85% 白色（2026-12-18 调淡）。
                // 位置与圆心同一个偏移量 → 图标正好在圆内居中。
                Image(systemName: "cable.connector")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(mode == .usb ? Theme.amber : Color.white.opacity(0.85))
                    .animation(.easeInOut(duration: 0.2), value: mode)
                    .offset(x: -travel)
                Image(systemName: "wifi")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(mode == .wifi ? Theme.accent : Color.white.opacity(0.85))
                    .animation(.easeInOut(duration: 0.2), value: mode)
                    .offset(x: travel)
            }
            .frame(width: trackW, height: trackH)
            .contentShape(Capsule())
            .onTapGesture { action() }
            .onAppear { knobOffset = (mode == .usb ? -1 : 1) * travel }
            .onChange(of: mode) { newValue in
                knobOffset = (newValue == .usb ? -1 : 1) * travel
            }
        }
    }

    private var qualityCard: some View {
        GlassPanel(tint: Theme.greenDeep, tint2: Theme.greenBright) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "slider.horizontal.3")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Color.white)
                    Text("当前画质")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(Color.black.opacity(0.85))
                    Spacer()
                }
                HStack(spacing: 6) {
                    metricPill(sizeLabels[max(0, sizeValues.firstIndex(of: model.prefs.maxSize) ?? 0)])
                    metricPill(model.prefs.bitrate)
                    metricPill(AppModel.codecLabel(model.prefs.codec))
                    metricPill(model.prefs.fps == "0" ? "不限帧率" : "\(model.prefs.fps)FPS")
                }
                Text("在右侧「画质与参数」里调整")
                    .font(.system(size: 10))
                    .foregroundStyle(Color.black.opacity(0.6))
            }
        }
    }

    /// 白底深琥珀字，比同色系胶囊清楚得多
    private func metricPill(_ text: String) -> some View {
        Text(verbatim: text)
            .font(.system(size: 11, weight: .semibold, design: .monospaced))
            .foregroundStyle(Color.black.opacity(0.85))
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(
                LinearGradient(colors: [Color.white.opacity(0.96), Color.white.opacity(0.88)],
                               startPoint: .top, endPoint: .bottom)
            )
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder(Color.black.opacity(0.08), lineWidth: 0.8)
            )
    }

    /// 放在关于卡外面：工具条开关 / 重置 App
    private var sidebarActions: some View {
        HStack(spacing: 8) {
            Button {
                showShortcuts = true
            } label: {
                Text("快捷操作")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(PillButtonStyle(compact: true))

            Button {
                showResetConfirm = true
            } label: {
                Text("重置 App")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(PillButtonStyle(kind: .danger, compact: true))
        }
        .padding(.horizontal, 2)
    }

    private var aboutCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: "info.circle")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(Color.white)
                Text("关于")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(Color.white)
                Spacer()
                Text("v" + appVersion)
                    .font(.system(size: 9.5, design: .monospaced))
                    .foregroundStyle(Theme.ink.opacity(0.55))
            }

            // 描述区：垂直居中于「标题 ↔ 底部信息」之间，卡片高度变化时自动跟着居中
            Spacer(minLength: 4)

            VStack(alignment: .leading, spacing: 3) {
                Text("把 scrcpy 包成图形界面：插线读 IP、打开无线通道、挑画质、一键投屏。")
                    .font(.system(size: 9.5))
                    .foregroundStyle(Theme.ink.opacity(0.78))
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)

                VStack(alignment: .leading, spacing: 2) {
                    bullet("局域网探测，设备在线状态实时更新")
                    bullet("品牌型号、画质参数、信息齐全")
                    bullet("USB插线主动探测，有线无线投屏均可选")
                }
                .padding(.top, 1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, 1)

            Spacer(minLength: 4)

            HStack(spacing: 5) {
                // 常规体：这一行是纯中文，PingFang 在 medium 下笔画明显比旁边那截
                // 英文/数字重（2026-12-16 用户肉眼看出来的）—— 降到 regular 与右侧齐平。
                Text("基于开源项目")
                    .font(.system(size: 10, weight: .regular))
                    .foregroundStyle(Theme.ink.opacity(0.92))
                Text(verbatim: "· scrcpy \(model.version) · Apache-2.0")
                    .font(.system(size: 9))
                    .foregroundStyle(Theme.ink.opacity(0.62))
                    .lineLimit(1)
                Spacer(minLength: 0)
            }

            Button {
                openRepo()
            } label: {
                Label("在 GitHub 上查看", systemImage: "arrow.up.right.square")
                    .font(.system(size: 10, weight: .semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 4)
                    .foregroundStyle(Color.black.opacity(0.85))
                    .background(
                        LinearGradient(colors: [Color.white.opacity(0.96), Color.white.opacity(0.88)],
                                       startPoint: .top, endPoint: .bottom)
                    )
                    .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                    .hoverPop()
                    .overlay(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .strokeBorder(Theme.plum.opacity(0.26), lineWidth: 0.8)
                    )
            }
            .buttonStyle(.plain)
        }
        .padding(8)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background {
            ZStack {
                RoundedRectangle(cornerRadius: 12.5, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [Theme.pinkDeep, Theme.pinkBright],
                            startPoint: .topLeading, endPoint: .bottomTrailing
                        )
                    )
                RoundedRectangle(cornerRadius: 12.5, style: .continuous)
                    .strokeBorder(
                        LinearGradient(
                            colors: [Color.white.opacity(0.66), Theme.pinkDeep.opacity(0.20)],
                            startPoint: .top, endPoint: .bottom
                        ),
                        lineWidth: 1
                    )
            }
        }
        .shadow(color: .black.opacity(0.05), radius: 6, y: 2)
    }

    private func bullet(_ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 5) {
            Image(systemName: "checkmark.circle")
                .font(.system(size: 8.5, weight: .semibold))
                .foregroundStyle(Theme.ink.opacity(0.72))   // 与文字同色（原来用 pinkDeep 在粉底上几乎看不见）
                .frame(width: 9, alignment: .leading)      // 固定标记宽度 → 悬挂缩进对齐
            Text(text)
                .font(.system(size: 9.5))
                .foregroundStyle(Theme.ink.opacity(0.72))
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// 版本号统一走 `SystemInfo.appVersion`（2026-12-16 用户定：日志第一行也要用，
    /// ⛔ 不许在两处各读一次 Bundle —— 同一个决策只能有一个实现）。
    private var appVersion: String { SystemInfo.appVersion }

    private func openRepo() {
        if let url = URL(string: "https://github.com/xitihangto/scrcpy-desk") {
            NSWorkspace.shared.open(url)
        }
    }

    private var hintCard: some View {
        HStack(alignment: .top, spacing: 7) {
            Circle()
                .fill(hintDotColor)
                .frame(width: 6, height: 6)
                .padding(.top, 4)
            Text(model.hint)
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer(minLength: 0)
            // 转圈恒定占位（只切透明度），避免 busy 切换时撑高卡片导致左栏出现滚动条
            ProgressView()
                .controlSize(.small)
                .opacity(model.busy ? 1 : 0)
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 4)
        // 无边框、无背景、无描边：纯一行提示文字
    }

    /// 左下角状态点：初始化中为琥珀色，运行中为主色，其余（就绪）为绿色
    /// 左下角提示点：只有"已经选定一台可用设备"才是绿点，其余一律黄点。
    private var hintDotColor: Color {
        if model.running { return Theme.accent }
        // 唯一绿点条件：总参数里有一台被选中、且仍在线
        if model.activeSerial != nil { return Theme.ok }
        return Theme.warn
    }

    // MARK: 右栏

    private var main: some View {
        VStack(spacing: 0) {
            // 工具栏在 ThinScroll **外面**，所以天然就吸在顶部：设备行只在滚动容器里滑，
            // 永远盖不到它头上（Windows 端是靠 sticky + 不透明底色 + z-index 才做到的）。
            toolbar
            // 主滚动条：加粗到 4pt，并**居中在右栏内容右侧那 16pt 留白里**
            // （内容区 .padding(.horizontal, 16)）→ 距窗口右边 6pt、距内容右边 6pt。
            // depth 0.40 > 日志框的 0.34：用户实测「宽的那条肉眼看着浅一点」，
            // 同等不透明度下面积大 + 抗锯齿占比小会显得淡，所以宽的这条单独加深补回来。
            ThinScroll(fillViewport: true, onLayout: { viewport, content in
                rightViewport = viewport
                report("右栏", content: content, viewport: viewport)
            }, onScroll: { offset in
                if abs(offset - rightScrollOffset) > 0.5 { rightScrollOffset = offset }
            }, thumbWidth: 4, trailingInset: 6, depth: 0.40) {
                VStack(spacing: 9) {
                    deviceGroup
                    qualityGroup
                    runGroup
                    logGroup
                        // ≤3 行：minHeight 138 + 弹性撑满，与改动前逐像素一致。
                        // ≥4 行：min = max = 固定高度（照搬 Windows 端的 applyRightLayout）。
                        // 用同一个 .frame(minHeight:maxHeight:) 表达两种状态，避免 if/else
                        // 换视图身份 —— 那会给「设备栏与卡片同一帧出现」添一帧抖动。
                        .frame(minHeight: fixedLogHeight ?? 138,
                               maxHeight: fixedLogHeight ?? .infinity)
                        .onGeometryChange(for: CGFloat.self) {
                            $0.frame(in: .named("rightContent")).minY
                        } action: { newTop in
                            if abs(newTop - logTop) > 0.5 { logTop = newTop }
                        }
                }
                .padding(.horizontal, 16)
                .padding(.top, 14)
                // ⚠️ 底部留白已挪到滚动容器**外面**做成吸底块（见 main 末尾），
                // 这里必须是 0 —— 挪出来是为了让滚动内容永远够不到 app 底边。
                // 两处相加仍是 15pt，所以 ≤3 行与改动前逐像素一致。
                // 量日志框顶部用的坐标系：挂在内容上（不是视口上），所以滚动不影响读数。
                .coordinateSpace(name: "rightContent")
            }
            // 底部吸底留白：把原来内容里的 .padding(.bottom, 15) 挪到滚动容器外面固定住。
            // 与工具栏吸顶同理（布局兄弟、不重叠）：滚动内容被容器裁掉，
            // 永远画不到这块里 → ≥4 行滚到底时日志框底边框也停在 app 底边上方 15pt。
            // ≤3 行时内容刚好等于视口，这块 15pt 与原来内容里的 padding 视觉完全等价。
            //
            // ⚠️ **这里只是一块纯留白，没有任何边线 / 投影**（2026-12-13 用户定，与 Windows 对齐）：
            // Windows 端是 `.app` 的 `padding-bottom: 15px` 天然留白，同样不带线。
            // 试过朝上的投影（0.10 / 0.16 / 0.20 三组参数，用户始终觉得怪 —— 光源方向与
            // 工具栏朝下的吸顶投影矛盾），也试过 1pt 实线，最终都去掉：两端一致比装饰重要。
            Color.clear
                .frame(height: Self.rightPadBottom)
        }
    }

    /// ≥4 行时日志框的固定高度；≤3 行返回 nil（走原来的弹性布局，一个像素都不动）。
    ///
    /// 做法与 Windows 端一致：把「日志框顶部位置」按多出来的行归一到 logBaseRows 台时，
    /// 再用视口高度减掉它 —— 得到的就是「只有 2 台设备时日志框实际能有多高」。
    private var fixedLogHeight: CGFloat? {
        let n = model.mergedDevices.count
        guard n > Self.scrollRows else { return nil }
        guard rightViewport > 0, logTop > 0 else { return nil }
        // 多出来的行（从第 logBaseRows+1 行起）一共占多高：每行实际高度 + 1pt 分隔线。
        // 还没量到的行用已量到的平均值兜底，避免「某一帧少算几行」导致日志框跳一下。
        let known = (0..<n).compactMap { rowHeights[$0] }
        let fallback = known.isEmpty
            ? Self.rowHeightGuess
            : known.reduce(0, +) / CGFloat(known.count)
        var extra: CGFloat = 0
        for i in Self.logBaseRows..<n {
            extra += (rowHeights[i] ?? fallback) + 1
        }
        let aboveBase = logTop - extra
        // ⚠️ 这里**不减 rightPadBottom**：那块 15pt 已经挪到滚动容器外面做成吸底块，
        // rightViewport 本身就不含它了（视口 = 右栏总高 − 15），内容里的 padding 也是 0。
        // 改动前是「视口 − 15 − aboveBase」，现在是「(视口 − 15) − aboveBase」—— 数值等价，
        // 所以 ≥4 行日志框的高度与改动前逐像素一致，滚动距离也不变。
        return max(0, (rightViewport - aboveBase).rounded())
    }

    /// 工具栏「被顶住了」—— 只在 ≥4 行且右栏真的滚起来时成立（与 Windows 端 .stuck 同义）。
    /// ≤3 行右栏不滚动，永远为 false，投影不会出现。
    private var toolbarStuck: Bool {
        model.mergedDevices.count > Self.scrollRows && rightScrollOffset > 0.5
    }

    private func setRowHeight(_ idx: Int, _ h: CGFloat) {
        if let old = rowHeights[idx], abs(old - h) < 0.5 { return }
        rowHeights[idx] = h
    }

    private var toolbar: some View {
        // 只有标题：刷新按钮已移除（状态本来就每 2 秒自动轮询，手动刷新是多余的入口）
        // 控制台 + 链路胶囊，整体水平居中
        HStack(spacing: 8) {
            Text(model.usbOnlyShown ? "控制台（仅USB模式）" : "控制台").font(.system(size: 13, weight: .bold))
                // 2 号卡开关「无法切换」的提示（2026-12-15 用户定）：**绝对横移**到「控制台」文案位置、
                // 水平绝对居中并盖住它，高度不变（仍上下居中）。
                // ⚠️ 必须挂在「控制台」这个 Text 上、而不是工具栏上 ——
                //    挂工具栏会跟着整行居中，旁边有胶囊时提示条就偏了；
                //    挂在 Text 上则「控制台」相对提示条永远水平居中。
                //
                // ⚠️ **必须加 .fixedSize()**（2026-12-15 踩坑）：overlay 给子视图的提议尺寸
                //    是父视图（「控制台」三个字，约 40pt）的尺寸，不加的话提示条会被压到只剩
                //    一个圆圈 i 的宽度、文字被挤没了。fixedSize 让它按理想尺寸渲染、不被父视图压缩。
                .overlay { LinkTipLayer(model: model).fixedSize() }
            if model.running {
                Chip(text: model.mirroringOverUSB ? "有线投屏中" : "无线投屏中", tint: Theme.accent)
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: 44)
        .padding(.horizontal, 16)
        .overlay(Rectangle().fill(Theme.hairline).frame(height: 1), alignment: .bottom)
        // 吸顶投影：只在真的滚起来时出现（对应 Windows 端 .toolbar.stuck 的 box-shadow）。
        // 不滚的时候透明度是 0，≤3 行观感与改动前完全一致。
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(Color.black.opacity(toolbarStuck ? 0.10 : 0))
                .frame(height: 3)
                .blur(radius: 2)
                .offset(y: 2)
                .allowsHitTesting(false)
        }
    }

    private var deviceGroup: some View {
        SettingGroup(title: "设备", crisp: true) {
            if model.mergedDevices.isEmpty {
                if model.scanRunning || model.redetecting || model.progressFilling || !model.booted {
                    DetectingRow(text: model.showFinishingText && !model.scanPhase.isEmpty
                                       ? "\(model.scanPhase)，正在结束扫描"
                                       : model.scanPhase,
                                 progress: (model.scanRunning || model.progressFilling)
                                     ? Double(model.scanScanned) / Double(max(model.scanTotal, 1)) : nil,
                                 indeterminate: model.identifying,
                                 warmup: model.warmingUp)
                } else {
                    emptyDeviceRow
                }
            } else {
                // 已有设备时，扫描中也在列表顶部显示进度行（真实「重新探测」能看到过程）
                if model.scanRunning || model.progressFilling {
                    DetectingRow(text: model.showFinishingText && !model.scanPhase.isEmpty
                                       ? "\(model.scanPhase)，正在结束扫描"
                                       : model.scanPhase,
                                 progress: Double(model.scanScanned) / Double(max(model.scanTotal, 1)),
                                 indeterminate: model.identifying,
                                 warmup: model.warmingUp)
                    RowDivider()
                }
                ForEach(Array(model.mergedDevices.enumerated()), id: \.element.id) { idx, m in
                    if idx > 0 { RowDivider() }
                    mergedRow(m)
                        // 现场量每行的实际高度（mac 行高是自然撑开的，不能像 Windows 那样写死 50）。
                        // 只读几何，不改布局。
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { h in
                            setRowHeight(idx, h)
                        }
                }
            }
        }
    }

    /// 同一台设备同时有 USB 与无线时，只显示一行，右侧标出两条连接
    /// 图标区宽度随实际图标数量收缩：两个 34pt，一个 18pt（避免拔线后留一大块空白）
    private func iconWidth(for m: AppModel.MergedDevice) -> CGFloat {
        iconCount(for: m) >= 2 ? 34 : 18
    }

    /// 单图标时保持原来的居中风格（不要因为多出的间隔被推到左边），双图标才左对齐
    private func iconCount(for m: AppModel.MergedDevice) -> Int {
        (m.usb != nil ? 1 : 0) + (m.wireless != nil ? 1 : 0)
    }

    /// 无设备态：完全复用 mergedRow 的布局结构（图标列 + 两行文字 spacing 1 + 同样的 padding），
    /// 只是内容换成提示语。这样和"单设备/offline"三种状态视觉完全一致。
    private var emptyDeviceRow: some View {
        HStack(spacing: 8) {
            // 左栏空位占位图标（2026-12-20 用户定 B = circle.slash；与设备离线行左栏同一个图标）
            Image(systemName: "circle.slash")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Theme.offlinePlaceholder)
                .frame(width: 18)          // 与 mergedRow 单图标时的 iconWidth 一致
            VStack(alignment: .leading, spacing: 1) {
                Text("未检测到设备")
                    .font(.system(size: 12, weight: .semibold))
                    .lineLimit(1)
                Text("插上数据线，或点右上角「重新探测」")
                    .font(.system(size: 9.5, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 6)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    /// 把 adb 的原始状态翻译成用户能看懂的话；认不出的统一兜底为「设备离线」
    static func friendlyState(_ raw: String) -> String {
        switch raw.lowercased().trimmingCharacters(in: .whitespaces) {
        case "offline":        return "设备离线"
        case "unauthorized":   return "未授权"
        case "authorizing":    return "等待授权"
        case "device":         return "在线"
        case "connecting":     return "连接中"
        case "rescue":         return "连接异常"
        case "", "unknown":    return "已断开"
        default:               return "设备离线"     // 任何脏数据都不直接显示
        }
    }

    /// 只显示形如 IP:端口 或正常序列号的串；否则兜底，避免 adb 输出被截断后出现「adb:」这类乱码
    static func safeSerial(_ raw: String) -> String {
        let s = raw.trimmingCharacters(in: .whitespaces)
        let ipPort = s.split(separator: ":")
        if ipPort.count == 2,
           ipPort[0].split(separator: ".").count == 4,
           Int(ipPort[1]) != nil { return s }
        // 正常序列号：字母数字为主、长度 >= 4、不含异常冒号结尾
        if s.count >= 4, !s.hasSuffix(":"), !s.hasPrefix(":"),
           s.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" || $0 == "." }) {
            return s
        }
        return "设备地址未知"
    }

    private func mergedRow(_ m: AppModel.MergedDevice) -> some View {
        let d = m.primary
        let offline = m.usb == nil && m.wireless == nil
        return HStack(spacing: 8) {
            // 有线在左、无线在右；只有一种连接时只显示那一个
            HStack(spacing: 6) {          // 两个图标之间留出约一个半角空格的间距
                if m.usb != nil {
                    Image(systemName: "cable.connector")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Theme.amber)
                }
                if m.wireless != nil {
                    Image(systemName: "wifi")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Theme.accent)
                }
                if offline {
                    // 离线行左栏与零设备兜底统一用占位图标 B = circle.slash（深灰）
                    Image(systemName: "circle.slash")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Theme.offlinePlaceholder)
                }
            }
            // 单图标：固定 18pt 居中，保证所有行图标对齐
            // 双图标：不设固定宽度，让两个图标自然撑开（否则会多出空白，wifi 后面像是多了个空格）
            .frame(width: iconCount(for: m) >= 2 ? nil : 18,
                   alignment: iconCount(for: m) >= 2 ? .leading : .center)
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 4) {
                    Text(model.displayName(for: d))
                        .font(.system(size: 12, weight: .semibold))
                        .lineLimit(1)
                    // 名字后面标一个类别小图标：在线时电视用显示器、其余用手机（灰）；
                    // 离线时替换成红色斜杠图标（电视 tv.slash / 手机 iphone.slash）
                    Image(systemName: offline ? (m.isTV ? "tv.slash" : "iphone.slash")
                                              : (m.isTV ? "display" : "iphone"))
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(offline ? AnyShapeStyle(Theme.bad) : AnyShapeStyle(.secondary))
                }
                let sub = model.subtitle(for: d)
                if !sub.isEmpty {
                    Text(verbatim: sub)
                        .font(.system(size: 9.5, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 6)
            if let w = m.wireless {
                Text(verbatim: displayAddr(Self.safeSerial(w.serial)))
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            if m.usb != nil {
                Chip(text: "USB 已连接", tint: Theme.amber, filled: false)
            }
            if m.wireless != nil {
                Chip(text: "WiFi 在线", tint: Theme.ok, filled: false)
            }
            if m.usb == nil && m.wireless == nil {
                Chip(text: Self.friendlyState(d.state), tint: Theme.bad, filled: false)
            }
            // 可投屏设备 > 1 时，每行都提供「选用」按钮（无线和纯 USB 都能选）
            if model.selectableDevices.count > 1 {
                let prim = m.primary
                let primSerial = prim.serial
                // 选中判断直接问总参数（USB/WiFi 任一链路命中即算选中），与 win 一致
                let picked = model.isPicked(m)
                if picked {
                    // 「已选」胶囊可以点：点击 = 取消选择，回到无人被选中
                    Button { model.unchoose() } label: { Text("已选") }
                        .buttonStyle(PickedCapsuleStyle())
                } else {
                    Button("选用") { model.choose(primSerial) }
                        .buttonStyle(PillButtonStyle(compact: true))
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }




    private func miniToggle(_ title: String, _ binding: Binding<Bool>) -> some View {
        Button {
            binding.wrappedValue.toggle()
        } label: {
            HStack(spacing: 3) {
                Image(systemName: binding.wrappedValue ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(binding.wrappedValue ? Theme.accent : Color.secondary.opacity(0.55))
                Text(title)
                    .font(.system(size: 10.5))
                    .foregroundStyle(binding.wrappedValue ? Color.primary : Color.secondary)
                    .lineLimit(1)
            }
            .padding(.horizontal, 5)
            .padding(.vertical, 3)
        }
        .buttonStyle(.plain)
    }

    private var qualityGroup: some View {
        SettingGroup(title: "画质与参数", crisp: true) {
            pickerRow("分辨率", icon: "arrow.down.backward.and.arrow.up.forward.rectangle") {
                GlassSegmented(items: zip(sizeValues, sizeLabels).map { SegItem(id: $0.0, label: $0.1) },
                               selection: $model.prefs.maxSize)
            }
            RowDivider()
            pickerRow("码率", icon: "speedometer") {
                GlassSegmented(items: rates.map { SegItem(id: $0, label: $0) },
                               selection: $model.prefs.bitrate)
            }
            RowDivider()
            HStack(spacing: 9) {
                Image(systemName: "film")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Theme.accent)
                    .frame(width: 20)
                Text("编码").font(.system(size: 12.5)).frame(width: 52, alignment: .leading)   // 原宽 74 的 70%
                // 界面只给两档（2026-12-16 用户定：选择过多不是好事，VP 系列兼容性也不好）。
                // VP8 纯后台兜底 —— 只有连 H.264 都不支持的设备才会走到，见 AppModel.appCodecs。
                GlassSegmented(items: [SegItem(id: "h264", label: "H.264"),
                                       SegItem(id: "h265", label: "H.265")],
                               selection: $model.prefs.codec)
                    .frame(minWidth: 116, maxWidth: .infinity)      // 跟着窗口宽度自适应
                Text("帧率")
                    .font(.system(size: 12.5))
                    .fixedSize()
                    .padding(.leading, 2)
                GlassSegmented(items: zip(fpsValues, fpsLabels).map { SegItem(id: $0.0, label: $0.1) },
                               selection: $model.prefs.fps)
                    .frame(minWidth: 116, maxWidth: .infinity)      // 同上
                HStack(spacing: 8) {
                    miniToggle("静音", $model.prefs.noAudio)
                    miniToggle("全屏", $model.prefs.fullscreen)
                    miniToggle("保持唤醒", $model.prefs.stayAwake)
                    miniToggle("启动即熄屏", $model.prefs.turnScreenOff)
                }
                .fixedSize()                                            // 开关文字绝不压缩
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
    }

    private func pickerRow<C: View>(_ label: String, icon: String, @ViewBuilder content: () -> C) -> some View {
        HStack(spacing: 9) {
            Image(systemName: icon)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Theme.accent)
                .frame(width: 20)
            Text(label).font(.system(size: 12.5)).frame(width: 52, alignment: .leading)     // 原宽 74 的 70%
            content()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    private var runGroup: some View {
        VStack(spacing: 6) {
            Button {
                if model.running { model.stopScrcpy() } else { model.startScrcpy() }
            } label: {
                Label(model.running ? "停止投屏" : "启动投屏",
                      systemImage: model.running ? "stop.fill" : "play.fill")
            }
            .buttonStyle(LaunchButtonStyle(enabled: (!model.devices.isEmpty && !model.isUndecided) || model.running))
            .disabled((model.devices.isEmpty || model.isUndecided) && !model.running)
            .padding(.horizontal, 2)

            // 按钮下方原有一行提示文案，已删除；不加占位，靠容器天然间距
        }
    }



    private var logGroup: some View {
        SettingGroup(title: "运行日志", fill: true, crisp: true) {
            ScrollViewReader { proxy in
                // 日志框滚动条：往左移 1pt（2 → 3），宽度 6pt 试过后按用户要求改回 3pt。
                // depth 0.34 保持 —— 它比右栏主滚动条窄，0.34 肉眼已经和 0.40 的那条一样实。
                ThinScroll(thumbWidth: 3, trailingInset: 3, depth: 0.34) {
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(Array(model.log.enumerated()), id: \.offset) { idx, line in
                            Text(line)
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .id(idx)
                        }
                    }
                    .padding(8)
                    // 日志要能选中复制（2026-12-13 用户要求）：僵死提示里那行命令
                    // 用户得整行复制到终端里执行，SwiftUI 的文字默认不可选中。
                    .textSelection(.enabled)
                }
                .onChange(of: model.log.count) { count in
                    // 日志一有变化就滚到底部（下一帧再滚，保证新行已经渲染出来，
                    // 否则会"滚到旧的最后一行"，看起来半滚不滚）。
                    // 没有变化时不做任何事，用户自己滚动不受干扰。
                    guard count > 0 else { return }
                    DispatchQueue.main.async {
                        withAnimation(.easeOut(duration: 0.12)) {
                            proxy.scrollTo(count - 1, anchor: .bottom)
                        }
                    }
                }
            }
        }
    }
}

// MARK: - 快捷操作弹窗（主窗口内，逻辑同 Windows 版）

/// 快捷操作按钮的数据项（顶层类型，ShortcutTile 需要引用）
struct ShortcutsSheetItem: Identifiable {
    let id = UUID()
    let icon: String
    let label: String
    let key: String
    let code: Int        // -1 = 旋转
}

struct ShortcutsSheet: View {
    @ObservedObject var model: AppModel
    @Binding var isPresented: Bool

    private let items: [ShortcutsSheetItem] = [
        ShortcutsSheetItem(icon: "arrow.uturn.backward", label: "返回", key: "Alt+B", code: 4),
        ShortcutsSheetItem(icon: "house", label: "回到桌面", key: "Alt+H", code: 3),
        ShortcutsSheetItem(icon: "square.stack.3d.up", label: "最近任务", key: "Alt+S", code: 187),
        ShortcutsSheetItem(icon: "rectangle.landscape.rotate", label: "旋转屏幕", key: "Alt+← / →", code: -1),
        ShortcutsSheetItem(icon: "speaker.plus", label: "音量加", key: "Alt+↑", code: 24),
        ShortcutsSheetItem(icon: "speaker.minus", label: "音量减", key: "Alt+↓", code: 25),
    ]

    private let cols = [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("快捷操作")
                .font(.system(size: 13, weight: .bold))

            LazyVGrid(columns: cols, spacing: 8) {
                ForEach(items) { it in
                    ShortcutTile(item: it) {
                        // 点按钮只发命令，不关闭弹窗（方便连续点多个）；关闭用下方「关闭」按钮
                        if it.code == -1 { model.toggleRotation() }
                        else { model.sendKey(it.code, name: it.label) }
                    }
                }
            }

            // 提示文字严格居中于面板宽度（不受右侧关闭按钮影响），关闭按钮浮右侧
            ZStack {
                Text("此处的操作仅在投屏过程中有效")
                    .font(.system(size: 11.5))
                    .tracking(0.5)
                    .foregroundStyle(Color(red: 1.0, green: 0.31, blue: 0.40))  // #ff4f66，与 Windows 一致
                HStack {
                    Spacer(minLength: 0)
                    Button("关闭") { isPresented = false }
                        .buttonStyle(PillButtonStyle(compact: true))
                }
            }
        }
        .padding(16)
        .frame(width: 360)
    }
}

// MARK: - 「已选」胶囊：彩色渐变流转边框

/// 类型擦除，便于在两种 ButtonStyle 间按条件切换
struct AnyButtonStyle: ButtonStyle {
    private let _make: (Configuration) -> AnyView
    init<S: ButtonStyle>(_ style: S) {
        _make = { AnyView(style.makeBody(configuration: $0)) }
    }
    func makeBody(configuration: Configuration) -> some View {
        _make(configuration)
    }
}

/// 已选设备胶囊：白底 + 一圈 1px 彩色渐变 border，渐变色绕圈流动
struct PickedCapsuleStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        PickedBody(configuration: configuration)
    }

    private struct PickedBody: View {
        let configuration: Configuration
        @State private var angle: Double = 0        // 边框流转角度
        @State private var hovering = false        // 鼠标悬停：外圈向外扩 1px
        @State private var anchorFrame: CGRect = .zero   // 胶囊在根坐标系里的位置
        @State private var tipTask: Task<Void, Never>?

        /// 冒泡延迟（秒）。系统自带的 `.help()` 延迟太久（实测要等一两秒），
        /// 2026-12-20 用户要求从 0.5 秒缩短到 0.2 秒。
        private static let tipDelay: TimeInterval = 0.2

        var body: some View {
            // ⚠️ 文字**恒为「已选」**（2026-12-14 用户定）：原来悬停时会变成「取消」，
            // 实测体验不好 —— 字一变就像状态变了，容易看成「已经取消」。
            // 悬停提示只保留两样：外圈向外扩 1px + 「点击取消选择」的冒泡提示。
            // 与 Windows 端一致（win 是 `title="点击取消选择"`）。
            configuration.label
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(Color.black.opacity(0.80))
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
                .background(capsuleFill)
                .overlay(flowBorder)
                .overlay(hoverRing)
                // ⚠️ **冒泡不在这里画** —— 画在根视图最外层的 `PickedTipLayer` 里。
                // 画在胶囊身上会被两处裁掉：设备栏卡片的圆角裁剪（clipShape）+ 滚动容器。
                // 这里只负责把「我在根坐标系里的位置」量出来报上去。
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("appRoot")) } action: { newFrame in
                    if abs(newFrame.minX - anchorFrame.minX) > 0.5
                        || abs(newFrame.minY - anchorFrame.minY) > 0.5
                        || abs(newFrame.width - anchorFrame.width) > 0.5 {
                        anchorFrame = newFrame
                    }
                }
                .accessibilityHint("点击取消选择")
                .onHover(perform: handleHover)
                .onDisappear {
                    tipTask?.cancel()
                    PickedTipCenter.shared.visible = false
                }
                .onAppear {
                    withAnimation(.linear(duration: 3).repeatForever(autoreverses: false)) {
                        angle = 360
                    }
                }
        }

        // ⚠️ 下面几块**必须拆开写**：合成一个长链时编译器推不出类型
        // （报 "unable to type-check this expression in reasonable time"）。

        private var capsuleFill: some View {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.white.opacity(0.94))
        }

        /// 2px 彩色流转边框（角度随时间转）
        private var flowBorder: some View {
            let colors: [Color] = [
                Color(red: 0.36, green: 0.42, blue: 0.95),
                Color(red: 0.90, green: 0.35, blue: 0.75),
                Color(red: 0.30, green: 0.80, blue: 0.70),
                Color(red: 0.36, green: 0.42, blue: 0.95),
            ]
            return RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(
                    AngularGradient(gradient: Gradient(colors: colors),
                                    center: .center,
                                    angle: .degrees(angle)),
                    lineWidth: 2
                )
        }

        /// 悬停时在彩色边框**外面**再套一圈 1px。底色与彩边一律不动。
        private var hoverRing: some View {
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(Color.black.opacity(hovering ? 0.30 : 0), lineWidth: 1)
                .padding(-1)
        }

        /// 悬停：外圈立刻出，冒泡延迟 0.2 秒后浮出；移开立刻收。
        private func handleHover(_ inside: Bool) {
            hovering = inside
            tipTask?.cancel()
            let center = PickedTipCenter.shared
            if inside {
                center.anchor = anchorFrame
                let nanos = UInt64(Self.tipDelay * 1_000_000_000)
                tipTask = Task { @MainActor in
                    try? await Task.sleep(nanoseconds: nanos)
                    guard !Task.isCancelled else { return }
                    withAnimation(.easeOut(duration: 0.12)) { center.visible = true }
                }
            } else {
                withAnimation(.easeOut(duration: 0.08)) { center.visible = false }
            }
        }
    }
}

/// 「已选」胶囊冒泡的**全局状态**：胶囊把自己在根坐标系里的位置报上来，
/// 冒泡由根视图统一画（见 `PickedTipLayer`）—— 这样它不会被设备栏卡片的圆角裁剪
/// 和滚动容器截断，永远浮在最外面。
final class PickedTipCenter: ObservableObject {
    static let shared = PickedTipCenter()
    /// 冒泡是否显示
    @Published var visible = false
    /// 胶囊在 `appRoot` 坐标系里的位置
    @Published var anchor: CGRect = .zero
    /// 冒泡自身尺寸（根层量到后回填，用于贴边翻转 / 收拢）
    @Published var bubbleSize: CGSize = .zero
    private init() {}
}

/// 画在根视图最外层的冒泡。
///
/// - 默认浮在胶囊**正上方**、水平居中。
/// - **贴到顶边就自动翻到胶囊下方**，左右也收拢在窗口内 ——
///   所以它永远不会被任何框截断（窗口本身也裁不到它）。
/// - 一直渲染（隐藏时只是透明度 0），这样尺寸能量到一次，贴边判断才准。
private struct PickedTipLayer: View {
    @ObservedObject private var tip = PickedTipCenter.shared

    /// 冒泡在胶囊**上方**时的间距。
    /// ⚠️ 2026-12-14 用户要求「往下挪 4 个 px」：原来上下都是 6，
    /// 上方改成 2（冒泡离胶囊更近 4pt）。**只改上方**，翻到下方时仍用 `gapBelow`。
    private static let gapAbove: CGFloat = 2
    /// 冒泡翻到胶囊**下方**时的间距（贴顶边翻转时用）。
    private static let gapBelow: CGFloat = 6
    /// 贴边时留的最小空隙
    private static let margin: CGFloat = 4

    var body: some View {
        GeometryReader { geo in
            let w = tip.bubbleSize.width
            let h = tip.bubbleSize.height
            // 水平：默认以胶囊中心对齐，收拢在窗口内
            let rawX = tip.anchor.midX - w / 2
            let x = min(max(rawX, Self.margin), max(geo.size.width - w - Self.margin, Self.margin))
            // 垂直：默认在胶囊上方；上方放不下就翻到下方
            // ⚠️ 必须写成表达式 —— ViewBuilder 里放 `var` + `if` 语句会报
            // 「type '()' cannot conform to 'View'」。
            let aboveY = tip.anchor.minY - Self.gapAbove - h
            let y = aboveY < Self.margin ? tip.anchor.maxY + Self.gapBelow : aboveY

            Text("点击取消选择")
                .font(.system(size: 11))
                .foregroundStyle(Color(nsColor: .labelColor))
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(Color(nsColor: .controlBackgroundColor))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .strokeBorder(Color(nsColor: .separatorColor), lineWidth: 0.5)
                )
                .shadow(color: Color.black.opacity(0.18), radius: 3, x: 0, y: 1)
                .fixedSize()
                .onGeometryChange(for: CGSize.self) { $0.size } action: { newSize in
                    // ⚠️ 必须判变化再写回，否则每帧都触发一次 @Published → 反复重绘
                    if abs(newSize.width - tip.bubbleSize.width) > 0.5
                        || abs(newSize.height - tip.bubbleSize.height) > 0.5 {
                        tip.bubbleSize = newSize
                    }
                }
                .offset(x: x, y: y)
                .opacity(tip.visible ? 1 : 0)
                .animation(.easeOut(duration: 0.12), value: tip.visible)
                .allowsHitTesting(false)
        }
        .allowsHitTesting(false)
    }
}

// MARK: - 快捷操作按钮（hover 1px 灰边）

struct ShortcutTile: View {
    let item: ShortcutsSheetItem
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                // 固定图标占位高度，避免不同 SF Symbol 视觉高度不一导致卡片高矮不齐
                Image(systemName: item.icon)
                    .font(.system(size: 18))
                    .frame(height: 22)
                Text(item.label)
                    .font(.system(size: 11.5, weight: .semibold))
                Text(item.key)
                    .font(.system(size: 9.5, design: .monospaced))
                    .foregroundStyle(.secondary)
            }
            // 以改版前为基准（74+12×2=98pt）取 80% ≈ 78pt：minHeight 74→54、padding 保持 12
            .frame(maxWidth: .infinity, minHeight: 54, alignment: .center)
            .padding(.vertical, 12)
            .background(Color.black.opacity(0.04))
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(hovering ? Color.gray.opacity(0.45) : Color.clear, lineWidth: 1)
            )
            .onHover { inside in hovering = inside }
        }
        .buttonStyle(.plain)
    }
}

// MARK: - 标题栏高度探针

/// 把窗口真实标题栏高度报给 SwiftUI，并关掉系统自带的分隔线。
///
/// 为什么不能写死：SwiftUI WindowGroup 的内容会铺到标题栏底下，自绘标题栏的高度
/// 必须跟系统一致。app 用不同版本的 SDK 编译，在同一个系统上的标题栏外观不同
/// （macOS 27 SDK = 透明无系统分隔线；macOS 15 SDK 编译的在 macOS 26/27 上走兼容外观，
/// 更矮且系统自带分隔线）—— 写死 32pt 在兼容外观下就会和系统线错开成两条。
struct TitlebarProbe: NSViewRepresentable {
    var onChange: (CGFloat) -> Void

    func makeNSView(context: Context) -> ProbeView {
        let v = ProbeView()
        v.onChange = onChange
        return v
    }

    func updateNSView(_ nsView: ProbeView, context: Context) {
        nsView.onChange = onChange
    }

    final class ProbeView: NSView {
        var onChange: ((CGFloat) -> Void)?
        private var last: CGFloat = -1
        private var observing = false

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard let win = window else { return }
            // 系统分隔线交给自绘的那条，避免兼容外观下叠成两条线
            win.titlebarSeparatorStyle = .none
            if !observing {
                observing = true
                let c = NotificationCenter.default
                for name in [NSWindow.didResizeNotification,
                             NSWindow.didEnterFullScreenNotification,
                             NSWindow.didExitFullScreenNotification] {
                    c.addObserver(self, selector: #selector(refresh), name: name, object: win)
                }
            }
            refresh()
        }

        @objc private func refresh() {
            guard let win = window else { return }
            // 全屏时标题栏自动隐藏，不画自绘标题栏
            let h: CGFloat = win.styleMask.contains(.fullScreen)
                ? 0
                : max(0, win.frame.height - win.contentLayoutRect.height)
            guard abs(h - last) > 0.5 else { return }
            last = h
            DispatchQueue.main.async { [weak self] in self?.onChange?(h) }
        }

        deinit { NotificationCenter.default.removeObserver(self) }
    }
}

// MARK: - 设备分组「检测中」行

/// 正在检测设备/扫描时的过渡行：旋转的进度圈 + 文字 + 动态省略号
/// 转圈：用 CAShapeLayer + CABasicAnimation 驱动（Core Animation 直接渲染，
/// 不依赖 SwiftUI 主线程重绘）。SwiftUI 那边再怎么刷 body，转圈都不受影响、不会卡。
struct CASpinView: NSViewRepresentable {
    var size: CGFloat = 14
    var lineWidth: CGFloat = 2
    var duration: Double = 0.9

    func makeNSView(context: Context) -> NSView {
        let v = NSView(frame: CGRect(x: 0, y: 0, width: size, height: size))
        v.wantsLayer = true
        let layer = CAShapeLayer()
        layer.fillColor = nil
        // 用主题色（与 SwiftUI 版一致），不用系统高亮蓝（太艳）
        layer.strokeColor = NSColor(srgbRed: 0.36, green: 0.42, blue: 0.95, alpha: 1.0).cgColor
        layer.lineWidth = lineWidth
        layer.lineCap = .round
        layer.frame = CGRect(x: 0, y: 0, width: size, height: size)
        let r = (size - lineWidth) / 2

        // ① 底色轨道：整圈淡淡的底色，让"没转到的那一段"也有依托（不是空白）
        let track = CAShapeLayer()
        track.fillColor = nil
        track.strokeColor = NSColor(srgbRed: 0.36, green: 0.42, blue: 0.95, alpha: 0.16).cgColor
        track.lineWidth = lineWidth
        track.lineCap = .round
        track.frame = CGRect(x: 0, y: 0, width: size, height: size)
        let fullPath = CGMutablePath()
        fullPath.addArc(center: CGPoint(x: size / 2, y: size / 2), radius: r,
                        startAngle: 0, endAngle: .pi * 2, clockwise: false)
        track.path = fullPath
        v.layer?.addSublayer(track)

        // ② 蓝色弧（70%），跟着 layer 旋转
        let path = CGMutablePath()
        path.addArc(center: CGPoint(x: size / 2, y: size / 2), radius: r,
                    startAngle: 0, endAngle: .pi * 1.4, clockwise: false)
        layer.path = path
        v.layer?.addSublayer(layer)

        let anim = CABasicAnimation(keyPath: "transform.rotation.z")
        anim.fromValue = 0
        anim.toValue = -Double.pi * 2   // 逆时针（与原来 SwiftUI 版方向一致）
        anim.duration = duration
        anim.repeatCount = .infinity
        anim.isRemovedOnCompletion = false
        layer.add(anim, forKey: "spin")

        // 显式约束到固定尺寸，避免 SwiftUI 给的 bounds 是 0
        v.translatesAutoresizingMaskIntoConstraints = false
        v.widthAnchor.constraint(equalToConstant: size).isActive = true
        v.heightAnchor.constraint(equalToConstant: size).isActive = true
        return v
    }

    func updateNSView(_ nsView: NSView, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator() }

    final class Coordinator { var layer: CAShapeLayer? }
}

struct DetectingRow: View {
    let text: String
    var progress: Double? = nil     // 0..1，nil 表示不确定进度
    var indeterminate = false       // true：进度条改为彩色渐变循环流动（识别阶段）
    var warmup = false              // true：预热阶段 —— 满格橙色占位条、不显示百分比
    @State private var spin = false
    @State private var flow: CGFloat = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 9) {
                CASpinView(size: 14)
                // 动态三个点（0.4 秒一档）。用 TimelineView(.animation) + 绝对时间取模，
                // 不依赖 "from: .now"（那样视图一重建时间基准就跳、点会凝固）。
                TimelineView(.animation(minimumInterval: 0.15)) { ctx in
                    let n = Int(ctx.date.timeIntervalSinceReferenceDate / 0.4) % 4
                    let base = text.isEmpty ? "正在预热，请稍后" : text
                    Text(base + String(repeating: "·", count: n))
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                if !warmup, let p = progress, !indeterminate {
                    Text(verbatim: "\(Int(p * 100))%")
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
            }
            // 进度条恒定占位（无进度时也保留 3pt 高度），避免高度跳动
            GeometryReader { geo in
                let p = progress ?? 0
                let w = geo.size.width
                ZStack(alignment: .leading) {
                    // 底色：预热阶段用淡橙（与预热氛围一致），其余用淡蓝
                    Capsule().fill(warmup
                                   ? Theme.warn.opacity(0.18)
                                   : Theme.accent.opacity(progress == nil && !indeterminate ? 0.06 : 0.15))
                    if warmup {
                        // 预热阶段：橙色系渐变带，缓慢向右流动（与识别阶段的流动同机制，只是配色偏暖）
                        Capsule()
                            .fill(
                                LinearGradient(
                                    colors: [
                                        Color(red: 0.92, green: 0.60, blue: 0.20).opacity(0.30),
                                        Color(red: 0.92, green: 0.60, blue: 0.20).opacity(0.85),
                                        Color(red: 0.98, green: 0.78, blue: 0.42).opacity(0.55),
                                        Color(red: 0.92, green: 0.60, blue: 0.20).opacity(0.30),
                                    ],
                                    startPoint: .leading, endPoint: .trailing
                                )
                            )
                            .frame(width: w)
                            .hueRotation(.degrees(flow * 90))   // 幅度小一点，避免变成其它色相
                    } else if indeterminate {
                        Capsule()
                            .fill(
                                LinearGradient(
                                    colors: [
                                        Color(red: 0.36, green: 0.42, blue: 0.95),
                                        Color(red: 0.90, green: 0.35, blue: 0.75),
                                        Color(red: 0.30, green: 0.80, blue: 0.70),
                                        Color(red: 0.36, green: 0.42, blue: 0.95),
                                    ],
                                    startPoint: .leading, endPoint: .trailing
                                )
                            )
                            .frame(width: w)
                            .hueRotation(.degrees(flow * 360))
                    } else if progress != nil {
                        Capsule().fill(Theme.accent)
                            .frame(width: max(2, w * CGFloat(min(max(p, 0), 1))))
                    }
                }
            }
            .frame(height: 3)
            .animation(.easeOut(duration: 0.55), value: progress ?? 0)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .onAppear {
            spin = true
            if indeterminate || warmup {
                // 识别阶段 / 预热阶段都需要渐变流动
                withAnimation(.linear(duration: warmup ? 2.4 : 1.6).repeatForever(autoreverses: false)) {
                    flow = 1
                }
            }
        }
    }
}

/// 2 号卡开关「无法切换」的提示条（2026-12-15 用户定）。
/// 带圆圈 i 图标、1 秒后自动消失，贴在**右侧吸顶栏的左侧**（见 `toolbar` 的 overlay）。
/// ⛔ 不是「已选」胶囊那种冒泡 —— 那个是贴在胶囊身上的小气泡，这个是吸顶栏里的通知条。
private struct LinkTipLayer: View {
    @ObservedObject var model: AppModel

    var body: some View {
        if let text = model.linkTip {
            HStack(spacing: 6) {
                Image(systemName: "info.circle.fill")
                    .font(.system(size: 12, weight: .semibold))
                Text(text)
                    .font(.system(size: 11.5, weight: .semibold))
                    .lineLimit(1)
            }
            .foregroundStyle(Color.white)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(
                Capsule().fill(Color.black.opacity(0.82))
            )
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.18), lineWidth: 0.8))
            .shadow(color: Color.black.opacity(0.28), radius: 6, x: 2, y: 3)
            .transition(.move(edge: .top).combined(with: .opacity))
            .animation(.spring(response: 0.24, dampingFraction: 0.82), value: model.linkTip)
            .allowsHitTesting(false)
        }
    }
}
