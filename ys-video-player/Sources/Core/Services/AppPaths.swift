import Foundation

public enum AppPaths {
    public static let applicationSupport: URL = {
        let url = FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("YSVideoPlayer", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }()

    public static let databaseURL: URL =
        applicationSupport.appendingPathComponent("articles.db")

    public static let cacheDirectory: URL = {
        let url =
            applicationSupport
            .appendingPathComponent("covers", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }()

    public static let legacyCacheDirectory: URL = {
        let url = FileManager.default
            .urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("YSVideoPlayer/covers", isDirectory: true)
        return url
    }()
}
