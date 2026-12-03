import SwiftUI

private struct ThinOffsetKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}

private struct ThinHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}

/// 自己画的细滚动条容器：隐藏系统滚动条，只用一根 3pt 宽的淡色胶囊
struct ThinScroll<Content: View>: View {
    var fillViewport = false                              // 内容不足一屏时撑满，方便把日志压到底
    var onLayout: ((_ viewport: CGFloat, _ content: CGFloat) -> Void)? = nil
    @ViewBuilder var content: () -> Content

    @State private var offset: CGFloat = 0
    @State private var contentHeight: CGFloat = 0

    var body: some View {
        GeometryReader { geo in
            ScrollView(.vertical) {
                content()
                    .background(
                        GeometryReader { proxy in
                            Color.clear
                                .preference(key: ThinOffsetKey.self,
                                            value: -proxy.frame(in: .named("thinScrollSpace")).minY)
                                .onAppear {
                                    contentHeight = proxy.size.height
                                    onLayout?(geo.size.height, proxy.size.height)
                                }
                                .onChange(of: proxy.size.height) { h in
                                    contentHeight = h
                                    onLayout?(geo.size.height, h)
                                }
                        }
                    )
                    .frame(minHeight: fillViewport ? geo.size.height : nil, alignment: .top)
            }
            .coordinateSpace(name: "thinScrollSpace")
            .scrollIndicators(.never)
            .onPreferenceChange(ThinOffsetKey.self) { offset = $0 }
            .overlay(alignment: .topTrailing) { indicator(viewport: geo.size.height) }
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
                .fill(Color.primary.opacity(0.26))          // 比系统默认淡一档
                .overlay(Capsule().strokeBorder(Color.white.opacity(0.16), lineWidth: 0.5))
                .frame(width: 3, height: thumbHeight)       // 3pt 细条
                .padding(.trailing, 2)
                .offset(y: 6 + (track - thumbHeight) * progress)
                .allowsHitTesting(false)
        }
    }
}
