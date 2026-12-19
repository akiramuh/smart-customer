"""Helpers for identifying network camera sources."""

from __future__ import annotations

from urllib.parse import urlsplit


NETWORK_CAMERA_SCHEMES = frozenset({"rtsp", "rtsps", "http", "https"})


def is_network_stream_source(source: int | str) -> bool:
    """Return True only for RTSP/HTTP URLs, not local devices or video paths."""
    if not isinstance(source, str):
        return False

    try:
        scheme = urlsplit(source.strip()).scheme.lower()
    except ValueError:
        return False

    return scheme in NETWORK_CAMERA_SCHEMES
