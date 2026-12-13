import SwiftUI

/// 自绘细滚动条容器：隐藏系统滚动条，只用一条淡色胶囊。
/// 滚动位置/内容高度用 ScrollGeometry 实时读取（macOS 15+），保证滚动时条子跟着动。
///
/// 三处滚动条（左栏 / 右栏 / 日志框）共用这一个实现，**尺寸各自传** ——
/// 默认值就是左栏现在的样子（左栏不改）。
///   thumbWidth    —— 滑块宽度
///   trailingInset —— 滑块右边缘到本容器右边缘的距离
///   depth         —— 深浅（不透明度）。⛔ 需要对齐的两条必须传同一个值：
///                    滑块变宽以后同样的不透明度看起来会变淡，只调一条会一条实一条虚。
struct ThinScroll<Content: View>: View {
    var fillViewport = false
    var onLayout: ((_ viewport: CGFloat, _ content: CGFloat) -> Void)? = nil
    /// 滚动位置变化时回调（默认 nil = 不关心）。右栏用它判断「工具栏被顶住了没有」。
    var onScroll: ((_ offset: CGFloat) -> Void)? = nil
    var thumbWidth: CGFloat = 3
    var trailingInset: CGFloat = 2
    var depth: Double = 0.26
    @ViewBuilder var content: () -> Content

    @State private var offset: CGFloat = 0
    @State private var contentHeight: CGFloat = 0
    @State private var viewport: CGFloat = 0

    private var debugScroll: Bool { ProcessInfo.processInfo.arguments.contains("--measure") }

    var body: some View {
        GeometryReader { geo in
            let vp = viewport > 0 ? viewport : geo.size.height
            ScrollView(.vertical) {
                content()
                    .frame(minHeight: fillViewport ? vp : nil, alignment: .top)
            }
            .scrollIndicators(.never)
            .onScrollGeometryChange(for: ThinGeo.self) { g in
                ThinGeo(offset: g.contentOffset.y,
                        content: g.contentSize.height,
                        viewport: g.containerSize.height)
            } action: { _, new in
                let heightChanged = abs(new.content - contentHeight) > 0.5
                    || abs(new.viewport - viewport) > 0.5
                let offsetChanged = abs(new.offset - offset) > 0.5
                offset = new.offset
                contentHeight = new.content
                viewport = new.viewport
                if heightChanged {
                    onLayout?(new.viewport, new.content)
                }
                if offsetChanged {
                    onScroll?(new.offset)
                }
                if heightChanged || offsetChanged {
                    logScroll(new)   // 仅 --measure 时落盘
                }
            }
            .overlay(alignment: .topTrailing) { indicator(viewport: vp) }
        }
    }

    private func logScroll(_ g: ThinGeo) {
        guard debugScroll else { return }
        let line = String(format: "offset=%.1f content=%.1f viewport=%.1f\n", g.offset, g.content, g.viewport)
        let url = URL(fileURLWithPath: "/tmp/thinscroll.log")
        if let h = try? FileHandle(forWritingTo: url) {
            defer { try? h.close() }
            h.seekToEndOfFile()
            h.write(Data(line.utf8))
        } else {
            try? Data(line.utf8).write(to: url)
        }
    }

    @ViewBuilder
    private func indicator(viewport: CGFloat) -> some View {
        let needsBar = contentHeight > viewport + 1
        let track = max(viewport - 12, 1)
        let thumbHeight = max(26, track * (viewport / max(contentHeight, 1)))
        let maxScroll = max(contentHeight - viewport, 1)
        let progress = min(max(offset / maxScroll, 0), 1)

        if needsBar {
            Capsule()
                .fill(Color.primary.opacity(depth))
                .overlay(Capsule().strokeBorder(Color.white.opacity(0.16), lineWidth: 0.5))
                .frame(width: thumbWidth, height: thumbHeight)
                .padding(.trailing, trailingInset)
                .offset(y: 6 + (track - thumbHeight) * progress)
                .allowsHitTesting(false)
        }
    }
}

struct ThinGeo: Equatable {
    var offset: CGFloat
    var content: CGFloat
    var viewport: CGFloat
}
