"""Perspective-aware finite virtual-line crossing logic."""

from __future__ import annotations

from dataclasses import dataclass
from math import hypot
from time import monotonic
from typing import Literal

Direction = Literal["negative-to-positive", "positive-to-negative"]


@dataclass
class _TrackState:
    stable_side: int | None
    last_stable_point: tuple[float, float] | None
    pending_side: int | None
    pending_frames: int
    pending_crosses_segment: bool
    last_seen: float


class VirtualLineCounter:
    """Detect stable track transitions across a finite, configurable image line."""

    def __init__(
        self,
        line_start: tuple[float, float],
        line_end: tuple[float, float],
        *,
        deadband_px: float = 10.0,
        confirm_frames: int = 2,
        track_timeout_seconds: float = 10.0,
    ) -> None:
        self._validate_point(line_start, "line_start")
        self._validate_point(line_end, "line_end")
        if line_start == line_end:
            raise ValueError("Virtual-line endpoints must be different.")
        if deadband_px < 0:
            raise ValueError("deadband_px must be zero or greater.")
        if confirm_frames < 1:
            raise ValueError("confirm_frames must be at least 1.")
        if track_timeout_seconds <= 0:
            raise ValueError("track_timeout_seconds must be greater than zero.")

        self.line_start = line_start
        self.line_end = line_end
        self.deadband_px = float(deadband_px)
        self.confirm_frames = int(confirm_frames)
        self.track_timeout_seconds = float(track_timeout_seconds)
        self._tracks: dict[int, _TrackState] = {}

    @staticmethod
    def _validate_point(point: tuple[float, float], name: str) -> None:
        if len(point) != 2 or any(not 0.0 <= float(value) <= 1.0 for value in point):
            raise ValueError(f"{name} must contain normalized x/y coordinates in the 0..1 range.")

    def line_pixels(self, frame_size: tuple[int, int]) -> tuple[tuple[int, int], tuple[int, int]]:
        """Return line endpoints in pixel coordinates for (width, height)."""
        width, height = frame_size
        if width < 1 or height < 1:
            raise ValueError("Frame width and height must be positive.")
        start = (
            round(self.line_start[0] * (width - 1)),
            round(self.line_start[1] * (height - 1)),
        )
        end = (
            round(self.line_end[0] * (width - 1)),
            round(self.line_end[1] * (height - 1)),
        )
        return start, end

    def signed_distance(
        self,
        point: tuple[float, float],
        frame_size: tuple[int, int],
    ) -> float:
        """Signed perpendicular distance in pixels from point to directed line."""
        (ax, ay), (bx, by) = self.line_pixels(frame_size)
        dx = bx - ax
        dy = by - ay
        length = hypot(dx, dy)
        if length == 0:
            raise ValueError("Virtual line has zero length at this frame size.")
        px, py = point
        return (dx * (py - ay) - dy * (px - ax)) / length

    @staticmethod
    def _cross(
        first: tuple[float, float],
        second: tuple[float, float],
    ) -> float:
        return first[0] * second[1] - first[1] * second[0]

    def _movement_intersects_line_segment(
        self,
        previous_point: tuple[float, float],
        current_point: tuple[float, float],
        frame_size: tuple[int, int],
    ) -> bool:
        """Return true only if the movement path intersects the finite A-B segment."""
        (ax, ay), (bx, by) = self.line_pixels(frame_size)
        px, py = previous_point
        qx, qy = current_point

        movement = (qx - px, qy - py)
        line_vector = (bx - ax, by - ay)
        denominator = self._cross(movement, line_vector)
        if abs(denominator) < 1e-9:
            return False

        offset = (ax - px, ay - py)
        movement_ratio = self._cross(offset, line_vector) / denominator
        line_ratio = self._cross(offset, movement) / denominator
        epsilon = 1e-6
        return (
            -epsilon <= movement_ratio <= 1.0 + epsilon
            and -epsilon <= line_ratio <= 1.0 + epsilon
        )

    def _prune_expired(self, now: float) -> None:
        expired = [
            track_id
            for track_id, state in self._tracks.items()
            if now - state.last_seen > self.track_timeout_seconds
        ]
        for track_id in expired:
            del self._tracks[track_id]

    def update(
        self,
        track_id: int,
        point: tuple[float, float],
        *,
        frame_size: tuple[int, int],
        now: float | None = None,
    ) -> Direction | None:
        """Return a confirmed crossing direction when the path crosses segment A-B."""
        timestamp = monotonic() if now is None else float(now)
        current_point = (float(point[0]), float(point[1]))
        self._prune_expired(timestamp)
        distance = self.signed_distance(current_point, frame_size)

        if distance > self.deadband_px:
            observed_side = 1
        elif distance < -self.deadband_px:
            observed_side = -1
        else:
            observed_side = 0

        key = int(track_id)
        state = self._tracks.get(key)
        if state is None:
            self._tracks[key] = _TrackState(
                stable_side=observed_side if observed_side else None,
                last_stable_point=current_point if observed_side else None,
                pending_side=None,
                pending_frames=0,
                pending_crosses_segment=False,
                last_seen=timestamp,
            )
            return None

        state.last_seen = timestamp
        if observed_side == 0:
            # In the hysteresis band: retain the last point outside the band.
            return None

        if state.stable_side is None:
            state.stable_side = observed_side
            state.last_stable_point = current_point
            state.pending_side = None
            state.pending_frames = 0
            state.pending_crosses_segment = False
            return None

        if observed_side == state.stable_side:
            state.last_stable_point = current_point
            state.pending_side = None
            state.pending_frames = 0
            state.pending_crosses_segment = False
            return None

        if state.pending_side == observed_side:
            state.pending_frames += 1
        else:
            state.pending_side = observed_side
            state.pending_frames = 1
            state.pending_crosses_segment = (
                state.last_stable_point is not None
                and self._movement_intersects_line_segment(
                    state.last_stable_point, current_point, frame_size
                )
            )

        if state.pending_frames < self.confirm_frames:
            return None

        previous_side = state.stable_side
        crossed_finite_segment = state.pending_crosses_segment
        state.stable_side = observed_side
        state.last_stable_point = current_point
        state.pending_side = None
        state.pending_frames = 0
        state.pending_crosses_segment = False

        if not crossed_finite_segment:
            return None
        if previous_side < observed_side:
            return "negative-to-positive"
        return "positive-to-negative"

    def clear(self) -> None:
        """Forget all track history after a camera disconnect or restart."""
        self._tracks.clear()
