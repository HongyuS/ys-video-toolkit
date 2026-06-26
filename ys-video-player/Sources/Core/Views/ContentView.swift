import AppKit
import SwiftUI

/// 主标签页枚举
enum AppTab: String, CaseIterable {
    case timeline = "时间线"
    case allVideos = "全部视频"
    case cutscene = "剧情动画"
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
    private let openArticle: (Article) -> Void
    
    public init(openArticle: @escaping (Article) -> Void = { _ in }) {
        self.openArticle = openArticle
    }
    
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
                ContentUnavailableView {
                    Label("暂无视频", systemImage: "video.slash")
                } description: {
                    Text("点击工具栏中的刷新按钮获取最新视频")
                } actions: {
                    Button("刷新") {
                        Task { await store.refresh() }
                    }
                    .disabled(store.isRefreshing || store.state == .loading)
                }
                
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
        .navigationDestination(for: Article.self) { article in
            VideoDetailView(article: article)
        }
        .navigationTitle("天空岛档案")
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
                    text: Binding(
                        get: { store.searchText },
                        set: { store.searchText = $0 }
                    ),
                    placeholder: "搜索",
                    width: 180
                )
                .accessibilityLabel("搜索")
            }
        }
        .task {
            await store.initialLoad()
        }
    }
    
    /// 标签页内容
    @ViewBuilder
    private var tabContent: some View {
        TabView(selection: $selectedTab) {
            Tab(AppTab.timeline.rawValue, systemImage: AppTab.timeline.systemImage, value: AppTab.timeline) {
                TimelineView(
                    groupedArticles: store.groupedArticles,
                    openArticle: openArticle
                )
            }
            
            Tab(AppTab.allVideos.rawValue, systemImage: AppTab.allVideos.systemImage, value: AppTab.allVideos) {
                allVideosView
            }
            
            Tab(AppTab.cutscene.rawValue, systemImage: AppTab.cutscene.systemImage, value: AppTab.cutscene) {
                FilteredVideoListView(articles: store.filteredArticles(for: .cutscene))
            }
            
            Tab(AppTab.character.rawValue, systemImage: AppTab.character.systemImage, value: AppTab.character) {
                FilteredVideoListView(articles: store.filteredArticles(for: .character))
            }
            
            Tab(AppTab.versionPreview.rawValue, systemImage: AppTab.versionPreview.systemImage, value: AppTab.versionPreview) {
                FilteredVideoListView(articles: store.filteredArticles(for: .versionPreview))
            }
            
            Tab(AppTab.behindTheScenes.rawValue, systemImage: AppTab.behindTheScenes.systemImage, value: AppTab.behindTheScenes) {
                FilteredVideoListView(articles: store.filteredArticles(for: .behindTheScenes))
            }
            
            Tab(AppTab.music.rawValue, systemImage: AppTab.music.systemImage, value: AppTab.music) {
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

@MainActor
private struct ToolbarSearchField: NSViewRepresentable {
    @Binding var text: String
    
    let placeholder: String
    let width: CGFloat
    
    func makeCoordinator() -> Coordinator {
        Coordinator(text: $text)
    }
    
    func makeNSView(context: Context) -> ToolbarSearchFieldContainer {
        let container = ToolbarSearchFieldContainer(preferredWidth: width)
        let searchField = container.searchField
        
        searchField.delegate = context.coordinator
        searchField.focusRingType = .default
        searchField.placeholderString = placeholder
        searchField.stringValue = text
        searchField.controlSize = .regular
        searchField.isBordered = true
        searchField.bezelStyle = .roundedBezel
        searchField.drawsBackground = true
        searchField.sendsSearchStringImmediately = true
        searchField.setContentHuggingPriority(.required, for: .horizontal)
        searchField.setContentCompressionResistancePriority(.required, for: .horizontal)
        
        if let cell = searchField.cell as? NSSearchFieldCell {
            cell.isScrollable = true
        }
        
        return container
    }
    
    func updateNSView(_ nsView: ToolbarSearchFieldContainer, context: Context) {
        let searchField = nsView.searchField
        
        if searchField.stringValue != text {
            searchField.stringValue = text
        }
        
        if searchField.placeholderString != placeholder {
            searchField.placeholderString = placeholder
        }
        
        nsView.preferredWidth = width
        nsView.updateLayoutMetrics()
    }
    
    @available(macOS 13.0, *)
    func sizeThatFits(
        _ proposal: ProposedViewSize,
        nsView: ToolbarSearchFieldContainer,
        context: Context
    ) -> CGSize? {
        nsView.preferredWidth = width
        return nsView.intrinsicContentSize
    }
    
    @MainActor
    final class Coordinator: NSObject, NSSearchFieldDelegate {
        @Binding var text: String
        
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

@MainActor
private final class ToolbarSearchFieldContainer: NSView {
    private enum Metrics {
        static let fieldHeightAdjustment: CGFloat = 0
    }
    
    let searchField = ToolbarSearchFieldControl(frame: .zero)
    private let fieldHeightConstraint: NSLayoutConstraint
    
    var preferredWidth: CGFloat {
        didSet {
            guard oldValue != preferredWidth else {
                return
            }
            
            invalidateIntrinsicContentSize()
        }
    }
    
    override var wantsDefaultClipping: Bool {
        false
    }
    
    init(preferredWidth: CGFloat) {
        self.preferredWidth = preferredWidth
        self.fieldHeightConstraint = searchField.heightAnchor.constraint(
            equalToConstant: searchField.fittingSize.height + Metrics.fieldHeightAdjustment
        )
        super.init(frame: .zero)
        
        translatesAutoresizingMaskIntoConstraints = false
        searchField.translatesAutoresizingMaskIntoConstraints = false
        addSubview(searchField)
        
        NSLayoutConstraint.activate([
            searchField.leadingAnchor.constraint(equalTo: leadingAnchor),
            searchField.trailingAnchor.constraint(equalTo: trailingAnchor),
            searchField.centerYAnchor.constraint(equalTo: centerYAnchor),
            fieldHeightConstraint,
        ])
        
        updateLayoutMetrics()
    }
    
    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    func updateLayoutMetrics() {
        fieldHeightConstraint.constant =
        searchField.fittingSize.height + Metrics.fieldHeightAdjustment
        searchField.noteFocusRingMaskChanged()
        invalidateIntrinsicContentSize()
    }
    
    override var intrinsicContentSize: NSSize {
        return NSSize(
            width: preferredWidth,
            height: fieldHeightConstraint.constant
        )
    }
}

@MainActor
private final class ToolbarSearchFieldControl: NSSearchField {
    override class var cellClass: AnyClass? {
        get { ToolbarSearchFieldCell.self }
        set {}
    }
    
    override func layout() {
        super.layout()
        noteFocusRingMaskChanged()
    }
}

@MainActor
private final class ToolbarSearchFieldCell: NSSearchFieldCell {
    private enum Metrics {
        static let focusRingHorizontalInset: CGFloat = 0.5
        static let focusRingVerticalOutset: CGFloat = 5
        static let horizontalContentPadding: CGFloat = 0  // without this zero padding, the search icon would have incorrect placement
    }
    
    override func searchButtonRect(forBounds rect: NSRect) -> NSRect {
        var buttonRect = super.searchButtonRect(forBounds: rect)
        buttonRect.size.width += Metrics.horizontalContentPadding * 2
        return buttonRect
    }
    
    override func searchTextRect(forBounds rect: NSRect) -> NSRect {
        super.searchTextRect(forBounds: rect).insetBy(dx: Metrics.horizontalContentPadding * 2, dy: 0)
    }
    
    override func cancelButtonRect(forBounds rect: NSRect) -> NSRect {
        var buttonRect = super.cancelButtonRect(forBounds: rect)
        buttonRect.origin.x -= Metrics.horizontalContentPadding * 2
        buttonRect.size.width += Metrics.horizontalContentPadding * 2
        return buttonRect
    }
    
    override func focusRingMaskBounds(forFrame cellFrame: NSRect, in controlView: NSView) -> NSRect
    {
        focusRingRect(for: cellFrame)
    }
    
    override func drawFocusRingMask(withFrame cellFrame: NSRect, in controlView: NSView) {
        let rect = focusRingRect(for: cellFrame)
        NSBezierPath(
            roundedRect: rect,
            xRadius: rect.height / 2,
            yRadius: rect.height / 2
        ).fill()
    }
    
    private func focusRingRect(for cellFrame: NSRect) -> NSRect {
        cellFrame.insetBy(dx: Metrics.focusRingHorizontalInset, dy: -Metrics.focusRingVerticalOutset)
    }
}
