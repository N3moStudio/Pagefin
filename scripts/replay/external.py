"""Independent video replays. Never train or choose a shutter using these labels."""
import argparse
from collections import Counter, deque
from concurrent.futures import ThreadPoolExecutor
import csv
import json
from pathlib import Path
import subprocess
import tempfile

import cv2
from PIL import Image

from experiment import SIZE, compile_detector, predict
from metrics import mask, steady
from motion import Shutter

cv2.setNumThreads(1)
FIELDS = ["source", "clip", "frames_processed", "first_capture", "capture_result",
          "capture_iou", "outlines", "good_outlines", "fully_visible",
          "reference_result", "reference_iou"]


def prepare(im):
    # Use only frame dimensions to choose orientation, never the label.
    if im.height > im.width:
        im = im.transpose(Image.Transpose.ROTATE_90)
    if im.width * 9 != im.height * 16:
        raise ValueError(f"Unexpected image dimensions {im.size}")
    return im.convert("RGB").resize(SIZE, Image.Resampling.BILINEAR).tobytes()


def normalize(points, size):
    w, h = size
    return [(y/h, 1-x/w) if h > w else (x/w, y/h) for x, y in points]


def score(points, truth):
    if not points:
        return "skipped", None
    a, b = mask(points), mask(truth)
    iou = (a & b).bit_count() / (a | b).bit_count()
    return ("good" if iou >= .90 else "poor"), iou


def trigger(history, points):
    if not points:
        history.clear()
        return False
    history.append(points)
    return steady(history)


def midv(command, clip, motion=False):
    images = sorted(clip.glob("*.tif"))
    if len(images) != 30:
        raise ValueError(f"Expected 30 labeled frames in {clip}")
    root = clip.parents[1]
    result = dict(source="MIDV-500", clip=f"{root.name}/{clip.name}", frames_processed=len(images),
                  capture_result="skipped", outlines=0, good_outlines=0, fully_visible=0)
    history = deque(maxlen=4)
    shutter = Shutter() if motion else None
    with subprocess.Popen(command, stdin=subprocess.PIPE, stdout=subprocess.PIPE) as proc:
        for n, path in enumerate(images, 1):
            if int(path.stem.split("_")[-1]) != n:
                raise ValueError(f"Missing frame before {path}")
            with Image.open(path) as image:
                size = image.size
                rgb = prepare(image)
                points, _, mode = predict(proc, rgb)
            eligible = shutter.update(points, mode, rgb) if shutter else trigger(history, points)
            fired = eligible and "first_capture" not in result
            label = root / "ground_truth" / clip.name / path.with_suffix(".json").name
            truth = normalize(json.loads(label.read_text())["quad"], size)
            result["fully_visible"] += int(all(0 <= x <= 1 and 0 <= y <= 1 for x, y in truth))
            classification, overlap = score(points, truth)
            result["outlines"] += int(bool(points))
            result["good_outlines"] += int(classification == "good")
            if fired:
                result.update(first_capture=n, capture_iou=overlap, capture_result=classification)
        proc.stdin.close()
        if proc.wait():
            raise RuntimeError(f"Detector failed in {clip}")
    return result


def smartdoc17(command, clip, motion=False):
    # Score the official reference PNG independently, with no history.
    meta = json.loads((clip / "task_data.json").read_text())
    quad = meta["object_coord_in_ref_frame"]
    corners = [(quad[k]["x"], quad[k]["y"]) for k in
               ("top_left", "top_right", "bottom_right", "bottom_left")]
    with Image.open(next(clip.glob("reference_frame_*_extracted.png"))) as im:
        truth = normalize(corners, im.size)
        frame = prepare(im)
    with subprocess.Popen(command, stdin=subprocess.PIPE, stdout=subprocess.PIPE) as proc:
        classification, overlap = score(predict(proc, frame)[0], truth)
        proc.stdin.close()
        if proc.wait():
            raise RuntimeError(f"Detector failed in {clip}")
    result = dict(source="SmartDoc-2017", clip=f"{clip.parent.name}/{clip.name}",
                  reference_result=classification, reference_iou=overlap,
                  capture_result="skipped", frames_processed=0, outlines=0)
    history = deque(maxlen=4)
    shutter = Shutter() if motion else None
    cap = cv2.VideoCapture(str(clip / "input.mp4"), cv2.CAP_FFMPEG,
                           [cv2.CAP_PROP_N_THREADS, 1])
    cap.set(cv2.CAP_PROP_ORIENTATION_AUTO, 0)
    expected = int(cap.get(cv2.CAP_PROP_FRAME_COUNT))
    if not cap.isOpened() or expected < 1:
        raise ValueError(f"Could not open {clip}")
    try:
        with subprocess.Popen(command, stdin=subprocess.PIPE, stdout=subprocess.PIPE) as proc:
            for n in range(1, expected+1):
                valid, bgr = cap.read()
                if not valid:
                    raise ValueError(f"Frame {n} missing in {clip}")
                if bgr.shape[0] > bgr.shape[1]:
                    bgr = cv2.rotate(bgr, cv2.ROTATE_90_COUNTERCLOCKWISE)
                small = cv2.resize(bgr, SIZE, interpolation=cv2.INTER_AREA)
                rgb = cv2.cvtColor(small, cv2.COLOR_BGR2RGB).tobytes()
                points, _, mode = predict(proc, rgb)
                result["frames_processed"] = n
                result["outlines"] += int(bool(points))
                eligible = (shutter.update(points, mode, gray=cv2.cvtColor(small, cv2.COLOR_BGR2GRAY))
                            if shutter else trigger(history, points))
                if eligible:
                    # Reference corners apply only to the supplied still.
                    result.update(first_capture=n, capture_result="unscored")
                    break
            proc.stdin.close()
            if proc.wait():
                raise RuntimeError(f"Detector failed in {clip}")
    finally:
        cap.release()
    return result


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("dataset", type=Path)
    parser.add_argument("--source", choices=["midv", "smartdoc17"], required=True)
    parser.add_argument("--ids", nargs="+", type=int, default=[1, 11, 21, 31, 41])
    parser.add_argument("--motion", action="store_true", help="Enable motion and quality checks")
    parser.add_argument("--out", type=Path, required=True)
    parser.add_argument("--jobs", type=int, default=3)
    parser.add_argument("--binary", type=Path, help="Override default compilation for comparison")
    args = parser.parse_args()
    if args.source == "midv":
        fn = midv
        clips = [p for i in args.ids for p in sorted(args.dataset.glob(f"{i:02}_*/images/*")) if p.is_dir()]
        if len(clips) != 10 * len(args.ids):
            raise ValueError("Expected ten clips per identity document")
    else:
        fn = smartdoc17
        clips = sorted(p.parent for p in args.dataset.glob("smartdoc17*/*/task_data.json"))
        if len(clips) != 47:
            raise ValueError("Unpack both SmartDoc 2017 releases")
    with tempfile.TemporaryDirectory() as temp, ThreadPoolExecutor(args.jobs) as pool:
        command = [args.binary.resolve() if args.binary else compile_detector(temp), "--track"]
        with args.out.open("w", newline="") as f:
            writer = csv.DictWriter(f, FIELDS, lineterminator="\n")
            writer.writeheader()
            totals, refs = Counter(), Counter()
            for item in pool.map(lambda p: fn(command, p, args.motion), clips):
                writer.writerow(item)
                f.flush()
                totals[item["capture_result"]] += 1
                if "reference_result" in item:
                    refs[item["reference_result"]] += 1
            print("First capture", dict(totals), "Labeled references", dict(refs))


if __name__ == "__main__":
    main()
