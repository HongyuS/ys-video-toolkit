import Foundation
import SQLiteData

public struct CVEntry: Equatable, Sendable {
    public let character: String
    public let actor: String
    
    public init(character: String, actor: String) {
        self.character = character
        self.actor = actor
    }
}

public struct ArticleDescriptionContent: Equatable, Sendable {
    public let summaryParagraphs: [String]
    public let cvEntries: [CVEntry]
    
    public init(summaryParagraphs: [String], cvEntries: [CVEntry]) {
        self.summaryParagraphs = summaryParagraphs
        self.cvEntries = cvEntries
    }
    
    public var hasContent: Bool {
        !summaryParagraphs.isEmpty || !cvEntries.isEmpty
    }
}

/// 映射 ys-video-scraper 创建的 articles 表
@Table("articles")
public struct Article {
    @Column("article_id", primaryKey: true)
    public let articleId: Int
    public var title: String = ""
    @Column("publish_time")
    public var publishTime: String = ""
    @Column("article_url")
    public var articleUrl: String = ""
    @Column("video_url")
    public var videoUrl: String = ""
    @Column("video_cover")
    public var videoCover: String?
    @Column("description")
    public var articleDescription: String = ""
    @Column("extra_videos")
    public var extraVideos: String = "[]"
    @Column("fetched_at")
    public var fetchedAt: String = ""
}

extension Article: Identifiable {
    public var id: Int { articleId }
}

extension Article: Hashable {}

extension Article {
    public var parsedDescriptionContent: ArticleDescriptionContent {
        ArticleDescriptionParser.parse(articleDescription)
    }
}

enum ArticleDescriptionParser {
    private static let cvSeparator = "——"
    private static let implicitSentencePunctuation: Set<Character> = ["，", "。", "！", "？", "；", "：", "、", "…"]
    
    static func parse(_ raw: String) -> ArticleDescriptionContent {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return ArticleDescriptionContent(summaryParagraphs: [], cvEntries: [])
        }
        
        let lines =
        trimmed
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        
        guard !lines.isEmpty else {
            return ArticleDescriptionContent(summaryParagraphs: [], cvEntries: [])
        }
        
        if let headerIndex = lines.firstIndex(where: isCVHeaderLine) {
            var summary = Array(lines[..<headerIndex])
            var cvLines = Array(lines[(headerIndex + 1)...])
            
            if let inlineEntry = inlineCVEntry(fromHeaderLine: lines[headerIndex]) {
                cvLines.insert(inlineEntry, at: 0)
            }
            
            let parsedEntries = cvLines.compactMap(parseExplicitCVEntry)
            let leftover = cvLines.filter { parseExplicitCVEntry($0) == nil }
            summary.append(contentsOf: leftover)
            
            return ArticleDescriptionContent(summaryParagraphs: summary, cvEntries: parsedEntries)
        }
        
        if let cvRange = detectCVBlock(in: lines) {
            let cvEntries = lines[cvRange].compactMap(parseImplicitCVEntry)
            var summary = Array(lines[..<cvRange.lowerBound])
            if cvRange.upperBound < lines.count {
                summary.append(contentsOf: lines[cvRange.upperBound..<lines.count])
            }
            return ArticleDescriptionContent(summaryParagraphs: summary, cvEntries: cvEntries)
        }
        
        return ArticleDescriptionContent(summaryParagraphs: lines, cvEntries: [])
    }
    
    private static func detectCVBlock(in lines: [String]) -> Range<Int>? {
        var index = 0
        
        while index < lines.count {
            guard parseImplicitCVEntry(lines[index]) != nil else {
                index += 1
                continue
            }
            
            let start = index
            while index < lines.count, parseImplicitCVEntry(lines[index]) != nil {
                index += 1
            }
            let range = start..<index
            
            if range.count >= 2 {
                return range
            }
        }
        
        return nil
    }
    
    private static func isCVHeaderLine(_ line: String) -> Bool {
        let normalized =
        line
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "：", with: ":")
            .lowercased()
        
        if normalized == "cv" || normalized == "cv:" {
            return true
        }
        
        return normalized.hasPrefix("cv:")
    }
    
    private static func inlineCVEntry(fromHeaderLine line: String) -> String? {
        let normalized = line.replacingOccurrences(of: "：", with: ":")
        guard let colonIndex = normalized.firstIndex(of: ":") else {
            return nil
        }
        
        let content = normalized[normalized.index(after: colonIndex)...]
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return content.isEmpty ? nil : content
    }
    
    private static func parseExplicitCVEntry(_ line: String) -> CVEntry? {
        parseCVEntry(line)
    }
    
    private static func parseImplicitCVEntry(_ line: String) -> CVEntry? {
        guard let entry = parseCVEntry(line) else {
            return nil
        }
        
        guard isImplicitCVComponent(entry.character), isImplicitCVComponent(entry.actor) else {
            return nil
        }
        
        return entry
    }
    
    private static func parseCVEntry(_ line: String) -> CVEntry? {
        let components = line.components(separatedBy: cvSeparator)
        guard components.count == 2 else {
            return nil
        }
        
        let character = components[0].trimmingCharacters(in: .whitespacesAndNewlines)
        let actor = components[1].trimmingCharacters(in: .whitespacesAndNewlines)
        guard !character.isEmpty, !actor.isEmpty else {
            return nil
        }
        
        return CVEntry(character: character, actor: actor)
    }
    
    private static func isImplicitCVComponent(_ value: String) -> Bool {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return false
        }
        
        return !trimmed.contains(where: { implicitSentencePunctuation.contains($0) })
    }
}
