import AppKit
import SwiftUI

/// 主标签页枚举
enum AppTab: String, CaseIterable {
    case timeline = "时间线"
    case allVideos = "全部视频"
    case cutscene = "过场动画"
    case character = "角色视频"
    case versionPreview = "版本预告"
    case behindTheScenes = "制作幕后"
    case music = "音乐视频"
    
    var systemImage: String {
        switch self {
        case .timeline: "calendar.day.timeline.left"
        case .allVideos: "grid"
        case .cutscene: VideoCategory.cutscene.systemImage
        case .character: VideoCategory.character.systemImage
        case .versionPreview: VideoCategory.versionPreview.systemImage
        case .behindTheScenes: VideoCategory.behindTheScenes.systemImage
        case .music: VideoCategory.music.systemImage
        }
    }
}

enum WaterfallGridLayout {
    static let targetCardWidth: CGFloat = 320
    static let minColumns = 2
    static let maxColumns = 8
    static let maxMeasuredWidth = targetCardWidth * CGFloat(maxColumns)
    
    static func clampedWidth(for availableWidth: CGFloat) -> CGFloat {
        guard availableWidth.isFinite, availableWidth > 0 else {
            return targetCardWidth * CGFloat(minColumns)
        }
        
        return min(
            max(availableWidth, targetCardWidth * CGFloat(minColumns)),
            maxMeasuredWidth
        )
    }
    
    static func columnCount(for availableWidth: CGFloat) -> Int {
        let width = clampedWidth(for: availableWidth)
        return min(maxColumns, max(minColumns, Int(width / targetCardWidth)))
    }
}

public struct ContentView: View {
    @State private var store = VideoStore()
    @State private var selectedTab: AppTab = .timeline
    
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
                tabContent
                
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
            ToolbarItem(id: "refresh", placement: .automatic) {
                Button {
                    Task { await store.refresh() }
                } label: {
                    Label("刷新", systemImage: "arrow.clockwise")
                }
                .disabled(store.isRefreshing || store.state == .loading)
                .keyboardShortcut("r", modifiers: .command)
            }
            
            ToolbarSpacer(.fixed, placement: .automatic)
            
            ToolbarItem(id: "search", placement: .automatic) {
                ToolbarSearchField(
                    text: $store.searchText,
                    placeholder: "搜索视频",
                    width: 200
                )
                .accessibilityLabel("搜索视频")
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
    
    /// 标签页内容
    @ViewBuilder
    private var tabContent: some View {
        TabView(selection: $selectedTab) {
            Tab("时间线", systemImage: AppTab.timeline.systemImage, value: AppTab.timeline) {
                TimelineView(groupedArticles: store.groupedArticles)
            }
            
            Tab("全部视频", systemImage: AppTab.allVideos.systemImage, value: AppTab.allVideos) {
                allVideosView
            }
            
            Tab("过场动画", systemImage: AppTab.cutscene.systemImage, value: AppTab.cutscene) {
                FilteredVideoListView(articles: store.filteredArticles(for: .cutscene))
            }
            
            Tab("角色视频", systemImage: AppTab.character.systemImage, value: AppTab.character) {
                FilteredVideoListView(articles: store.filteredArticles(for: .character))
            }
            
            Tab(
                "版本预告", systemImage: AppTab.versionPreview.systemImage, value: AppTab.versionPreview
            ) {
                FilteredVideoListView(articles: store.filteredArticles(for: .versionPreview))
            }
            
            Tab(
                "制作幕后", systemImage: AppTab.behindTheScenes.systemImage,
                value: AppTab.behindTheScenes
            ) {
                FilteredVideoListView(articles: store.filteredArticles(for: .behindTheScenes))
            }
            
            Tab("音乐视频", systemImage: AppTab.music.systemImage, value: AppTab.music) {
                FilteredVideoListView(articles: store.filteredArticles(for: .music))
            }
        }
    }
    
    // MARK: - 全部视频
    
    private var allVideosView: some View {
        GeometryReader { geometry in
            let availableWidth = WaterfallGridLayout.clampedWidth(for: geometry.size.width)
            let columnCount = WaterfallGridLayout.columnCount(for: geometry.size.width)
            
            ScrollView {
                WaterfallGrid(
                    data: store.searchFilteredArticles,
                    columns: columnCount,
                    spacing: 16
                ) { article in
                    NavigationLink(value: article) {
                        VideoCardView(article: article)
                    }
                    .buttonStyle(.plain)
                }
                .frame(maxWidth: availableWidth, alignment: .topLeading)
                .padding()
            }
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

private struct ToolbarSearchField: NSViewRepresentable {
    @Binding var text: String
    
    let placeholder: String
    let width: CGFloat
    
    func makeCoordinator() -> Coordinator {
        Coordinator(text: $text)
    }
    
    func makeNSView(context: Context) -> NSSearchField {
        let searchField = NSSearchField()
        searchField.delegate = context.coordinator
        searchField.placeholderString = placeholder
        searchField.stringValue = text
        searchField.sendsSearchStringImmediately = true
        searchField.setContentHuggingPriority(.required, for: .horizontal)
        searchField.setContentCompressionResistancePriority(.required, for: .horizontal)
        
        let widthConstraint = searchField.widthAnchor.constraint(equalToConstant: width)
        widthConstraint.isActive = true
        context.coordinator.widthConstraint = widthConstraint
        
        return searchField
    }
    
    func updateNSView(_ nsView: NSSearchField, context: Context) {
        if nsView.stringValue != text {
            nsView.stringValue = text
        }
        
        if nsView.placeholderString != placeholder {
            nsView.placeholderString = placeholder
        }
        
        context.coordinator.widthConstraint?.constant = width
    }
    
    final class Coordinator: NSObject, NSSearchFieldDelegate {
        @Binding var text: String
        var widthConstraint: NSLayoutConstraint?
        
        init(text: Binding<String>) {
            _text = text
        }
        
        func controlTextDidChange(_ notification: Notification) {
            guard let searchField = notification.object as? NSSearchField else {
                return
            }
            
            text = searchField.stringValue
        }
    }
}
