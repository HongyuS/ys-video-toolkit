"""
原神官网新闻 HTTP 抓取与 HTML 解析

API 信息（逆向自 ys.mihoyo.com/main/_nuxt/72f2b0b.js）:
  - 基础 URL:   https://act-api-takumi-static.mihoyo.com/content_v2_user
  - App Key:    16471662a82d418a
  - App ID:     43
  - 频道 LATEST: 719（最新新闻，包含全部文章）
"""

from __future__ import annotations

import asyncio
import math
from typing import TYPE_CHECKING, Any, cast

import httpx
from bs4 import BeautifulSoup, Tag

from models import VideoArticle

if TYPE_CHECKING:
    from rich.progress import Progress, TaskID

# ── API 常量 ──────────────────────────────────────────────────────────────────
_API_BASE = "https://act-api-takumi-static.mihoyo.com/content_v2_user"
_APP_KEY = "16471662a82d418a"
_APP_ID = 43
_CHANNEL_LATEST = 719
_LANG = "zh-cn"
_NEWS_DETAIL_BASE = "https://ys.mihoyo.com/main/news/detail"

_HEADERS: dict[str, str] = {
    "Referer": "https://ys.mihoyo.com/",
    "User-Agent": (
        "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) "
        "AppleWebKit/537.36 (KHTML, like Gecko) "
        "Chrome/131.0.0.0 Safari/537.36"
    ),
}


# ── HTTP 请求 ─────────────────────────────────────────────────────────────────

async def _fetch_page(
    client: httpx.AsyncClient,
    page: int,
    page_size: int,
) -> dict[str, Any]:
    """获取第 page 页的文章列表，返回 API data 字段"""
    resp = await client.get(
        f"{_API_BASE}/app/{_APP_KEY}/getContentList",
        params={
            "iAppId": _APP_ID,
            "iChanId": _CHANNEL_LATEST,
            "iPageSize": page_size,
            "iPage": page,
            "sLangKey": _LANG,
        },
        headers=_HEADERS,
        timeout=30.0,
    )
    resp.raise_for_status()
    payload: dict[str, Any] = resp.json()
    if payload.get("retcode") != 0:
        msg = f"API 返回错误: {payload}"
        raise RuntimeError(msg)
    return cast("dict[str, Any]", payload["data"])


# ── HTML 解析 ─────────────────────────────────────────────────────────────────

def _tag_str(tag: Tag, attr: str, default: str = "") -> str:
    """安全读取 BS4 Tag 的属性，处理 str | list[str] | None 的返回类型"""
    val = tag.get(attr, default)
    if isinstance(val, list):
        return str(val[0]) if val else default
    return str(val) if val else default


def _parse_article(raw: dict[str, Any]) -> VideoArticle | None:
    """
    解析单篇文章原始数据，若含 <video> 标签则返回 VideoArticle，否则返回 None。

    视频嵌入格式：<video src="...mp4" poster="...png" ...>
    """
    content_html: str = raw.get("sContent") or ""
    if "<video" not in content_html:
        return None

    soup = BeautifulSoup(content_html, "lxml")
    video_tags = [t for t in soup.find_all("video") if isinstance(t, Tag)]
    if not video_tags:
        return None

    primary = video_tags[0]
    video_url = _tag_str(primary, "src")

    # fallback：从 <source> 子元素获取
    if not video_url:
        source = primary.find("source")
        if isinstance(source, Tag):
            video_url = _tag_str(source, "src")

    if not video_url:
        return None

    video_cover: str | None = _tag_str(primary, "poster") or None

    # 额外视频（文章含多个 <video>）
    extra_videos: list[dict[str, str | None]] = []
    for tag in video_tags[1:]:
        src = _tag_str(tag, "src")
        if not src:
            src_el = tag.find("source")
            if isinstance(src_el, Tag):
                src = _tag_str(src_el, "src")
        if src:
            extra_videos.append({"video_url": src, "video_cover": _tag_str(tag, "poster") or None})

    # 描述：移除 <video> 后提取段落纯文本
    for v in soup.find_all("video"):
        v.decompose()

    paragraphs = [p.get_text(strip=True) for p in soup.find_all("p") if p.get_text(strip=True)]
    # 截断通用尾部"关于《原神》"段落
    try:
        cut = next(i for i, t in enumerate(paragraphs) if t.startswith("关于《原神》"))
        paragraphs = paragraphs[:cut]
    except StopIteration:
        pass

    article_id = int(raw["iInfoId"])
    return VideoArticle(
        article_id=article_id,
        title=str(raw["sTitle"]),
        publish_time=str(raw.get("dtStartTime") or raw.get("dtCreateTime") or ""),
        article_url=f"{_NEWS_DETAIL_BASE}/{article_id}",
        video_url=video_url,
        video_cover=video_cover,
        description="\n".join(paragraphs).strip(),
        extra_videos=extra_videos,
    )


# ── 分页并发抓取 ──────────────────────────────────────────────────────────────

async def fetch_articles(
    *,
    max_pages: int = 0,
    page_size: int = 100,
    concurrency: int = 5,
    stop_if_max_id_known: int = 0,
    progress: Progress,
    task_id: TaskID,
) -> tuple[list[VideoArticle], int]:
    """
    并发拉取所有文章页并解析，返回 (videos, page1_max_id)。

    page1_max_id 是第 1 页所有文章（包括非视频）的最大 article_id，
    供调用方存入 sync_meta 以作下次增量早退的基准。

    stop_if_max_id_known:
        若 > 0，先检查第 1 页；若第 1 页所有 article_id 均 ≤ 该值，
        则视为无新内容，立即返回 ([], page1_max_id)（增量模式提前退出优化）。
    """
    semaphore = asyncio.Semaphore(concurrency)

    async with httpx.AsyncClient() as client:
        # ── 第 1 页：获取 total 并判断是否早退 ──────────────────────────────
        first_data = await _fetch_page(client, 1, page_size)
        total: int = int(first_data["iTotal"])
        total_pages = math.ceil(total / page_size)
        if max_pages > 0:
            total_pages = min(total_pages, max_pages)

        progress.update(task_id, total=total_pages)
        progress.advance(task_id)

        first_items: list[dict[str, Any]] = cast("list[dict[str, Any]]", first_data["list"])

        # 增量早退：第 1 页最新 ID ≤ 已知最大 ID → 无需继续
        page1_max_id = max((int(item["iInfoId"]) for item in first_items), default=0)
        if stop_if_max_id_known > 0 and page1_max_id <= stop_if_max_id_known:
            progress.update(task_id, completed=total_pages)
            return [], page1_max_id

        # ── 并发拉取第 2~N 页 ────────────────────────────────────────────────
        async def fetch_one(p: int) -> list[dict[str, Any]]:
            async with semaphore:
                data = await _fetch_page(client, p, page_size)
                progress.advance(task_id)
                return cast("list[dict[str, Any]]", data["list"])

        remaining: list[list[dict[str, Any]]] = []
        if total_pages > 1:
            tasks: list[asyncio.Task[list[dict[str, Any]]]] = [
                asyncio.create_task(fetch_one(p)) for p in range(2, total_pages + 1)
            ]
            remaining = list(await asyncio.gather(*tasks))

    # ── 解析所有页 ────────────────────────────────────────────────────────────
    results: list[VideoArticle] = []
    for item in first_items:
        article = _parse_article(item)
        if article:
            results.append(article)
    for page_items in remaining:
        for item in page_items:
            article = _parse_article(item)
            if article:
                results.append(article)

    return results, page1_max_id

