import AVFoundation
import AVKit
import AppKit
import Foundation
import ObjectiveC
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

@Test func articleDescriptionParsesImplicitCVBlockAfterIntroSentence() {
    let raw = """
        行囊轻启，新朋旧友的絮语随流光溢出——他们珍藏的回忆，他们走过的风景，他们皎洁的心愿……此刻与你一同分享。
        感谢以下演员送来的祝福！
        温迪——喵☆酱
        钟离——彭博
        """

    let parsed = ArticleDescriptionParser.parse(raw)
    #expect(
        parsed.summaryParagraphs
            == [
                "行囊轻启，新朋旧友的絮语随流光溢出——他们珍藏的回忆，他们走过的风景，他们皎洁的心愿……此刻与你一同分享。",
                "感谢以下演员送来的祝福！",
            ])
    #expect(parsed.cvEntries == [
        CVEntry(character: "温迪", actor: "喵☆酱"),
        CVEntry(character: "钟离", actor: "彭博"),
    ])
}

@Test func articleDescriptionDoesNotTreatMVMusicCreditsAsCV() {
    let raw = """
        本次《原神》4.6版本「光与影的诀别」音乐MV在东京艺术剧场录制，由东京爱乐乐团、合唱团及女中音歌唱家共同演绎。
        ——————————————————
        音乐出品：HOYO-MiX
        作曲：苑迪萌@HOYO-MiX
        女中音歌唱家：朱慧玲
        """

    let parsed = ArticleDescriptionParser.parse(raw)
    #expect(parsed.summaryParagraphs == [
        "本次《原神》4.6版本「光与影的诀别」音乐MV在东京艺术剧场录制，由东京爱乐乐团、合唱团及女中音歌唱家共同演绎。",
        "——————————————————",
        "音乐出品：HOYO-MiX",
        "作曲：苑迪萌@HOYO-MiX",
        "女中音歌唱家：朱慧玲",
    ])
    #expect(parsed.cvEntries.isEmpty)
}

@Test func articleDescriptionDoesNotTreatNarrativeDoubleDashAsCV() {
    let raw = """
        建立美味帝国和成就伟大的魔术，有着共同的秘密——都需要一点点绝处逢生的灵感，再加入一点点峰回路转的奇妙！
        快看，一场精彩演出即将开始。
        """

    let parsed = ArticleDescriptionParser.parse(raw)
    #expect(parsed.summaryParagraphs == [
        "建立美味帝国和成就伟大的魔术，有着共同的秘密——都需要一点点绝处逢生的灵感，再加入一点点峰回路转的奇妙！",
        "快看，一场精彩演出即将开始。",
    ])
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

@Test func videoDetailLayoutUsesResolvedVideoAspectRatioForMediaHeight() {
    let contentWidth = CGFloat(840)
    let standardHeight = VideoDetailLayout.videoHeight(
        for: contentWidth,
        aspectRatio: VideoDetailLayout.defaultVideoAspectRatio
    )
    let ultrawideHeight = VideoDetailLayout.videoHeight(for: contentWidth, aspectRatio: 21.0 / 9.0)
    let standardFourByThreeHeight = VideoDetailLayout.videoHeight(
        for: contentWidth,
        aspectRatio: 4.0 / 3.0
    )

    #expect(abs(ultrawideHeight - 360) < 0.001)
    #expect(abs(standardFourByThreeHeight - 630) < 0.001)
    #expect(ultrawideHeight < standardHeight)
}

@Test func videoDetailLayoutFallsBackForInvalidVideoAspectRatio() {
    let expectedHeight = 840 / VideoDetailLayout.defaultVideoAspectRatio

    #expect(VideoDetailLayout.sanitizedVideoAspectRatio(nil) == VideoDetailLayout.defaultVideoAspectRatio)
    #expect(VideoDetailLayout.sanitizedVideoAspectRatio(0) == VideoDetailLayout.defaultVideoAspectRatio)
    #expect(VideoDetailLayout.sanitizedVideoAspectRatio(.nan) == VideoDetailLayout.defaultVideoAspectRatio)
    #expect(abs(VideoDetailLayout.videoHeight(for: 840, aspectRatio: nil) - expectedHeight) < 0.001)
    #expect(abs(VideoDetailLayout.videoHeight(for: 840, aspectRatio: .nan) - expectedHeight) < 0.001)
}

// MARK: - Timeline magnification

@Test func timelineMagnificationIsNeutralWithoutPointerOrWhenDisabled() {
    let enabled = TimelineMagnification(isEnabled: true)
    #expect(enabled.scale(nodeCenterY: 100, pointer: nil) == 1)

    let disabled = TimelineMagnification(isEnabled: false)
    #expect(disabled.scale(nodeCenterY: 100, pointer: CGPoint(x: 50, y: 100)) == 1)
    #expect(disabled.fontScale == 1)
    #expect(disabled.opacity(scale: 1, isCurrent: false) == 1)
}

@Test func timelineMagnificationPeaksAtNodeInsidePanel() {
    let m = TimelineMagnification(isEnabled: true)
    let peak = m.scale(nodeCenterY: 200, pointer: CGPoint(x: m.panelTrailingX - 20, y: 200))
    #expect(abs(peak - (1 + m.maxExtraScale)) < 0.0001)
    #expect(m.opacity(scale: peak, isCurrent: false) == 1)
}

@Test func timelineMagnificationRampsUpWhileApproachingFromTheRight() {
    let m = TimelineMagnification(isEnabled: true)
    let y: CGFloat = 300
    let farOutside = m.scale(nodeCenterY: y, pointer: CGPoint(x: m.panelTrailingX + m.approachDistance + 1, y: y))
    let far = m.scale(nodeCenterY: y, pointer: CGPoint(x: m.panelTrailingX + 120, y: y))
    let near = m.scale(nodeCenterY: y, pointer: CGPoint(x: m.panelTrailingX + 40, y: y))
    let atEdge = m.scale(nodeCenterY: y, pointer: CGPoint(x: m.panelTrailingX, y: y))

    #expect(farOutside == 1)
    #expect(1 < far)
    #expect(far < near)
    #expect(near < atEdge)
    #expect(abs(atEdge - (1 + m.maxExtraScale)) < 0.0001)
}

@Test func timelineMagnificationFallsOffVerticallyAndKeepsCurrentOpaque() {
    let m = TimelineMagnification(isEnabled: true)
    let pointer = CGPoint(x: 40, y: 100)
    let near = m.scale(nodeCenterY: 110, pointer: pointer)
    let far = m.scale(nodeCenterY: 400, pointer: pointer)

    #expect(near > far)
    #expect(far < 1.001)
    #expect(abs(m.opacity(scale: 1, isCurrent: false) - m.restOpacity) < 0.0001)
    #expect(m.opacity(scale: 1, isCurrent: true) == 1)
}

// MARK: - Timeline entries

@Test func timelineEntriesInsertYearHeadersAndMarkLineEnds() {
    let entries = TimelineEntry.make(from: [
        (key: "2027-01", count: 3),
        (key: "2026-12", count: 8),
        (key: "2026-09", count: 10),
    ])

    #expect(entries.count == 5)

    guard case .year("2027", continuesLine: false) = entries[0].kind else {
        Issue.record("expected leading 2027 header without line, got \(entries[0].kind)")
        return
    }
    guard case .month(let first) = entries[1].kind,
          case .year("2026", continuesLine: true) = entries[2].kind,
          case .month(let middle) = entries[3].kind,
          case .month(let last) = entries[4].kind
    else {
        Issue.record("unexpected entry layout: \(entries.map(\.kind))")
        return
    }

    #expect(first.isFirst && !first.isLast)
    #expect(!middle.isFirst && !middle.isLast)
    #expect(!last.isFirst && last.isLast)
    #expect(last.monthText == "9月")
    #expect(last.accessibilityName == "2026年9月")
    #expect(entries[4].id == TimelineEntry.monthID("2026-09"))
    #expect(Set(entries.map(\.id)).count == entries.count)
}

@Test func timelineEntriesHandleEmptyInput() {
    #expect(TimelineEntry.make(from: []).isEmpty)
}

// MARK: - Timeline current section

private func row(_ section: String, header: Bool = false, _ minY: CGFloat) -> SectionOffsetTracker.Row {
    SectionOffsetTracker.Row(section: section, isHeader: header, minY: minY)
}

@Test func currentSectionFollowsRowAboveReadingLine() {
    let keys = ["2026-12", "2026-11", "2026-10"]
    // 11 月的标题刚从底部露出（在阅读线下方），阅读线仍落在 12 月的视频上
    #expect(SectionOffsetTracker.activeKey(
        orderedKeys: keys,
        rows: [row("2026-12", 60), row("2026-12", 330), row("2026-11", header: true, 650)],
        readingLine: 250
    ) == "2026-12")
    // 11 月标题越过阅读线后才切换
    #expect(SectionOffsetTracker.activeKey(
        orderedKeys: keys,
        rows: [row("2026-12", -40), row("2026-11", header: true, 240), row("2026-11", 300)],
        readingLine: 250
    ) == "2026-11")
}

@Test func currentSectionWhenAllKnownRowsAreBelowReadingLine() {
    let keys = ["2026-12", "2026-11", "2026-10"]
    // 最上面是 11 月的标题 → 阅读线处属于 12 月
    #expect(SectionOffsetTracker.activeKey(
        orderedKeys: keys,
        rows: [row("2026-11", header: true, 400), row("2026-11", 460)],
        readingLine: 250
    ) == "2026-12")
    // 最上面是 11 月的视频行 → 阅读线仍在 11 月内
    #expect(SectionOffsetTracker.activeKey(
        orderedKeys: keys,
        rows: [row("2026-11", 400)],
        readingLine: 250
    ) == "2026-11")
    #expect(SectionOffsetTracker.activeKey(orderedKeys: keys, rows: [], readingLine: 250) == nil)
}

@Test func currentSectionIsLastMonthWhenScrolledToBottom() {
    let tracker = SectionOffsetTracker()
    tracker.rows = ["a": row("2026-02", 100), "h": row("2026-01", header: true, 500)]
    tracker.viewport = .init(visibleTop: 52, visibleHeight: 700, isAtBottom: true)
    #expect(tracker.activeKey(in: ["2026-02", "2026-01"]) == "2026-01")

    tracker.viewport.isAtBottom = false
    #expect(tracker.activeKey(in: ["2026-02", "2026-01"]) == "2026-02")
}

// MARK: - Playback controls auto-hide

private func playingVideoContext(
    isPlaying: Bool = true,
    isApplicationActive: Bool = true,
    isWindowKey: Bool = true,
    isFullScreen: Bool = false,
    isTransitioningFullScreen: Bool = false,
    isPointerInsideVideo: Bool = true,
    isTopmostWindowUnderPointer: Bool = true,
    isMouseButtonPressed: Bool = false,
    isMenuTracking: Bool = false,
    hasAttachedSheetOrPopover: Bool = false,
    isScrubbing: Bool = false,
    isVoiceOverEnabled: Bool = false
) -> PlaybackControlsAutoHidePolicy.Context {
    PlaybackControlsAutoHidePolicy.Context(
        isPlaying: isPlaying,
        isApplicationActive: isApplicationActive,
        isWindowKey: isWindowKey,
        isFullScreen: isFullScreen,
        isTransitioningFullScreen: isTransitioningFullScreen,
        isPointerInsideVideo: isPointerInsideVideo,
        isTopmostWindowUnderPointer: isTopmostWindowUnderPointer,
        isMouseButtonPressed: isMouseButtonPressed,
        isMenuTracking: isMenuTracking,
        hasAttachedSheetOrPopover: hasAttachedSheetOrPopover,
        isScrubbing: isScrubbing,
        isVoiceOverEnabled: isVoiceOverEnabled
    )
}

@Test func playbackAutoHideHidesControlsAndCursorWhenStationaryInsideVideo() {
    #expect(
        PlaybackControlsAutoHidePolicy.idleAction(for: playingVideoContext(isFullScreen: false))
            == .hideControlsAndCursor
    )
    #expect(
        PlaybackControlsAutoHidePolicy.idleAction(for: playingVideoContext(isFullScreen: true))
            == .hideControlsAndCursor
    )
}

@Test func playbackAutoHideOnlyHidesControlsWhenPointerLeavesWindowedVideo() {
    let outsideWindowed = playingVideoContext(
        isFullScreen: false,
        isPointerInsideVideo: false,
        isTopmostWindowUnderPointer: false
    )
    #expect(PlaybackControlsAutoHidePolicy.idleAction(for: outsideWindowed) == .hideControlsOnly)

    let coveredByOtherWindow = playingVideoContext(
        isFullScreen: false,
        isPointerInsideVideo: true,
        isTopmostWindowUnderPointer: false
    )
    #expect(PlaybackControlsAutoHidePolicy.idleAction(for: coveredByOtherWindow) == .none)

    let coveredInFullScreen = playingVideoContext(
        isFullScreen: true,
        isPointerInsideVideo: true,
        isTopmostWindowUnderPointer: false
    )
    #expect(PlaybackControlsAutoHidePolicy.idleAction(for: coveredInFullScreen) == .none)
}

@Test func playbackAutoHideRespectsPauseInteractionAndAccessibilityGuards() {
    #expect(
        PlaybackControlsAutoHidePolicy.idleAction(for: playingVideoContext(isPlaying: false))
            == .none
    )
    #expect(
        PlaybackControlsAutoHidePolicy.idleAction(for: playingVideoContext(isApplicationActive: false))
            == .none
    )
    #expect(
        PlaybackControlsAutoHidePolicy.idleAction(for: playingVideoContext(isWindowKey: false))
            == .none
    )
    #expect(
        PlaybackControlsAutoHidePolicy.idleAction(for: playingVideoContext(isTransitioningFullScreen: true))
            == .none
    )
    #expect(
        PlaybackControlsAutoHidePolicy.idleAction(for: playingVideoContext(isMouseButtonPressed: true))
            == .none
    )
    #expect(
        PlaybackControlsAutoHidePolicy.idleAction(for: playingVideoContext(isMenuTracking: true))
            == .none
    )
    #expect(
        PlaybackControlsAutoHidePolicy.idleAction(for: playingVideoContext(hasAttachedSheetOrPopover: true))
            == .none
    )
    #expect(
        PlaybackControlsAutoHidePolicy.idleAction(for: playingVideoContext(isScrubbing: true))
            == .none
    )
    #expect(
        PlaybackControlsAutoHidePolicy.idleAction(for: playingVideoContext(isVoiceOverEnabled: true))
            == .none
    )
}

@Test func playbackAutoHideFiltersZeroDeltaJitterWhileWakingOnTinyMovementWhenHidden() {
    let origin = CGPoint(x: 320, y: 240)

    #expect(
        PlaybackControlsAutoHidePolicy.shouldTreatAsPointerMovement(
            from: nil,
            to: origin,
            delta: .zero,
            isCurrentlyHidden: false
        )
    )
    #expect(
        !PlaybackControlsAutoHidePolicy.shouldTreatAsPointerMovement(
            from: origin,
            to: origin,
            delta: .zero,
            isCurrentlyHidden: false
        )
    )
    #expect(
        !PlaybackControlsAutoHidePolicy.shouldTreatAsPointerMovement(
            from: origin,
            to: CGPoint(x: 320.2, y: 240.1),
            delta: CGVector(dx: 0.2, dy: 0.1),
            isCurrentlyHidden: false
        )
    )
    #expect(
        PlaybackControlsAutoHidePolicy.shouldTreatAsPointerMovement(
            from: origin,
            to: CGPoint(x: 321.0, y: 240.0),
            delta: CGVector(dx: 1.0, dy: 0),
            isCurrentlyHidden: false
        )
    )
    #expect(
        PlaybackControlsAutoHidePolicy.shouldTreatAsPointerMovement(
            from: origin,
            to: CGPoint(x: 320.1, y: 240.0),
            delta: CGVector(dx: 0.1, dy: 0),
            isCurrentlyHidden: true
        )
    )
    #expect(
        !PlaybackControlsAutoHidePolicy.shouldTreatAsPointerMovement(
            from: origin,
            to: origin,
            delta: .zero,
            isCurrentlyHidden: true
        )
    )
}

@Test @MainActor func avPlayerViewControlsBridgeClearsStuckHoverAndHidesFloatingControls() async throws {
    _ = NSApplication.shared

    let window = NSWindow(
        contentRect: NSRect(x: 100, y: 100, width: 840, height: 472),
        styleMask: [.titled, .closable, .resizable],
        backing: .buffered,
        defer: false
    )
    window.isReleasedWhenClosed = false
    defer { window.close() }

    let playerView = AVPlayerView(frame: NSRect(x: 0, y: 0, width: 840, height: 472))
    playerView.controlsStyle = .floating
    playerView.showsFullScreenToggleButton = true
    playerView.player = AVPlayer()
    window.contentView = playerView
    window.orderBack(nil)

    try await Task.sleep(for: .milliseconds(200))

    let contentView = try #require(AVPlayerViewControlsBridge.activeContentView(for: playerView))

    // 触发浮层控件显示
    let showSelector = NSSelectorFromString("_showControlsWithTrigger:")
    guard contentView.responds(to: showSelector),
          let showMethod = class_getInstanceMethod(type(of: contentView), showSelector)
    else {
        Issue.record("AVDesktopPlayerViewContentView 不再支持 _showControlsWithTrigger:")
        return
    }
    typealias ShowFn = @convention(c) (AnyObject, Selector, Int) -> Void
    unsafeBitCast(method_getImplementation(showMethod), to: ShowFn.self)(contentView, showSelector, 3)

    try await Task.sleep(for: .milliseconds(350))

    let controlsContainer = try #require(
        contentView.value(forKey: "controlsContainerViewController") as? NSViewController
    )
    let controlsVCBefore = contentView.value(forKey: "controlsViewController") as? NSViewController
    #expect(controlsContainer.view.alphaValue == 1.0)

    // 模拟 AVKit updateTrackingAreas 缺陷：_mouseIsOverControlsView 卡在 true
    let hoverIvar = try #require(class_getInstanceVariable(type(of: contentView), "_mouseIsOverControlsView"))
    let hoverPtr = Unmanaged.passUnretained(contentView).toOpaque().advanced(by: ivar_getOffset(hoverIvar))
    hoverPtr.storeBytes(of: UInt8(1), as: UInt8.self)

    // 1. 指针不在控件矩形内时，repairStaleControlsHoverIfNeeded 应立即清除陈旧的 hover 状态
    let farOutsidePoint = NSPoint(x: window.frame.minX + 10, y: window.frame.maxY - 10)
    AVPlayerViewControlsBridge.repairStaleControlsHoverIfNeeded(
        for: playerView,
        screenPoint: farOutsidePoint
    )
    #expect(hoverPtr.load(as: UInt8.self) == 0)

    // 2. 再次置为 true 并验证 hideControlsNatively 能清除状态、原生淡出隐藏且保留同一 controlsViewController
    hoverPtr.storeBytes(of: UInt8(1), as: UInt8.self)
    let didHide = AVPlayerViewControlsBridge.hideControlsNatively(for: playerView, hidePointer: false)
    #expect(didHide)

    try await Task.sleep(for: .milliseconds(450))

    #expect(hoverPtr.load(as: UInt8.self) == 0)
    #expect(controlsContainer.view.alphaValue == 0.0)
    let controlsVCAfter = contentView.value(forKey: "controlsViewController") as? NSViewController
    #expect(controlsVCBefore === controlsVCAfter)
}
