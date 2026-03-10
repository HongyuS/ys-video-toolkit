import AppKit
import SwiftUI

public struct VideoCardView: View {
    let article: Article
    private static let thumbnailMaxPixelSize: CGFloat = 640
    @State private var isHovering = false
    @State private var coverImage: NSImage?

    public init(article: Article) {
        self.article = article
    }

    /// 容器宽高比：使用图片自然比例，但最高不超过正方形（1:1）
    /// - 宽图（16:9、21:9）→ 保持自然宽高比，完整显示
    /// - 方图（1:1）→ 正方形
    /// - 竖图（9:16）→ 强制为 1:1 正方形，图片 scaledToFit 后两侧留空
    private var containerRatio: CGFloat {
        guard let img = coverImage, img.size.height > 0 else { return 16.0 / 9.0 }
        return max(img.size.width / img.size.height, 1.0)
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            // Color.clear 定义正确的比例框架；overlay 在 bounds 内渲染图片
            Color.clear
                .aspectRatio(containerRatio, contentMode: .fit)
                .overlay {
                    if let image = coverImage {
                        Image(nsImage: image)
                            .resizable()
                            .scaledToFit()  // 永不裁切，完整显示
                    } else {
                        Rectangle()
                            .fill(.quaternary)
                            .overlay {
                                Image(systemName: "photo")
                                    .font(.title2)
                                    .foregroundStyle(.secondary)
                            }
                    }
                }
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
        .task {
            guard let urlString = article.videoCover, !urlString.isEmpty else { return }
            coverImage = await ImageCacheService.shared.image(
                for: urlString,
                preferredName: article.title,
                publishedAt: article.publishTime,
                maxPixelSize: Self.thumbnailMaxPixelSize
            )
        }
    }

    private func formatDate(_ raw: String) -> String {
        if let spaceIndex = raw.firstIndex(of: " ") {
            return String(raw[raw.startIndex..<spaceIndex])
        }
        return raw
    }
}
