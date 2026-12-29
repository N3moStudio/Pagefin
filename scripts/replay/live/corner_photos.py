"""Replay an independent smartphone still set on two frozen Pagefin scanners.

Shima Dizaj, A New Image Dataset for Document Corner Localization, version 3.
Data doi:10.17632/x3nm4cxr83.3 (CC BY 4.0).
Article doi:10.1109/MVIP49855.2020.9116896.
Labels are read only by the scorer. No photographs or EXIF data are exported.
"""

import argparse
import csv
import io
import re
import zipfile
from collections import Counter, defaultdict
from pathlib import Path

import cv2 as cv
import numpy as np
from PIL import Image, ImageOps

from replay import COLUMNS, run, score


def display_size(image):
    w, h = image.size
    return (h, w) if image.getexif().get(274, 1) in (5, 6, 7, 8) else (w, h)


def usable(labels, size):
    return bool(labels) and all(
        box.shape == (4, 2) and np.isfinite(box).all() and
        np.all(box >= 0) and np.all(box <= size) and len(cv.convexHull(box)) == 4
        for box in labels
    )


def groups(archive):
    """Group copies, including a few exact images stored under two numbers."""
    matches = defaultdict(list)
    ids = sorted(int(m[1]) for name in archive.namelist()
                 if (m := re.fullmatch(r"All My Dataset/\((\d+)\)\.jpg", name)))
    if len(ids) != 1094 or len(set(ids)) != 1094:
        raise ValueError("Use the published Mendeley version 3 ZIP")
    for number in ids:
        base = f"All My Dataset/({number})"
        image = archive.getinfo(base + ".jpg")
        label = archive.read(base + ".csv")
        for name in (base + ".jpg", base + ".csv"):
            if name + " 2" in archive.NameToInfo and archive.read(name) != archive.read(name + " 2"):
                raise ValueError(f"File copy mismatch at {number}")
        coords = next(csv.reader([label.decode("utf-8-sig")]))[:8]
        box = np.float32(coords).reshape(4, 2)
        group = matches[image.CRC, image.file_size]
        if group and archive.read(group[0][1]) != archive.read(image):
            raise ValueError("Non-identical images grouped together")
        group.append((number, image, box))
    if len(matches) != 1085:
        raise ValueError("Unexpected distinct photo count")
    return matches.values()


def fit(image, labels):
    """Fit the whole camera frame without stretching it or adding a visible matte."""
    w, h = display_size(image)
    portrait = h > w
    width, height = (432, 768) if portrait else (768, 432)
    scale = min(width/w, height/h)
    dw, dh = round(w*scale), round(h*scale)
    x, y = (width-dw)//2, (height-dh)//2
    image.draft("RGB", (dw, dh) if image.size == (w, h) else (dh, dw))
    upright = ImageOps.exif_transpose(image)
    rgb = np.asarray(upright.convert("RGB").resize((dw, dh), Image.Resampling.LANCZOS))
    rgb = cv.copyMakeBorder(rgb, y, height-y-dh, x, width-x-dw, cv.BORDER_REPLICATE)
    if portrait:
        rgb = cv.rotate(rgb, cv.ROTATE_90_COUNTERCLOCKWISE)
    targets = []
    for box in labels:
        scaled = (box * [dw/w, dh/h] + [x, y]) / [width, height]
        if portrait:
            scaled = np.array([(v, 1-u) for u, v in scaled])
        targets.append(cv.convexHull(scaled.astype(np.float32)).reshape(4, 2).tolist())
    return rgb, targets


def grade(points, labels):
    # A conflicting annotation cannot improve the score for either scanner.
    overlap = min(score(points, box)[1] for box in labels)
    return ("good" if overlap >= .90 else "poor"), overlap


def evaluate(archive, binaries, files):
    sets = groups(archive)
    writers = [csv.DictWriter(f, COLUMNS, lineterminator="\n") for f in files]
    for writer in writers:
        writer.writeheader()
    counts = [Counter(), Counter()]
    unscorable = []
    for group in sets:
        case_id = "-".join(str(row[0]) for row in group)
        with Image.open(io.BytesIO(archive.read(group[0][1]))) as im:
            labels = [row[2] for row in group]
            # Decide eligibility before seeing either detector output.
            if not usable(labels, display_size(im)):
                unscorable.append(case_id)
                continue
            sample = fit(im, labels)
        for i, (binary, writer, file) in enumerate(zip(binaries, writers, files, strict=True)):
            row = run(binary, "photo", case_id, [sample] * 6, grade=grade)
            writer.writerow(row)
            file.flush()
            counts[i][row["result"]] += 1
            counts[i]["extra"] += row["extra"]
    print("Nonconvex or outside the displayed image", unscorable)
    if len(unscorable) != 18:
        raise ValueError("Unexpected label eligibility count")
    print("Build 14", counts[0])
    print("Revision", counts[1])


if __name__ == "__main__":
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("archive", type=Path)
    cli.add_argument("before", type=Path)
    cli.add_argument("after", type=Path)
    cli.add_argument("--original-out", type=Path, required=True)
    cli.add_argument("--revision-out", type=Path, required=True)
    a = cli.parse_args()
    files = (a.original_out.resolve(), a.revision_out.resolve())
    inputs = (a.archive.resolve(), a.before.resolve(), a.after.resolve())
    if len(set(files)) < 2 or set(files).intersection(inputs):
        cli.error("Choose separate output paths")
    with (zipfile.ZipFile(a.archive) as z, files[0].open("w", newline="") as left,
          files[1].open("w", newline="") as right):
        evaluate(z, inputs[1:], (left, right))
