import Foundation

/// 视频分类枚举，基于标题关键词匹配
enum VideoCategory: String, CaseIterable, Identifiable {
    case cutscene = "过场动画"
    case character = "角色视频"
    case versionPreview = "版本预告"
    case behindTheScenes = "制作幕后"
    case music = "音乐视频"
    
    var id: String { rawValue }
    
    var systemImage: String {
        switch self {
        case .cutscene: "film"
        case .character: "person"
        case .versionPreview: "flag"
        case .behindTheScenes: "wrench.and.screwdriver"
        case .music: "music.note"
        }
    }
    
    /// 判断文章是否属于此分类
    func contains(_ article: Article) -> Bool {
        let title = article.title
        switch self {
        case .cutscene:
            return title.contains("过场动画")
            || title.contains("剧情PV")
            || title.contains("剧情预告")
            || isFullAnimationShort(title: title)
            
        case .character:
            return title.contains("角色演示")
            || title.contains("角色预告")
            || title.contains("角色PV")
            || title.contains("拾枝杂谈")
            
        case .versionPreview:
            return title.contains("版本PV")
            || isFullLivestream(title: title)
            || title.contains("前瞻短片")
            || isSpecialPV(title: title)
            
        case .behindTheScenes:
            return title.contains("幕后")
            
        case .music:
            let hasKeyword = title.contains("现场")
            || title.contains("EP")
            || title.contains("MV")
            || title.contains("主题曲")
            || title.contains("音乐会")
            return hasKeyword && !title.contains("预告")
        }
    }
    
    /// "动画短片"正片：标题包含"动画短片"但排除预告类
    private func isFullAnimationShort(title: String) -> Bool {
        guard title.contains("动画短片") else { return false }
        let excludeKeywords = ["预告", "即将发布", "先行", "先导", "前瞻"]
        return !excludeKeywords.contains { title.contains($0) }
    }
    
    /// "前瞻特别节目"正片：包含"前瞻特别节目"但排除预告
    private func isFullLivestream(title: String) -> Bool {
        guard title.contains("前瞻特别节目") else { return false }
        let excludeKeywords = ["预告", "预告片"]
        return !excludeKeywords.contains { title.contains($0) }
    }
    
    /// 特殊PV：提瓦特篇、前瞻PV、幕间PV、序曲PV、引燃PV、空月之歌PV、印象PV 等非常规PV
    private func isSpecialPV(title: String) -> Bool {
        let specialPrefixes = ["提瓦特篇", "前瞻PV", "幕间PV", "序曲PV", "引燃PV", "空月之歌PV", "印象PV"]
        return specialPrefixes.contains { title.contains($0) }
    }
}

extension Article {
    /// 文章所属的所有分类
    var categories: [VideoCategory] {
        VideoCategory.allCases.filter { $0.contains(self) }
    }
    
    /// 从发布时间提取年月，用于时间线分组
    var yearMonth: String {
        guard !publishTime.isEmpty else { return "未知" }
        let parts = publishTime.components(separatedBy: "-")
        if parts.count >= 2 {
            return "\(parts[0])-\(parts[1])"
        }
        return publishTime
    }
    
    /// 从发布时间提取年份
    var year: String {
        guard !publishTime.isEmpty else { return "未知" }
        let parts = publishTime.components(separatedBy: "-")
        return parts.first ?? "未知"
    }
    
    /// 从发布时间提取月份
    var month: String {
        guard !publishTime.isEmpty else { return "" }
        let parts = publishTime.components(separatedBy: "-")
        guard parts.count >= 2 else { return "" }
        return parts[1]
    }
    
    /// 格式化显示日期（只保留日期部分）
    var displayDate: String {
        if let spaceIndex = publishTime.firstIndex(of: " ") {
            return String(publishTime[publishTime.startIndex..<spaceIndex])
        }
        return publishTime
    }
}
