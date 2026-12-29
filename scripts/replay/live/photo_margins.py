"""Diagnostic follow-up for corner_photos.py. Keep the original overlap test unchanged.

Rerun both scanners on whole stills and also check four virtual marks 3% inward.
The angle and page size bands describe the labels, never the camera output.
See Dizaj & Soheili, MVIP 2020 (doi:10.1109/MVIP49855.2020.9116896) and
Shima Dizaj, dataset v3 (doi:10.17632/x3nm4cxr83.3, CC BY 4.0).
"""

import argparse
import csv
import io
import zipfile
from collections import Counter
from pathlib import Path

import cv2 as cv
import numpy as np
from PIL import Image

from conditions import grade as margin_grade
from corner_photos import display_size, fit, grade, groups, usable
from replay import run


def geometry(labels, size):
    """Smallest labeled area and largest absolute departure from a right angle."""
    area, deviation = 1., 0.
    for label in labels:
        ordered = cv.convexHull(label).reshape(4, 2).astype(float)
        before = np.roll(ordered, 1, axis=0) - ordered
        after = np.roll(ordered, -1, axis=0) - ordered
        cosine = np.sum(before * after, axis=1) / (
            np.linalg.norm(before, axis=1) * np.linalg.norm(after, axis=1))
        angles = np.degrees(np.arccos(np.clip(cosine, -1, 1)))
        deviation = max(deviation, float(np.max(np.abs(angles - 90))))
        area = min(area, cv.contourArea(ordered.astype(np.float32)) / (size[0] * size[1]))
    return ("portrait" if size[1] > size[0] else "landscape", area, deviation)


def inspect(binary, name, sample):
    marks = []

    def grade_both(points, labels):
        marks.append(all(margin_grade(points, label)[0] == "good" for label in labels))
        return grade(points, labels)

    row = run(binary, "photo", name, [sample] * 6, grade=grade_both)
    strict = row["captures"] == 1 and marks[0]
    return row["result"], row.get("iou", ""), row["captures"], int(strict)


def evaluate(archive, binaries, output):
    fields = ["clip", "orientation", "area_fraction", "angle_deviation_deg"]
    for arm in ("original", "revision"):
        fields.extend(f"{arm}_{k}" for k in ("result", "iou", "captures", "strict"))
    writer = csv.writer(output, lineterminator="\n")
    writer.writerow(fields)
    summary = Counter()
    for group in groups(archive):
        name = "-".join(str(row[0]) for row in group)
        with Image.open(io.BytesIO(archive.read(group[0][1]))) as image:
            labels = [row[2] for row in group]
            size = display_size(image)
            if not usable(labels, size):
                continue
            meta = geometry(labels, size)
            sample = fit(image, labels)
        a, b = (inspect(binary, name, sample) for binary in binaries)
        writer.writerow((name, *meta, *a, *b))
        output.flush()
        summary.update({"photos": 1, "build14_strict": a[-1], "revision_strict": b[-1]})
    if summary["photos"] != 1067:
        raise ValueError("Incomplete diagnostic replay")
    print(dict(summary))


if __name__ == "__main__":
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("archive", type=Path)
    cli.add_argument("before", type=Path)
    cli.add_argument("after", type=Path)
    cli.add_argument("--out", type=Path, required=True)
    args = cli.parse_args()
    inputs = (args.archive.resolve(), args.before.resolve(), args.after.resolve())
    if args.out.resolve() in inputs:
        cli.error("Choose a separate output file")
    with zipfile.ZipFile(inputs[0]) as archive, args.out.open("w", newline="") as output:
        evaluate(archive, inputs[1:], output)
