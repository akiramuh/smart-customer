"""Live webcam/video test for the local visitor visual-category classifier.

This test runner does not connect to Firebase and does not save or upload frames.
It detects/tracks people with YOLO, classifies person crops, and shows smoothed
probabilities so the model can be inspected before operational use.
"""

from __future__ import annotations

import argparse
import os
from pathlib import Path

import cv2
from ultralytics import YOLO

try:
    from .visitor_gender import FEMALE, MALE, UNKNOWN, VisitorGenderClassifier
except ImportError:
    from visitor_gender import FEMALE, MALE, UNKNOWN, VisitorGenderClassifier


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        description="Test the trained visitor-category classifier using a webcam or video."
    )
    parser.add_argument(
        "--source",
        default="0",
        help="Camera index, video path, or stream URL (default: 0).",
    )
    parser.add_argument(
        "--gender-model",
        required=True,
        help="Path to the trained two-class Ultralytics classification weights (best.pt).",
    )
    parser.add_argument(
        "--detector-model",
        default="yolo26n.pt",
        help="YOLO person-detection weights (default: yolo26n.pt).",
    )
    parser.add_argument("--confidence", type=float, default=0.35)
    parser.add_argument("--min-confidence", type=float, default=0.70)
    parser.add_argument("--min-margin", type=float, default=0.15)
    parser.add_argument("--min-observations", type=int, default=3)
    parser.add_argument("--sample-interval", type=int, default=6)
    parser.add_argument("--image-size", type=int, default=224)
    parser.add_argument(
        "--device",
        default=None,
        help="Optional inference device, e.g. cpu or 0 for the first CUDA GPU.",
    )
    return parser.parse_args()


def parse_source(value: str) -> int | str:
    raw = value.strip()
    if not raw:
        raise SystemExit("--source must not be empty.")
    try:
        return int(raw)
    except ValueError:
        return raw


def open_source(source: int | str):
    """Open a webcam, video file, or stream without changing the source."""
    if isinstance(source, int) and os.name == "nt" and hasattr(cv2, "CAP_DSHOW"):
        capture = cv2.VideoCapture(source, cv2.CAP_DSHOW)
        if capture.isOpened():
            return capture
        capture.release()

    capture = cv2.VideoCapture(source)
    try:
        capture.set(cv2.CAP_PROP_BUFFERSIZE, 1)
    except (AttributeError, cv2.error):
        pass
    return capture


def main() -> None:
    args = parse_args()
    if not 0.0 <= args.confidence <= 1.0:
        raise SystemExit("--confidence must be between 0 and 1.")
    if not 0.0 <= args.min_confidence <= 1.0:
        raise SystemExit("--min-confidence must be between 0 and 1.")
    if not 0.0 <= args.min_margin <= 1.0:
        raise SystemExit("--min-margin must be between 0 and 1.")
    if args.min_observations < 1 or args.sample_interval < 1:
        raise SystemExit("--min-observations and --sample-interval must be at least 1.")
    if args.image_size < 32:
        raise SystemExit("--image-size must be at least 32.")

    gender_weights = Path(args.gender_model).expanduser()
    if not gender_weights.is_file():
        raise SystemExit(
            f"Classifier weights not found: {gender_weights}\n"
            "Train the model first or pass the correct best.pt path."
        )

    print(f"Loading visitor classifier: {gender_weights.resolve()}")
    classifier = VisitorGenderClassifier(
        gender_weights,
        min_confidence=args.min_confidence,
        min_observations=args.min_observations,
        min_margin=args.min_margin,
        sample_interval_frames=args.sample_interval,
        image_size=args.image_size,
        device=args.device,
    )

    detector_weights = Path(args.detector_model).expanduser()
    detector_source = (
        str(detector_weights)
        if detector_weights.is_file()
        else args.detector_model
    )
    print(f"Loading person detector: {detector_source}")
    detector = YOLO(detector_source)

    source = parse_source(args.source)
    capture = open_source(source)
    if not capture.isOpened():
        capture.release()
        raise SystemExit(f"Could not open video source: {source}")

    print("Classifier test started. Press Q or Esc in the video window to stop.")
    print("No video, crop, or individual classification result is saved or uploaded.")
    frame_index = 0
    try:
        while True:
            ok, frame = capture.read()
            if not ok:
                print("Video source ended or frame could not be read.")
                break

            frame_index += 1
            track_kwargs = {
                "source": frame,
                "persist": True,
                "tracker": "bytetrack.yaml",
                "classes": [0],
                "conf": args.confidence,
                "verbose": False,
            }
            if args.device is not None:
                track_kwargs["device"] = args.device
            result = detector.track(**track_kwargs)[0]

            tracked_people: list[tuple[int, tuple[int, int, int, int]]] = []
            boxes = result.boxes
            if boxes is not None and boxes.id is not None:
                coordinates = boxes.xyxy.cpu().tolist()
                track_ids = boxes.id.int().cpu().tolist()
                tracked_people = [
                    (
                        int(track_id),
                        tuple(int(value) for value in box),
                    )
                    for box, track_id in zip(coordinates, track_ids)
                ]

            classifier.observe_many(
                frame,
                tracked_people,
                frame_index=frame_index,
            )

            for track_id, (x1, y1, x2, y2) in tracked_people:
                label, male_score, female_score, observations = (
                    classifier.estimate_details(track_id)
                )
                if label == MALE:
                    display_label = "Pria (estimasi)"
                    color = (70, 200, 110)
                elif label == FEMALE:
                    display_label = "Perempuan (estimasi)"
                    color = (200, 100, 230)
                else:
                    display_label = "Unknown"
                    color = (0, 190, 240)

                if observations < args.min_observations:
                    detail = f"sampling {observations}/{args.min_observations}"
                else:
                    detail = f"M:{male_score:.2f} F:{female_score:.2f}"

                text = f"ID {track_id} | {display_label} | {detail}"
                cv2.rectangle(frame, (x1, y1), (x2, y2), color, 2)
                text_y = max(24, y1 - 8)
                cv2.putText(
                    frame,
                    text,
                    (x1, text_y),
                    cv2.FONT_HERSHEY_SIMPLEX,
                    0.52,
                    color,
                    2,
                    cv2.LINE_AA,
                )

            cv2.rectangle(frame, (8, 8), (500, 42), (25, 32, 48), -1)
            cv2.putText(
                frame,
                f"CLASSIFIER TEST | tracked people: {len(tracked_people)} | Q: quit",
                (18, 31),
                cv2.FONT_HERSHEY_SIMPLEX,
                0.52,
                (255, 255, 255),
                1,
                cv2.LINE_AA,
            )
            if not tracked_people:
                cv2.putText(
                    frame,
                    "Belum ada orang dengan ID tracking yang terdeteksi.",
                    (18, 68),
                    cv2.FONT_HERSHEY_SIMPLEX,
                    0.55,
                    (0, 190, 240),
                    2,
                    cv2.LINE_AA,
                )

            cv2.imshow("Smart Customer - Visitor Classifier Test", frame)
            key = cv2.waitKey(1) & 0xFF
            if key in (ord("q"), 27):
                break
    except KeyboardInterrupt:
        print("Test stopped by user.")
    finally:
        capture.release()
        cv2.destroyAllWindows()

    print("Classifier test finished.")


if __name__ == "__main__":
    main()
