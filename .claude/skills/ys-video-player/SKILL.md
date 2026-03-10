---
name: ys-video-player
description: 天空岛档案 macOS SwiftUI 应用的开发、构建与测试指南。包含项目结构、SPM 依赖管理、Xcode CLI 构建命令、Swift Testing 测试方法、SQLiteData 数据库集成、scraper 调用、图片缓存等完整说明。当开发或调试 ys-video-player 时使用。
compatibility: 需要 macOS 15+、Xcode（含 Swift 6.2 工具链）
metadata:
  author: teyvat
  version: "1.2"
---

# ys-video-player 技能指南

---

## ⚠️ Agent 强制行为规范

**每次修改代码之后，Agent 必须立即执行以下步骤，不得遗漏：**

1. **用 `bash run.sh` 一步完成构建 + 启动**，禁止把 `swift build` 与 `run.sh --no-build` 拆开当作等价流程
2. **修复编译错误后再返回**：如有报错，必须修复到 `Build complete!` 为止，才能停止
3. **禁止静默完成**：不允许仅描述"已修改文件"后放弃控制权——用户需要看到验证结果

```bash
# ✅ 唯一正确的验证流程（构建 + 启动 SwiftPM 自动生成的 App Bundle）
cd /Users/hongyushi/Data/Teyvat/ys-video-toolkit/ys-video-player
bash run.sh
```

```bash
# ✅ 只更新开发期 App Bundle，不启动窗口
cd /Users/hongyushi/Data/Teyvat/ys-video-toolkit/ys-video-player
bash run.sh --build-only

# ✅ 统一测试入口
cd /Users/hongyushi/Data/Teyvat/ys-video-toolkit/ys-video-player
bash test.sh
```

### ❌ 严禁的错误流程

```bash
# ❌ 错误！不要把“构建二进制”和“运行已有 Bundle”拼成伪工作流
swift build
bash run.sh --no-build   # ← 启动的是旧 Bundle，新代码根本没有生效

# ❌ 错误！同上
swift build && bash run.sh --no-build
```

**原因**：当前项目只认 **SwiftPM 自动生成的 App Bundle**（`.build/<config>/天空岛档案.app`）。`run.sh` / `build.sh` 会在该 Bundle 内同步 `scraper`，而 `swift build` 本身不保证你重新打开的是最新、已同步依赖的 Bundle。

`--no-build` 仅用于：**不修改代码**、只想重新打开已有 Bundle 时（如 App 意外退出需要重启）。

### ✅ 当前唯一认可的 Bundle 约定

- **开发/调试 Bundle**：`.build/debug/天空岛档案.app`
- **发布 Bundle**：`.build/release/天空岛档案.app`
- 在 Apple Silicon 上，`.build/debug` / `.build/release` 往往是指向 `.build/arm64-apple-macosx/<config>` 的符号链接
- **不再手动组装 `dist/天空岛档案.app`**
- `build.sh` 是 **唯一** 的 Bundle 准备入口；`run.sh` 在需要构建时会复用 `build.sh --debug`
- `build.sh` / `run.sh` 只会对 SwiftPM 自动生成的 Bundle 做“补同步 scraper”这一步

---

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

# 构建 Debug/Release 二进制（主要供编辑器调试任务使用）
swift build --product YSVideoPlayer
swift build -c release --product YSVideoPlayer

# 统一测试入口
bash test.sh

# 准备 SwiftPM 自动生成的 App Bundle
bash build.sh --debug
bash build.sh

# 开发期运行（推荐）
bash run.sh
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
# 推荐：统一测试入口
bash test.sh

# 带覆盖率
bash test.sh --coverage

# 运行特定测试
bash test.sh --filter ImageCache

# Xcode CLI
xcodebuild test -scheme YSVideoPlayerTests -destination 'platform=macOS'

# 直接使用 Swift CLI（仅在明确需要时）
swift test --parallel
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
2. App Bundle 同目录（`Contents/MacOS/scraper`）
3. Bundle 资源
4. 开发路径 `../ys-video-scraper/dist/scraper`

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

### VS Code / Agent 推荐入口

- 默认构建任务：`ys-video-player: Build Debug App Bundle`
- 调试前置任务：`ys-video-player: Build Debug SwiftPM App`
- 测试任务：`ys-video-player: Test`
- 如需只准备 Bundle，不启动 UI，优先使用 `bash run.sh --build-only`

---

## 调试与日志工作流

### run.sh 已内置实时日志

`run.sh` 内部同时启动 `log stream` 和 App，**终端直接可见所有系统日志**：

```bash
# 构建 + 启动 SwiftPM 自动生成的 App Bundle（日志实时到终端）
cd ys-video-player
bash run.sh

# 只更新 Bundle，不启动
bash run.sh --build-only

# 仅调试不重新构建
bash run.sh --no-build
```

`run.sh` 工作原理：

1. 调用 `build.sh --debug`，统一完成 Debug Bundle 准备与 scraper 同步
2. 后台启动 `log stream --predicate 'process == "YSVideoPlayer"' --level debug`
3. `open -W` 阻塞等待 App 退出
4. App 退出后自动 `kill` 日志流进程

### 手动查看日志（App 已在运行时）

```bash
# 实时流式输出 App 日志
log stream --predicate 'process == "YSVideoPlayer"' --level debug

# 查询最近 5 分钟的 fault/error
log show --predicate 'process == "YSVideoPlayer"' --last 5m --style compact \
  | grep -E "fault|error|SIGABRT|EXC_BAD|assert"
```

### 崩溃报告位置

```
/Library/Logs/DiagnosticReports/YSVideoPlayer_*.diag
```

---

## 已知问题与解决方案

### SwiftUI `VideoPlayer` 在 SPM 构建中崩溃

**现象**：点击视频卡片后 App 立即崩溃，日志报：

```
failed to demangle superclass of VideoPlayerView from mangled name 'So12AVPlayerViewC': unknown error
```

**原因**：SwiftUI `VideoPlayer` 继承 `AVKit.AVPlayerView`，SPM 构建的二进制在运行时找不到父类，类注册失败。

**解决方案**（已实施）：

1. `Package.swift` 中为 `YSVideoPlayerCore` 显式链接 AVKit/AVFoundation：
   ```swift
   linkerSettings: [
       .linkedFramework("AVKit"),
       .linkedFramework("AVFoundation"),
   ]
   ```
2. `VideoDetailView.swift` 用 `NSViewRepresentable` 包裹 `AVPlayerView`，完全绕开 SwiftUI `VideoPlayer`：
   ```swift
   private struct AVPlayerViewRepresentable: NSViewRepresentable {
       let player: AVPlayer
       func makeNSView(context: Context) -> AVPlayerView {
           let view = AVPlayerView()
           view.player = player
           view.controlsStyle = .inline
           return view
       }
       func updateNSView(_ nsView: AVPlayerView, context: Context) {
           nsView.player = player
       }
   }
   ```

> **结论**：在此项目中，凡需要视频播放器，均使用 `AVPlayerViewRepresentable`，禁止使用 SwiftUI `VideoPlayer`。

### `navigationDestination` 必须挂在导航栈视图上

**错误做法**：将 `.navigationDestination` 放在 `ScrollView` 或 `WaterfallGrid` 内部 → 崩溃。

**正确做法**：挂在 `Group`（`NavigationStack` 的直接子视图）的修饰符链上，与 `.navigationTitle` 同级：

```swift
// ✅ 正确
Group { ... }
    .navigationDestination(for: Article.self) { article in
        VideoDetailView(article: article)
    }
    .navigationTitle("天空岛档案")
```
