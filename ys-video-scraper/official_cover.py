"""原神官网官方封面解析。"""

from __future__ import annotations

import json
from dataclasses import dataclass
from typing import Any, Literal, cast
from urllib.parse import urlparse

from bs4 import BeautifulSoup, Tag

JSONDict = dict[str, Any]
CoverSource = Literal[
    "official_ext",
    "official_poster",
    "official_snapshot",
    "official_content_image",
    "official_holder",
    "unresolved",
]
CoverConfidence = Literal["high", "medium", "low", "none"]

_OFFICIAL_HOSTS = {
    "fastcdn.mihoyo.com",
    "uploadstatic.mihoyo.com",
    "webstatic.mihoyo.com",
    "ys.mihoyo.com",
}
_PLACEHOLDER_SEGMENTS = (
    "/_nuxt/img/holder.",
    "/_nuxt/img/holder-",
    "/_nuxt/img/holder",
)
_EXT_PREFERRED_KEYWORDS = ("封面", "banner", "sns", "720x320", "690x320")
_NON_COVER_KEYWORDS = (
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
class ResolvedCover:
    """单篇文章的官网封面解析结果。"""

    url: str | None
    source: CoverSource
    confidence: CoverConfidence


def resolve_official_cover(
    raw: JSONDict,
    *,
    soup: BeautifulSoup,
    primary_video: Tag,
) -> ResolvedCover:
    """按既定优先级解析文章的官方封面。"""
    poster_url = _extract_video_poster(primary_video)
    placeholder_cover: str | None = None
    snapshot_cover: str | None = None
    if poster_url:
        if is_placeholder_cover(poster_url):
            placeholder_cover = poster_url
        elif looks_like_snapshot_cover(poster_url):
            snapshot_cover = poster_url
        elif is_official_url(poster_url):
            return ResolvedCover(
                url=poster_url,
                source="official_poster",
                confidence="high",
            )

    ext_cover = _resolve_s_ext_cover(raw)
    if ext_cover:
        return ResolvedCover(
            url=ext_cover,
            source="official_ext",
            confidence="high",
        )

    if snapshot_cover:
        return ResolvedCover(
            url=snapshot_cover,
            source="official_snapshot",
            confidence="medium",
        )

    content_image = extract_first_official_image(soup)
    if content_image:
        return ResolvedCover(
            url=content_image,
            source="official_content_image",
            confidence="medium",
        )

    if placeholder_cover:
        return ResolvedCover(
            url=placeholder_cover,
            source="official_holder",
            confidence="low",
        )

    return ResolvedCover(url=None, source="unresolved", confidence="none")


def extract_first_official_image(soup: BeautifulSoup) -> str | None:
    """提取正文中的第一张官方图片。"""
    for img in soup.find_all("img"):
        if not isinstance(img, Tag):
            continue
        image_url = clean_url(_tag_str(img, "src"))
        if not image_url:
            continue
        if not is_official_url(image_url) or is_placeholder_cover(image_url):
            continue
        if _looks_like_non_cover_text(_image_text(image_url)):
            continue
        return image_url
    return None


def is_official_url(url: str) -> bool:
    """判断链接是否落在原神官方资源域名白名单。"""
    if not url:
        return False
    parsed = urlparse(url)
    return parsed.hostname in _OFFICIAL_HOSTS


def is_placeholder_cover(url: str) -> bool:
    """判断链接是否为官网 holder 占位图。"""
    normalized = url.lower()
    return any(segment in normalized for segment in _PLACEHOLDER_SEGMENTS)


def looks_like_snapshot_cover(url: str) -> bool:
    """判断链接是否为视频首帧快照图。"""
    normalized = url.lower()
    return (
        "x-oss-process=video%2fsnapshot" in normalized
        or "x-oss-process=video/snapshot" in normalized
    )


def clean_url(url: str) -> str | None:
    """清洗资源 URL。"""
    if not url:
        return None
    if url.startswith("//"):
        return f"https:{url}"
    if url.startswith("http://"):
        return "https://" + url.removeprefix("http://")
    return url


def _resolve_s_ext_cover(raw: JSONDict) -> str | None:
    ext_data = _parse_s_ext(raw.get("sExt"))
    if not ext_data:
        return None

    best_url: str | None = None
    best_score = -1
    channel_ids = [_as_str(chan_id) for chan_id in _as_list(raw.get("sChanId")) if _as_str(chan_id)]
    if "720" not in channel_ids:
        channel_ids.append("720")

    for channel_id in channel_ids:
        items = _as_list(ext_data.get(f"{channel_id}_1"))
        for item in items:
            item_dict = _as_dict(item)
            image_url = clean_url(_as_str(item_dict.get("url")))
            if not image_url or not is_official_url(image_url) or is_placeholder_cover(image_url):
                continue

            candidate_text = _image_text(_as_str(item_dict.get("name")), image_url)
            if _looks_like_non_cover_text(candidate_text):
                continue

            score = 0
            if any(keyword in candidate_text for keyword in _EXT_PREFERRED_KEYWORDS):
                score += 10
            if channel_id == "720":
                score += 1

            if score > best_score:
                best_score = score
                best_url = image_url

    return best_url


def _extract_video_poster(primary_video: Tag) -> str | None:
    return clean_url(_tag_str(primary_video, "poster"))


def _parse_s_ext(value: Any) -> JSONDict:
    if isinstance(value, dict):
        return cast("JSONDict", value)
    if not isinstance(value, str) or not value.strip():
        return {}
    try:
        parsed = json.loads(value)
    except json.JSONDecodeError:
        return {}
    return cast("JSONDict", parsed) if isinstance(parsed, dict) else {}


def _image_text(*values: str) -> str:
    return " ".join(value for value in values if value).lower()


def _looks_like_non_cover_text(text: str) -> bool:
    return any(keyword in text for keyword in _NON_COVER_KEYWORDS)


def _tag_str(tag: Tag, attr: str, default: str = "") -> str:
    val = tag.get(attr, default)
    if isinstance(val, list):
        return str(val[0]) if val else default
    return str(val) if val else default


def _as_dict(value: Any) -> JSONDict:
    return cast("JSONDict", value) if isinstance(value, dict) else {}


def _as_list(value: Any) -> list[Any]:
    return cast("list[Any]", value) if isinstance(value, list) else []


def _as_str(value: Any) -> str:
    return "" if value is None else str(value)
