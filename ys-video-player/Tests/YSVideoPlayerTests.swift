import Foundation
import Testing

@testable import YSVideoPlayerCore

@Test func appPathsDatabaseURL() {
    let url = AppPaths.databaseURL
    #expect(url.lastPathComponent == "articles.db")
    #expect(url.path.contains("YSVideoPlayer"))
}

@Test func appPathsCacheDirectory() {
    let url = AppPaths.cacheDirectory
    #expect(url.lastPathComponent == "covers")
    #expect(url.path.contains("YSVideoPlayer"))
}

@Test func imageCacheSizeNonNegative() async throws {
    let size = try await ImageCacheService.shared.cacheSize()
    #expect(size >= 0)
}

@Test func imageCacheClearSucceeds() async throws {
    try await ImageCacheService.shared.clearCache()
    let size = try await ImageCacheService.shared.cacheSize()
    #expect(size == 0)
}

@Test func scraperErrorDescription() {
    let err1 = ScraperError.binaryNotFound
    #expect(err1.localizedDescription.contains("scraper"))

    let err2 = ScraperError.executionFailed("test error")
    #expect(err2.localizedDescription.contains("test error"))
}

@Test func syncSummaryDecoding() throws {
    let json = #"{"added": 5, "updated": 2, "total": 100}"#
    let data = Data(json.utf8)
    let summary = try JSONDecoder().decode(SyncSummary.self, from: data)
    #expect(summary.added == 5)
    #expect(summary.updated == 2)
    #expect(summary.total == 100)
}
