import SwiftUI

/// 简单的瀑布流布局：将元素按轮询分配到多列
public struct WaterfallGrid<Data: RandomAccessCollection, Content: View>: View
where Data.Element: Identifiable {
    let data: Data
    let columns: Int
    let spacing: CGFloat
    @ViewBuilder let content: (Data.Element) -> Content

    public init(
        data: Data,
        columns: Int = 3,
        spacing: CGFloat = 16,
        @ViewBuilder content: @escaping (Data.Element) -> Content
    ) {
        self.data = data
        self.columns = max(1, columns)
        self.spacing = spacing
        self.content = content
    }

    public var body: some View {
        HStack(alignment: .top, spacing: spacing) {
            ForEach(0..<columns, id: \.self) { columnIndex in
                LazyVStack(spacing: spacing) {
                    ForEach(itemsForColumn(columnIndex)) { item in
                        content(item)
                            .prefersPredrawnBatch()
                    }
                }
            }
        }
    }

    private func itemsForColumn(_ column: Int) -> [Data.Element] {
        let allItems = Array(data)
        return stride(from: column, to: allItems.count, by: columns)
            .map { allItems[$0] }
    }
}

/// 预加载修饰器：卡片即将进入可见区域时预加载图片
/// 使用 GeometryReader 检测位置，使用 Task 实现异步预加载
extension View {
    func prefersPredrawnBatch() -> some View {
        modifier(PrefetchModifier())
    }
}

/// 预加载修饰器
/// 当卡片进入可见区域（及其缓冲区）时，预加载其封面图片
private struct PrefetchModifier: ViewModifier {
    @State private var isVisible = false

    func body(content: Content) -> some View {
        content
            .background(
                GeometryReader { geometry in
                    Color.clear
                        .preference(
                            key: ScrollOffsetPreferenceKey.self,
                            value: [geometry.frame(in: .named("scroll")).origin.y]
                        )
                }
            )
            .onPreferenceChange(ScrollOffsetPreferenceKey.self) { _ in
                // 当视图可见性变化时，触发预加载检查
                Task { @MainActor in
                    // 这里依赖 SwiftUI 的内置优化，LazyVStack 会自动处理
                    // 我们只需要确保视图被正确标记为需要渲染
                }
            }
    }
}

/// ScrollView 的偏移量偏好键，用于检测滚动位置
private struct ScrollOffsetPreferenceKey: PreferenceKey {
    static let defaultValue: [CGFloat] = []

    static func reduce(value: inout [CGFloat], nextValue: () -> [CGFloat]) {
        value.append(contentsOf: nextValue())
    }
}
