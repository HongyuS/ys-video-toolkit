import AppKit
import CryptoKit
import Foundation

public actor ImageCacheService {
    public static let shared = ImageCacheService()

    private let cacheDirectory: URL
    /// 原始数据缓存（磁盘读写用）
    private var dataCache: [String: Data] = [:]
    /// 解码后的 NSImage 缓存——避免在 view body 里反复 NSImage(data:)
    private var imageCache: [String: NSImage] = [:]

    init() {
        self.cacheDirectory = AppPaths.cacheDirectory
    }

    /// 获取解码后的 NSImage（内存 → 磁盘 → 网络）
    /// 返回前在 actor 后台调用 prerasterize 强制像素解码，
    /// 避免首次渲染时在主线程触发懒加载解码导致滚动卡顿
    public func image(for urlString: String) async -> NSImage? {
        if let cached = imageCache[urlString] {
            return cached
        }
        guard let data = await imageData(for: urlString),
            let nsImage = NSImage(data: data)
        else { return nil }
        // 在 actor 后台线程强制解码像素，后续主线程渲染直接用 CGImage
        let decoded = prerasterize(nsImage)
        imageCache[urlString] = decoded
        return decoded
    }

    /// 通过 cgImage(forProposedRect:) 触发像素解码，返回持有 CGImage 表示的新 NSImage
    private func prerasterize(_ image: NSImage) -> NSImage {
        guard let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            return image
        }
        return NSImage(cgImage: cgImage, size: image.size)
    }

    /// 获取图片原始数据（内存 → 磁盘 → 网络）
    public func imageData(for urlString: String) async -> Data? {
        if let cached = dataCache[urlString] {
            return cached
        }

        let fileURL = cacheFileURL(for: urlString)

        if let data = try? Data(contentsOf: fileURL) {
            dataCache[urlString] = data
            return data
        }

        guard let url = URL(string: urlString) else { return nil }
        do {
            let (data, response) = try await URLSession.shared.data(from: url)
            guard let httpResponse = response as? HTTPURLResponse,
                (200...299).contains(httpResponse.statusCode)
            else { return nil }
            try? data.write(to: fileURL, options: .atomic)
            dataCache[urlString] = data
            return data
        } catch {
            return nil
        }
    }

    /// 清空全部缓存（内存 + 磁盘）
    public func clearCache() throws {
        dataCache.removeAll()
        imageCache.removeAll()
        guard FileManager.default.fileExists(atPath: cacheDirectory.path) else { return }
        let contents = try FileManager.default.contentsOfDirectory(
            at: cacheDirectory, includingPropertiesForKeys: nil
        )
        for file in contents {
            try FileManager.default.removeItem(at: file)
        }
    }

    /// 计算磁盘缓存大小（字节）
    public func cacheSize() throws -> Int64 {
        guard FileManager.default.fileExists(atPath: cacheDirectory.path) else { return 0 }
        let contents = try FileManager.default.contentsOfDirectory(
            at: cacheDirectory, includingPropertiesForKeys: [.fileSizeKey]
        )
        return try contents.reduce(into: Int64(0)) { total, url in
            let values = try url.resourceValues(forKeys: [.fileSizeKey])
            total += Int64(values.fileSize ?? 0)
        }
    }

    private func cacheFileURL(for urlString: String) -> URL {
        let hash = SHA256.hash(data: Data(urlString.utf8))
            .map { String(format: "%02x", $0) }
            .joined()
        return cacheDirectory.appendingPathComponent(hash)
    }
}
