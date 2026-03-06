import SQLiteData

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
