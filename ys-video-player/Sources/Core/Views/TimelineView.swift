import AppKit
import SwiftUI

/// 时间线视图：左侧悬浮 Liquid Glass 时间线面板（光标驱动的 Dock 放大特效）+ 右侧视频列表
struct TimelineView: View {
    let groupedArticles: [(key: String, value: [Article])]
    let openArticle: (Article) -> Void
    
    /// 右侧列表当前所在的年月分区（时间线高亮项）。
    /// 放在 Observable 对象里且只由面板读取：高亮切换时不会让右侧惰性列表重新求值、重新估算布局，
    /// 否则布局变化又会反过来改变当前分区，形成反馈抖动。
    @State private var selection = TimelineSelection()
    /// 右侧列表已创建行的位置。普通引用类型，滚动时每帧更新也不会触发视图重新求值
    @State private var sectionTracker = SectionOffsetTracker()
    /// 点击时间线触发的跳转目标
    @State private var scrollTarget: String?
    /// 光标在本视图坐标系中的位置。
    /// 只有时间线面板读取 `location`，光标移动时不会让右侧整个视频列表重新求值。
    @State private var pointer = TimelinePointer()
    
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    
    private let thumbnailSize: CGFloat = 240
    private let maxListWidth: CGFloat = 960
    private let scrollAnimation: Animation = .easeInOut(duration: 0.3)
    
    var body: some View {
        videoList
            // 面板占用左侧安全区，列表内容不会被遮挡；面板本身位于工具栏下方
            .safeAreaInset(edge: .leading, spacing: 0) {
                TimelinePanel(
                    months: groupedArticles.map { (key: $0.key, count: $0.value.count) },
                    selection: selection,
                    pointer: pointer,
                    onSelect: jumpToSection
                )
                .frame(width: TimelinePanelMetrics.width)
                .padding(.leading, TimelinePanelMetrics.inset)
                .padding(.vertical, TimelinePanelMetrics.inset)
            }
            // 放大效果完全由光标在整个时间线页面中的坐标驱动（AppKit tracking area），
            // 不依赖 SwiftUI hover，因此不受面板上 interactive glass 的事件拦截影响，
            // 并且光标从右侧靠近面板时就会开始渐进放大。
            .background {
                PointerTrackingView { location in
                    updatePointer(location)
                }
            }
            .coordinateSpace(.named(TimelinePanelMetrics.coordinateSpace))
            .onDisappear {
                // 推入详情页等场景下不会收到 mouseExited，避免返回时残留放大状态
                pointer.location = nil
            }
    }
    
    private func updatePointer(_ location: CGPoint?) {
        guard !reduceMotion else {
            pointer.location = nil
            return
        }
        // 进入/离开时用短动画过渡；移动过程中直接跟手，不叠加动画
        if (pointer.location == nil) != (location == nil) {
            withAnimation(.easeOut(duration: 0.2)) {
                pointer.location = location
            }
        } else {
            pointer.location = location
        }
    }
    
    // MARK: - 右侧视频列表
    
    private var videoList: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(groupedArticles, id: \.key) { group in
                        Section {
                            LazyVStack(spacing: 14) {
                                ForEach(group.value) { article in
                                    Button {
                                        openArticle(article)
                                    } label: {
                                        VideoListRow(article: article, thumbnailSize: thumbnailSize)
                                            .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                    .frame(maxWidth: maxListWidth)
                                    .modifier(
                                        SectionRowTracking(
                                            tracker: sectionTracker,
                                            rowID: "article-\(article.id)",
                                            row: .init(section: group.key, isHeader: false),
                                            onChange: refreshVisibleSection
                                        )
                                    )
                                }
                            }
                            .padding(.horizontal)
                            .padding(.bottom, 24)
                        } header: {
                            sectionHeader(for: group.key)
                                .id(group.key)
                                .modifier(
                                    SectionRowTracking(
                                        tracker: sectionTracker,
                                        rowID: "header-\(group.key)",
                                        row: .init(section: group.key, isHeader: true),
                                        onChange: refreshVisibleSection
                                    )
                                )
                        }
                    }
                }
                .frame(maxWidth: .infinity)
            }
            .onScrollGeometryChange(for: SectionOffsetTracker.Viewport.self) { geometry in
                // visibleRect 是整个滚动视图（含工具栏下方被遮挡的部分）在内容坐标系中的区域；
                // 行坐标使用 .scrollView 坐标系，原点同样是滚动视图顶部，因此可见区域从 insets.top 开始。
                let insets = geometry.contentInsets
                let visible = geometry.visibleRect
                return SectionOffsetTracker.Viewport(
                    visibleTop: insets.top,
                    visibleHeight: visible.height - insets.top - insets.bottom,
                    isAtBottom: geometry.contentSize.height > visible.height - insets.top - insets.bottom
                        && visible.maxY - insets.bottom >= geometry.contentSize.height - 1
                )
            } action: { _, viewport in
                sectionTracker.viewport = viewport
                refreshVisibleSection()
            }
            .onScrollPhaseChange { _, newPhase in
                // 用户开始滚动后，解除点击跳转对高亮项的锁定，恢复按滚动位置判定
                if newPhase == .interacting {
                    sectionTracker.isPinnedByJump = false
                }
            }
            .onChange(of: groupedArticles.map(\.key), initial: true) { _, keys in
                // 首次加载或搜索过滤后，当前高亮项可能已不存在
                if let current = selection.currentKey, keys.contains(current) { return }
                sectionTracker.isPinnedByJump = false
                selection.currentKey = sectionTracker.activeKey(in: keys) ?? keys.first
            }
            .onChange(of: scrollTarget) { _, newValue in
                if let key = newValue {
                    scrollTarget = nil
                    // 点击的月份保持高亮，直到用户自己滚动：跳转动画途中会经过其他分区，
                    // 靠近末尾的月份也可能无法滚到顶部而停在“已到底部”，都不应改写用户的选择
                    sectionTracker.isPinnedByJump = true
                    selection.currentKey = key
                    
                    withAnimation(reduceMotion ? nil : scrollAnimation) {
                        proxy.scrollTo(key, anchor: .top)
                    }
                }
            }
        }
    }
    
    /// 分区标题：年月 + 文章数量
    private func sectionHeader(for key: String) -> some View {
        let display = TimelineEntry.displayParts(for: key)
        let count = groupedArticles.first { $0.key == key }?.value.count ?? 0
        
        return HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(display.year)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Text(display.month)
                    .font(.title2)
                    .fontWeight(.bold)
            }
            Text("·")
                .foregroundStyle(.tertiary)
            Text("\(count) 个视频")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Spacer()
        }
        .padding(.horizontal)
        .padding(.vertical, 10)
    }
    
    // MARK: - 辅助方法
    
    private func jumpToSection(_ key: String) {
        scrollTarget = key
    }
    
    private func refreshVisibleSection() {
        guard !sectionTracker.isPinnedByJump else { return }
        guard let key = sectionTracker.activeKey(in: groupedArticles.map(\.key)),
              key != selection.currentKey
        else { return }
        selection.currentKey = key
    }
}

// MARK: - 当前分区判定

/// 记录右侧列表中已创建的行（分区标题与视频行）在滚动视口中的 Y，并据此判定“当前所在月份”。
///
/// 只使用行级位置，不使用整个分区的顶部位置：嵌套的 LazyVStack 会反复重新估算屏幕外内容的高度，
/// 分区顶部（往往远在屏幕外）的坐标在滚动中会跳变上千点；而阅读线附近的行就在屏幕上，坐标是实际绘制位置。
///
/// 判定规则：阅读线（可见区域上方 `readingLineFraction` 处）落在哪个月的内容上，哪个月就是当前月份。
/// 下一个月的标题刚从底部露出时不会抢先切换；滚到底部时选中最后一个月
/// （它可能不足一屏，永远到不了阅读线）。
final class SectionOffsetTracker {
    struct Viewport: Equatable {
        var visibleTop: CGFloat = 0
        var visibleHeight: CGFloat = 0
        var isAtBottom = false
    }
    
    struct Row: Equatable {
        var section: String
        var isHeader: Bool
        var minY: CGFloat = 0
    }
    
    static let readingLineFraction: CGFloat = 0.3
    
    var rows: [String: Row] = [:]
    var viewport = Viewport()
    /// 点击时间线跳转后锁定高亮项，直到用户开始滚动
    var isPinnedByJump = false
    
    func activeKey(in orderedKeys: [String]) -> String? {
        if viewport.isAtBottom { return orderedKeys.last }
        return Self.activeKey(
            orderedKeys: orderedKeys,
            rows: Array(rows.values),
            readingLine: viewport.visibleTop + viewport.visibleHeight * Self.readingLineFraction
        )
    }
    
    /// 阅读线上方最近一行所属的分区。
    /// 若已知行都在阅读线下方：最上面一行是视频行时，阅读线仍在该分区内；
    /// 是分区标题时，阅读线属于前一个分区。
    static func activeKey(orderedKeys: [String], rows: [Row], readingLine: CGFloat) -> String? {
        if let above = rows.filter({ $0.minY <= readingLine }).max(by: { $0.minY < $1.minY }) {
            return above.section
        }
        guard let topmost = rows.min(by: { $0.minY < $1.minY }) else { return nil }
        guard topmost.isHeader, let index = orderedKeys.firstIndex(of: topmost.section) else {
            return topmost.section
        }
        return orderedKeys[max(index - 1, 0)]
    }
}

/// 把一行在滚动视口中的位置上报给 `SectionOffsetTracker`，行被惰性列表回收时移除。
private struct SectionRowTracking: ViewModifier {
    let tracker: SectionOffsetTracker
    let rowID: String
    let row: SectionOffsetTracker.Row
    let onChange: () -> Void
    
    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGFloat.self) { proxy in
                proxy.frame(in: .scrollView).minY
            } action: { minY in
                var row = row
                row.minY = minY
                tracker.rows[rowID] = row
                onChange()
            }
            .onDisappear {
                tracker.rows[rowID] = nil
            }
    }
}

// MARK: - 布局常量

enum TimelinePanelMetrics {
    static let width: CGFloat = 112
    /// 面板与窗口边缘 / 右侧列表之间的留白
    static let inset: CGFloat = 10
    /// 面板非贴近窗口圆角处的最小圆角，贴近窗口圆角处自动与窗口同心
    static let minCornerRadius: CGFloat = 18
    /// 面板内滚动内容上下边缘的淡出高度
    static let edgeFade: CGFloat = 14
    static let contentVerticalPadding: CGFloat = 16
    
    /// 竖线中心 X
    static let lineX: CGFloat = 22
    static let lineWidth: CGFloat = 1.5
    static let dotSize: CGFloat = 8
    /// 线段端点到圆点中心的距离：圆点半径 4pt + 3pt 留白。
    /// 竖线与圆点都是半透明（玻璃上的前景会被做成 vibrant），二者不重叠才不会叠色干扰。
    static let lineGap: CGFloat = 7
    /// 文字列起点
    static let textLeading: CGFloat = 40
    
    static let monthRowHeight: CGFloat = 56
    /// 圆点中心 / 月份文字中心在行内的 Y
    static let nodeCenterY: CGFloat = 22
    static let yearRowHeight: CGFloat = 28
    
    /// 当前月份高亮底块：只覆盖文字列，不与竖线和圆点重叠
    static let highlightLeading: CGFloat = 32
    static let highlightTrailing: CGFloat = 6
    static let highlightCornerRadius: CGFloat = 10
    
    static let coordinateSpace = "timeline"
    
    /// 面板右边缘在 `coordinateSpace` 中的 X
    static var trailingX: CGFloat { inset + width }
}

// MARK: - 放大计算

/// 光标驱动的 Dock 式放大。纯函数，便于测试。
struct TimelineMagnification: Equatable, Sendable {
    /// 最大额外放大倍率（1.0 + maxExtraScale = 最大缩放比）
    var maxExtraScale: CGFloat = 0.25
    /// 纵向高斯曲线的标准差（pt）
    var verticalSigma: CGFloat = TimelinePanelMetrics.monthRowHeight * 1.2
    /// 光标位于面板右侧多远以内开始产生放大（pt）
    var approachDistance: CGFloat = 160
    /// 面板右边缘 X
    var panelTrailingX: CGFloat = TimelinePanelMetrics.trailingX
    /// 远离光标时非当前月份的不透明度
    var restOpacity: Double = 0.7
    /// 关闭时（减弱动态效果）不缩放、不降低不透明度
    var isEnabled: Bool
    
    /// 文字按最大尺寸渲染再缩小，避免放大时模糊；关闭放大时直接按原尺寸渲染
    var fontScale: CGFloat { isEnabled ? 1 + maxExtraScale : 1 }
    
    func scale(nodeCenterY: CGFloat, pointer: CGPoint?) -> CGFloat {
        guard isEnabled, let pointer else { return 1 }
        
        let dx = max(0, pointer.x - panelTrailingX)
        guard dx < approachDistance else { return 1 }
        let t = dx / approachDistance
        // 1 - smoothstep：面板内为 1，向右平滑衰减到 0，两端导数为 0，进出不突兀
        let horizontal = 1 - t * t * (3 - 2 * t)
        
        let dy = pointer.y - nodeCenterY
        let vertical = exp(-(dy * dy) / (2 * verticalSigma * verticalSigma))
        
        return 1 + maxExtraScale * horizontal * vertical
    }
    
    func opacity(scale: CGFloat, isCurrent: Bool) -> Double {
        guard isEnabled, !isCurrent else { return 1 }
        let intensity = min(max((scale - 1) / maxExtraScale, 0), 1)
        return restOpacity + (1 - restOpacity) * Double(intensity)
    }
}

// MARK: - 条目模型

struct TimelineEntry: Identifiable, Equatable {
    struct Month: Equatable {
        let key: String
        let monthText: String
        let accessibilityName: String
        let count: Int
        let isFirst: Bool
        let isLast: Bool
    }
    
    enum Kind: Equatable {
        /// 年份分隔行；`continuesLine` 表示上方已有节点，竖线需要穿过本行
        case year(String, continuesLine: Bool)
        case month(Month)
    }
    
    let id: String
    let kind: Kind
    
    static func monthID(_ key: String) -> String { "sidebar-\(key)" }
    
    /// `months` 需按时间倒序；年份变化时插入年份分隔行
    static func make(from months: [(key: String, count: Int)]) -> [TimelineEntry] {
        var entries: [TimelineEntry] = []
        var previousYear: String?
        
        for (index, month) in months.enumerated() {
            let parts = displayParts(for: month.key)
            if parts.year != previousYear {
                entries.append(
                    TimelineEntry(
                        id: "year-\(parts.year)-\(index)",
                        kind: .year(parts.year, continuesLine: index > 0)
                    )
                )
                previousYear = parts.year
            }
            
            let accessibilityName = parts.monthNumber.map { "\(parts.year)年\($0)月" } ?? month.key
            entries.append(
                TimelineEntry(
                    id: monthID(month.key),
                    kind: .month(
                        Month(
                            key: month.key,
                            monthText: parts.month,
                            accessibilityName: accessibilityName,
                            count: month.count,
                            isFirst: index == 0,
                            isLast: index == months.count - 1
                        )
                    )
                )
            )
        }
        return entries
    }
    
    /// "2026-09" → ("2026", "9月", 9)；月份按中文习惯不补零
    static func displayParts(for key: String) -> (year: String, month: String, monthNumber: Int?) {
        let parts = key.components(separatedBy: "-")
        guard parts.count >= 2 else { return (key, "", nil) }
        let monthNumber = Int(parts[1])
        return (parts[0], monthNumber.map { "\($0)月" } ?? parts[1] + "月", monthNumber)
    }
}

// MARK: - Liquid Glass 时间线面板

@MainActor
@Observable
final class TimelinePointer {
    var location: CGPoint?
}

@MainActor
@Observable
final class TimelineSelection {
    var currentKey: String?
}

private struct TimelinePanel: View {
    let months: [(key: String, count: Int)]
    let selection: TimelineSelection
    let pointer: TimelinePointer
    let onSelect: (String) -> Void
    
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    
    private typealias Metrics = TimelinePanelMetrics
    
    private var panelShape: ConcentricRectangle {
        ConcentricRectangle(corners: .concentric(minimum: .fixed(Metrics.minCornerRadius)))
    }
    
    var body: some View {
        let magnification = TimelineMagnification(isEnabled: !reduceMotion)
        let pointerLocation = reduceMotion ? nil : pointer.location
        let entries = TimelineEntry.make(from: months)
        let currentKey = selection.currentKey
        
        ScrollViewReader { proxy in
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(entries) { entry in
                        switch entry.kind {
                        case .year(let year, let continuesLine):
                            TimelineYearRow(year: year, continuesLine: continuesLine)
                        case .month(let month):
                            TimelineMonthRow(
                                month: month,
                                isCurrent: month.key == currentKey,
                                pointerLocation: pointerLocation,
                                magnification: magnification
                            ) {
                                onSelect(month.key)
                            }
                            .id(entry.id)
                        }
                    }
                }
                .padding(.vertical, Metrics.contentVerticalPadding)
            }
            .scrollIndicators(.hidden)
            .onChange(of: currentKey) { _, newKey in
                guard let newKey else { return }
                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.3)) {
                    proxy.scrollTo(TimelineEntry.monthID(newKey), anchor: .center)
                }
            }
        }
        // 滚动内容在面板上下边缘柔和淡出，而不是被圆角硬裁切
        .mask {
            VStack(spacing: 0) {
                LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom)
                    .frame(height: Metrics.edgeFade)
                Rectangle()
                LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom)
                    .frame(height: Metrics.edgeFade)
            }
        }
        .clipShape(panelShape)
        .glassEffect(.regular.interactive(), in: panelShape)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("时间线")
    }
}

/// 竖线的一段，纵向范围 [from, to)
private struct TimelineLineSegment: View {
    let from: CGFloat
    let to: CGFloat
    
    var body: some View {
        Rectangle()
            .fill(Color.secondary.opacity(0.2))
            .frame(width: TimelinePanelMetrics.lineWidth, height: max(0, to - from))
            .padding(.leading, TimelinePanelMetrics.lineX - TimelinePanelMetrics.lineWidth / 2)
            .padding(.top, from)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .accessibilityHidden(true)
    }
}

private struct TimelineYearRow: View {
    let year: String
    let continuesLine: Bool
    
    var body: some View {
        Text(year)
            .font(.system(size: 11, weight: .semibold))
            .monospacedDigit()
            .foregroundStyle(.secondary)
            .padding(.leading, TimelinePanelMetrics.textLeading)
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(height: TimelinePanelMetrics.yearRowHeight)
            .background {
                if continuesLine {
                    TimelineLineSegment(from: 0, to: TimelinePanelMetrics.yearRowHeight)
                }
            }
            .accessibilityLabel("\(year)年")
            .accessibilityAddTraits(.isHeader)
    }
}

private struct TimelineMonthRow: View {
    let month: TimelineEntry.Month
    let isCurrent: Bool
    let pointerLocation: CGPoint?
    let magnification: TimelineMagnification
    let onSelect: () -> Void
    
    private typealias Metrics = TimelinePanelMetrics
    
    var body: some View {
        Button(action: onSelect) {
            ZStack(alignment: .topLeading) {
                if isCurrent {
                    RoundedRectangle(cornerRadius: Metrics.highlightCornerRadius, style: .continuous)
                        .fill(Color.primary.opacity(0.08))
                        .padding(.leading, Metrics.highlightLeading)
                        .padding(.trailing, Metrics.highlightTrailing)
                        .padding(.vertical, 1)
                }
                
                // 竖线在圆点上下各留出空隙，二者互不覆盖
                if !month.isFirst {
                    TimelineLineSegment(from: 0, to: Metrics.nodeCenterY - Metrics.lineGap)
                }
                if !month.isLast {
                    TimelineLineSegment(
                        from: Metrics.nodeCenterY + Metrics.lineGap,
                        to: Metrics.monthRowHeight
                    )
                }
                
                HStack(spacing: 0) {
                    // 圆点固定在竖线上，不参与缩放；accentColor 表示右侧当前可见分区
                    Circle()
                        .fill(isCurrent ? Color.accentColor : Color.primary)
                        .frame(width: Metrics.dotSize, height: Metrics.dotSize)
                        .padding(.leading, Metrics.lineX - Metrics.dotSize / 2)
                    monthLabel
                        .padding(.leading, Metrics.textLeading - Metrics.lineX - Metrics.dotSize / 2)
                    Spacer(minLength: 0)
                }
                .frame(height: Metrics.nodeCenterY * 2)
            }
            .frame(height: Metrics.monthRowHeight, alignment: .top)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(month.accessibilityName)
        .accessibilityValue("\(month.count) 个视频")
        .accessibilityAddTraits(isCurrent ? .isSelected : [])
    }
    
    /// 月份文字决定布局尺寸，视频数量以 overlay 挂在其下方（不参与布局），
    /// 因此以 `.leading` 为锚点缩放时，月份文字中心始终与圆点中心对齐。
    private var monthLabel: some View {
        let magnification = magnification
        let pointerLocation = pointerLocation
        let isCurrent = isCurrent
        let fontScale = magnification.fontScale
        
        return Text(month.monthText)
            // 字重只随“是否当前月份”变化，不随放大程度跳变
            .font(.system(size: 17 * fontScale, weight: isCurrent ? .bold : .medium))
            .foregroundStyle(.primary)
            .fixedSize()
            .overlay(alignment: .bottomLeading) {
                Text("\(month.count) 个视频")
                    .font(.system(size: 11 * fontScale))
                    .foregroundStyle(.secondary)
                    .fixedSize()
                    .alignmentGuide(.bottom) { d in d[.top] - 2 * fontScale }
            }
            .visualEffect { content, proxy in
                let frame = proxy.frame(in: .named(TimelinePanelMetrics.coordinateSpace))
                let scale = magnification.scale(nodeCenterY: frame.midY, pointer: pointerLocation)
                return content
                    .scaleEffect(scale / magnification.fontScale, anchor: .leading)
                    .opacity(magnification.opacity(scale: scale, isCurrent: isCurrent))
            }
    }
}

// MARK: - 光标追踪

/// 透明的 AppKit 视图：通过 tracking area 获取光标在本视图中的坐标（左上角原点），
/// 不参与点击命中，也不依赖 SwiftUI hover。
private struct PointerTrackingView: NSViewRepresentable {
    let onChange: @MainActor (CGPoint?) -> Void
    
    func makeNSView(context: Context) -> PointerTrackingNSView {
        let view = PointerTrackingNSView()
        view.onChange = onChange
        return view
    }
    
    func updateNSView(_ nsView: PointerTrackingNSView, context: Context) {
        nsView.onChange = onChange
    }
}

private final class PointerTrackingNSView: NSView {
    var onChange: (@MainActor (CGPoint?) -> Void)?
    private var trackingArea: NSTrackingArea?
    
    override var isFlipped: Bool { true }
    
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea {
            removeTrackingArea(trackingArea)
        }
        let area = NSTrackingArea(
            rect: .zero,
            options: [.mouseMoved, .mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingArea = area
    }
    
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        NotificationCenter.default.removeObserver(
            self, name: NSApplication.didResignActiveNotification, object: nil)
        if window != nil {
            // 应用失去激活后不再收到 mouseMoved / mouseExited，主动复位
            NotificationCenter.default.addObserver(
                self,
                selector: #selector(applicationDidResignActive(_:)),
                name: NSApplication.didResignActiveNotification,
                object: nil
            )
        }
    }
    
    @objc private func applicationDidResignActive(_ notification: Notification) {
        onChange?(nil)
    }
    
    override func mouseEntered(with event: NSEvent) { report(event) }
    override func mouseMoved(with event: NSEvent) { report(event) }
    override func mouseExited(with event: NSEvent) { onChange?(nil) }
    
    private func report(_ event: NSEvent) {
        onChange?(convert(event.locationInWindow, from: nil))
    }
}
