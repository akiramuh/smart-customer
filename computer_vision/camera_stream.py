"""OpenCV capture factory with bounded timeouts for network cameras."""

from __future__ import annotations

from typing import Any


NETWORK_SCHEMES = ("rtsp://", "rtsps://", "http://", "https://")


def is_network_camera_source(source: int | str) -> bool:
    return isinstance(source, str) and source.strip().lower().startswith(NETWORK_SCHEMES)


def open_capture(
    cv2_module: Any,
    source: int | str,
    *,
    open_timeout_ms: int = 5000,
    read_timeout_ms: int = 5000,
    platform_name: str | None = None,
):
    """Open local/video sources normally and network URLs via timed FFmpeg.

    Open/read timeout properties are passed at construction time because OpenCV
    treats them as open-only parameters. For network URLs, this helper refuses an
    unbounded fallback if FFmpeg or timeout properties are unavailable; the calling
    service can retry without hanging its main loop.
    """
    if open_timeout_ms < 1 or read_timeout_ms < 1:
        raise ValueError("Camera open/read timeouts must be at least 1 millisecond.")

    if is_network_camera_source(source):
        required = (
            "CAP_FFMPEG",
            "CAP_PROP_OPEN_TIMEOUT_MSEC",
            "CAP_PROP_READ_TIMEOUT_MSEC",
        )
        missing = [name for name in required if not hasattr(cv2_module, name)]
        if missing:
            raise RuntimeError(
                "This OpenCV build cannot apply bounded network-camera timeouts; "
                f"missing constants: {', '.join(missing)}. Reinstall a current "
                "opencv-python build with FFmpeg support."
            )

        params = [
            cv2_module.CAP_PROP_OPEN_TIMEOUT_MSEC,
            int(open_timeout_ms),
            cv2_module.CAP_PROP_READ_TIMEOUT_MSEC,
            int(read_timeout_ms),
        ]
        try:
            capture = cv2_module.VideoCapture(source, cv2_module.CAP_FFMPEG, params)
        except Exception as exc:  # noqa: BLE001 - caller retries after reporting.
            raise RuntimeError(
                "Could not open the network stream with FFmpeg timeouts enabled."
            ) from exc
    else:
        if (
            isinstance(source, int)
            and platform_name == "nt"
            and hasattr(cv2_module, "CAP_DSHOW")
        ):
            capture = cv2_module.VideoCapture(source, cv2_module.CAP_DSHOW)
            if capture.isOpened():
                return capture
            capture.release()
        capture = cv2_module.VideoCapture(source)

    try:
        if hasattr(cv2_module, "CAP_PROP_BUFFERSIZE"):
            capture.set(cv2_module.CAP_PROP_BUFFERSIZE, 1)
    except Exception:  # noqa: BLE001 - buffer size is a best-effort optimization.
        pass
    return capture
