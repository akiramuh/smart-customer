"""Opt-in, local-only visual gender-presentation estimation.

This module does not identify a person's actual sex or gender identity. It produces
only a coarse visual estimate from a custom-trained Ultralytics classification
model. Low-confidence or insufficient observations resolve to "unknown".

No frame, crop, or person-level classification is persisted or sent to Firestore.
Only aggregate entry counters are published by the caller.
"""

from __future__ import annotations

from dataclasses import dataclass, field
from math import isfinite
from pathlib import Path
from time import monotonic
from typing import Mapping

MALE = "male"
FEMALE = "female"
UNKNOWN = "unknown"


def normalize_gender_label(label: str) -> str | None:
    normalized = (
        str(label).strip().lower()
        .replace("_", " ")
        .replace("-", " ")
        .replace("/", " ")
    )
    normalized = " ".join(normalized.split())
    if normalized in {"male", "man", "men", "boy", "laki laki", "pria"}:
        return MALE
    if normalized in {"female", "woman", "women", "girl", "perempuan", "wanita"}:
        return FEMALE
    return None


@dataclass
class _TrackScores:
    male_total: float = 0.0
    female_total: float = 0.0
    observations: int = 0
    last_seen: float = field(default_factory=monotonic)


class TrackGenderAggregator:
    """Smooth repeated classifier probabilities per tracker ID without storing images."""

    def __init__(
        self,
        *,
        min_observations: int = 3,
        min_confidence: float = 0.70,
        min_margin: float = 0.15,
        track_timeout_seconds: float = 15.0,
    ) -> None:
        if min_observations < 1:
            raise ValueError("min_observations must be at least 1.")
        if not 0.0 <= min_confidence <= 1.0:
            raise ValueError("min_confidence must be between 0 and 1.")
        if not 0.0 <= min_margin <= 1.0:
            raise ValueError("min_margin must be between 0 and 1.")
        if track_timeout_seconds <= 0:
            raise ValueError("track_timeout_seconds must be greater than zero.")
        self.min_observations = int(min_observations)
        self.min_confidence = float(min_confidence)
        self.min_margin = float(min_margin)
        self.track_timeout_seconds = float(track_timeout_seconds)
        self._tracks: dict[int, _TrackScores] = {}

    def _prune(self, now: float) -> None:
        expired = [
            track_id for track_id, state in self._tracks.items()
            if now - state.last_seen > self.track_timeout_seconds
        ]
        for track_id in expired:
            del self._tracks[track_id]

    def touch(self, track_id: int, *, now: float | None = None) -> None:
        timestamp = monotonic() if now is None else float(now)
        self._prune(timestamp)
        self._tracks.setdefault(int(track_id), _TrackScores()).last_seen = timestamp

    def add_observation(
        self,
        track_id: int,
        probabilities: Mapping[str, float],
        *,
        now: float | None = None,
    ) -> None:
        timestamp = monotonic() if now is None else float(now)
        self.touch(track_id, now=timestamp)
        male = float(probabilities.get(MALE, 0.0))
        female = float(probabilities.get(FEMALE, 0.0))
        if (
            not isfinite(male)
            or not isfinite(female)
            or not 0.0 <= male <= 1.0
            or not 0.0 <= female <= 1.0
        ):
            raise ValueError("Classifier probabilities must be finite values between 0 and 1.")
        state = self._tracks[int(track_id)]
        state.male_total += male
        state.female_total += female
        state.observations += 1

    def estimate_details(
        self,
        track_id: int,
        *,
        now: float | None = None,
    ) -> tuple[str, float, float, int]:
        """Return label, mean male/female probabilities, and sample count."""
        timestamp = monotonic() if now is None else float(now)
        self._prune(timestamp)
        state = self._tracks.get(int(track_id))
        if state is None:
            return UNKNOWN, 0.0, 0.0, 0

        observations = state.observations
        if observations == 0:
            return UNKNOWN, 0.0, 0.0, 0

        male_mean = state.male_total / observations
        female_mean = state.female_total / observations
        if observations < self.min_observations:
            return UNKNOWN, male_mean, female_mean, observations
        if abs(male_mean - female_mean) < self.min_margin:
            return UNKNOWN, male_mean, female_mean, observations
        if male_mean >= self.min_confidence and male_mean > female_mean:
            return MALE, male_mean, female_mean, observations
        if female_mean >= self.min_confidence and female_mean > male_mean:
            return FEMALE, male_mean, female_mean, observations
        return UNKNOWN, male_mean, female_mean, observations

    def estimate(self, track_id: int, *, now: float | None = None) -> str:
        return self.estimate_details(track_id, now=now)[0]

    def clear(self) -> None:
        self._tracks.clear()


class VisitorGenderClassifier:
    """Run a local Ultralytics classifier on sampled crops of tracked people."""

    def __init__(
        self,
        weights_path: str | Path,
        *,
        min_confidence: float = 0.70,
        min_observations: int = 3,
        min_margin: float = 0.15,
        sample_interval_frames: int = 6,
        image_size: int = 224,
        device: str | int | None = None,
    ) -> None:
        if sample_interval_frames < 1:
            raise ValueError("sample_interval_frames must be at least 1.")
        if image_size < 32:
            raise ValueError("image_size must be at least 32.")
        if device is not None and not str(device).strip():
            raise ValueError("device must be None or a non-empty device identifier.")
        try:
            from ultralytics import YOLO
        except ImportError as exc:
            raise RuntimeError("Ultralytics is required for the optional classifier.") from exc
        path = Path(weights_path).expanduser()
        if not path.is_file():
            raise ValueError(f"Classification weights not found: {path}")
        self.model = YOLO(str(path))
        task = getattr(self.model, "task", None)
        if task and task != "classify":
            raise ValueError(f"Expected an Ultralytics classification model, got task={task!r}.")

        names = self.model.names
        name_items = list(names.items() if isinstance(names, dict) else enumerate(names))
        self.class_count = len(name_items)
        self.class_categories: dict[int, str] = {}
        for index, name in name_items:
            category = normalize_gender_label(str(name))
            if category:
                self.class_categories[int(index)] = category
        if (
            self.class_count != 2
            or len(self.class_categories) != 2
            or set(self.class_categories) != set(range(self.class_count))
            or set(self.class_categories.values()) != {MALE, FEMALE}
        ):
            raise ValueError(
                "Classifier labels must include both male/pria and female/perempuan classes."
            )

        self.aggregator = TrackGenderAggregator(
            min_observations=min_observations,
            min_confidence=min_confidence,
            min_margin=min_margin,
        )
        self.sample_interval_frames = int(sample_interval_frames)
        self.image_size = int(image_size)
        self.device = device
        self._last_sample_frame: dict[int, int] = {}
        self._last_seen: dict[int, float] = {}
        self.track_timeout_seconds = 15.0

    def _prune(self, now: float) -> None:
        expired = [
            track_id for track_id, last_seen in self._last_seen.items()
            if now - last_seen > self.track_timeout_seconds
        ]
        for track_id in expired:
            self._last_seen.pop(track_id, None)
            self._last_sample_frame.pop(track_id, None)

    @staticmethod
    def _probability_values(result) -> list[float]:
        if result is None or result.probs is None:
            raise RuntimeError(
                "The supplied model must be an Ultralytics image-classification model."
            )
        raw_scores = result.probs.data
        if hasattr(raw_scores, "detach"):
            values = raw_scores.detach().cpu().tolist()
        elif hasattr(raw_scores, "tolist"):
            values = raw_scores.tolist()
        else:
            values = list(raw_scores)
        probabilities = [float(value) for value in values]
        if any(
            not isfinite(value) or value < 0.0 or value > 1.0
            for value in probabilities
        ):
            raise RuntimeError("Classifier returned invalid probability values.")
        return probabilities

    def observe_many(
        self,
        frame,
        visitors: list[tuple[int, tuple[int, int, int, int]]],
        *,
        frame_index: int,
    ) -> None:
        """Sample eligible tracks and classify all crops in one inference batch."""
        now = monotonic()
        self._prune(now)
        height, width = frame.shape[:2]
        crops = []
        sampled_track_ids: list[int] = []

        for track_id, box in visitors:
            key = int(track_id)
            self._last_seen[key] = now
            self.aggregator.touch(key, now=now)

            last_sample = self._last_sample_frame.get(key)
            if (
                last_sample is not None
                and frame_index - last_sample < self.sample_interval_frames
            ):
                continue

            x1, y1, x2, y2 = box
            x1 = max(0, min(width, int(x1)))
            x2 = max(0, min(width, int(x2)))
            y1 = max(0, min(height, int(y1)))
            y2 = max(0, min(height, int(y2)))
            if x2 - x1 < 24 or y2 - y1 < 40:
                continue

            crop = frame[y1:y2, x1:x2]
            if crop.size == 0:
                continue

            self._last_sample_frame[key] = frame_index
            crops.append(crop)
            sampled_track_ids.append(key)

        if not crops:
            return

        predict_kwargs = {
            "source": crops,
            "batch": len(crops),
            "imgsz": self.image_size,
            "verbose": False,
        }
        if self.device is not None:
            predict_kwargs["device"] = self.device
        results = self.model.predict(**predict_kwargs)
        if len(results) != len(sampled_track_ids):
            raise RuntimeError(
                "Classifier returned a different number of results than input crops."
            )

        for track_id, result in zip(sampled_track_ids, results):
            values = self._probability_values(result)
            if len(values) != self.class_count:
                raise RuntimeError(
                    "Classifier output does not match the two class-name metadata entries."
                )

            scores = {MALE: 0.0, FEMALE: 0.0}
            for class_index, category in self.class_categories.items():
                scores[category] += values[class_index]
            self.aggregator.add_observation(track_id, scores, now=now)

    def observe(
        self,
        track_id: int,
        frame,
        box: tuple[int, int, int, int],
        *,
        frame_index: int,
    ) -> None:
        """Backward-compatible single-track wrapper around batched inference."""
        self.observe_many(
            frame,
            [(int(track_id), box)],
            frame_index=frame_index,
        )

    def estimate_details(self, track_id: int) -> tuple[str, float, float, int]:
        """Expose smoothed scores for local testing and preview overlays."""
        return self.aggregator.estimate_details(int(track_id))

    def estimate(self, track_id: int) -> str:
        return self.aggregator.estimate(int(track_id))

    def clear(self) -> None:
        self.aggregator.clear()
        self._last_sample_frame.clear()
        self._last_seen.clear()
