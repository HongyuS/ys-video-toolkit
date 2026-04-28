import SwiftUI

/// 时间线视图：左侧纵向时间线（Dock 放大特效）+ 右侧视频列表
struct TimelineView: View {
    let groupedArticles: [(key: String, value: [Article])]
    let openArticle: (Article) -> Void
    
    /// 当前鼠标悬浮的条目 index
    @State private var hoveredIndex: Int?
    /// 右侧列表当前可见的年月分区
    @State private var currentVisibleKey: String?
    /// 点击时间线触发的跳转目标
    @State private var scrollTarget: String?
    /// 当前是否处于程序化滚动中，用于抑制 header onAppear 引发的反馈更新
    @State private var programmaticScrollKey: String?
    
    private let sidebarWidth: CGFloat = 120
    private let baseItemHeight: CGFloat = 72
    private let thumbnailSize: CGFloat = 240
    private let maxListWidth: CGFloat = 960
    private let scrollAnimation: Animation = .easeInOut(duration: 0.3)
    /// 最大额外放大倍率（1.0 + maxExtraScale = 最大缩放比）
    private let maxExtraScale: CGFloat = 0.25
    /// 高斯曲线的标准差（以条目间距为单位，值越大影响范围越广）
    private let gaussianSigma: Double = 1.2
    /// 竖线 X 位置
    private let lineX: CGFloat = 22
    
    var body: some View {
        NavigationSplitView(columnVisibility: .constant(.all)) {
            timelineSidebar
                .navigationSplitViewColumnWidth(sidebarWidth)
                .toolbar(removing: .sidebarToggle)
        } detail: {
            videoList
        }
    }
    
    // MARK: - 高斯缩放计算
    
    /// 基于 index 距离的高斯缩放：离鼠标越近越大，符合 bell shape
    private func scaleForItem(at index: Int) -> CGFloat {
        guard let hovered = hoveredIndex else { return 1.0 }
        let distance = Double(abs(index - hovered))
        return 1.0 + maxExtraScale
        * exp(-(distance * distance) / (2 * gaussianSigma * gaussianSigma))
    }
    
    // MARK: - 左侧时间线
    
    private var timelineSidebar: some View {
        ScrollViewReader { proxy in
            ZStack(alignment: .topLeading) {
                // 固定竖线层：贯穿整个侧栏
                Rectangle()
                    .fill(Color.secondary.opacity(0.15))
                    .frame(width: 1.5)
                    .offset(x: lineX - 0.75)
                
                // 时间线条目层
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(Array(groupedArticles.enumerated()), id: \.element.key) {
                            index, group in
                            let scale = scaleForItem(at: index)
                            timelineItem(
                                for: group.key,
                                articleCount: group.value.count,
                                index: index,
                                scale: scale
                            )
                            .id("sidebar-\(group.key)")
                        }
                    }
                    .padding(.vertical, 16)
                }
                .scrollIndicators(.hidden)
            }
            .contentShape(Rectangle())
            // 鼠标离开侧栏时重置 hover
            .onHover { hovering in
                if !hovering {
                    withAnimation(.easeOut(duration: 0.2)) {
                        hoveredIndex = nil
                    }
                }
            }
            .onChange(of: currentVisibleKey) { _, newKey in
                if let key = newKey {
                    withAnimation(scrollAnimation) {
                        proxy.scrollTo("sidebar-\(key)", anchor: .center)
                    }
                }
            }
        }
    }
    
    /// 单个时间线条目
    /// - 圆点始终固定在竖线上（不参与缩放）
    /// - 仅文字部分缩放，锚点动态计算：以鼠标位置为中心向两侧辐射
    /// - frame 高度固定，缩放不影响布局
    private func timelineItem(for key: String, articleCount: Int, index: Int, scale: CGFloat)
    -> some View
    {
        let isCurrent = currentVisibleKey == key
        let display = formatYearMonth(key)
        
        // 文字缩放强度 0..1（用于颜色/字重插值）
        let intensity = (scale - 1.0) / maxExtraScale
        
        // 防模糊策略：文字以最大尺寸渲染，仅做 scaleEffect 缩小
        let maxScale = 1.0 + maxExtraScale
        let renderScale = scale / maxScale
        
        return Button {
            jumpToSection(key)
        } label: {
            HStack(alignment: .top, spacing: 0) {
                // 圆点：始终完全不透明，固定在竖线上
                // accentColor 仅表示右侧当前可见分区，hover 不改变颜色
                Circle()
                    .fill(isCurrent ? Color.accentColor : Color.primary)
                    .frame(width: 8, height: 8)
                    .offset(x: lineX - 4)
                    .padding(.top, 3)
                
                // 文字：以最大尺寸渲染，topLeading 锚点确保年份首行与圆点对齐
                VStack(alignment: .leading, spacing: 2) {
                    Text(display.year)
                        .font(.system(size: 12 * maxScale))
                        .foregroundStyle(.secondary)
                    Text(display.month)
                        .font(
                            .system(size: 17 * maxScale, weight: intensity > 0.5 ? .bold : .medium)
                        )
                        .foregroundStyle(
                            intensity > 0.3 ? .primary : .secondary
                        )
                    Text("\(articleCount) 个视频")
                        .font(.system(size: 11 * maxScale))
                        .foregroundStyle(.tertiary)
                }
                .padding(.leading, lineX + 10)
                .scaleEffect(renderScale, anchor: .topLeading)
                
                Spacer(minLength: 0)
            }
            .frame(height: baseItemHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.2)) {
                hoveredIndex = hovering ? index : nil
            }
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
                                }
                            }
                            .padding(.horizontal)
                            .padding(.bottom, 24)
                        } header: {
                            sectionHeader(for: group.key)
                                .id(group.key)
                                .onAppear {
                                    updateVisibleSection(group.key)
                                }
                        }
                    }
                }
                .frame(maxWidth: .infinity)
            }
            .onChange(of: scrollTarget) { _, newValue in
                if let key = newValue {
                    scrollTarget = nil
                    programmaticScrollKey = key
                    currentVisibleKey = key
                    
                    withAnimation(scrollAnimation, completionCriteria: .logicallyComplete) {
                        proxy.scrollTo(key, anchor: .top)
                    } completion: {
                        if programmaticScrollKey == key {
                            programmaticScrollKey = nil
                        }
                    }
                }
            }
        }
    }
    
    /// 分区标题：年月 + 文章数量
    private func sectionHeader(for key: String) -> some View {
        let display = formatYearMonth(key)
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
    
    private func formatYearMonth(_ key: String) -> (year: String, month: String) {
        let parts = key.components(separatedBy: "-")
        if parts.count >= 2 {
            return (parts[0], parts[1] + "月")
        }
        return (key, "")
    }
    
    private func jumpToSection(_ key: String) {
        scrollTarget = key
    }
    
    private func updateVisibleSection(_ key: String) {
        guard programmaticScrollKey == nil else { return }
        guard currentVisibleKey != key else { return }
        currentVisibleKey = key
    }
}
