"""Probe field retention on original CORD v2 test images, without saving receipt content.

This optional diagnostic needs pyarrow. CORD labels words, not consistently the
outer edges of a complete sheet. A pass means a shot retained the annotated
words. It says nothing about the quality of the background or OCR.
"""

import argparse
import csv
import hashlib
import io
import json
from collections import Counter
from pathlib import Path

import cv2 as cv
import numpy as np
from PIL import Image

from replay import run

SHA256 = "51c65f1788faff392abe2a0b55b023eb23e9be551c509138eaa3a832514224e7"
W, H = 432, 768
FIELDS = ("row", "words", "samples", "captures", "first", "result",
          "least_word_fraction", "words_below_98pct", "extra")


def photo(image, labels):
    # Fit the complete photo in the portrait preview. Extend the edge pixels
    # instead of drawing an artificial rectangular frame around the receipt.
    w, h = image.size
    scale = min(W / w, H / h)
    dw, dh = round(w * scale), round(h * scale)
    x, y = (W - dw) // 2, (H - dh) // 2
    rgb = np.asarray(image.convert("RGB").resize((dw, dh), Image.Resampling.LANCZOS))
    padded = cv.copyMakeBorder(rgb, y, H-dh-y, x, W-dw-x, cv.BORDER_REPLICATE)
    # Evaluate the visible area of each annotated box in original pixels.
    original = np.float32([[0, 0], [w, 0], [w, h], [0, h]])
    words = []
    for line in labels["valid_line"]:
        for word in line["words"]:
            q = word["quad"]
            poly = cv.convexHull(np.float32([[q[f"x{i}"], q[f"y{i}"]] for i in range(1, 5)]))
            visible, box = cv.intersectConvexConvex(original, poly)
            if visible <= 0:
                raise ValueError("Missing visible text annotation")
            words.append((box, visible))
    if not words:
        raise ValueError("Missing word labels")
    return cv.rotate(padded, cv.ROTATE_90_COUNTERCLOCKWISE), (x, y, dw/w, dh/h, words)


def fractions(prediction, truth):
    x, y, sx, sy, words = truth
    crop = np.float32([[((1 - v)*W - x)/sx, (u*H - y)/sy] for u, v in prediction])
    if not cv.isContourConvex(crop):
        return [0.] * len(words)
    return [max(0., min(1., cv.intersectConvexConvex(crop, box)[0] / area))
            for box, area in words]


def evaluate(binary, file, output):
    import pyarrow.parquet as pq

    check = hashlib.sha256()
    with file.open("rb") as fp:
        for block in iter(lambda: fp.read(1024 * 1024), b""):
            check.update(block)
    if check.hexdigest() != SHA256:
        raise ValueError("Use the original CORD v2 test parquet listed in SCANNER-RESULTS.md")
    data = pq.ParquetFile(file)
    if data.metadata.num_rows != 100:
        raise ValueError("Expected the 100-photo test split")
    counts = Counter()
    with output.open("w", newline="") as f:
        writer = csv.DictWriter(f, FIELDS, lineterminator="\n")
        writer.writeheader()
        rows = (item for batch in data.iter_batches(batch_size=4) for item in batch.to_pylist())
        for i, row in enumerate(rows, 1):
            with Image.open(io.BytesIO(row["image"]["bytes"])) as image:
                rgb, truth = photo(image, json.loads(row["ground_truth"]))
            lost = []

            def grade(points, truth):
                values = fractions(points, truth)
                lost.append(sum(n < .98 for n in values))
                return ("clipped" if lost[-1] else "good"), min(values)

            # Repetition models a perfectly stationary image, never independent
            # samples. The scorer sees labels only after the shutter fires.
            outcome = run(binary, "cord", str(i), [(rgb, truth)] * 6, grade=grade)
            result = {key: outcome.get(key) for key in FIELDS}
            result.update(row=i, words=len(truth[-1]), least_word_fraction=outcome.get("iou"),
                          words_below_98pct=lost[0] if lost else None)
            writer.writerow(result)
            f.flush()
            counts[outcome["result"]] += 1
            counts["extra"] += outcome["extra"]
    print(dict(counts))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("binary", type=Path)
    parser.add_argument("parquet", type=Path)
    parser.add_argument("--out", type=Path, required=True)
    args = parser.parse_args()
    evaluate(args.binary.resolve(), args.parquet, args.out)
