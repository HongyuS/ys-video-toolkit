---
name: ys-video-player
description: 天空岛档案 macOS SwiftUI 应用的开发、构建与测试指南。包含项目结构、SPM 依赖管理、Xcode CLI 构建命令、Swift Testing 测试方法、SQLiteData 数据库集成、scraper 调用、图片缓存等完整说明。当开发或调试 ys-video-player 时使用。
compatibility: 需要 macOS 15+、Xcode（含 Swift 6.2 工具链）
metadata:
  author: teyvat
  version: "1.0"
---

# ys-video-player 技能指南

天空岛档案 — 原神官网视频浏览器，macOS 原生 SwiftUI 应用。

## 项目位置

```
ys-video-toolkit/ys-video-player/
```

## 技术栈

- **语言**: Swift 6.2
- **UI 框架**: SwiftUI (macOS 原生)
- **最低系统版本**: macOS Sequoia 15.0
- **包管理**: Swift Package Manager
- **数据库**: [sqlite-data](https://github.com/pointfreeco/sqlite-data)（基于 GRDB + StructuredQueries）
- **测试框架**: Swift Testing（`import Testing`，使用 `@Test`、`#expect` 等 API）

## 项目结构

```
ys-video-player/
├── Package.swift                    # SPM 清单
├── Sources/
│   ├── Core/                        # 库目标 (YSVideoPlayerCore)
│   │   ├── Models/
│   │   │   └── Article.swift        # @Table 模型，映射 scraper 数据库
│   │   ├── Services/
│   │   │   ├── AppPaths.swift       # 应用路径常量
│   │   │   ├── ImageCacheService.swift  # 封面图片磁盘缓存
│   │   │   └── ScraperService.swift     # scraper 二进制调用
│   │   └── Views/
│   │       ├── CachedAsyncImage.swift   # 带缓存的异步图片加载
│   │       ├── ContentView.swift        # 主视图（瀑布流）
│   │       ├── SettingsView.swift       # 设置（缓存管理）
│   │       ├── VideoCardView.swift      # 视频卡片
│   │       ├── VideoStore.swift         # 视频数据状态管理
│   │       └── WaterfallGrid.swift      # 瀑布流布局组件
│   └── App/
│       └── YSVideoPlayerApp.swift   # @main 入口 (YSVideoPlayer)
└── Tests/
    └── YSVideoPlayerTests.swift     # 测试 (YSVideoPlayerTests)
```

### SPM Targets

| Target               | 类型       | 说明                       |
| -------------------- | ---------- | -------------------------- |
| `YSVideoPlayerCore`  | library    | 核心逻辑：模型、服务、视图 |
| `YSVideoPlayer`      | executable | App 入口点                 |
| `YSVideoPlayerTests` | test       | 依赖 Core 的单元测试       |

## 构建与运行

所有命令在 `ys-video-player/` 目录下执行。

### 使用 Swift CLI

```bash
# 解析依赖
swift package resolve

# 构建
swift build

# 运行
swift run YSVideoPlayer

# 发布构建
swift build -c release
```

### 使用 Xcode CLI 工具

```bash
# 构建（自动推导 scheme）
xcodebuild -scheme YSVideoPlayer -destination 'platform=macOS' build

# Release 构建
xcodebuild -scheme YSVideoPlayer -destination 'platform=macOS' -configuration Release build
```

### 在 Xcode IDE 中打开

```bash
open Package.swift
```

Xcode 会自动识别 SPM 项目结构，支持预览、调试等全部功能。

## 测试

使用 Apple 的 Swift Testing 框架（非 XCTest）。

### 运行测试

```bash
# Swift CLI
swift test

# Xcode CLI
xcodebuild test -scheme YSVideoPlayerTests -destination 'platform=macOS'

# 运行特定测试
swift test --filter "ImageCache"
```

### 编写测试

```swift
import Testing
@testable import YSVideoPlayerCore

@Test func myTest() {
    #expect(someValue == expected)
}

@Test func asyncTest() async throws {
    let result = try await someAsyncOperation()
    #expect(result != nil)
}
```

## 数据库集成

### @Table 模型映射

数据库由 ys-video-scraper 创建和管理，Swift 端使用 `@Table` 宏映射已有 schema：

```swift
import SQLiteData

@Table("articles")
struct Article {
    @Column("article_id", primaryKey: true)
    let articleId: Int
    var title: String = ""
    @Column("publish_time")
    var publishTime: String = ""
    // ...
}
```

- 使用 `@Table("tableName")` 指定表名
- 使用 `@Column("column_name")` 映射 snake_case 列名到 camelCase 属性
- 使用 `@Column("column_name", primaryKey: true)` 指定主键

### 读取数据

```swift
import SQLiteData

let dbQueue = try DatabaseQueue(path: dbPath)
let articles = try dbQueue.read { db in
    try Article.order { $0.articleId.desc() }.fetchAll(db)
}
```

## Scraper 集成

### 二进制查找顺序

1. 环境变量 `SCRAPER_PATH`
2. Bundle 资源
3. 开发路径 `../ys-video-scraper/dist/scraper`

### 调用方式

```swift
// Process 参数
["--db", dbPath, "sync", "--quiet", "--json-summary"]

// 解析 stdout JSON
struct SyncSummary: Codable {
    let added: Int
    let updated: Int
    let total: Int
}
```

## 图片缓存

- **缓存目录**: `~/Library/Caches/YSVideoPlayer/covers/`
- **缓存键**: URL 的 SHA256 哈希
- **二级缓存**: 内存 (Dictionary) + 磁盘 (文件)
- **设置页面**: 显示缓存大小，提供清空按钮

## 应用数据路径

| 用途     | 路径                                                      |
| -------- | --------------------------------------------------------- |
| 数据库   | `~/Library/Application Support/YSVideoPlayer/articles.db` |
| 图片缓存 | `~/Library/Caches/YSVideoPlayer/covers/`                  |

## 开发环境配置

### 环境变量

开发时设置 `SCRAPER_PATH` 指向编译好的 scraper 二进制：

```bash
export SCRAPER_PATH=/path/to/ys-video-scraper/dist/scraper
swift run YSVideoPlayer
```

### 先编译 scraper

```bash
cd ../ys-video-scraper
bash build.sh
# 产物: dist/scraper
```
