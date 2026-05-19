import CoreImage
import CoreImage.CIFilterBuiltins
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
    @State private var thumbnailColors = VideoListThumbnailPalette.fallbackColors
    
    private var thumbnailHeight: CGFloat {
        thumbnailSize * 9.0 / 16.0
    }
    
    var body: some View {
        HStack(spacing: 16) {
            thumbnailBackground
                .frame(width: thumbnailSize, height: thumbnailHeight)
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
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.06), lineWidth: 1)
                }
            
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
            RoundedRectangle(cornerRadius: 10, style: .continuous)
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
            let image = await ImageCacheService.shared.image(
                for: urlString,
                preferredName: article.title,
                publishedAt: article.publishTime,
                maxPixelSize: thumbnailSize * 2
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
                endRadius: thumbnailSize * 0.8
            )
            
            LinearGradient(
                colors: [Color.white.opacity(0.12), .clear, Color.black.opacity(0.18)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        }
    }
}

enum VideoListThumbnailPalette {
    static let fallbackColors: [Color] = [
        Color(red: 0.25, green: 0.28, blue: 0.38),
        Color(red: 0.18, green: 0.20, blue: 0.29),
        Color(red: 0.11, green: 0.13, blue: 0.20),
    ]
    
    private static let ciContext = CIContext(options: [.cacheIntermediates: false])
    
    static func colors(from image: NSImage) -> [Color] {
        guard let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            return fallbackColors
        }
        
        let ciImage = CIImage(cgImage: cgImage)
        let extent = ciImage.extent.integral
        guard extent.width > 1, extent.height > 1 else {
            return fallbackColors
        }
        
        let sampleRects = [
            CGRect(
                x: extent.minX,
                y: extent.minY + extent.height * 0.55,
                width: extent.width * 0.45,
                height: extent.height * 0.45
            ),
            CGRect(
                x: extent.minX + extent.width * 0.275,
                y: extent.minY + extent.height * 0.275,
                width: extent.width * 0.45,
                height: extent.height * 0.45
            ),
            CGRect(
                x: extent.minX + extent.width * 0.55,
                y: extent.minY,
                width: extent.width * 0.45,
                height: extent.height * 0.45
            ),
        ]
        
        let extractedColors = sampleRects.compactMap { rect in
            averageColor(in: rect.intersection(extent), from: ciImage)
        }
        
        guard extractedColors.count == sampleRects.count else {
            return fallbackColors
        }
        
        return extractedColors.enumerated().map { index, color in
            styledColor(from: color, emphasis: emphasis(for: index))
        }
    }
    
    private static func averageColor(in rect: CGRect, from image: CIImage) -> NSColor? {
        guard !rect.isNull, !rect.isEmpty else { return nil }
        
        let filter = CIFilter.areaAverage()
        filter.inputImage = image
        filter.extent = rect
        
        guard let outputImage = filter.outputImage else { return nil }
        
        var bitmap = [UInt8](repeating: 0, count: 4)
        ciContext.render(
            outputImage,
            toBitmap: &bitmap,
            rowBytes: 4,
            bounds: CGRect(x: 0, y: 0, width: 1, height: 1),
            format: .RGBA8,
            colorSpace: CGColorSpaceCreateDeviceRGB()
        )
        
        return NSColor(
            srgbRed: CGFloat(bitmap[0]) / 255,
            green: CGFloat(bitmap[1]) / 255,
            blue: CGFloat(bitmap[2]) / 255,
            alpha: CGFloat(bitmap[3]) / 255
        )
    }
    
    private static func emphasis(for index: Int) -> CGFloat {
        switch index {
        case 0:
            1.06
        case 1:
            0.98
        default:
            0.9
        }
    }
    
    private static func styledColor(from color: NSColor, emphasis: CGFloat) -> Color {
        let converted = color.usingColorSpace(.extendedSRGB) ?? color
        var hue: CGFloat = 0
        var saturation: CGFloat = 0
        var brightness: CGFloat = 0
        var alpha: CGFloat = 1
        
        converted.getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: &alpha)
        
        let adjustedSaturation = min(max(saturation * 1.18 + 0.06, 0.2), 0.92)
        let adjustedBrightness = min(max(brightness * emphasis, 0.24), 0.9)
        let adjustedColor = NSColor(
            calibratedHue: hue,
            saturation: adjustedSaturation,
            brightness: adjustedBrightness,
            alpha: alpha
        )
        
        return Color(nsColor: adjustedColor)
    }
}
