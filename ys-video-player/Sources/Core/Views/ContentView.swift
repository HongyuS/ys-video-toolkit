import SwiftUI

public struct ContentView: View {
    @State private var store = VideoStore()

    public init() {}

    public var body: some View {
        Group {
            switch store.state {
            case .loading:
                VStack(spacing: 16) {
                    ProgressView()
                        .scaleEffect(1.5)
                    Text("正在获取视频数据…")
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            case .empty:
                ContentUnavailableView(
                    "暂无视频",
                    systemImage: "video.slash",
                    description: Text("点击右上角刷新按钮获取最新视频")
                )

            case .loaded:
                GeometryReader { geometry in
                    let columnCount = max(2, Int(geometry.size.width / 320))
                    ScrollView {
                        WaterfallGrid(
                            data: store.articles,
                            columns: columnCount,
                            spacing: 16
                        ) { article in
                            NavigationLink(value: article) {
                                VideoCardView(article: article)
                            }
                            .buttonStyle(.plain)
                        }
                        .padding()
                    }
                }

            case .error(let message):
                ContentUnavailableView {
                    Label("加载失败", systemImage: "exclamationmark.triangle")
                } description: {
                    Text(message)
                } actions: {
                    Button("重试") {
                        Task { await store.initialLoad() }
                    }
                }
            }
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    Task { await store.refresh() }
                } label: {
                    Label("刷新", systemImage: "arrow.clockwise")
                }
                .disabled(store.isRefreshing || store.state == .loading)
                .keyboardShortcut("r", modifiers: .command)
            }
        }
        .navigationDestination(for: Article.self) { article in
            VideoDetailView(article: article)
        }
        .navigationTitle("天空岛档案")
        .task {
            await store.initialLoad()
        }
    }
}

extension VideoStore.State {
    fileprivate static func == (lhs: Self, rhs: Self) -> Bool {
        switch (lhs, rhs) {
        case (.loading, .loading), (.loaded, .loaded), (.empty, .empty):
            true
        case (.error(let a), .error(let b)):
            a == b
        default:
            false
        }
    }
}
