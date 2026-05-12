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
from dataclasses import dataclass
from typing import TYPE_CHECKING, Any, cast

import httpx
from bs4 import BeautifulSoup, NavigableString, Tag

from models import VideoArticle
from official_cover import resolve_official_cover

if TYPE_CHECKING:
    from rich.progress import Progress, TaskID


@dataclass(slots=True)
class FetchProgressTarget:
    """抓取流程使用的进度条目标。"""

    progress: Progress
    task_id: TaskID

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


async def _fetch_article_detail(client: httpx.AsyncClient, article_id: int) -> dict[str, Any]:
    """获取单篇文章详情。"""
    resp = await client.get(
        f"{_API_BASE}/app/{_APP_KEY}/getContent",
        params={
            "iAppId": _APP_ID,
            "iInfoId": article_id,
            "sLangKey": _LANG,
            "iAround": 0,
        },
        headers=_HEADERS,
        timeout=30.0,
    )
    resp.raise_for_status()
    payload: dict[str, Any] = resp.json()
    if payload.get("retcode") != 0:
        msg = f"详情 API 返回错误: {payload}"
        raise RuntimeError(msg)
    return cast("dict[str, Any]", payload["data"])


# ── HTML 解析 ─────────────────────────────────────────────────────────────────

def _tag_str(tag: Tag, attr: str, default: str = "") -> str:
    """安全读取 BS4 Tag 的属性，处理 str | list[str] | None 的返回类型"""
    val = tag.get(attr, default)
    if isinstance(val, list):
        return str(val[0]) if val else default
    return str(val) if val else default


def _extract_video_url(video_tag: Tag) -> str:
    """提取 video/src 或 source/src 中的视频地址。"""
    video_url = _tag_str(video_tag, "src")
    if video_url:
        return video_url

    source = video_tag.find("source")
    if isinstance(source, Tag):
        return _tag_str(source, "src")

    return ""


def _collect_extra_videos(video_tags: list[Tag]) -> list[dict[str, str | None]]:
    """收集文章中主视频之外的额外视频信息。"""
    extra_videos: list[dict[str, str | None]] = []
    for tag in video_tags[1:]:
        src = _extract_video_url(tag)
        if not src:
            continue
        extra_videos.append({"video_url": src, "video_cover": _tag_str(tag, "poster") or None})
    return extra_videos


def _extract_paragraph_text(paragraph: Tag) -> str:
    """提取单段正文文本，仅保留 <br> 对应的换行。"""
    fragments: list[str] = []
    for node in paragraph.descendants:
        if isinstance(node, Tag):
            if node.name == "br":
                fragments.append("\n")
            continue

        if not isinstance(node, NavigableString):
            continue

        text = str(node).replace("\xa0", " ")
        if fragments and fragments[-1].endswith("\n"):
            text = text.lstrip()

        if not text:
            continue

        if text.isspace():
            continue

        fragments.append(text)

    lines = [line.strip() for line in "".join(fragments).splitlines()]
    return "\n".join(lines).strip()


def _extract_description(soup: BeautifulSoup) -> str:
    """移除视频节点后提取正文描述。"""
    for video in soup.find_all("video"):
        video.decompose()

    paragraphs = [text for p in soup.find_all("p") if (text := _extract_paragraph_text(p))]
    try:
        cut = next(i for i, text in enumerate(paragraphs) if text.startswith("关于《原神》"))
        paragraphs = paragraphs[:cut]
    except StopIteration:
        pass

    return "\n".join(paragraphs).strip()


def _needs_detail_refresh(article: VideoArticle) -> bool:
    """仅对官网结果已明确失败的文章触发详情补查。"""
    if not article.video_cover:
        return True
    return article.cover_source in {"official_holder", "unresolved"}


def _cover_rank(article: VideoArticle) -> int:
    ranks = {
        "official_poster": 5,
        "official_ext": 4,
        "official_snapshot": 3,
        "official_content_image": 2,
        "official_holder": 1,
        "unresolved": 0,
    }
    return ranks.get(article.cover_source, 0)


def _should_replace_cover(current: VideoArticle, candidate: VideoArticle) -> bool:
    """判断详情补查结果是否优于列表结果。"""
    current_rank = _cover_rank(current)
    candidate_rank = _cover_rank(candidate)
    if candidate_rank != current_rank:
        return candidate_rank > current_rank
    if not current.video_cover and candidate.video_cover:
        return True
    if current.cover_confidence != candidate.cover_confidence:
        confidence_rank = {"none": 0, "low": 1, "medium": 2, "high": 3}
        return confidence_rank.get(candidate.cover_confidence, 0) > confidence_rank.get(
            current.cover_confidence,
            0,
        )
    return False


async def _refresh_low_confidence_articles(
    client: httpx.AsyncClient,
    articles: list[VideoArticle],
    *,
    concurrency: int,
) -> None:
    """对低置信文章补查详情，并在结果更优时替换封面。"""
    semaphore = asyncio.Semaphore(concurrency)

    async def refresh_one(index: int, article: VideoArticle) -> None:
        if not _needs_detail_refresh(article):
            return
        async with semaphore:
            try:
                detail_raw = await _fetch_article_detail(client, article.article_id)
            except (httpx.HTTPError, RuntimeError):
                return

        detail_article = _parse_article(detail_raw)
        if detail_article and _should_replace_cover(article, detail_article):
            articles[index] = detail_article

    tasks = [
        asyncio.create_task(refresh_one(index, article))
        for index, article in enumerate(articles)
    ]
    if tasks:
        await asyncio.gather(*tasks)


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
    video_url = _extract_video_url(primary)
    if not video_url:
        return None

    resolved_cover = resolve_official_cover(raw, soup=soup, primary_video=primary)
    extra_videos = _collect_extra_videos(video_tags)
    description = _extract_description(soup)

    article_id = int(raw["iInfoId"])
    return VideoArticle(
        article_id=article_id,
        title=str(raw["sTitle"]),
        publish_time=str(raw.get("dtStartTime") or raw.get("dtCreateTime") or ""),
        article_url=f"{_NEWS_DETAIL_BASE}/{article_id}",
        video_url=video_url,
        video_cover=resolved_cover.url,
        description=description,
        extra_videos=extra_videos,
        cover_source=resolved_cover.source,
        cover_confidence=resolved_cover.confidence,
    )


# ── 分页并发抓取 ──────────────────────────────────────────────────────────────

async def fetch_articles(
    *,
    max_pages: int = 0,
    page_size: int = 100,
    concurrency: int = 5,
    stop_if_max_id_known: int = 0,
    progress_target: FetchProgressTarget,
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

        progress_target.progress.update(progress_target.task_id, total=total_pages)
        progress_target.progress.advance(progress_target.task_id)

        first_items: list[dict[str, Any]] = cast("list[dict[str, Any]]", first_data["list"])

        # 增量早退：第 1 页最新 ID ≤ 已知最大 ID → 无需继续
        page1_max_id = max((int(item["iInfoId"]) for item in first_items), default=0)
        if stop_if_max_id_known > 0 and page1_max_id <= stop_if_max_id_known:
            progress_target.progress.update(progress_target.task_id, completed=total_pages)
            return [], page1_max_id

        # ── 并发拉取第 2~N 页 ────────────────────────────────────────────────
        async def fetch_one(p: int) -> list[dict[str, Any]]:
            async with semaphore:
                data = await _fetch_page(client, p, page_size)
                progress_target.progress.advance(progress_target.task_id)
                return cast("list[dict[str, Any]]", data["list"])

        remaining: list[list[dict[str, Any]]] = []
        if total_pages > 1:
            tasks: list[asyncio.Task[list[dict[str, Any]]]] = [
                asyncio.create_task(fetch_one(p)) for p in range(2, total_pages + 1)
            ]
            remaining = list(await asyncio.gather(*tasks))

        # ── 解析所有页 ────────────────────────────────────────────────────────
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

        await _refresh_low_confidence_articles(client, results, concurrency=min(3, concurrency))

    return results, page1_max_id

