"""Train the optional visual visitor-category classifier.

Expected dataset structure:
  dataset/
    train/male/
    train/female/
    val/male/
    val/female/
    test/male/      # optional
    test/female/    # optional

Use only images collected with an appropriate legal basis and participant consent.
Do not commit datasets, sample crops, or trained weights to this repository.
"""

from __future__ import annotations

import argparse
from pathlib import Path

from ultralytics import YOLO


CLASSES = ("male", "female")
IMAGE_SUFFIXES = {".jpg", ".jpeg", ".png", ".bmp", ".webp"}


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        description="Train a small Ultralytics image classifier for visual visitor-category estimates."
    )
    parser.add_argument("--data", required=True, help="Local dataset root containing train/ and val/.")
    parser.add_argument("--model", default="yolo26n-cls.pt", help="Pretrained Ultralytics classification weights.")
    parser.add_argument("--epochs", type=int, default=80)
    parser.add_argument("--imgsz", type=int, default=224)
    parser.add_argument("--batch", type=int, default=32)
    parser.add_argument("--workers", type=int, default=4)
    parser.add_argument("--device", default=None, help="Optional device, e.g. 0 or cpu.")
    parser.add_argument("--project", default="computer_vision/runs/classify")
    parser.add_argument("--name", default="visitor-gender")
    return parser.parse_args()


def validate_dataset(dataset: Path) -> None:
    if not dataset.is_dir():
        raise SystemExit(f"Dataset directory not found: {dataset}")

    for split in ("train", "val"):
        split_dir = dataset / split
        if not split_dir.is_dir():
            raise SystemExit(f"Required split directory not found: {split_dir}")
        for class_name in CLASSES:
            class_dir = split_dir / class_name
            if not class_dir.is_dir():
                raise SystemExit(f"Required class directory not found: {class_dir}")
            images = [
                path for path in class_dir.rglob("*")
                if path.is_file() and path.suffix.lower() in IMAGE_SUFFIXES
            ]
            if not images:
                raise SystemExit(f"No images found in {class_dir}")

    test_dir = dataset / "test"
    if test_dir.exists():
        for class_name in CLASSES:
            class_dir = test_dir / class_name
            if not class_dir.is_dir():
                raise SystemExit(f"If test/ exists, it must contain {class_name}/: {class_dir}")


def main() -> None:
    args = parse_args()
    if args.epochs < 1 or args.imgsz < 32 or args.batch < 1 or args.workers < 0:
        raise SystemExit("epochs/batch must be positive, imgsz must be >= 32, workers must be >= 0.")

    dataset = Path(args.data).expanduser().resolve()
    validate_dataset(dataset)

    model = YOLO(args.model)
    train_kwargs = {
        "data": str(dataset),
        "epochs": args.epochs,
        "imgsz": args.imgsz,
        "batch": args.batch,
        "workers": args.workers,
        "project": args.project,
        "name": args.name,
    }
    if args.device is not None:
        train_kwargs["device"] = args.device

    print(f"Training visual category classifier with dataset: {dataset}")
    model.train(**train_kwargs)

    save_dir = Path(model.trainer.save_dir) if getattr(model, "trainer", None) else Path(args.project) / args.name
    best_weights = save_dir / "weights" / "best.pt"
    print(f"Training complete. Best weights are expected at: {best_weights.resolve()}")

    if (dataset / "test").is_dir():
        print("Evaluating on the held-out test split...")
        best_model = YOLO(str(best_weights))
        metrics = best_model.val(data=str(dataset), split="test", imgsz=args.imgsz)
        print(f"Test metrics: {metrics.results_dict}")


if __name__ == "__main__":
    main()
