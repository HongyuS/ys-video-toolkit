import AppKit
import SwiftUI

public struct CachedAsyncImage: View {
    let urlString: String?
    @State private var imageData: Data?
    @State private var isLoading = false

    public init(url: String?) {
        self.urlString = url
    }

    public var body: some View {
        Group {
            if let imageData, let nsImage = NSImage(data: imageData) {
                Image(nsImage: nsImage)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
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
            imageData = await ImageCacheService.shared.imageData(for: urlString)
            isLoading = false
        }
    }
}
