@preconcurrency import AVFoundation
import AVKit
import AppKit
import Foundation
import OSLog
import SwiftUI

private let logger = Logger(subsystem: "io.teyvat.ys-video-player", category: "VideoDetail")

enum VideoDetailLayout {
    static let defaultVideoAspectRatio: CGFloat = 16.0 / 9.0
    static let minimumContentWidth: CGFloat = 480
    static let preferredContentWidth: CGFloat = 840
    static let maximumContentWidth: CGFloat = 960
    static let outerPadding: CGFloat = 16
    static let videoCornerRadius: CGFloat = 12
    static let minimumVideoAspectRatio: CGFloat = 9.0 / 16.0
    static let maximumVideoAspectRatio: CGFloat = 16.0 / 9.0
    static let maximumVideoHeight: CGFloat = 760
    static let maximumVideoHeightFraction: CGFloat = 0.9
    static let infoSectionPadding: CGFloat = 18
    static let cvCardMinimumWidth: CGFloat = 228
    static let cvGridSpacing: CGFloat = 12
    static let maximumCVColumns = 3
    
    static func contentWidth(for availableWidth: CGFloat) -> CGFloat {
        guard availableWidth.isFinite, availableWidth > 0 else {
            return preferredContentWidth
        }
        
        let paddedWidth = availableWidth - outerPadding * 2
        return min(max(paddedWidth, minimumContentWidth), maximumContentWidth)
    }
    
    static func sanitizedVideoAspectRatio(_ aspectRatio: CGFloat?) -> CGFloat {
        guard let aspectRatio, aspectRatio.isFinite, aspectRatio > 0 else {
            return defaultVideoAspectRatio
        }
        
        return aspectRatio
    }
    
    static func displayedVideoAspectRatio(_ aspectRatio: CGFloat?) -> CGFloat {
        min(
            maximumVideoAspectRatio,
            max(minimumVideoAspectRatio, sanitizedVideoAspectRatio(aspectRatio))
        )
    }
    
    static func videoHeight(for contentWidth: CGFloat, aspectRatio: CGFloat?) -> CGFloat {
        let resolvedContentWidth = if contentWidth.isFinite, contentWidth > 0 {
            contentWidth
        } else {
            preferredContentWidth
        }
        
        return resolvedContentWidth / displayedVideoAspectRatio(aspectRatio)
    }
    
    static func videoFrame(
        for contentWidth: CGFloat,
        availableHeight: CGFloat,
        aspectRatio: CGFloat?
    ) -> CGSize {
        let resolvedContentWidth = if contentWidth.isFinite, contentWidth > 0 {
            contentWidth
        } else {
            preferredContentWidth
        }
        
        let resolvedAspectRatio = displayedVideoAspectRatio(aspectRatio)
        let naturalHeight = videoHeight(for: resolvedContentWidth, aspectRatio: aspectRatio)
        let resolvedHeight = min(naturalHeight, videoHeightCap(for: availableHeight))
        let resolvedWidth = min(resolvedContentWidth, resolvedHeight * resolvedAspectRatio)
        
        return CGSize(width: resolvedWidth, height: resolvedHeight)
    }
    
    static func videoHeightCap(for availableHeight: CGFloat) -> CGFloat {
        guard availableHeight.isFinite, availableHeight > 0 else {
            return maximumVideoHeight
        }
        
        return min(maximumVideoHeight, availableHeight * maximumVideoHeightFraction)
    }
    
    static func aspectRatio(for size: CGSize) -> CGFloat? {
        let width = abs(size.width)
        let height = abs(size.height)
        guard width.isFinite, height.isFinite, width > 0, height > 0 else {
            return nil
        }
        
        return width / height
    }
    
    static func gridAvailableWidth(for contentWidth: CGFloat) -> CGFloat {
        guard contentWidth.isFinite, contentWidth > 0 else {
            return cvCardMinimumWidth
        }
        
        return max(contentWidth - infoSectionPadding * 2, cvCardMinimumWidth)
    }
    
    static func cvColumnCount(for contentWidth: CGFloat) -> Int {
        let availableWidth = gridAvailableWidth(for: contentWidth)
        let rawColumnCount = Int((availableWidth + cvGridSpacing) / (cvCardMinimumWidth + cvGridSpacing))
        return min(maximumCVColumns, max(1, rawColumnCount))
    }
    
    static func cvColumns(for contentWidth: CGFloat) -> [GridItem] {
        Array(
            repeating: GridItem(
                .flexible(minimum: cvCardMinimumWidth),
                spacing: cvGridSpacing,
                alignment: .top
            ),
            count: cvColumnCount(for: contentWidth)
        )
    }
}

/// NSViewRepresentable 包裹 AVPlayerView，规避 SPM 构建下 SwiftUI VideoPlayer
/// 运行时 demangling 失败 (So12AVPlayerViewC) 的崩溃问题
private struct AVPlayerViewRepresentable: NSViewRepresentable {
    let player: AVPlayer
    
    func makeCoordinator() -> Coordinator {
        Coordinator()
    }
    
    func makeNSView(context: Context) -> AVPlayerView {
        let view = AVPlayerView()
        view.controlsStyle = .floating
        view.videoGravity = .resizeAspect
        view.showsFullScreenToggleButton = true
        view.player = player
        view.delegate = context.coordinator
        context.coordinator.autoHideController.attach(playerView: view, player: player)
        return view
    }
    
    func updateNSView(_ nsView: AVPlayerView, context: Context) {
        if nsView.player !== player {
            nsView.player = player
        }
        if nsView.videoGravity != .resizeAspect {
            nsView.videoGravity = .resizeAspect
        }
        if !nsView.showsFullScreenToggleButton {
            nsView.showsFullScreenToggleButton = true
        }
        if nsView.delegate !== context.coordinator {
            nsView.delegate = context.coordinator
        }
        context.coordinator.autoHideController.attach(playerView: nsView, player: player)
    }
    
    static func dismantleNSView(_ nsView: AVPlayerView, coordinator: Coordinator) {
        coordinator.autoHideController.teardown()
        nsView.delegate = nil
    }
    
    @MainActor
    final class Coordinator: NSObject, AVPlayerViewDelegate {
        let autoHideController = PlaybackControlsAutoHideController()
        
        nonisolated func playerViewWillEnterFullScreen(_ playerView: AVPlayerView) {
            MainActor.assumeIsolated {
                autoHideController.willEnterFullScreen()
            }
        }
        
        nonisolated func playerViewDidEnterFullScreen(_ playerView: AVPlayerView) {
            MainActor.assumeIsolated {
                autoHideController.didEnterFullScreen()
            }
        }
        
        nonisolated func playerViewWillExitFullScreen(_ playerView: AVPlayerView) {
            MainActor.assumeIsolated {
                autoHideController.willExitFullScreen()
            }
        }
        
        nonisolated func playerViewDidExitFullScreen(_ playerView: AVPlayerView) {
            MainActor.assumeIsolated {
                autoHideController.didExitFullScreen()
            }
        }
        
        nonisolated func playerView(
            _ playerView: AVPlayerView,
            restoreUserInterfaceForFullScreenExitWithCompletionHandler completionHandler: @escaping @Sendable (Bool) -> Void
        ) {
            completionHandler(true)
        }
    }
}

@MainActor
private final class VideoPlaybackController: ObservableObject {
    enum Phase: Equatable {
        case idle
        case preparing
        case ready
        case failed(String)
    }
    
    @Published var player: AVPlayer?
    @Published var phase: Phase = .idle
    @Published var isDisplayingPlayer = false
    @Published var isBuffering = false
    @Published var showSlowLoadingHint = false
    @Published private(set) var videoAspectRatio: CGFloat?
    
    private var itemObservations: [NSKeyValueObservation] = []
    private var playerObservations: [NSKeyValueObservation] = []
    private var notificationTokens: [NSObjectProtocol] = []
    private var timeoutTask: Task<Void, Never>?
    private var currentURL: URL?
    private var retryCount = 0
    private var shouldResumeAfterBuffering = false
    private let maxRetryCount = 1
    
    func startPlayback(for article: Article) {
        guard phase != .preparing else { return }
        guard let url = URL(string: article.videoUrl), !article.videoUrl.isEmpty else {
            logger.error("无效的视频 URL: \(article.videoUrl, privacy: .public)")
            phase = .failed("无效的视频地址")
            return
        }
        
        preparePlayer(url: url, autoRetry: true)
    }
    
    func retryPlayback(for article: Article) {
        cleanupPlayer(resetRetryCount: true)
        phase = .idle
        startPlayback(for: article)
    }
    
    func preloadVideoAspectRatio(for article: Article) async {
        videoAspectRatio = nil
        
        guard let url = URL(string: article.videoUrl), !article.videoUrl.isEmpty else {
            return
        }
        
        do {
            guard let aspectRatio = try await Self.loadVideoAspectRatio(from: url) else { return }
            applyVideoAspectRatio(aspectRatio)
        } catch is CancellationError {
            return
        } catch {
            logger.warning("解析视频宽高比失败: \(error.localizedDescription, privacy: .public)")
        }
    }
    
    func stopPlayback() {
        cleanupPlayer(resetRetryCount: true)
        phase = .idle
        showSlowLoadingHint = false
        isDisplayingPlayer = false
        isBuffering = false
    }
    
    private func preparePlayer(url: URL, autoRetry: Bool) {
        cleanupPlayer(resetRetryCount: false)
        currentURL = url
        phase = .preparing
        isDisplayingPlayer = false
        isBuffering = false
        showSlowLoadingHint = false
        shouldResumeAfterBuffering = true
        
        logger.info("开始准备视频播放: \(url.absoluteString, privacy: .public)")
        
        let item = AVPlayerItem(url: url)
        item.preferredForwardBufferDuration = 5
        
        let newPlayer = AVPlayer(playerItem: item)
        newPlayer.automaticallyWaitsToMinimizeStalling = true
        player = newPlayer
        
        observe(item: item, player: newPlayer, autoRetry: autoRetry)
        scheduleSlowLoadingHint(url: url, autoRetry: autoRetry)
        
        newPlayer.play()
    }
    
    private func observe(item: AVPlayerItem, player: AVPlayer, autoRetry: Bool) {
        itemObservations = [
            item.observe(\.status, options: [.initial, .new]) { [weak self] item, _ in
                Task { @MainActor [weak self] in
                    self?.handleItemStatus(item.status, item: item, autoRetry: autoRetry)
                }
            },
            item.observe(\.presentationSize, options: [.initial, .new]) { [weak self] item, _ in
                Task { @MainActor [weak self] in
                    self?.handlePresentationSize(item.presentationSize)
                }
            },
            item.observe(\.isPlaybackBufferEmpty, options: [.new]) { [weak self] item, _ in
                guard let self else { return }
                Task { @MainActor in
                    if item.isPlaybackBufferEmpty, self.phase == .ready {
                        self.isBuffering = true
                        self.shouldResumeAfterBuffering = true
                    }
                }
            },
            item.observe(\.isPlaybackLikelyToKeepUp, options: [.new]) { [weak self] item, _ in
                guard let self else { return }
                Task { @MainActor in
                    if item.isPlaybackLikelyToKeepUp {
                        self.isBuffering = false
                        if self.phase == .ready, self.shouldResumeAfterBuffering {
                            self.player?.play()
                            self.shouldResumeAfterBuffering = false
                        }
                    }
                }
            },
        ]
        
        playerObservations = [
            player.observe(\.timeControlStatus, options: [.initial, .new]) {
                [weak self] player, _ in
                Task { @MainActor [weak self] in
                    self?.handleTimeControlStatus(player.timeControlStatus)
                }
            }
        ]
        
        notificationTokens = [
            NotificationCenter.default.addObserver(
                forName: .AVPlayerItemFailedToPlayToEndTime,
                object: item,
                queue: .main
            ) { [weak self] notification in
                let error =
                notification.userInfo?[AVPlayerItemFailedToPlayToEndTimeErrorKey] as? NSError
                let message = error?.localizedDescription ?? "播放过程中断。"
                Task { @MainActor [weak self] in
                    self?.handleFailure(message: message, autoRetry: autoRetry)
                }
            },
            NotificationCenter.default.addObserver(
                forName: .AVPlayerItemPlaybackStalled,
                object: item,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let self, self.phase == .ready else { return }
                    self.isBuffering = true
                    self.shouldResumeAfterBuffering = true
                    self.player?.play()
                }
            },
        ]
    }
    
    private func handleItemStatus(
        _ status: AVPlayerItem.Status, item: AVPlayerItem, autoRetry: Bool
    ) {
        switch status {
        case .readyToPlay:
            timeoutTask?.cancel()
            phase = .ready
            isDisplayingPlayer = true
            isBuffering = false
            showSlowLoadingHint = false
            retryCount = 0
            shouldResumeAfterBuffering = false
            logger.info("视频已就绪，开始播放")
            player?.play()
            
        case .failed:
            let message = item.error?.localizedDescription ?? "视频加载失败。"
            handleFailure(message: message, autoRetry: autoRetry)
            
        case .unknown:
            break
            
        @unknown default:
            break
        }
    }
    
    private func handleTimeControlStatus(_ status: AVPlayer.TimeControlStatus) {
        switch status {
        case .paused:
            if phase == .ready {
                isBuffering = false
            }
            
        case .waitingToPlayAtSpecifiedRate:
            if phase == .ready {
                isBuffering = true
                shouldResumeAfterBuffering = true
            }
            
        case .playing:
            if phase == .ready {
                isBuffering = false
                shouldResumeAfterBuffering = false
            }
            
        @unknown default:
            break
        }
    }
    
    private func handlePresentationSize(_ size: CGSize) {
        guard let aspectRatio = VideoDetailLayout.aspectRatio(for: size) else { return }
        applyVideoAspectRatio(aspectRatio)
    }
    
    private func scheduleSlowLoadingHint(url: URL, autoRetry: Bool) {
        timeoutTask?.cancel()
        timeoutTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 8_000_000_000)
            guard let self, !Task.isCancelled else { return }
            await MainActor.run {
                guard self.phase == .preparing else { return }
                self.showSlowLoadingHint = true
                logger.info("视频加载较慢: \(url.absoluteString, privacy: .public)")
                
                if autoRetry, self.retryCount < self.maxRetryCount {
                    self.retryCount += 1
                    self.preparePlayer(url: url, autoRetry: false)
                }
            }
        }
    }
    
    private func handleFailure(message: String, autoRetry: Bool) {
        logger.error("视频播放失败: \(message, privacy: .public)")
        timeoutTask?.cancel()
        
        if autoRetry, let url = currentURL, retryCount < maxRetryCount {
            retryCount += 1
            preparePlayer(url: url, autoRetry: false)
            return
        }
        
        phase = .failed(message)
        isDisplayingPlayer = false
        isBuffering = false
        showSlowLoadingHint = false
        shouldResumeAfterBuffering = false
    }
    
    private func applyVideoAspectRatio(_ aspectRatio: CGFloat) {
        let sanitizedAspectRatio = VideoDetailLayout.sanitizedVideoAspectRatio(aspectRatio)
        if let currentAspectRatio = videoAspectRatio,
           abs(currentAspectRatio - sanitizedAspectRatio) <= 0.0001
        {
            return
        }
        videoAspectRatio = sanitizedAspectRatio
    }
    
    nonisolated private static func loadVideoAspectRatio(from url: URL) async throws -> CGFloat? {
        let asset = AVURLAsset(url: url)
        guard let videoTrack = try await asset.loadTracks(withMediaType: .video).first else {
            return nil
        }
        
        let naturalSize = try await videoTrack.load(.naturalSize)
        let preferredTransform = try await videoTrack.load(.preferredTransform)
        let displaySize = naturalSize.applying(preferredTransform)
        return VideoDetailLayout.aspectRatio(for: displaySize)
    }
    
    private func cleanupPlayer(resetRetryCount: Bool) {
        timeoutTask?.cancel()
        timeoutTask = nil
        
        for token in notificationTokens {
            NotificationCenter.default.removeObserver(token)
        }
        notificationTokens.removeAll()
        itemObservations.removeAll()
        playerObservations.removeAll()
        
        player?.pause()
        player?.replaceCurrentItem(with: nil)
        player = nil
        currentURL = nil
        shouldResumeAfterBuffering = false
        
        if resetRetryCount {
            retryCount = 0
        }
    }
}

public struct VideoDetailView: View {
    let article: Article
    
    @StateObject private var playbackController = VideoPlaybackController()
    @State private var coverAspectRatio: CGFloat?
    
    public init(article: Article) {
        self.article = article
    }
    
    public var body: some View {
        let descriptionContent = article.parsedDescriptionContent
        
        GeometryReader { geometry in
            let contentWidth = VideoDetailLayout.contentWidth(for: geometry.size.width)
            let cvColumns = VideoDetailLayout.cvColumns(for: contentWidth)
            let layoutAspectRatio = playbackController.videoAspectRatio ?? coverAspectRatio
            let videoFrame = VideoDetailLayout.videoFrame(
                for: contentWidth,
                availableHeight: geometry.size.height,
                aspectRatio: layoutAspectRatio
            )
            let videoShape = RoundedRectangle(
                cornerRadius: VideoDetailLayout.videoCornerRadius,
                style: .continuous
            )
            
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    ZStack {
                        Color.black.opacity(0.92)
                        
                        CachedAsyncImage(
                            url: article.videoCover,
                            preferredName: article.title,
                            publishedAt: article.publishTime,
                            maxPixelSize: 1600,
                            contentMode: .fit
                        )
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .overlay {
                            LinearGradient(
                                colors: [Color.black.opacity(0.15), Color.black.opacity(0.55)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        }
                        
                        if playbackController.isDisplayingPlayer,
                           let player = playbackController.player
                        {
                            AVPlayerViewRepresentable(player: player)
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                        }
                        
                        overlayView
                            .padding(24)
                    }
                    .frame(width: videoFrame.width, height: videoFrame.height)
                    .compositingGroup()
                    .clipShape(videoShape)
                    .frame(maxWidth: .infinity, alignment: .center)
                    
                    Label(formatDate(article.publishTime), systemImage: "calendar")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    
                    if !descriptionContent.summaryParagraphs.isEmpty {
                        infoSection(title: "简介", systemImage: "text.alignleft") {
                            VStack(alignment: .leading, spacing: 10) {
                                ForEach(
                                    Array(descriptionContent.summaryParagraphs.enumerated()),
                                    id: \.offset
                                ) { _, paragraph in
                                    Text(paragraph)
                                        .font(.body)
                                        .foregroundStyle(.primary)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                        }
                    }
                    
                    if !descriptionContent.cvEntries.isEmpty {
                        infoSection(title: "配音阵容", systemImage: "music.mic") {
                            LazyVGrid(
                                columns: cvColumns,
                                alignment: .leading,
                                spacing: VideoDetailLayout.cvGridSpacing
                            ) {
                                ForEach(Array(descriptionContent.cvEntries.enumerated()), id: \.offset)
                                { _, entry in
                                    VStack(alignment: .leading, spacing: 6) {
                                        Text(entry.character)
                                            .font(.headline)
                                        Text(entry.actor)
                                            .font(.subheadline)
                                            .foregroundStyle(.secondary)
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(14)
                                    .background(
                                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                                            .fill(Color.secondary.opacity(0.08))
                                    )
                                }
                            }
                        }
                    }
                    
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: contentWidth, alignment: .leading)
                .padding(VideoDetailLayout.outerPadding)
                .frame(maxWidth: .infinity, alignment: .center)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .navigationTitle(article.title)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    if let url = URL(string: article.articleUrl) {
                        NSWorkspace.shared.open(url)
                    }
                } label: {
                    Label("在浏览器中打开", systemImage: "safari")
                }
            }
        }
        .task(id: article.videoUrl) {
            await playbackController.preloadVideoAspectRatio(for: article)
        }
        .task(id: article.videoCover) {
            await preloadCoverAspectRatio()
        }
        .onDisappear {
            playbackController.stopPlayback()
        }
    }
    
    private func preloadCoverAspectRatio() async {
        guard let urlString = article.videoCover, !urlString.isEmpty else {
            await MainActor.run {
                coverAspectRatio = nil
            }
            return
        }
        
        let image = await ImageCacheService.shared.image(
            for: urlString,
            preferredName: article.title,
            publishedAt: article.publishTime,
            maxPixelSize: 1200
        )
        let aspectRatio = image.flatMap { VideoDetailLayout.aspectRatio(for: $0.size) }
        
        await MainActor.run {
            coverAspectRatio = aspectRatio
        }
    }
    
    @ViewBuilder
    private var overlayView: some View {
        switch playbackController.phase {
        case .idle:
            Button {
                playbackController.startPlayback(for: article)
            } label: {
                Image(systemName: "play.circle.fill")
                    .font(.system(size: 68))
                    .foregroundStyle(Color.white)
                    .shadow(radius: 12)
            }
            .buttonStyle(.plain)
            
        case .preparing:
            loadingOverlay
            
        case .ready:
            if playbackController.isBuffering {
                loadingOverlay
            }
            
        case .failed(let message):
            failureOverlay(message: message)
        }
    }
    
    private var loadingOverlay: some View {
        ProgressView()
            .controlSize(.large)
            .tint(.white)
            .scaleEffect(1.2)
            .shadow(radius: 8)
    }
    
    private func failureOverlay(message: String) -> some View {
        VStack(spacing: 12) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 36))
                .foregroundStyle(Color.yellow)
                .shadow(radius: 8)
            
            Text(message)
                .font(.subheadline)
                .foregroundStyle(Color.white.opacity(0.82))
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: 280)
            
            Button {
                playbackController.retryPlayback(for: article)
            } label: {
                Image(systemName: "arrow.clockwise.circle.fill")
                    .font(.system(size: 36))
                    .foregroundStyle(Color.white)
                    .shadow(radius: 8)
            }
            .buttonStyle(.plain)
        }
    }
    
    private func infoSection<Content: View>(
        title: String,
        systemImage: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Label(title, systemImage: systemImage)
                .font(.headline)
            
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color.secondary.opacity(0.08))
        )
    }
    
    private func formatDate(_ raw: String) -> String {
        if let spaceIndex = raw.firstIndex(of: " ") {
            return String(raw[raw.startIndex..<spaceIndex])
        }
        return raw
    }
}
