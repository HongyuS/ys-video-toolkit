import Foundation
import Testing

@testable import YSVideoPlayerCore

private let destructiveCacheTestsFlagURL = URL(
    fileURLWithPath: "/tmp/ysvp-enable-destructive-cache-tests")

private func destructiveCacheTestsEnabled() -> Bool {
    if ProcessInfo.processInfo.environment["YSVP_ENABLE_DESTRUCTIVE_CACHE_TESTS"] == "1" {
        return true
    }

    return FileManager.default.fileExists(atPath: destructiveCacheTestsFlagURL.path)
}

@Test func appPathsDatabaseURL() {
    let url = AppPaths.databaseURL
    #expect(url.lastPathComponent == "articles.db")
    #expect(url.path.contains("YSVideoPlayer"))
}

@Test func appPathsCacheDirectory() {
    let url = AppPaths.cacheDirectory
    #expect(url.lastPathComponent == "covers")
    #expect(url.path.contains("YSVideoPlayer"))
    #expect(url.path.contains("Application Support"))
}

@Test func appPathsLegacyCacheDirectory() {
    let url = AppPaths.legacyCacheDirectory
    #expect(url.lastPathComponent == "covers")
    #expect(url.path.contains("Caches"))
}

@Test func imageCacheSizeNonNegative() async throws {
    let size = try await ImageCacheService.shared.cacheSize()
    #expect(size >= 0)
}

@Test
func imageCacheClearSucceeds() async throws {
    guard destructiveCacheTestsEnabled() else {
        try Test.cancel("默认禁用破坏性缓存测试；请通过 test.sh 的 --enable-destructive-tests 手动启用。")
    }

    try await ImageCacheService.shared.clearCache()
    let size = try await ImageCacheService.shared.cacheSize()
    #expect(size == 0)
}

@Test func imageCacheUsesReadableDiskFilename() async {
    let url = "https://example.com/assets/furina-cover.webp?size=1080"
    let fileURL = await ImageCacheService.shared.cacheFileURL(for: url)

    #expect(fileURL.lastPathComponent.contains("furina-cover"))
    #expect(fileURL.pathExtension == "webp")
}

@Test func imageCachePrefersTitleBasedFilename() async {
    let url = "https://example.com/assets/cover.webp"
    let fileURL = await ImageCacheService.shared.cacheFileURL(
        for: url,
        preferredName: "芙宁娜 角色PV"
    )

    #expect(fileURL.lastPathComponent.contains("芙宁娜-角色PV"))
    #expect(fileURL.pathExtension == "webp")
}

@Test func imageCachePrefixesFilenameWithPublishDate() async {
    let url = "https://example.com/assets/cover.webp"
    let fileURL = await ImageCacheService.shared.cacheFileURL(
        for: url,
        preferredName: "芙宁娜 角色PV",
        publishedAt: "2024-04-12 12:34:56"
    )

    #expect(fileURL.lastPathComponent.hasPrefix("2024-04-12-"))
    #expect(fileURL.lastPathComponent.contains("芙宁娜-角色PV"))
}

@Test func imageCacheReadableFilenameStableAcrossNamingModes() async {
    let url = "https://example.com/assets/cover.webp"

    let defaultFileURL = await ImageCacheService.shared.cacheFileURL(for: url)
    let preferredFileURL = await ImageCacheService.shared.cacheFileURL(
        for: url,
        preferredName: "芙宁娜 角色PV"
    )
    let datedFileURL = await ImageCacheService.shared.cacheFileURL(
        for: url,
        preferredName: "芙宁娜 角色PV",
        publishedAt: "2024-04-12 12:34:56"
    )

    #expect(defaultFileURL.pathExtension == "webp")
    #expect(preferredFileURL.pathExtension == "webp")
    #expect(datedFileURL.pathExtension == "webp")
    #expect(defaultFileURL != preferredFileURL)
    #expect(preferredFileURL != datedFileURL)
    #expect(preferredFileURL.lastPathComponent.contains("芙宁娜-角色PV"))
    #expect(datedFileURL.lastPathComponent.hasPrefix("2024-04-12-"))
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

@Test func articleDescriptionParsesMarkedCVBlock() {
    let raw = """
        一些描述
        CV：
        芙宁娜——钱琛
        那维莱特——桑毓泽
        """

    let parsed = ArticleDescriptionParser.parse(raw)
    #expect(parsed.summaryParagraphs == ["一些描述"])
    #expect(parsed.cvEntries.count == 2)
    #expect(parsed.cvEntries[0] == CVEntry(character: "芙宁娜", actor: "钱琛"))
    #expect(parsed.cvEntries[1] == CVEntry(character: "那维莱特", actor: "桑毓泽"))
}

@Test func articleDescriptionParsesUnmarkedLeadingCVBlock() {
    let raw = """
        芙宁娜——钱琛
        那维莱特——桑毓泽
        """

    let parsed = ArticleDescriptionParser.parse(raw)
    #expect(parsed.summaryParagraphs.isEmpty)
    #expect(parsed.cvEntries.count == 2)
}

@Test func articleDescriptionParsesInlineMarkerAndRetainsSummary() {
    let raw = """
        4.6 版本前瞻特别节目
        CV: 芙宁娜——钱琛
        那维莱特——桑毓泽
        更多内容即将公开
        """

    let parsed = ArticleDescriptionParser.parse(raw)
    #expect(parsed.summaryParagraphs == ["4.6 版本前瞻特别节目", "更多内容即将公开"])
    #expect(parsed.cvEntries.count == 2)
    #expect(parsed.cvEntries[0] == CVEntry(character: "芙宁娜", actor: "钱琛"))
}

@Test func articleDescriptionKeepsPlainTextWhenNoCVBlockExists() {
    let raw = """
        这是纯描述
        没有角色配音表
        """

    let parsed = ArticleDescriptionParser.parse(raw)
    #expect(parsed.summaryParagraphs == ["这是纯描述", "没有角色配音表"])
    #expect(parsed.cvEntries.isEmpty)
}

@Test func waterfallGridLayoutKeepsNormalWindowColumnCounts() {
    #expect(WaterfallGridLayout.columnCount(for: 640) == 2)
    #expect(WaterfallGridLayout.columnCount(for: 1200) == 3)
    #expect(WaterfallGridLayout.columnCount(for: 1920) == 6)
}

@Test func waterfallGridLayoutClampsUnboundedMeasuredWidths() {
    let absurdWidth = CGFloat(2_569_126_465)

    #expect(
        WaterfallGridLayout.clampedWidth(for: absurdWidth) == WaterfallGridLayout.maxMeasuredWidth)
    #expect(WaterfallGridLayout.columnCount(for: absurdWidth) == WaterfallGridLayout.maxColumns)
}

@Test func waterfallGridLayoutFallsBackForInvalidWidths() {
    #expect(WaterfallGridLayout.clampedWidth(for: 0) == 640)
    #expect(WaterfallGridLayout.columnCount(for: 0) == 2)
    #expect(WaterfallGridLayout.columnCount(for: .nan) == 2)
}

@Test func videoDetailLayoutKeepsReasonableContentWidths() {
    #expect(VideoDetailLayout.contentWidth(for: 640) == 608)
    #expect(VideoDetailLayout.contentWidth(for: 960) == 928)
    #expect(VideoDetailLayout.contentWidth(for: 1280) == VideoDetailLayout.maximumContentWidth)
}

@Test func videoDetailLayoutClampsUnboundedMeasuredWidths() {
    let absurdWidth = CGFloat(2_569_126_465)

    #expect(VideoDetailLayout.contentWidth(for: absurdWidth) == VideoDetailLayout.maximumContentWidth)
    #expect(VideoDetailLayout.cvColumnCount(for: absurdWidth) == VideoDetailLayout.maximumCVColumns)
}

@Test func videoDetailLayoutFallsBackForInvalidWidths() {
    #expect(VideoDetailLayout.contentWidth(for: 0) == VideoDetailLayout.preferredContentWidth)
    #expect(VideoDetailLayout.contentWidth(for: .nan) == VideoDetailLayout.preferredContentWidth)
    #expect(VideoDetailLayout.cvColumnCount(for: 480) == 1)
    #expect(VideoDetailLayout.cvColumnCount(for: 720) == 2)
    #expect(VideoDetailLayout.cvColumnCount(for: 960) == 3)
}
