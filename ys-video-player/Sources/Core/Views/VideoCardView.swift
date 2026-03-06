import AppKit
import SwiftUI

public struct VideoCardView: View {
    let article: Article
    @State private var isHovering = false

    public init(article: Article) {
        self.article = article
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            CachedAsyncImage(url: article.videoCover)
                .aspectRatio(16.0 / 9.0, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 8))

            Text(article.title)
                .font(.headline)
                .lineLimit(2)

            Text(formatDate(article.publishTime))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(8)
        .background(
            RoundedRectangle(cornerRadius: 12)
                .fill(isHovering ? Color.secondary.opacity(0.08) : .clear)
        )
        .scaleEffect(isHovering ? 1.02 : 1.0)
        .animation(.easeInOut(duration: 0.2), value: isHovering)
        .onHover { hovering in
            isHovering = hovering
            if hovering {
                NSCursor.pointingHand.push()
            } else {
                NSCursor.pop()
            }
        }
        .contextMenu {
            Button {
                if let url = URL(string: article.articleUrl) {
                    NSWorkspace.shared.open(url)
                }
            } label: {
                Label("在浏览器中打开", systemImage: "safari")
            }
        }
        .accessibilityLabel(article.title)
    }

    private func formatDate(_ raw: String) -> String {
        // publish_time 格式为 "2024-01-15 12:00:00"，展示日期部分
        if let spaceIndex = raw.firstIndex(of: " ") {
            return String(raw[raw.startIndex..<spaceIndex])
        }
        return raw
    }
}
