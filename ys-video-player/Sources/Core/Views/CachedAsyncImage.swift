import AppKit
import SwiftUI

public struct CachedAsyncImage: View {
    let urlString: String?
    let preferredName: String?
    let publishedAt: String?
    let maxPixelSize: CGFloat?
    let contentMode: ContentMode
    /// 直接缓存解码后的 NSImage，避免在 body 里重复 NSImage(data:)
    @State private var image: NSImage?
    @State private var isLoading = false
    
    public init(
        url: String?,
        preferredName: String? = nil,
        publishedAt: String? = nil,
        maxPixelSize: CGFloat? = nil,
        contentMode: ContentMode = .fill
    ) {
        self.urlString = url
        self.preferredName = preferredName
        self.publishedAt = publishedAt
        self.maxPixelSize = maxPixelSize
        self.contentMode = contentMode
    }
    
    public var body: some View {
        Group {
            if let image {
                configuredImage(image)
            } else if isLoading {
                Rectangle()
                    .fill(.quaternary)
                    .overlay { ProgressView() }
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
        .task(id: urlString) {
            guard let urlString, !urlString.isEmpty else { return }
            isLoading = true
            image = await ImageCacheService.shared.image(
                for: urlString,
                preferredName: preferredName,
                publishedAt: publishedAt,
                maxPixelSize: maxPixelSize
            )
            isLoading = false
        }
    }
    
    @ViewBuilder
    private func configuredImage(_ image: NSImage) -> some View {
        switch contentMode {
        case .fill:
            Image(nsImage: image)
                .resizable()
                .scaledToFill()
            
        case .fit:
            Image(nsImage: image)
                .resizable()
                .scaledToFit()
        }
    }
}
