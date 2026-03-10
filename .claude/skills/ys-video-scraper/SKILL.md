---
name: ys-video-scraper
description: 原神官网视频信息抓取工具（Python + Nuitka），负责从 ys.mihoyo.com 抓取视频文章数据并存入 SQLite 数据库。提供构建、运行、GUI 集成等完整指南。当需要编译 scraper 二进制、运行同步命令、了解数据库 schema 或调试 scraper 时使用。
compatibility: 需要 Python 3.12+、uv 包管理器、Nuitka（仅编译时）
metadata:
  author: teyvat
  version: "1.1"
---

# ys-video-scraper 技能指南

原神官网视频信息抓取工具，基于 Python 构建，负责从 ys.mihoyo.com 抓取视频文章数据并存入 SQLite 数据库。

## 项目位置

```
ys-video-toolkit/ys-video-scraper/
```

## 技术栈

- **语言**: Python 3.12+
- **包管理器**: [uv](https://docs.astral.sh/uv/)
- **HTTP 客户端**: httpx (async)
- **HTML 解析**: BeautifulSoup4 + lxml
- **数据库**: aiosqlite (async SQLite)
- **CLI 输出**: Rich
- **编译打包**: Nuitka (编译为独立二进制)

## 数据库 Schema

```sql
CREATE TABLE IF NOT EXISTS articles (
    article_id   INTEGER PRIMARY KEY,
    title        TEXT    NOT NULL,
    publish_time TEXT    NOT NULL,
    article_url  TEXT    NOT NULL,
    video_url    TEXT    NOT NULL,
    video_cover  TEXT,
    description  TEXT    NOT NULL,
    extra_videos TEXT    NOT NULL DEFAULT '[]',   -- JSON array
    fetched_at   TEXT    NOT NULL
);

CREATE TABLE IF NOT EXISTS sync_meta (
    key   TEXT PRIMARY KEY,
    value TEXT NOT NULL
);
```

- `extra_videos` 存储 JSON 数组，每个元素为 `{"video_url": "...", "video_cover": "..."}`
- `fetched_at` 为 ISO 8601 UTC 时间戳
- `article_id` 降序排列即为最新文章优先

## 环境配置

```bash
cd ys-video-scraper

# 安装依赖（uv 会自动创建 .venv）
uv sync

# 安装开发依赖
uv sync --group dev
```

## 运行方式

### 开发模式（通过 uv）

```bash
# 增量同步（默认）
uv run main.py sync

# 全量同步
uv run main.py sync --full

# 指定数据库路径
uv run main.py --db /path/to/articles.db sync

# 静默模式 + JSON 摘要（适合 GUI 集成）
uv run main.py --db /path/to/articles.db sync --quiet --json-summary
# stdout 输出: {"added": N, "updated": N, "total": N}

# 导出为 JSON
uv run main.py export --stdout
uv run main.py export -o articles.json
```

### 编译为二进制

```bash
# 执行编译脚本
bash build.sh

# 编译产物位于 dist/scraper
./dist/scraper sync --help
./dist/scraper --db /path/to/db sync --quiet --json-summary
```

## GUI 集成说明

供 ys-video-player 调用时的关键约定：

1. **进程调用**: `scraper --db <DB_PATH> sync --quiet --json-summary`
2. **stdout**: 仅输出 JSON 摘要 `{"added": N, "updated": N, "total": N}`
3. **stderr**: 进度/日志信息（可忽略）
4. **退出码**: 0 成功，1 失败
5. **数据库锁**: scraper 运行期间会持有 SQLite 写锁，GUI 应在 scraper 完成后再读取数据库

### 与 ys-video-player 的最新打包约定

- `ys-video-player` **不再手动组装 `dist/天空岛档案.app`**
- scraper 的职责仍然不变：产出 `dist/scraper`
- `ys-video-player/build.sh` / `ys-video-player/run.sh` 会把该二进制同步到 SwiftPM 自动生成的 App Bundle：
  - `.build/debug/天空岛档案.app/Contents/MacOS/scraper`
  - `.build/release/天空岛档案.app/Contents/MacOS/scraper`
- 因此，若 Agent 在调试播放器联调问题，应该优先确认 `ys-video-scraper/dist/scraper` 是否已更新，而不是去查一个独立的 `dist/*.app`

## 代码质量

```bash
# 类型检查
uv run mypy .

# 代码格式化和检查
uv run ruff check .
uv run ruff format .
```
