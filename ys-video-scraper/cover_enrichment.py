"""视频封面增强：在米游社封面缺失或纯黑时，回退到 B 站官方动态或视频封面。"""

from __future__ import annotations

import asyncio
import io
from dataclasses import dataclass
from typing import TYPE_CHECKING, Any, Literal, cast

import httpx
from PIL import Image, ImageStat, UnidentifiedImageError

from official_cover import is_official_url, is_placeholder_cover, looks_like_snapshot_cover

if TYPE_CHECKING:
    from models import VideoArticle

JSONDict = dict[str, Any]
CoverSource = Literal["opus", "archive"]

_BILI_OFFICIAL_HOST_MID = "401742377"
_BILI_SEARCH_URL = "https://api.bilibili.com/x/polymer/web-dynamic/v1/feed/space/search"
_BILI_FEATURES = (
    "itemOpusStyle,listOnlyfans,opusBigCover,onlyfansVote,"
    "forwardListHidden,decorationCard"
)
_BILI_WEB_LOCATION = "333.1387"
_BILI_HEADERS: dict[str, str] = {
    "User-Agent": (
        "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) "
        "AppleWebKit/537.36 (KHTML, like Gecko) "
        "Chrome/131.0.0.0 Safari/537.36"
    ),
    "Referer": "https://space.bilibili.com/401742377/search",
    "Origin": "https://space.bilibili.com",
}

_BLACK_MAX_LUMA_THRESHOLD = 8
_BLACK_MEAN_LUMA_THRESHOLD = 2.0
_BLACK_STDDEV_THRESHOLD = 2.0
_MIN_MATCH_SCORE = 60
_DEFAULT_CONCURRENCY = 3
_MAX_OPUS_IMAGE_HEIGHT_WIDTH_RATIO = 1.8
_OPUS_RELEASE_KEYWORDS = (
    "现已发布",
    "正式发布",
    "现已上线",
    "正式上线",
    "今日发布",
    "今日上线",
)
_OPUS_NON_COVER_KEYWORDS = (
    "回顾长图",
    "长图",
    "一图流",
    "总结",
    "汇总",
    "预告时间",
    "特别节目预告",
    "直播预告",
    "即将开启",
    "即将发布",
    "马上开始",
    "直播间地址",
    "直播间",
)


@dataclass(slots=True)
class CoverCandidate:
    """候选封面资源。"""

    source: CoverSource
    image_url: str
    score: int
    summary_text: str = ""
    desc_text: str = ""


@dataclass(slots=True)
class CoverEnhancementStats:
    """封面增强的统计信息，仅用于 CLI 的 stderr 摘要。"""

    checked: int = 0
    replaced: int = 0
    replaced_from_opus: int = 0
    replaced_from_archive: int = 0
    skipped: int = 0
    missing_candidates: int = 0
    failures: int = 0


async def enrich_article_covers(
    articles: list[VideoArticle],
    *,
    concurrency: int = _DEFAULT_CONCURRENCY,
) -> CoverEnhancementStats:
    """在不改变 CLI/GUI 契约的前提下，原地增强文章封面。"""
    if not articles:
        return CoverEnhancementStats()

    stats = CoverEnhancementStats()
    semaphore = asyncio.Semaphore(max(1, concurrency))

    async with httpx.AsyncClient(follow_redirects=True, timeout=20.0) as client:
        tasks = [
            asyncio.create_task(_enrich_one_article(article, client, semaphore, stats))
            for article in articles
        ]
        await asyncio.gather(*tasks)

    return stats


async def _enrich_one_article(
    article: VideoArticle,
    client: httpx.AsyncClient,
    semaphore: asyncio.Semaphore,
    stats: CoverEnhancementStats,
) -> None:
    async with semaphore:
        stats.checked += 1

        try:
            if not await _needs_cover_fallback(client, article):
                stats.skipped += 1
                return

            candidate = await _find_best_bilibili_cover(client, article.title)
            if candidate is None:
                stats.missing_candidates += 1
                return

            if candidate.image_url == article.video_cover:
                stats.skipped += 1
                return

            article.video_cover = candidate.image_url
            stats.replaced += 1
            if candidate.source == "opus":
                stats.replaced_from_opus += 1
            else:
                stats.replaced_from_archive += 1
        except Exception:  # noqa: BLE001
            stats.failures += 1


async def _needs_cover_fallback(  # noqa: PLR0911
    client: httpx.AsyncClient,
    article: VideoArticle,
) -> bool:
    cover_url = article.video_cover
    if not cover_url:
        return True

    if article.cover_source in {"official_ext", "official_poster", "official_content_image"}:
        return False

    if article.cover_source in {"official_snapshot", "official_holder"}:
        return True

    if is_placeholder_cover(cover_url):
        return True

    if looks_like_snapshot_cover(cover_url):
        return True

    if not is_official_url(cover_url):
        return True

    try:
        response = await client.get(cover_url)
        response.raise_for_status()
    except httpx.HTTPError:
        return True

    return _is_black_image_bytes(response.content)


async def _find_best_bilibili_cover(
    client: httpx.AsyncClient,
    title: str,
) -> CoverCandidate | None:
    response = await client.get(
        _BILI_SEARCH_URL,
        params={
            "host_mid": _BILI_OFFICIAL_HOST_MID,
            "page": 1,
            "offset": "",
            "keyword": title,
            "features": _BILI_FEATURES,
            "web_location": _BILI_WEB_LOCATION,
        },
        headers=_BILI_HEADERS,
    )
    response.raise_for_status()
    payload = cast("JSONDict", response.json())
    if int(payload.get("code", -1)) != 0:
        return None

    target = _normalize_text(title)
    items = _as_list(_as_dict(payload.get("data")).get("items"))
    best_opus: CoverCandidate | None = None
    best_archive: CoverCandidate | None = None

    for item_value in items:
        item = _as_dict(item_value)
        modules = _as_dict(item.get("modules"))
        dynamic = _as_dict(modules.get("module_dynamic"))
        major = _as_dict(dynamic.get("major"))

        archive = _build_archive_candidate(target, major)
        if archive is not None and (best_archive is None or archive.score > best_archive.score):
            best_archive = archive

        opus = _build_opus_candidate(target, dynamic, major)
        if (
            opus is not None
            and await _is_valid_opus_candidate(client, opus)
            and (best_opus is None or opus.score > best_opus.score)
        ):
            best_opus = opus

    if best_opus is not None and best_opus.score >= _MIN_MATCH_SCORE:
        return best_opus
    if best_archive is not None and best_archive.score >= _MIN_MATCH_SCORE:
        return best_archive
    return None


async def _is_valid_opus_candidate(
    client: httpx.AsyncClient,
    candidate: CoverCandidate,
) -> bool:
    if candidate.score < _MIN_MATCH_SCORE:
        return False

    if not _looks_like_release_opus(candidate.summary_text, candidate.desc_text):
        return False

    return not await _is_overly_tall_image(client, candidate.image_url)


def _looks_like_release_opus(summary_text: str, desc_text: str) -> bool:
    combined_text = f"{summary_text}\n{desc_text}"

    if any(keyword in combined_text for keyword in _OPUS_NON_COVER_KEYWORDS):
        return False

    has_release_keyword = any(keyword in combined_text for keyword in _OPUS_RELEASE_KEYWORDS)
    has_video_link = "bilibili.com/video/" in combined_text
    return has_release_keyword or has_video_link


async def _is_overly_tall_image(client: httpx.AsyncClient, image_url: str) -> bool:
    try:
        response = await client.get(image_url)
        response.raise_for_status()
        with Image.open(io.BytesIO(response.content)) as image:
            width, height = image.size
    except (httpx.HTTPError, UnidentifiedImageError, OSError):
        return False

    if width <= 0 or height <= 0:
        return False

    return (height / width) > _MAX_OPUS_IMAGE_HEIGHT_WIDTH_RATIO


def _build_archive_candidate(target: str, major: JSONDict) -> CoverCandidate | None:
    archive = _as_dict(major.get("archive"))
    if not archive:
        return None

    image_url = _clean_url(_as_str(archive.get("cover")))
    if image_url is None:
        return None

    title = _as_str(archive.get("title"))
    score = _title_match_score(target, title)
    if score < _MIN_MATCH_SCORE:
        return None

    return CoverCandidate(source="archive", image_url=image_url, score=score)


def _build_opus_candidate(
    target: str,
    dynamic: JSONDict,
    major: JSONDict,
) -> CoverCandidate | None:
    opus = _as_dict(major.get("opus"))
    if not opus:
        return None

    pics = _as_list(opus.get("pics"))
    first_pic = _as_dict(pics[0]) if pics else {}
    image_url = _clean_url(_as_str(first_pic.get("url")))
    if image_url is None:
        return None

    summary_text = _as_str(_as_dict(opus.get("summary")).get("text"))
    desc_text = _as_str(_as_dict(dynamic.get("desc")).get("text"))
    score = max(_title_match_score(target, summary_text), _title_match_score(target, desc_text))
    if "现已发布" in summary_text:
        score += 5
    if score < _MIN_MATCH_SCORE:
        return None

    return CoverCandidate(
        source="opus",
        image_url=image_url,
        score=score,
        summary_text=summary_text,
        desc_text=desc_text,
    )


def _is_black_image_bytes(data: bytes) -> bool:
    try:
        with Image.open(io.BytesIO(data)) as image:
            grayscale = image.convert("L")
            extrema = cast("tuple[float, float]", grayscale.getextrema())
            stat = ImageStat.Stat(grayscale)
    except (UnidentifiedImageError, OSError):
        return True

    max_luma = int(extrema[1])
    if max_luma <= _BLACK_MAX_LUMA_THRESHOLD:
        return True
    return (
        stat.mean[0] <= _BLACK_MEAN_LUMA_THRESHOLD
        and stat.stddev[0] <= _BLACK_STDDEV_THRESHOLD
    )


def _normalize_text(text: str) -> str:
    normalized = text.strip().lower()
    normalized = normalized.replace("——", "-").replace("—", "-")
    return "".join(normalized.split())


def _title_match_score(target: str, candidate: str) -> int:
    if not candidate:
        return -1

    normalized = _normalize_text(candidate)
    if normalized == target:
        return 100
    if target in normalized:
        return 80
    if normalized in target:
        return 60
    return sum(1 for char in set(target) if char in normalized)


def _clean_url(url: str) -> str | None:
    if not url:
        return None
    if url.startswith("//"):
        return f"https:{url}"
    if url.startswith("http://"):
        return "https://" + url.removeprefix("http://")
    return url


def _as_dict(value: Any) -> JSONDict:
    return cast("JSONDict", value) if isinstance(value, dict) else {}


def _as_list(value: Any) -> list[Any]:
    return cast("list[Any]", value) if isinstance(value, list) else []


def _as_str(value: Any) -> str:
    return "" if value is None else str(value)
