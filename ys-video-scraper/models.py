"""数据模型定义"""

from __future__ import annotations

from dataclasses import dataclass, field
from typing import Any


@dataclass
class VideoArticle:
    """含视频的新闻文章"""

    article_id: int
    title: str
    publish_time: str
    article_url: str
    video_url: str
    video_cover: str | None
    description: str
    extra_videos: list[dict[str, str | None]] = field(default_factory=list)
    fetched_at: str = ""
    cover_source: str = ""
    cover_confidence: str = ""

    def to_dict(self) -> dict[str, Any]:
        """将文章序列化为普通字典，便于 JSON 序列化"""
        return {
            "article_id": self.article_id,
            "title": self.title,
            "publish_time": self.publish_time,
            "article_url": self.article_url,
            "video_url": self.video_url,
            "video_cover": self.video_cover,
            "description": self.description,
            "extra_videos": self.extra_videos,
            "fetched_at": self.fetched_at,
        }
