"""Seeded horizontal ID-shaped targets and empty card blanks on pale desks."""

import argparse
import csv
from concurrent.futures import ProcessPoolExecutor
from pathlib import Path

import cv2 as cv
import numpy as np
from replay import COLUMNS, run

WIDTH, HEIGHT = 432, 768


def scenes(index, tone, blank):
    rng = np.random.default_rng(8000 + index)
    card = np.full((216, 344, 3), tone, np.uint8)
    if not blank:
        cv.rectangle(card, (11, 52), (102, 177), (122, 166, 190), -1)
        cv.circle(card, (56, 96), 27, (39, 74, 96), -1)
        cv.ellipse(card, (56, 174), (44, 41), 0, 180, 360, (39, 74, 96), -1)
        for x, y, text in [(12, 33, "SAMPLE  /  TEST CARD"),
                           (117, 77, "PAGEFIN"), (117, 104, "EXAMPLE"),
                           (117, 153, "DEMO 0000"), (16, 201, "NOT VALID FOR IDENTIFICATION")]:
            cv.putText(card, text, (x, y), cv.FONT_HERSHEY_SIMPLEX, .55,
                       (24, 39, 63), 1, cv.LINE_AA)
    src = np.float32([[0, 0], [343, 0], [343, 215], [0, 215]])
    matrix = cv.getRotationMatrix2D((171.5, 107.5), rng.uniform(-11, 11),
                                    rng.uniform(.74, 1.01))
    base = cv.transform(src[None], matrix)[0]
    base += (44.5, 276.5) + rng.uniform(-12, 12, 2)
    base += rng.uniform(-6, 6, (4, 2))
    for _ in range(8):
        quad = np.float32(base + rng.uniform(-1.4, 1.4, (4, 2)))
        image = cv.warpPerspective(card, cv.getPerspectiveTransform(src, quad),
                                   (WIDTH, HEIGHT), borderValue=(216, 216, 216))
        image = cv.GaussianBlur(image, (3, 3), .6)
        noise = rng.normal(0, 2, (HEIGHT, WIDTH, 1))
        image = np.clip(image + noise, 0, 255).astype(np.uint8)
        truth = None if blank else [(y / HEIGHT, 1 - x / WIDTH) for x, y in quad]
        yield cv.rotate(image, cv.ROTATE_90_COUNTERCLOCKWISE), truth


def check(job):
    binary, index = job
    blank = index >= 90
    tone = (185, 229, 246)[index // 30 % 3]
    return run(binary, "negative" if blank else "cards", f"{tone}-{index % 30}",
               scenes(index % 30, tone, blank))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("binary", type=Path)
    parser.add_argument("--out", type=Path, required=True)
    args = parser.parse_args()
    with ProcessPoolExecutor(2) as pool, args.out.open("w", newline="") as file:
        writer = csv.DictWriter(file, COLUMNS, lineterminator="\n")
        writer.writeheader()
        rows = list(pool.map(check, [(args.binary.resolve(), i) for i in range(180)]))
        writer.writerows(rows)
    print(sum(row["result"] == "good" for row in rows), "of 90 correct")
    if any(row["incorrect"] or row["extra"] for row in rows):
        raise SystemExit("Inspect incorrect or duplicate captures.")
