import AppKit
import CryptoKit
import Foundation
import ImageIO

public struct ImageCacheSummary: Sendable {
    public let totalBytes: Int64
    public let itemCount: Int
    public let directoryURL: URL

    public init(totalBytes: Int64, itemCount: Int, directoryURL: URL) {
        self.totalBytes = totalBytes
        self.itemCount = itemCount
        self.directoryURL = directoryURL
    }
}

struct ImageCacheManifestEntry: Codable, Sendable {
    var originalURL: String
    var fileName: String
    var displayName: String?
    var byteSize: Int
    var updatedAt: Date
}

public actor ImageCacheService {
    public static let shared = ImageCacheService()

    private let cacheDirectory: URL
    private let manifestURL: URL
    private var manifest: [String: ImageCacheManifestEntry] = [:]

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
        self.manifestURL = AppPaths.cacheDirectory.appendingPathComponent("manifest.json")
        try? FileManager.default.createDirectory(
            at: cacheDirectory,
            withIntermediateDirectories: true
        )
        if let data = try? Data(contentsOf: manifestURL),
            let decoded = try? JSONDecoder().decode(
                [String: ImageCacheManifestEntry].self, from: data)
        {
            manifest = decoded
        }
    }

    /// 获取解码后的 NSImage（内存 → 磁盘 → 网络）
    /// 返回前在 actor 后台调用 prerasterize 强制像素解码，
    /// 避免首次渲染时在主线程触发懒加载解码导致滚动卡顿
    public func image(
        for urlString: String,
        preferredName: String? = nil,
        maxPixelSize: CGFloat? = nil
    ) async -> NSImage? {
        let cacheKey = imageCacheKey(for: urlString, maxPixelSize: maxPixelSize)
        if let cached = imageCache.object(forKey: cacheKey) {
            return cached
        }
        guard let data = await imageData(for: urlString, preferredName: preferredName),
            let nsImage = decodedImage(from: data, maxPixelSize: maxPixelSize)
        else { return nil }
        // 使用图片像素数作为成本，用于 NSCache LRU 淘汰计算
        let cost = Int(nsImage.size.width * nsImage.size.height * 4)  // RGBA
        imageCache.setObject(nsImage, forKey: cacheKey, cost: cost)
        return nsImage
    }

    /// 通过 CGImageSource 在后台完成解码；对列表场景优先生成缩略图，避免大图参与滚动渲染
    private func decodedImage(from data: Data, maxPixelSize: CGFloat?) -> NSImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else {
            return NSImage(data: data)
        }

        let options: [CFString: Any]
        if let maxPixelSize {
            options = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceShouldCacheImmediately: true,
                kCGImageSourceShouldCache: true,
                kCGImageSourceThumbnailMaxPixelSize: max(1, Int(maxPixelSize.rounded(.up))),
            ]
        } else {
            options = [
                kCGImageSourceShouldCacheImmediately: true,
                kCGImageSourceShouldCache: true,
            ]
        }

        guard
            let cgImage =
                (maxPixelSize != nil
                    ? CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
                    : CGImageSourceCreateImageAtIndex(source, 0, options as CFDictionary))
        else {
            return NSImage(data: data)
        }

        return NSImage(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height))
    }

    /// 获取图片原始数据（内存 → 磁盘 → 网络）
    public func imageData(for urlString: String, preferredName: String? = nil) async -> Data? {
        let cacheKey = urlString as NSString

        // 1. 内存缓存检查（NSCache）
        if let cached = rawDataCache.object(forKey: cacheKey) {
            return cached as Data
        }

        // 2. manifest 命中
        if let manifestEntry = manifest[urlString] {
            let manifestFileURL = cacheDirectory.appendingPathComponent(manifestEntry.fileName)
            if let data = try? Data(contentsOf: manifestFileURL) {
                rawDataCache.setObject(data as NSData, forKey: cacheKey, cost: data.count)
                return data
            }
            manifest.removeValue(forKey: urlString)
            try? persistManifest()
        }

        // 3. 磁盘缓存检查（新文件名 / URL 文件名 / 旧哈希文件）
        for candidateURL in cacheCandidateFileURLs(for: urlString, preferredName: preferredName) {
            if let data = try? Data(contentsOf: candidateURL) {
                rawDataCache.setObject(data as NSData, forKey: cacheKey, cost: data.count)
                updateManifest(
                    for: urlString,
                    fileName: candidateURL.lastPathComponent,
                    preferredName: preferredName,
                    byteSize: data.count
                )
                return data
            }
        }

        // 4. 网络请求
        guard let url = URL(string: urlString) else { return nil }
        do {
            let (data, response) = try await URLSession.shared.data(from: url)
            guard let httpResponse = response as? HTTPURLResponse,
                (200...299).contains(httpResponse.statusCode)
            else { return nil }
            let fileURL = cacheFileURL(for: urlString, preferredName: preferredName)
            try? FileManager.default.createDirectory(
                at: cacheDirectory,
                withIntermediateDirectories: true
            )
            try? data.write(to: fileURL, options: .atomic)
            updateManifest(
                for: urlString,
                fileName: fileURL.lastPathComponent,
                preferredName: preferredName,
                byteSize: data.count
            )
            // 存入内存缓存
            rawDataCache.setObject(data as NSData, forKey: cacheKey, cost: data.count)
            return data
        } catch {
            return nil
        }
    }

    /// 清空全部缓存（内存 + 磁盘）
    public func clearCache() throws {
        // NSCache 会自动淘汰，但显式移除所有对象
        imageCache.removeAllObjects()
        rawDataCache.removeAllObjects()
        manifest.removeAll()
        guard FileManager.default.fileExists(atPath: cacheDirectory.path) else { return }
        let contents = try FileManager.default.contentsOfDirectory(
            at: cacheDirectory, includingPropertiesForKeys: nil
        )
        for file in contents {
            try FileManager.default.removeItem(at: file)
        }
        try persistManifest()
    }

    /// 计算磁盘缓存大小（字节）
    public func cacheSize() throws -> Int64 {
        guard FileManager.default.fileExists(atPath: cacheDirectory.path) else { return 0 }
        let contents = try FileManager.default.contentsOfDirectory(
            at: cacheDirectory, includingPropertiesForKeys: [.fileSizeKey],
            options: [.skipsHiddenFiles]
        )
        return try contents.reduce(into: Int64(0)) { total, url in
            guard url.lastPathComponent != manifestURL.lastPathComponent else { return }
            let values = try url.resourceValues(forKeys: [.fileSizeKey])
            total += Int64(values.fileSize ?? 0)
        }
    }

    public func cacheSummary() throws -> ImageCacheSummary {
        let byteSize = try cacheSize()
        let itemCount = manifest.count
        return ImageCacheSummary(
            totalBytes: byteSize,
            itemCount: itemCount,
            directoryURL: cacheDirectory
        )
    }

    public func cacheDirectoryURL() -> URL {
        cacheDirectory
    }

    private func imageCacheKey(for urlString: String, maxPixelSize: CGFloat?) -> NSString {
        guard let maxPixelSize else { return urlString as NSString }
        return "\(urlString)#thumb:\(Int(maxPixelSize.rounded(.up)))" as NSString
    }

    func cacheFileURL(for urlString: String, preferredName: String? = nil) -> URL {
        let filename = cacheFileName(for: urlString, preferredName: preferredName)
        return cacheDirectory.appendingPathComponent(filename)
    }

    func cacheFileName(for urlString: String, preferredName: String? = nil) -> String {
        let shortHash = shortHash(for: urlString)

        guard let url = URL(string: urlString) else {
            return "image-\(shortHash).bin"
        }

        let derivedName = preferredName?.trimmingCharacters(in: .whitespacesAndNewlines)
        let decodedLastPath = url.lastPathComponent.removingPercentEncoding ?? url.lastPathComponent
        let baseName = sanitizedFilenameComponent(
            derivedName.flatMap { !$0.isEmpty ? $0 : nil }
                ?? (decodedLastPath as NSString).deletingPathExtension,
            fallback: url.host ?? "image"
        )
        let ext = normalizedExtension(from: url.pathExtension)

        return "\(baseName)-\(shortHash).\(ext)"
    }

    private func normalizedExtension(from pathExtension: String) -> String {
        let trimmed = pathExtension.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return "img"
        }
        return sanitizedFilenameComponent(trimmed.lowercased(), fallback: "img")
    }

    private func sanitizedFilenameComponent(_ value: String, fallback: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_"))
        let scalars = value.unicodeScalars.map { allowed.contains($0) ? Character($0) : "-" }
        let collapsed = String(scalars)
            .replacingOccurrences(of: "--+", with: "-", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: "-_. "))

        return collapsed.isEmpty ? fallback : collapsed
    }

    private func shortHash(for urlString: String) -> String {
        let hash = SHA256.hash(data: Data(urlString.utf8))
            .map { String(format: "%02x", $0) }
            .joined()
        return String(hash.prefix(12))
    }

    private func cacheCandidateFileURLs(for urlString: String, preferredName: String?) -> [URL] {
        var candidates: [URL] = []

        let preferredURL = cacheFileURL(for: urlString, preferredName: preferredName)
        candidates.append(preferredURL)

        let defaultReadableURL = cacheFileURL(for: urlString, preferredName: nil)
        if defaultReadableURL != preferredURL {
            candidates.append(defaultReadableURL)
        }

        candidates.append(legacyCacheFileURL(for: urlString))
        return candidates
    }

    private func updateManifest(
        for urlString: String,
        fileName: String,
        preferredName: String?,
        byteSize: Int
    ) {
        manifest[urlString] = ImageCacheManifestEntry(
            originalURL: urlString,
            fileName: fileName,
            displayName: preferredName,
            byteSize: byteSize,
            updatedAt: Date()
        )
        try? persistManifest()
    }

    private func persistManifest() throws {
        try FileManager.default.createDirectory(
            at: cacheDirectory,
            withIntermediateDirectories: true
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        let data = try encoder.encode(manifest)
        try data.write(to: manifestURL, options: .atomic)
    }

    private func legacyCacheFileURL(for urlString: String) -> URL {
        let hash = SHA256.hash(data: Data(urlString.utf8))
            .map { String(format: "%02x", $0) }
            .joined()
        return cacheDirectory.appendingPathComponent(hash)
    }
}
