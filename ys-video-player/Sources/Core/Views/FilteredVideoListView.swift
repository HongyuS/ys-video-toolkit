import SwiftUI

/// 分类视频列表视图：左封面 + 右标题/简介的列表布局
struct FilteredVideoListView: View {
    let articles: [Article]
    private let thumbnailSize: CGFloat = 240
    private let maxListWidth: CGFloat = 960

    var body: some View {
        Group {
            if articles.isEmpty {
                ContentUnavailableView(
                    "暂无视频",
                    systemImage: "video.slash",
                    description: Text("该分类下没有视频")
                )
            } else {
                ScrollView {
                    LazyVStack(spacing: 14) {
                        ForEach(articles) { article in
                            NavigationLink(value: article) {
                                VideoListRow(article: article, thumbnailSize: thumbnailSize)
                            }
                            .buttonStyle(.plain)
                            .frame(maxWidth: maxListWidth)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding()
                }
            }
        }
    }
}

/// 列表行：左封面 + 右标题/简介
struct VideoListRow: View {
    let article: Article
    let thumbnailSize: CGFloat
    @State private var isHovering = false
    @State private var coverImage: NSImage?

    private var aspectRatio: CGFloat {
        guard let img = coverImage, img.size.height > 0 else { return 16.0 / 9.0 }
        return max(img.size.width / img.size.height, 1.0)
    }

    private var thumbnailHeight: CGFloat {
        thumbnailSize / aspectRatio
    }

    var body: some View {
        HStack(spacing: 16) {
            // 封面图片
            Color.clear
                .frame(width: thumbnailSize, height: max(thumbnailHeight, 135))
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
                                    .font(.title)
                                    .foregroundStyle(.secondary)
                            }
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 8))

            // 标题 + 简介 + 日期
            VStack(alignment: .leading, spacing: 6) {
                Text(article.title)
                    .font(.title3)
                    .fontWeight(.semibold)
                    .lineLimit(2)

                if !article.articleDescription.isEmpty {
                    Text(article.articleDescription)
                        .font(.body)
                        .foregroundStyle(.secondary)
                        .lineLimit(3)
                }

                Spacer(minLength: 4)

                Text(article.displayDate)
                    .font(.subheadline)
                    .foregroundStyle(.tertiary)
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(isHovering ? Color.secondary.opacity(0.08) : .clear)
        )
        .animation(.easeInOut(duration: 0.15), value: isHovering)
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
                maxPixelSize: thumbnailSize * 2
            )
        }
    }
}
