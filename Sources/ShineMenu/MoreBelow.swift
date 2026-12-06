import SwiftUI

/// Scroll bars hide themselves on a Mac until the page is scrolled, so a page that
/// is longer than the panel gives no sign of it. This fades the bottom edge and
/// shows a small arrow while there is more below.
private struct ScrollExtent: Equatable {
    var offset: CGFloat = 0
    var content: CGFloat = 0
}

private struct ScrollExtentKey: PreferenceKey {
    static var defaultValue = ScrollExtent()
    static func reduce(value: inout ScrollExtent, nextValue: () -> ScrollExtent) {
        value = nextValue()
    }
}

struct MoreBelow<Content: View>: View {
    var background = Color(nsColor: .windowBackgroundColor)
    @ViewBuilder var content: Content
    @State private var extent = ScrollExtent()

    var body: some View {
        GeometryReader { outer in
            ScrollView {
                content
                    .background(GeometryReader { inner in
                        Color.clear.preference(
                            key: ScrollExtentKey.self,
                            value: ScrollExtent(
                                offset: -inner.frame(in: .named("moreBelowScroll")).minY,
                                content: inner.size.height))
                    })
            }
            .coordinateSpace(name: "moreBelowScroll")
            .onPreferenceChange(ScrollExtentKey.self) { extent = $0 }
            .overlay(alignment: .bottom) {
                if extent.content - extent.offset - outer.size.height > 12 {
                    ZStack(alignment: .bottom) {
                        LinearGradient(
                            colors: [background.opacity(0), background.opacity(0.95)],
                            startPoint: .top, endPoint: .bottom)
                            .frame(height: 44)
                        Image(systemName: "chevron.compact.down")
                            .font(.system(size: 20, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .padding(.bottom, 2)
                    }
                    .allowsHitTesting(false)
                    .transition(.opacity)
                }
            }
            .animation(.easeOut(duration: 0.15), value: extent.content - extent.offset > outer.size.height)
        }
    }
}
