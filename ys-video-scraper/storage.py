"""
SQLite 持久化存储

表结构：
  articles   — 主表，以 article_id 为 PRIMARY KEY 支持 upsert
  sync_meta  — 键值元信息（如最后同步时间）
"""

from __future__ import annotations

import json
from contextlib import asynccontextmanager
from datetime import UTC, datetime
from typing import TYPE_CHECKING, Any

import aiosqlite

from models import VideoArticle

if TYPE_CHECKING:
    from collections.abc import AsyncIterator
    from pathlib import Path

# ── DDL ───────────────────────────────────────────────────────────────────────
_SETUP_SQL = """\
CREATE TABLE IF NOT EXISTS articles (
    article_id   INTEGER PRIMARY KEY,
    title        TEXT    NOT NULL,
    publish_time TEXT    NOT NULL,
    article_url  TEXT    NOT NULL,
    video_url    TEXT    NOT NULL,
    video_cover  TEXT,
    description  TEXT    NOT NULL,
    extra_videos TEXT    NOT NULL DEFAULT '[]',
    fetched_at   TEXT    NOT NULL
);

CREATE TABLE IF NOT EXISTS sync_meta (
    key   TEXT PRIMARY KEY,
    value TEXT NOT NULL
);
"""


class ArticleStore:
    """SQLite 文章存储（全 async 接口）"""

    def __init__(self, db_path: Path) -> None:
        """初始化存储，指定数据库文件路径（文件不存在时会自动创建）"""
        self._path = db_path

    @asynccontextmanager
    async def _open(self) -> AsyncIterator[aiosqlite.Connection]:
        """打开数据库连接，自动初始化 schema"""
        self._path.parent.mkdir(parents=True, exist_ok=True)
        async with aiosqlite.connect(self._path) as conn:
            await conn.executescript(_SETUP_SQL)
            yield conn

    # ── 读取 ──────────────────────────────────────────────────────────────────

    async def known_ids(self) -> frozenset[int]:
        """返回所有已知的 article_id"""
        async with self._open() as conn, conn.execute("SELECT article_id FROM articles") as cur:
            rows = list(await cur.fetchall())
        return frozenset(int(row[0]) for row in rows)

    async def max_id(self) -> int:
        """返回最大 article_id；数据库为空时返回 0"""
        _sql = "SELECT MAX(article_id) FROM articles"
        async with self._open() as conn, conn.execute(_sql) as cur:
            row: Any = await cur.fetchone()
        return int(row[0]) if row and row[0] is not None else 0

    async def count(self) -> int:
        """返回文章总数"""
        async with self._open() as conn, conn.execute("SELECT COUNT(*) FROM articles") as cur:
            row = await cur.fetchone()
        return int(row[0]) if row else 0

    async def all_articles(self) -> list[VideoArticle]:
        """返回所有文章，按 article_id 降序排列"""
        async with self._open() as conn, conn.execute(
            "SELECT article_id, title, publish_time, article_url,"
            " video_url, video_cover, description, extra_videos, fetched_at"
            " FROM articles ORDER BY article_id DESC"
        ) as cur:
            rows = await cur.fetchall()
        return [_row_to_article(row) for row in rows]

    async def get_meta(self, key: str) -> str | None:
        """读取 sync_meta 中的键值"""
        async with self._open() as conn, conn.execute(
            "SELECT value FROM sync_meta WHERE key = ?", (key,)
        ) as cur:
            row = await cur.fetchone()
        return str(row[0]) if row else None

    # ── 写入 ──────────────────────────────────────────────────────────────────

    async def upsert(self, articles: list[VideoArticle]) -> tuple[int, int]:
        """
        批量 upsert 文章。返回 (新增数, 更新数)。

        以 article_id 为主键；已存在则全字段覆盖，并更新 fetched_at。
        """
        if not articles:
            return 0, 0

        now = datetime.now(tz=UTC).isoformat()
        ids = [a.article_id for a in articles]

        async with self._open() as conn:
            # 一次查询批量判断哪些 ID 已存在
            placeholders = ",".join("?" * len(ids))
            async with conn.execute(
                f"SELECT article_id FROM articles WHERE article_id IN ({placeholders})",
                ids,
            ) as cur:
                existing_rows = list(await cur.fetchall())
            existing: frozenset[int] = frozenset(int(r[0]) for r in existing_rows)

            added = sum(1 for a in articles if a.article_id not in existing)
            updated = len(articles) - added

            for a in articles:
                a.fetched_at = now
                await conn.execute(
                    """\
                    INSERT INTO articles
                        (article_id, title, publish_time, article_url,
                         video_url, video_cover, description, extra_videos, fetched_at)
                    VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
                    ON CONFLICT(article_id) DO UPDATE SET
                        title        = excluded.title,
                        publish_time = excluded.publish_time,
                        article_url  = excluded.article_url,
                        video_url    = excluded.video_url,
                        video_cover  = excluded.video_cover,
                        description  = excluded.description,
                        extra_videos = excluded.extra_videos,
                        fetched_at   = excluded.fetched_at
                    """,
                    (
                        a.article_id,
                        a.title,
                        a.publish_time,
                        a.article_url,
                        a.video_url,
                        a.video_cover,
                        a.description,
                        json.dumps(a.extra_videos, ensure_ascii=False),
                        a.fetched_at,
                    ),
                )
            await conn.commit()

        return added, updated

    async def set_meta(self, key: str, value: str) -> None:
        """写入 sync_meta 键值"""
        async with self._open() as conn:
            await conn.execute(
                "INSERT OR REPLACE INTO sync_meta (key, value) VALUES (?, ?)",
                (key, value),
            )
            await conn.commit()

    # ── 导出 ──────────────────────────────────────────────────────────────────

    async def export_json(self, path: Path | None = None) -> str:
        """
        将所有文章序列化为 JSON 字符串。

        若传入 path，同时将内容写入该文件。
        """
        articles = await self.all_articles()
        text = json.dumps([a.to_dict() for a in articles], ensure_ascii=False, indent=2)
        if path is not None:
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text(text, encoding="utf-8")
        return text


# ── 内部工具 ──────────────────────────────────────────────────────────────────

def _row_to_article(row: Any) -> VideoArticle:
    """将数据库行（按列顺序）转换为 VideoArticle"""
    return VideoArticle(
        article_id=int(row[0]),
        title=str(row[1]),
        publish_time=str(row[2]),
        article_url=str(row[3]),
        video_url=str(row[4]),
        video_cover=str(row[5]) if row[5] is not None else None,
        description=str(row[6]),
        extra_videos=json.loads(str(row[7])),
        fetched_at=str(row[8]),
    )
