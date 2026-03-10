import AppKit
import CryptoKit
import Foundation

public actor ImageCacheService {
    public static let shared = ImageCacheService()

    private let cacheDirectory: URL
    /// 原始数据缓存（磁盘读写用）
    private var dataCache: [String: Data] = [:]

    // MARK: - NSCache 配置

    /// 解码后的 NSImage 缓存——使用 NSCache 实现自动 LRU 淘汰
    /// - 最多缓存 100 张图片（根据设备内存可调整）
    /// - 每张图片成本按像素数计算，超过限制自动淘汰最久未使用的
    private let imageCache: NSCache<NSString, NSImage> = {
        let cache = NSCache<NSString, NSImage>()
        cache.countLimit = 100  // 最多缓存 100 张图片
        cache.totalCostLimit = 100 * 1024 * 1024  // 100MB 成本上限
        return cache
    }()

    /// 原始数据内存缓存——使用 NSCache 避免大 Data 占用主线程内存
    private let rawDataCache: NSCache<NSString, NSData> = {
        let cache = NSCache<NSString, NSData>()
        cache.countLimit = 50  // 最多缓存 50 个原始数据
        cache.totalCostLimit = 200 * 1024 * 1024  // 200MB 成本上限
        return cache
    }()

    init() {
        self.cacheDirectory = AppPaths.cacheDirectory
    }

    /// 获取解码后的 NSImage（内存 → 磁盘 → 网络）
    /// 返回前在 actor 后台调用 prerasterize 强制像素解码，
    /// 避免首次渲染时在主线程触发懒加载解码导致滚动卡顿
    public func image(for urlString: String) async -> NSImage? {
        let cacheKey = urlString as NSString
        if let cached = imageCache.object(forKey: cacheKey) {
            return cached
        }
        guard let data = await imageData(for: urlString),
            let nsImage = NSImage(data: data)
        else { return nil }
        // 在 actor 后台线程强制解码像素，后续主线程渲染直接用 CGImage
        let decoded = prerasterize(nsImage)
        // 使用图片像素数作为成本，用于 NSCache LRU 淘汰计算
        let cost = Int(decoded.size.width * decoded.size.height * 4)  // RGBA
        imageCache.setObject(decoded, forKey: cacheKey, cost: cost)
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
        let cacheKey = urlString as NSString

        // 1. 内存缓存检查（NSCache）
        if let cached = rawDataCache.object(forKey: cacheKey) {
            return cached as Data
        }

        // 2. 磁盘缓存检查
        let fileURL = cacheFileURL(for: urlString)
        if let data = try? Data(contentsOf: fileURL) {
            // 存入内存缓存
            rawDataCache.setObject(data as NSData, forKey: cacheKey, cost: data.count)
            return data
        }

        // 3. 网络请求
        guard let url = URL(string: urlString) else { return nil }
        do {
            let (data, response) = try await URLSession.shared.data(from: url)
            guard let httpResponse = response as? HTTPURLResponse,
                (200...299).contains(httpResponse.statusCode)
            else { return nil }
            try? data.write(to: fileURL, options: .atomic)
            // 存入内存缓存
            rawDataCache.setObject(data as NSData, forKey: cacheKey, cost: data.count)
            return data
        } catch {
            return nil
        }
    }

    /// 清空全部缓存（内存 + 磁盘）
    public func clearCache() throws {
        dataCache.removeAll()
        // NSCache 会自动淘汰，但显式移除所有对象
        imageCache.removeAllObjects()
        rawDataCache.removeAllObjects()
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
