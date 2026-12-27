"""Score first captures with a fixed camera profile, keeping all clips and skips."""

import argparse
import csv
import json
from collections import Counter
from concurrent.futures import ProcessPoolExecutor
from pathlib import Path

import cv2 as cv
import numpy as np
from PIL import Image

from capture_profiles import Shutter, detect, quality
from card_recovery import CardRecovery
from experiment import SIZE
from external import normalize, prepare, score

FIELDS = [
    "source",
    "clip",
    "frames",
    "first_capture",
    "capture_result",
    "capture_iou",
    "eligible",
    "poor_eligible",
    "partial_eligible",
    "partial_frames",
    "highlight_blocks",
    "reference_result",
    "reference_iou",
]


def replay(clip, profile, observations, *, recover=False):
    """Grade the first trigger, then keep counting subsequent eligible frames for audit."""
    h = Shutter(profile)
    recovery = CardRecovery() if recover else None
    if recover and profile != "card":
        raise ValueError("Recovery applies only to card video")
    labeled = profile == "card"
    row = {
        "source": "MIDV-500" if labeled else "SmartDoc-2017",
        "clip": clip,
        "frames": 0,
        "capture_result": "skipped",
        "eligible": 0,
        "highlight_blocks": 0,
    }
    if labeled:
        row.update(poor_eligible=0, partial_eligible=0, partial_frames=0)
    for n, (sample, truth) in enumerate(observations, 1):
        if recovery is not None:
            outline, decision = recovery.read(sample)
        else:
            outline, decision = sample, h.observe(sample)
        if labeled != (truth is not None):
            raise ValueError(f"Unexpected annotation availability in {clip}, frame {n}")
        row["frames"] = n
        row["highlight_blocks"] += int(decision == "highlight")
        if labeled:
            partial = any(x < 0 or x > 1 or y < 0 or y > 1 for x, y in truth)
            row["partial_frames"] += int(partial)
        if decision != "capture":
            continue
        row["eligible"] += 1
        result, overlap = "unscored", None
        if labeled:
            result, overlap = score(outline.points, truth)
            row["poor_eligible"] += int(result == "poor")
            row["partial_eligible"] += int(partial)
        if "first_capture" not in row:
            row.update(first_capture=n, capture_result=result, capture_iou=overlap)
    if not row["frames"] or (labeled and row["frames"] != 30):
        raise ValueError(f"Incomplete clip {clip}")
    return row


def frame(im):
    return np.frombuffer(prepare(im), np.uint8).reshape(SIZE[1], SIZE[0], 3)


def card_frames(clip):
    for n, path in enumerate(sorted(clip.glob("*.tif")), 1):
        if int(path.stem.split("_")[-1]) != n:
            raise ValueError(f"Missing frame before {path}")
        with Image.open(path) as image:
            size = image.size
            rgb = frame(image)
        label = clip.parents[1] / "ground_truth" / clip.name / path.with_suffix(".json").name
        yield rgb, normalize(json.loads(label.read_text())["quad"], size)


def card_observations(clip):
    for rgb, truth in card_frames(clip):
        yield detect(rgb, "card"), truth


def recovered_midv(clip):
    return replay(f"{clip.parents[1].name}/{clip.name}", "card", card_frames(clip), recover=True)


def midv(clip):
    return replay(f"{clip.parents[1].name}/{clip.name}", "card", card_observations(clip))


def wide_observations(clip):
    cap = cv.VideoCapture(str(clip / "input.mp4"), cv.CAP_FFMPEG, [cv.CAP_PROP_N_THREADS, 1])
    try:
        cap.set(cv.CAP_PROP_ORIENTATION_AUTO, 0)
        count = int(cap.get(cv.CAP_PROP_FRAME_COUNT))
        if not cap.isOpened() or count < 1:
            raise ValueError(f"Could not open {clip}")
        for n in range(count):
            ok, bgr = cap.read()
            if not ok:
                raise ValueError(f"Missing frame {n + 1} in {clip}")
            if bgr.shape[0] > bgr.shape[1]:
                bgr = cv.rotate(bgr, cv.ROTATE_90_COUNTERCLOCKWISE)
            rgb = cv.cvtColor(cv.resize(bgr, SIZE, interpolation=cv.INTER_AREA), cv.COLOR_BGR2RGB)
            yield detect(rgb, "wide"), None
    finally:
        cap.release()


def reference(clip):
    # The released quadrilateral labels only the still, never a later video frame.
    with Image.open(next(clip.glob("reference_frame_*_extracted.png"))) as image:
        outline = detect(frame(image), "wide")
        size = image.size
    quad = json.loads((clip / "task_data.json").read_text())["object_coord_in_ref_frame"]
    corners = [
        (quad[k]["x"], quad[k]["y"])
        for k in ("top_left", "top_right", "bottom_right", "bottom_left")
    ]
    truth = normalize(corners, size)
    result, overlap = score(outline.points if quality(outline, "wide") == "ok" else [], truth)
    return {"reference_result": result, "reference_iou": overlap}


def smartdoc17(clip):
    row = replay(f"{clip.parent.name}/{clip.name}", "wide", wide_observations(clip))
    row.update(reference(clip))
    return row


def save(path, rows):
    totals, refs = Counter(), Counter()
    with path.open("w", newline="") as f:
        writer = csv.DictWriter(f, FIELDS, lineterminator="\n")
        writer.writeheader()
        for row in rows:
            writer.writerow(row)
            totals[row["capture_result"]] += 1
            if "reference_result" in row:
                refs[row["reference_result"]] += 1
    print("First capture", dict(totals), "Labeled references", dict(refs))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("dataset", type=Path)
    parser.add_argument("--source", choices=["midv", "smartdoc17"], required=True)
    parser.add_argument("--ids", nargs="+", type=int, default=[1, 6, 11, 21, 26, 31, 41])
    parser.add_argument("--jobs", type=int, default=3)
    parser.add_argument("--out", type=Path, required=True)
    parser.add_argument(
        "--recover", action="store_true", help="Check card motion and detail on missed frames"
    )
    args = parser.parse_args()
    if args.recover and args.source != "midv":
        parser.error("--recover is available for MIDV only")
    if args.source == "midv":
        fn = recovered_midv if args.recover else midv
        clips = [
            p
            for i in sorted(args.ids)
            for p in sorted(args.dataset.glob(f"{i:02}_*/images/*"))
            if p.is_dir()
        ]
        if len(set(clips)) != 10 * len(args.ids):
            raise ValueError("Expected ten clips per document")
    else:
        fn = smartdoc17
        clips = sorted(p.parent for p in args.dataset.glob("smartdoc17*/*/task_data.json"))
        if len(clips) != 47:
            raise ValueError("Unpack both SmartDoc 2017 releases")
    with ProcessPoolExecutor(args.jobs) as pool:
        save(args.out, pool.map(fn, clips))


if __name__ == "__main__":
    main()
