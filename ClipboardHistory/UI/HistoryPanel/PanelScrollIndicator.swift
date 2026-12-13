import SwiftUI

// 最短滑块也使用同一段可移动距离，避免长列表拖不到底。
nonisolated struct PanelScrollMetrics: Equatable {
    let content: CGFloat
    let viewport: CGFloat
    let offset: CGFloat

    var range: CGFloat { max(0, content - viewport) }
    var track: CGFloat { max(0, viewport - 12) }
    var length: CGFloat { min(track, max(26, track * viewport / max(1, content))) }
    var travel: CGFloat { track - length }
    var top: CGFloat { 6 + travel * min(1, max(0, offset / max(1, range))) }

    func scrollOffset(top: CGFloat) -> CGFloat {
        range * min(1, max(0, (top - 6) / max(1, travel)))
    }
}

struct PanelScrollIndicator: ViewModifier {
    @Environment(AppPreferences.self) private var preferences
    @State private var position = ScrollPosition(edge: .top)
    @State private var metrics = PanelScrollMetrics(content: 0, viewport: 0, offset: 0)

    func body(content: Content) -> some View {
        // 保持 ScrollView 的身份，切换样式时不丢失当前阅读位置。
        content
            .scrollIndicators(preferences.useSystemScrollbars ? .automatic : .never, axes: .vertical)
            .scrollPosition($position)
            .onScrollGeometryChange(for: PanelScrollMetrics.self) { geometry in
                PanelScrollMetrics(content: geometry.contentSize.height,
                                   viewport: geometry.containerSize.height,
                                   offset: geometry.visibleRect.minY)
            } action: { _, new in
                metrics = new
            }
            .overlay(alignment: .trailing) {
                if !preferences.useSystemScrollbars {
                    PanelScrollThumb(metrics: metrics) { position.scrollTo(y: $0) }
                }
            }
    }
}

// SwiftUI 列表和 AppKit 文字预览共用外观、拖动映射及淡出行为。
struct PanelScrollThumb: View {
    let metrics: PanelScrollMetrics
    let onScroll: (CGFloat) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast
    @State private var scrolling = false
    @State private var hovering = false
    @State private var grabOffset: CGFloat?
    @State private var fade: Task<Void, Never>?

    var body: some View {
        Group {
            if metrics.range > 1, metrics.travel > 0 { indicator }
        }
        .onChange(of: metrics.offset) { flash() }
        .onDisappear {
            fade?.cancel()
            scrolling = false
            hovering = false
            grabOffset = nil
        }
    }

    private var indicator: some View {
        let active = hovering || grabOffset != nil
        let opacity = contrast == .increased ? 0.68 : active ? 0.44 : 0.27
        return Capsule()
            .fill(Color.primary.opacity(opacity))
            .frame(width: active ? 6 : 3, height: metrics.length)
            .offset(y: metrics.top)
            .frame(width: 10, height: metrics.viewport, alignment: .top)
            .opacity(active || scrolling ? 1 : 0)
            .animation(reduceMotion ? nil : .easeOut(duration: active || scrolling ? 0.09 : 0.22), value: active || scrolling)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: active)
            .contentShape(Rectangle())
            .onHover { hovering = $0 }
            .gesture(DragGesture(minimumDistance: 0).onChanged { drag in
                if grabOffset == nil {
                    let delta = drag.startLocation.y - metrics.top
                    grabOffset = (0...metrics.length).contains(delta) ? delta : metrics.length / 2
                }
                onScroll(metrics.scrollOffset(top: drag.location.y - (grabOffset ?? 0)))
            }.onEnded { _ in grabOffset = nil })
            .accessibilityHidden(true)
    }

    private func flash() {
        scrolling = true
        fade?.cancel()
        fade = Task { @MainActor in
            do { try await Task.sleep(for: .milliseconds(650)) } catch { return }
            scrolling = false
        }
    }
}
