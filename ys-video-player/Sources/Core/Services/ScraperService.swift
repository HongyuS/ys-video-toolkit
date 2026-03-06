import Foundation

public struct SyncSummary: Codable, Sendable {
    public let added: Int
    public let updated: Int
    public let total: Int
}

public enum ScraperError: Error, LocalizedError, Sendable {
    case binaryNotFound
    case executionFailed(String)

    public var errorDescription: String? {
        switch self {
        case .binaryNotFound:
            "找不到 scraper 二进制文件。请设置 SCRAPER_PATH 环境变量或编译 ys-video-scraper。"
        case .executionFailed(let msg):
            "Scraper 执行失败: \(msg)"
        }
    }
}

public actor ScraperService {
    public static let shared = ScraperService()

    /// 运行 scraper sync，返回同步摘要
    public func runSync(dbPath: URL) async throws -> SyncSummary {
        guard let scraperURL = findScraperBinary() else {
            throw ScraperError.binaryNotFound
        }

        return try await withCheckedThrowingContinuation { continuation in
            let process = Process()
            process.executableURL = scraperURL
            process.arguments = [
                "--db", dbPath.path,
                "sync", "--quiet", "--json-summary",
            ]

            let stdoutPipe = Pipe()
            let stderrPipe = Pipe()
            process.standardOutput = stdoutPipe
            process.standardError = stderrPipe

            process.terminationHandler = { _ in
                let outputData = stdoutPipe.fileHandleForReading.readDataToEndOfFile()
                let errorData = stderrPipe.fileHandleForReading.readDataToEndOfFile()

                guard process.terminationStatus == 0 else {
                    let errorStr =
                        String(data: errorData, encoding: .utf8)
                        ?? "退出码 \(process.terminationStatus)"
                    continuation.resume(throwing: ScraperError.executionFailed(errorStr))
                    return
                }

                do {
                    let summary = try JSONDecoder().decode(SyncSummary.self, from: outputData)
                    continuation.resume(returning: summary)
                } catch {
                    continuation.resume(
                        throwing: ScraperError.executionFailed("无法解析 JSON 输出: \(error)"))
                }
            }

            do {
                try process.run()
            } catch {
                continuation.resume(throwing: ScraperError.executionFailed("启动进程失败: \(error)"))
            }
        }
    }

    private func findScraperBinary() -> URL? {
        // 1. 环境变量
        if let path = ProcessInfo.processInfo.environment["SCRAPER_PATH"] {
            let url = URL(fileURLWithPath: path)
            if FileManager.default.isExecutableFile(atPath: url.path) {
                return url
            }
        }

        // 2. App Bundle 同目录（Contents/MacOS/scraper）
        if let execURL = Bundle.main.executableURL {
            let sibling = execURL.deletingLastPathComponent().appendingPathComponent("scraper")
            if FileManager.default.isExecutableFile(atPath: sibling.path) {
                return sibling
            }
        }

        // 3. Bundle Resources（兜底）
        if let bundled = Bundle.main.url(forResource: "scraper", withExtension: nil),
            FileManager.default.isExecutableFile(atPath: bundled.path)
        {
            return bundled
        }

        // 4. 开发路径（相对于当前工作目录或可执行文件所在目录）
        let cwd = FileManager.default.currentDirectoryPath
        let execDir = Bundle.main.executableURL?.deletingLastPathComponent().path ?? cwd
        let devPaths = [
            "\(cwd)/../ys-video-scraper/dist/scraper",
            "\(cwd)/ys-video-scraper/dist/scraper",
            "\(execDir)/../../../../../../ys-video-scraper/dist/scraper",  // swift run layout
        ]
        for path in devPaths {
            let resolved = URL(fileURLWithPath: path).standardizedFileURL
            if FileManager.default.isExecutableFile(atPath: resolved.path) {
                return resolved
            }
        }

        return nil
    }
}
