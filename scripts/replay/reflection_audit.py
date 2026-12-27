"""Post-capture reflection warnings. Does not change the frozen shutter or its results."""

import argparse
import csv
from concurrent.futures import ProcessPoolExecutor
from pathlib import Path

import cv2 as cv
import numpy as np

from card_recovery import CardRecovery
from external import score
from profile_replay import card_frames

FIELDS = [
    "clip",
    "first_capture",
    "reflection_warning",
    "first_unflagged",
    "unflagged_result",
    "unflagged_iou",
    "unflagged_partial",
]


def possible_reflection(rgb, corners):
    # A narrow strip over fine print can evade an area-only glare check.
    # Rectify to keep the length and area thresholds independent of zoom.
    destination = np.array([[0, 0], [320, 0], [320, 200], [0, 200]], np.float32)
    transform = cv.getPerspectiveTransform((corners * 2).astype(np.float32), destination)
    page = cv.warpPerspective(rgb, transform, (320, 200))
    low = page.min(axis=2)
    white = cv.morphologyEx((low >= 246).astype(np.uint8), cv.MORPH_OPEN, np.ones((3, 3), np.uint8))
    count, labels, stats, _ = cv.connectedComponentsWithStats(white)
    for component in range(1, count):
        if stats[component, cv.CC_STAT_AREA] < 300:
            continue
        inside = (labels == component).astype(np.uint8)
        _, dimensions, _ = cv.minAreaRect(cv.findNonZero(inside))
        short, long = sorted(dimensions)
        if long < 40 or long < 2.5 * short:
            continue
        # Test contrast against a local ring. Uniformly bright stock is common.
        ring = (cv.dilate(inside, np.ones((19, 19), np.uint8)) > 0) & (inside == 0)
        if ring.any() and np.median(low[ring]) <= 230:
            return True
    return False


def audit(name, stream):
    camera = CardRecovery()
    row = {"clip": name, "unflagged_result": "skipped"}
    for n, (rgb, truth) in enumerate(stream, 1):
        outline, decision = camera.read(rgb)
        if decision != "capture":
            continue
        flagged = possible_reflection(rgb, outline.corners)
        if "first_capture" not in row:
            row.update(first_capture=n, reflection_warning=int(flagged))
        if flagged:
            continue
        # Grade only after selecting the frame. No labels enter either decision.
        result, overlap = score(outline.points, truth)
        partial = any(x < 0 or x > 1 or y < 0 or y > 1 for x, y in truth)
        row.update(
            first_unflagged=n,
            unflagged_result=result,
            unflagged_iou=overlap,
            unflagged_partial=int(partial),
        )
        break
    return row


def run(clip):
    return audit(f"{clip.parents[1].name}/{clip.name}", card_frames(clip))


def save(path, rows):
    with path.open("w", newline="") as f:
        writer = csv.DictWriter(f, FIELDS, lineterminator="\n")
        writer.writeheader()
        writer.writerows(rows)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("dataset", type=Path)
    parser.add_argument("--ids", nargs="+", type=int, required=True)
    parser.add_argument("--out", type=Path, required=True)
    parser.add_argument("--jobs", type=int, default=3)
    args = parser.parse_args()
    clips = [
        p
        for i in sorted(args.ids)
        for p in sorted(args.dataset.glob(f"{i:02}_*/images/*"))
        if p.is_dir()
    ]
    if len(set(clips)) != 10 * len(args.ids):
        raise ValueError("Expected ten clips per document")
    with ProcessPoolExecutor(args.jobs) as pool:
        save(args.out, pool.map(run, clips))


if __name__ == "__main__":
    main()
