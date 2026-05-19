import AppKit
import SwiftUI

public struct VideoCardView: View {
    let article: Article
    private static let thumbnailMaxPixelSize: CGFloat = 640
    @State private var isHovering = false
    @State private var coverImage: NSImage?
    @State private var thumbnailColors = VideoListThumbnailPalette.fallbackColors
    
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
        let coverShape = RoundedRectangle(cornerRadius: 8, style: .continuous)
        
        VStack(alignment: .leading, spacing: 8) {
            Color.clear
                .aspectRatio(containerRatio, contentMode: .fit)
                .background {
                    thumbnailBackground
                }
                .overlay {
                    if let image = coverImage {
                        Image(nsImage: image)
                            .resizable()
                            .scaledToFit()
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
                .clipShape(coverShape)
                .overlay {
                    coverShape
                        .strokeBorder(Color.white.opacity(0.06), lineWidth: 1)
                }
            
            Text(article.title)
                .font(.headline)
                .lineLimit(2)
            
            Text(formatDate(article.publishTime))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(8)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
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
            let image = await ImageCacheService.shared.image(
                for: urlString,
                preferredName: article.title,
                publishedAt: article.publishTime,
                maxPixelSize: Self.thumbnailMaxPixelSize
            )
            coverImage = image
            if let image {
                thumbnailColors = VideoListThumbnailPalette.colors(from: image)
            } else {
                thumbnailColors = VideoListThumbnailPalette.fallbackColors
            }
        }
    }
    
    private var thumbnailBackground: some View {
        let highlightColor = thumbnailColors.first ?? VideoListThumbnailPalette.fallbackColors[0]
        
        return ZStack {
            LinearGradient(
                colors: thumbnailColors,
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            
            RadialGradient(
                colors: [highlightColor, .clear],
                center: .topTrailing,
                startRadius: 8,
                endRadius: Self.thumbnailMaxPixelSize * 0.5
            )
            
            LinearGradient(
                colors: [Color.white.opacity(0.12), .clear, Color.black.opacity(0.18)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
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
