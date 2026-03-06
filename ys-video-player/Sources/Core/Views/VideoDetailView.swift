import AVFoundation
import AVKit
import AppKit
import OSLog
import SwiftUI

private let logger = Logger(subsystem: "io.teyvat.ys-video-player", category: "VideoDetail")

/// NSViewRepresentable 包裹 AVPlayerView，规避 SPM 构建下 SwiftUI VideoPlayer
/// 运行时 demangling 失败 (So12AVPlayerViewC) 的崩溃问题
private struct AVPlayerViewRepresentable: NSViewRepresentable {
    let player: AVPlayer

    func makeNSView(context: Context) -> AVPlayerView {
        let view = AVPlayerView()
        view.player = player
        view.controlsStyle = .inline
        return view
    }

    func updateNSView(_ nsView: AVPlayerView, context: Context) {
        nsView.player = player
    }
}

public struct VideoDetailView: View {
    let article: Article

    private enum PlayerState {
        case loading
        case ready
        case failed(String)
    }

    @State private var player: AVPlayer?
    @State private var playerState: PlayerState = .loading

    public init(article: Article) {
        self.article = article
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                // 视频播放器区域
                ZStack {
                    RoundedRectangle(cornerRadius: 12)
                        .fill(Color.black)

                    switch playerState {
                    case .loading:
                        ProgressView()
                            .colorScheme(.dark)

                    case .ready:
                        if let player {
                            AVPlayerViewRepresentable(player: player)
                                .clipShape(RoundedRectangle(cornerRadius: 12))
                        }

                    case .failed(let message):
                        VStack(spacing: 12) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .font(.largeTitle)
                                .foregroundStyle(.yellow)
                            Text("视频加载失败")
                                .foregroundStyle(.white)
                                .font(.headline)
                            Text(message)
                                .foregroundStyle(.white.opacity(0.7))
                                .font(.caption)
                                .multilineTextAlignment(.center)
                                .padding(.horizontal, 24)
                            Button("在浏览器中播放") {
                                if let url = URL(string: article.articleUrl) {
                                    NSWorkspace.shared.open(url)
                                }
                            }
                            .buttonStyle(.borderedProminent)
                            .padding(.top, 4)
                        }
                    }
                }
                .aspectRatio(16.0 / 9.0, contentMode: .fit)

                // 发布时间
                Label(formatDate(article.publishTime), systemImage: "calendar")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)

                // 介绍文案
                if !article.articleDescription.isEmpty {
                    Text(article.articleDescription)
                        .font(.body)
                }

                Spacer(minLength: 0)
            }
            .padding()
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
        .task {
            await setupPlayer()
        }
        .onDisappear {
            player?.pause()
            player = nil
        }
    }

    /// 创建 AVPlayer 并立即交给 AVPlayerView 显示（含原生缓冲进度 UI）
    /// 后台持续观察错误状态，状态可见于 `log stream`
    private func setupPlayer() async {
        guard let url = URL(string: article.videoUrl), !article.videoUrl.isEmpty else {
            logger.error("无效的视频 URL: \(article.videoUrl, privacy: .public)")
            playerState = .failed("无效的视频 URL")
            return
        }

        logger.info("开始加载视频: \(url.absoluteString, privacy: .public)")

        let item = AVPlayerItem(url: url)
        let newPlayer = AVPlayer(playerItem: item)
        player = newPlayer

        // 立即进入 ready 状态，让原生 AVPlayerView 接管加载/缓冲进度显示
        // 避免竞态：在 for-await 订阅建立前 readyToPlay 已分发 → 永久转圈
        playerState = .ready

        // 后台观察错误（readyToPlay 返回；failed 切换到错误 UI）
        for await status in item.publisher(for: \.status).values {
            switch status {
            case .readyToPlay:
                logger.info("视频就绪: \(url.absoluteString, privacy: .public)")
                return
            case .failed:
                let msg = item.error?.localizedDescription ?? "未知错误"
                logger.error(
                    "视频加载失败: \(msg, privacy: .public) | \(url.absoluteString, privacy: .public)")
                playerState = .failed(msg)
                return
            case .unknown:
                continue
            @unknown default:
                continue
            }
        }
    }

    private func formatDate(_ raw: String) -> String {
        if let spaceIndex = raw.firstIndex(of: " ") {
            return String(raw[raw.startIndex..<spaceIndex])
        }
        return raw
    }
}
