import Foundation
import Observation
import SQLiteData

@Observable
@MainActor
public final class VideoStore {
    public enum State: Sendable {
        case loading
        case loaded
        case empty
        case error(String)
    }

    public private(set) var articles: [Article] = []
    public private(set) var state: State = .loading
    public private(set) var isRefreshing = false

    private let dbURL: URL

    public init(dbURL: URL = AppPaths.databaseURL) {
        self.dbURL = dbURL
    }

    /// 首次加载：如果数据库不存在则先运行 scraper
    public func initialLoad() async {
        state = .loading

        if !FileManager.default.fileExists(atPath: dbURL.path) {
            do {
                _ = try await ScraperService.shared.runSync(dbPath: dbURL)
            } catch {
                state = .error("首次同步失败: \(error.localizedDescription)")
                return
            }
        }

        loadFromDatabase()
    }

    /// 刷新：运行 scraper 后重新加载
    public func refresh() async {
        isRefreshing = true
        defer { isRefreshing = false }

        do {
            _ = try await ScraperService.shared.runSync(dbPath: dbURL)
            loadFromDatabase()
        } catch {
            state = .error("刷新失败: \(error.localizedDescription)")
        }
    }

    private func loadFromDatabase() {
        guard FileManager.default.fileExists(atPath: dbURL.path) else {
            articles = []
            state = .empty
            return
        }

        do {
            let dbQueue = try DatabaseQueue(path: dbURL.path)
            articles = try dbQueue.read { db in
                try Article
                    .order { $0.publishTime.desc() }
                    .fetchAll(db)
            }
            state = articles.isEmpty ? .empty : .loaded
        } catch {
            state = .error("读取数据库失败: \(error.localizedDescription)")
        }
    }
}
