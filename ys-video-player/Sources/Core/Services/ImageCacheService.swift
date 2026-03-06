import CryptoKit
import Foundation

public actor ImageCacheService {
    public static let shared = ImageCacheService()

    private let cacheDirectory: URL
    private var memoryCache: [String: Data] = [:]

    init() {
        self.cacheDirectory = AppPaths.cacheDirectory
    }

    /// 获取图片数据，按 内存缓存 → 磁盘缓存 → 网络 的顺序查找
    public func imageData(for urlString: String) async -> Data? {
        if let cached = memoryCache[urlString] {
            return cached
        }

        let fileURL = cacheFileURL(for: urlString)

        if let data = try? Data(contentsOf: fileURL) {
            memoryCache[urlString] = data
            return data
        }

        guard let url = URL(string: urlString) else { return nil }
        do {
            let (data, response) = try await URLSession.shared.data(from: url)
            guard let httpResponse = response as? HTTPURLResponse,
                (200...299).contains(httpResponse.statusCode)
            else { return nil }
            try? data.write(to: fileURL, options: .atomic)
            memoryCache[urlString] = data
            return data
        } catch {
            return nil
        }
    }

    /// 清空全部缓存（内存 + 磁盘）
    public func clearCache() throws {
        memoryCache.removeAll()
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
