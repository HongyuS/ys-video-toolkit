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

            let parsedEntries = cvLines.compactMap(parseCVEntry)
            let leftover = cvLines.filter { parseCVEntry($0) == nil }
            summary.append(contentsOf: leftover)

            return ArticleDescriptionContent(summaryParagraphs: summary, cvEntries: parsedEntries)
        }

        if let cvRange = detectCVBlock(in: lines) {
            let cvEntries = lines[cvRange].compactMap(parseCVEntry)
            var summary = Array(lines[..<cvRange.lowerBound])
            if cvRange.upperBound < lines.count {
                summary.append(contentsOf: lines[cvRange.upperBound..<lines.count])
            }
            return ArticleDescriptionContent(summaryParagraphs: summary, cvEntries: cvEntries)
        }

        return ArticleDescriptionContent(summaryParagraphs: lines, cvEntries: [])
    }

    private static func detectCVBlock(in lines: [String]) -> Range<Int>? {
        var bestRange: Range<Int>?
        var index = 0

        while index < lines.count {
            guard parseCVEntry(lines[index]) != nil else {
                index += 1
                continue
            }

            let start = index
            while index < lines.count, parseCVEntry(lines[index]) != nil {
                index += 1
            }
            let range = start..<index

            if range.count >= 2 {
                return range
            }

            if range.lowerBound == 0, range.count == lines.count {
                return range
            }

            if bestRange == nil {
                bestRange = range
            }
        }

        return bestRange?.lowerBound == 0 ? bestRange : nil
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

    private static func parseCVEntry(_ line: String) -> CVEntry? {
        let separators = ["——", "—", "--", "-", "–", "－"]

        for separator in separators {
            let components = line.components(separatedBy: separator)
            guard components.count >= 2 else { continue }

            let character = components[0].trimmingCharacters(in: .whitespacesAndNewlines)
            let actor = components[1...]
                .joined(separator: separator)
                .trimmingCharacters(in: .whitespacesAndNewlines)

            if !character.isEmpty, !actor.isEmpty {
                return CVEntry(character: character, actor: actor)
            }
        }

        return nil
    }
}
