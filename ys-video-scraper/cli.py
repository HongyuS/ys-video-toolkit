"""
命令行接口与子命令编排

子命令：
  sync    增量（默认）或全量同步文章到 SQLite 数据库
  export  将数据库导出为 JSON 文件或标准输出

GUI 集成说明：
  - 进度 / 日志统一写入 stderr（Console(stderr=True)）
  - stdout 保持干净，仅在 --json-summary / --stdout 时输出机器可读 JSON
  - 使用 --db 指定数据库路径，供外部进程管理
  - 退出码：0 成功，1 失败
"""

from __future__ import annotations

import argparse
import asyncio
import json
import sys
from datetime import UTC, datetime
from pathlib import Path
from typing import TYPE_CHECKING, cast

from rich.console import Console
from rich.progress import (
    BarColumn,
    MofNCompleteColumn,
    Progress,
    SpinnerColumn,
    TaskProgressColumn,
    TextColumn,
    TimeElapsedColumn,
)
from rich.table import Table

from cover_enrichment import CoverEnhancementStats, enrich_article_covers
from scraper import FetchProgressTarget, fetch_articles
from storage import ArticleStore

if TYPE_CHECKING:
    from models import VideoArticle

_DEFAULT_DB = Path("articles.db")
_URL_PREVIEW_LEN = 55


# ── sync 子命令 ───────────────────────────────────────────────────────────────

async def _cmd_sync(args: argparse.Namespace, console: Console) -> int:
    db_path = Path(cast("str", args.db))
    full: bool = bool(args.full)
    max_pages: int = int(args.pages)
    page_size: int = int(args.page_size)
    concurrency: int = int(args.concurrency)
    quiet: bool = bool(args.quiet)
    json_summary: bool = bool(args.json_summary)

    store = ArticleStore(db_path)

    # 增量模式：使用上次记录的第 1 页最大 ID（含非视频文章）作为早退基准
    stop_id = 0 if full else int(await store.get_meta("last_page1_max_id") or "0")

    if not quiet:
        mode = "全量" if full else "增量"
        console.print(f"[bold cyan]原神官网视频同步[/bold cyan]  模式={mode}  数据库={db_path}")

    with Progress(
        SpinnerColumn(),
        TextColumn("[progress.description]{task.description}"),
        BarColumn(),
        MofNCompleteColumn(),
        TaskProgressColumn(),
        TimeElapsedColumn(),
        console=console,
        disable=quiet,
    ) as progress:
        task_id = progress.add_task("拉取文章列表 …", total=None)
        articles, page1_max_id = await fetch_articles(
            max_pages=max_pages,
            page_size=page_size,
            concurrency=concurrency,
            stop_if_max_id_known=stop_id,
            progress_target=FetchProgressTarget(progress=progress, task_id=task_id),
        )

    cover_stats = await enrich_article_covers(articles, concurrency=min(3, concurrency))

    added, updated = await store.upsert(articles)
    total_in_db = await store.count()
    now = datetime.now(tz=UTC).isoformat()
    await store.set_meta("last_sync", now)
    if page1_max_id > 0:
        await store.set_meta("last_page1_max_id", str(page1_max_id))

    if json_summary:
        # 机器可读摘要 → stdout（stderr 仍有进度条）
        print(json.dumps({"added": added, "updated": updated, "total": total_in_db}))
    elif not quiet:
        if not articles:
            console.print("[green]已是最新，无需更新[/green]")
        else:
            console.print(
                f"\n[bold green]✓ 完成[/bold green]  "
                f"新增 [bold]{added}[/bold]  更新 [bold]{updated}[/bold]  "
                f"数据库总计 [bold]{total_in_db}[/bold] 篇\n"
            )
            _print_cover_enhancement_summary(cover_stats, console)
            if added > 0:
                _print_preview(articles[:10], console)

    return 0


# ── export 子命令 ─────────────────────────────────────────────────────────────

async def _cmd_export(args: argparse.Namespace, console: Console) -> int:
    db_path = Path(cast("str", args.db))
    to_stdout: bool = bool(args.stdout)
    out_path = Path(cast("str", args.output)) if args.output else None

    store = ArticleStore(db_path)

    if to_stdout:
        text = await store.export_json(path=None)
        print(text)
    else:
        dest = out_path or Path("articles_export.json")
        await store.export_json(path=dest)
        console.print(f"[green]导出完成：{dest}[/green]")

    return 0


# ── 辅助输出 ──────────────────────────────────────────────────────────────────

def _print_preview(articles: list[VideoArticle], console: Console) -> None:
    table = Table(title=f"新增视频文章预览（前 {len(articles)} 条）", show_lines=True)
    table.add_column("ID", style="dim", width=8)
    table.add_column("标题", max_width=36)
    table.add_column("发布时间", width=20)
    table.add_column("视频链接（前 55 字符）", max_width=57)

    for a in articles:
        suffix = "…" if len(a.video_url) > _URL_PREVIEW_LEN else ""
        url_preview = a.video_url[:_URL_PREVIEW_LEN] + suffix
        table.add_row(str(a.article_id), a.title, a.publish_time, url_preview)

    console.print(table)


def _print_cover_enhancement_summary(stats: CoverEnhancementStats, console: Console) -> None:
    if stats.checked == 0:
        return

    if stats.replaced == 0 and stats.missing_candidates == 0 and stats.failures == 0:
        return

    console.print(
        "[dim]封面增强："
        f"检查 {stats.checked} 篇，"
        f"替换 {stats.replaced} 篇（opus {stats.replaced_from_opus} / "
        f"archive {stats.replaced_from_archive}），"
        f"无候选 {stats.missing_candidates} 篇，"
        f"失败 {stats.failures} 篇[/dim]"
    )


# ── 解析器构建 ────────────────────────────────────────────────────────────────

def build_parser() -> argparse.ArgumentParser:
    """构建并返回命令行参数解析器"""
    parser = argparse.ArgumentParser(
        prog="scraper",
        description="原神官网视频信息抓取工具",
        formatter_class=argparse.RawDescriptionHelpFormatter,
        epilog=(
            "GUI 集成示例：\n"
            "  scraper sync --db /path/to/db.sqlite --quiet --json-summary\n"
            "  scraper export --db /path/to/db.sqlite --stdout\n"
        ),
    )
    parser.add_argument("--db", default=str(_DEFAULT_DB), metavar="PATH", help="SQLite 数据库路径")

    sub = parser.add_subparsers(dest="command", metavar="COMMAND")

    # sync
    p_sync = sub.add_parser("sync", help="同步视频文章到本地数据库")
    p_sync.add_argument("--full", action="store_true", help="全量重新抓取（默认为增量）")
    p_sync.add_argument(
        "--pages", type=int, default=0, metavar="N", help="最多抓取页数（0=全部）"
    )
    p_sync.add_argument("--page-size", type=int, default=100, dest="page_size")
    p_sync.add_argument("--concurrency", type=int, default=5, metavar="N")
    p_sync.add_argument("--quiet", action="store_true", help="静默模式，不输出进度")
    p_sync.add_argument(
        "--json-summary",
        action="store_true",
        dest="json_summary",
        help=(
            '同步完成后向 stdout 输出 JSON 摘要（供 GUI 调用）'
            '，格式：{"added":N,"updated":N,"total":N}'
        ),
    )

    # export
    p_export = sub.add_parser("export", help="将数据库导出为 JSON")
    p_export.add_argument("--output", "-o", default=None, metavar="PATH", help="输出文件路径")
    p_export.add_argument("--stdout", action="store_true", help="输出到标准输出（供 GUI 读取）")

    return parser


# ── 顶层入口 ──────────────────────────────────────────────────────────────────

def main() -> None:
    """命令行入口"""
    # stderr 输出进度/日志，保持 stdout 干净，方便 GUI 通过管道读取数据
    console = Console(stderr=True)
    parser = build_parser()
    args = parser.parse_args()

    if args.command is None:
        parser.print_help()
        sys.exit(0)

    async def _run() -> int:
        if args.command == "sync":
            return await _cmd_sync(args, console)
        if args.command == "export":
            return await _cmd_export(args, console)
        return 1

    sys.exit(asyncio.run(_run()))
