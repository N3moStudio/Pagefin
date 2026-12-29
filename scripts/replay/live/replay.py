"""Run the production portrait detector and shutter. Grade only after capture."""

import argparse
import csv
import gzip
import json
import subprocess
import sys
from collections import Counter, defaultdict
from concurrent.futures import ProcessPoolExecutor
from itertools import repeat
from pathlib import Path

import cv2 as cv
import numpy as np
from PIL import Image

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))
from distractors import CLIPS, frames
from external import normalize, score
from profile_replay import card_frames, frame

cv.setNumThreads(1)
COLUMNS = [
    "source",
    "clip",
    "samples",
    "outlines",
    "captures",
    "first",
    "result",
    "iou",
    "incorrect",
    "extra",
    "common_guide",
]


def run(binary, source, name, sequence, *, book=False, grade=score):
    report = {
        "source": source,
        "clip": name,
        "samples": 0,
        "outlines": 0,
        "captures": 0,
        "result": "clear" if source == "negative" else "skipped",
        "incorrect": 0,
        "extra": 0,
    }
    reasons = Counter()
    with subprocess.Popen(
        [binary, "--book"] if book else [binary], stdin=subprocess.PIPE, stdout=subprocess.PIPE
    ) as proc:
        previous_truth=None
        for index, (rgb, truth) in enumerate(sequence, 1):
            # Match upright camera rows and color order without using labels.
            bgra = cv.cvtColor(
                cv.rotate(rgb, cv.ROTATE_90_CLOCKWISE), cv.COLOR_RGB2BGRA
            )
            if bgra.shape != (768, 432, 4):
                raise ValueError("Unexpected frame dimensions")
            proc.stdin.write(bgra.tobytes())
            proc.stdin.flush()
            result = proc.stdout.readline().decode().split()
            if len(result) not in (8, 16):
                raise RuntimeError(f"Invalid detector response in {name} at {index}")
            report["samples"] = index
            reasons[int(result[1])] += 1
            report["outlines"] += int(result[2] != "0")
            label=previous_truth if result[0]=="2" else truth
            previous_truth=truth
            if result[0] not in ("1","2"):
                continue
            points = [
                (float(y), 1 - float(x)) for x, y in zip(result[8::2], result[9::2])
            ]
            if len(points) != 4:
                raise RuntimeError("Shutter fired without a complete outline")
            kind, iou = ("false", None) if label is None else grade(points, label)
            if report["captures"] == 0:
                report.update(first=index, result=kind, iou=iou)
            else:
                report["extra"] += 1
            report["captures"] += 1
            report["incorrect"] += int(kind != "good")
        proc.stdin.close()
        if proc.wait() or not report["samples"]:
            raise RuntimeError(f"Empty or failed replay for {name}")
    report["common_guide"] = reasons.most_common(1)[0][0]
    return report


def paper(root, rows, stride):
    for row in rows[::stride]:
        path = (root / row["image_path"]).resolve()
        if not path.is_relative_to(root.resolve()):
            raise ValueError("Invalid frame path")
        with Image.open(path) as im:
            if im.size != (1920, 1080):
                raise ValueError("Unexpected source resolution")
            im.draft("RGB", (768, 432))
            rgb = np.asarray(
                im.convert("RGB").resize((768, 432), Image.Resampling.BILINEAR)
            )
        truth = [
            (float(row[p + "_x"]) / 1920, float(row[p + "_y"]) / 1080)
            for p in ("tl", "tr", "br", "bl")
        ]
        yield rgb, truth


def reference(path):
    # Only the reference still has a polygon label. Repeating it isolates
    # the crop on a perfectly steady input and cannot measure video timing.
    with Image.open(next(path.glob("reference_frame_*_extracted.png"))) as image:
        rgb, size = frame(image), image.size
    quad = json.loads((path / "task_data.json").read_text())[
        "object_coord_in_ref_frame"
    ]
    points = [
        (quad[key]["x"], quad[key]["y"])
        for key in ("top_left", "top_right", "bottom_right", "bottom_left")
    ]
    return [(rgb, normalize(points, size))] * 5


def replay(job, book=False):
    binary, source, name, path, rows, stride = job
    if source == "pages":
        sequence = paper(path, rows, stride)
    elif source == "reference":
        sequence = reference(path)
    elif source == "ids":
        sequence = card_frames(path)
    else:
        sequence = ((frame, None) for frame in frames(path))
    return run(binary, source, name, sequence, book=book)


def jobs(args):
    if args.pages:
        clips = defaultdict(list)
        with gzip.open(args.pages / "metadata.csv.gz", "rt") as fp:
            for row in csv.DictReader(fp):
                key = row["bg_name"] + "/" + row["model_name"]
                clips[key].append(row)
        for name, rows in sorted(clips.items()):
            yield args.binary, "pages", name, args.pages, rows, args.stride
    if args.ids:
        for path in sorted(args.ids.glob("*/images/*")):
            if path.is_dir():
                yield (
                    args.binary,
                    "ids",
                    path.parents[1].name + "/" + path.name,
                    path,
                    None,
                    1,
                )
    for folder in args.stills:
        for path in sorted(folder.glob("*/task_data.json")):
            yield (
                args.binary,
                "reference",
                folder.name + "/" + path.parent.name,
                path.parent,
                None,
                1,
            )
    for path in getattr(args, "empty_scene", []):
        yield args.binary, "negative", path.name, path, None, 1
    if args.negative:
        for clip in CLIPS:
            name = Path(clip).name
            yield args.binary, "negative", name, args.negative / name, None, 1


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("binary", type=Path)
    parser.add_argument("--pages", type=Path)
    parser.add_argument("--ids", type=Path)
    parser.add_argument("--negative", type=Path)
    parser.add_argument("--empty-scene", type=Path, action="append", default=[],
                        help="Additional video without a document. Repeat for each file.")
    parser.add_argument("--stills", type=Path, action="append", default=[])
    parser.add_argument("--stride", type=int, default=3)
    parser.add_argument("--workers", type=int, default=3)
    parser.add_argument("--out", required=True, type=Path)
    parser.add_argument("--book", action="store_true", help="Check for duplicate book captures within each clip")
    args = parser.parse_args()
    args.binary = args.binary.resolve()
    tasks = list(jobs(args))
    if not tasks or args.stride < 1:
        parser.error("Provide a dataset and a positive stride")
    totals = Counter()
    failures = 0
    with (
        ProcessPoolExecutor(args.workers) as pool,
        args.out.open("w", newline="") as fp,
    ):
        writer = csv.DictWriter(fp, COLUMNS, lineterminator="\n")
        writer.writeheader()
        for row in pool.map(replay, tasks, repeat(args.book)):
            writer.writerow(row)
            fp.flush()
            totals[(row["source"], row["result"])] += 1
            failures += row["incorrect"] + row["extra"]
    print(dict(totals))
    if failures:
        raise SystemExit(
            "Unexpected crop, duplicate or false trigger. Inspect the report."
        )


if __name__ == "__main__":
    main()
