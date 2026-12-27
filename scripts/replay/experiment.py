"""Run the offline color detector over whole SmartDoc videos in chronological order."""
import argparse
from collections import Counter, deque
from concurrent.futures import ThreadPoolExecutor
import csv
import gzip
import math
from pathlib import Path
import subprocess
import tempfile

from PIL import Image
from metrics import mask, steady

SIZE = (768, 432)
FIELDS = ["frame", "found", "iou", "max_corner_error_384px", "shutter", "corner_pairs",
          "mode", "eligible", "split"]
SUMMARY = ["clip", "split", "frames", "shutter_frame", "iou", "max_corner_error_384px",
           "result", "eligible", "poor_eligible"]


def compile_detector(directory):
    source = Path(__file__).resolve().parent / "experimental"
    binary = Path(directory) / "rgb-detector"
    subprocess.run(["clang++", "-std=c++17", "-O3", "-ffp-contract=off", "-Wall", "-Wextra",
                    "-Werror", source / "detector.cpp", source / "main.cpp", "-o", binary], check=True)
    return binary


def predict(proc, rgb):
    proc.stdin.write(rgb)
    proc.stdin.flush()
    output = proc.stdout.readline().decode("ascii").strip()
    if output == "-":
        return [], "-", "none"
    values, _, mode = output.rpartition(" ")
    xy = list(map(float, values.split()))
    if len(xy) != 8 or not all(0 <= x <= 1 for x in xy) or mode not in ("1", "2", "3"):
        raise ValueError(f"Unexpected detector output {output!r}")
    return list(zip(xy[::2], xy[1::2])), values, {"1": "edge", "2": "print", "3": "tracked"}[mode]


def evaluate(points, row):
    if not points:
        return 0., None
    truth = [(float(row[p+"_x"])/1920, float(row[p+"_y"])/1080) for p in ("tl", "tr", "br", "bl")]
    a, b = mask(points), mask(truth)
    iou = (a & b).bit_count() / (a | b).bit_count()
    error = min(max(math.hypot((x-u)*384, (y-v)*216)
                    for (x, y), (u, v) in zip(points, truth[i:]+truth[:i])) for i in range(4))
    return iou, error


def replay(command, dataset, clip, split, rows, start_fraction=0., motion=False):
    # A separate process and empty history for every clip. Only pixels go to C++.
    shutter = None
    if motion:
        from motion import Shutter
        shutter = Shutter()
    history = deque(maxlen=4)
    records = []
    first = None
    offset = int(len(rows) * start_fraction)
    with subprocess.Popen(command, stdin=subprocess.PIPE, stdout=subprocess.PIPE) as proc:
        for index, row in enumerate(rows[offset:], offset + 1):
            name = row["image_path"]
            path = (dataset / name).resolve()
            if int(row["frame_index"]) != index or not path.is_relative_to(dataset):
                raise ValueError(f"Invalid sequence at {name}")
            with Image.open(path) as im:
                if im.size != (1920, 1080):
                    raise ValueError(f"Unexpected dimensions at {name}")
                im.draft("RGB", SIZE)
                rgb = im.convert("RGB").resize(SIZE, Image.Resampling.BILINEAR).tobytes()
            points, pairs, mode = predict(proc, rgb)
            if points:
                history.append(points)
            else:
                history.clear()
            eligible = shutter.update(points, mode, rgb) if shutter else steady(history)
            fired = eligible and first is None
            if fired:
                first = index
            # Scoring is entirely downstream of the decision. Continue past the
            # first capture so we can also audit every later steady opportunity.
            iou, error = evaluate(points, row)
            records.append(dict(zip(FIELDS, [name, int(bool(points)), iou, error, int(fired), pairs,
                                             mode, int(eligible), split])))
        proc.stdin.close()
        if proc.wait():
            raise RuntimeError(f"Detector failed on {clip}")
    shot = records[first-offset-1] if first else {}
    result = ("good" if shot["iou"] >= .9 else "poor") if shot else "skipped"
    eligible = [r for r in records if r["eligible"]]
    summary = [clip, split, len(records), first, shot.get("iou"), shot.get("max_corner_error_384px"),
               result, len(eligible), sum(r["iou"] < .9 for r in eligible)]
    return records, summary


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("dataset", type=Path)
    parser.add_argument("--out", type=Path, default=Path("color.csv"))
    parser.add_argument("--summary", type=Path, default=Path("captures.csv"))
    parser.add_argument("--split", choices=["all", "dev", "holdout"], default="all")
    parser.add_argument("--motion", action="store_true", help="Include tracking, quality and motion checks")
    parser.add_argument("--track", action="store_true", help="Use bounded single-corner tracking")
    parser.add_argument("--start-fraction", type=float, default=0.,
                        help="Skip this fraction of every clip before starting with empty history")
    parser.add_argument("--jobs", type=int, default=3)
    parser.add_argument("--require-clean", action="store_true", help="Fail on a poor or missing first capture")
    args = parser.parse_args()
    if not 0 <= args.start_fraction < 1:
        parser.error("Start fraction must be at least 0 and below 1")
    if args.jobs < 1 or args.out.resolve() == args.summary.resolve():
        parser.error("Use a positive job count and two distinct output files")
    dataset = args.dataset.resolve()
    clips = {}
    with gzip.open(dataset / "metadata.csv.gz", "rt") as f:
        for row in csv.DictReader(f):
            split = "holdout" if row["model_name"].endswith("005") else "dev"
            if args.split in ("all", split):
                clip = row["bg_name"] + "/" + row["model_name"]
                clips.setdefault((clip, split), []).append(row)
    if len(clips) != {"dev": 120, "holdout": 30, "all": 150}[args.split]:
        raise ValueError("Expected the complete SmartDoc v2 split")
    counts = Counter()
    totals = Counter()
    with tempfile.TemporaryDirectory() as temp, ThreadPoolExecutor(args.jobs) as pool, \
            args.out.open("w", newline="") as out, args.summary.open("w", newline="") as report:
        binary = compile_detector(temp)
        writer = csv.DictWriter(out, FIELDS, lineterminator="\n")
        writer.writeheader()
        table = csv.writer(report, lineterminator="\n")
        table.writerow(SUMMARY)
        command = [binary, "--track"] if args.track or args.motion else [binary]
        futures = [pool.submit(replay, command, dataset, clip, split, rows, args.start_fraction, args.motion)
                   for (clip, split), rows in sorted(clips.items())]
        for i, future in enumerate(futures, 1):
            records, summary = future.result()
            writer.writerows(records)
            table.writerow(summary)
            clip, split, _, _, _, _, result, eligible, poor = summary
            counts[split, result] += 1
            totals.update(frames=len(records), found=sum(r["found"] for r in records),
                          good=sum(r["iou"] >= .90 for r in records), eligible=eligible, poor=poor)
            if result != "good":
                print(clip, result, summary[4], flush=True)
            if i % 10 == 0:
                print(f"{i}/{len(futures)} clips processed", flush=True)
    for split in sorted({s for _, s in clips}):
        print(split, *(f"{counts[split,k]} {k}" for k in ("good", "poor", "skipped")))
    print(f"{totals['frames']} frames, {totals['found']} outlines, {totals['good']} good")
    print(f"{totals['poor']} below threshold across all {totals['eligible']} steady frames")
    if args.require_clean and any(k != "good" and v for (_, k), v in counts.items()):
        raise SystemExit(1)


if __name__ == "__main__":
    main()
