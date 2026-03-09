import AppKit
import SwiftUI

public struct CachedAsyncImage: View {
    let urlString: String?
    /// 直接缓存解码后的 NSImage，避免在 body 里重复 NSImage(data:)
    @State private var image: NSImage?
    @State private var isLoading = false

    public init(url: String?) {
        self.urlString = url
    }

    public var body: some View {
        Group {
            if let image {
                Image(nsImage: image)
                    .resizable()
                    .scaledToFill()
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
            image = await ImageCacheService.shared.image(for: urlString)
            isLoading = false
        }
    }
}
