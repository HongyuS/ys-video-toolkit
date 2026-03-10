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
