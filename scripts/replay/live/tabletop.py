"""Synthetic portrait paper sequences with labeled edges and fixed random noise."""

import argparse
import csv
from concurrent.futures import ProcessPoolExecutor
from pathlib import Path

import cv2 as cv
import numpy as np
from replay import COLUMNS, run

W, H = 432, 768
corners = np.float32([[0, 0], [359, 0], [359, 499], [0, 499]])
paper = np.full((500, 360), 235, np.uint8)
for index, text in enumerate(
    [
        "Pagefin studio",
        "Invoice 2604",
        "Daylight panels    82.00",
        "Reflectors          6.50",
        "Backdrop           20.00",
        "Session starts at 09:00",
        "Return before 17:15",
        "Thank you",
        "1 of 3",
    ]
):
    cv.putText(
        paper,
        text,
        (23, 52 + index * 47),
        cv.FONT_HERSHEY_SIMPLEX,
        0.77 if index == 0 else 0.58,
        35,
        1,
        cv.LINE_AA,
    )
cv.line(paper, (25, 70), (335, 70), 50, 2)


def camera(i, bg, tilt, dx):
    rng = np.random.default_rng(i)
    angle = rng.uniform(-0.17, 0.17)
    rotation = np.array(
        [[np.cos(angle), -np.sin(angle)], [np.sin(angle), np.cos(angle)]]
    )
    scale = rng.uniform(0.72, 0.93)
    center = rng.uniform(-12, 12, 2) + [W / 2, H / 2]
    perspective = rng.uniform(-tilt, tilt, size=(4, 2))
    rim = (corners - [180, 250]) @ rotation * scale + center + perspective
    for j in range(8):
        quad = np.float32(rim + rng.uniform(-dx, dx, size=(4, 2)))
        transform = cv.getPerspectiveTransform(corners, quad)
        im = cv.warpPerspective(paper, transform, (W, H), borderValue=bg)
        im = cv.GaussianBlur(im, (3, 3), 0.65)
        im = np.clip(im + rng.normal(0, 2.5, (H, W)), 0, 255).astype(np.uint8)
        yield (
            cv.cvtColor(
                cv.rotate(im, cv.ROTATE_90_COUNTERCLOCKWISE), cv.COLOR_GRAY2RGB
            ),
            [(y / H, 1 - x / W) for x, y in quad],
        )


def patterns(n, k):
    rng = np.random.default_rng(n)
    y, x = np.mgrid[:768, :432]
    tone = rng.uniform(170, 213)
    desk = tone + 8 * np.sin((x + 2 * y) / 256)
    patch = (abs(x - 216) < rng.integers(85, 172)) & (
        abs(y - 384) < rng.integers(138, 275)
    )
    if k == "tile":
        desk += (((x + n) // 78 + y // 78) % 2) * 23
    if k == "fleece":
        desk += 17 * np.sin(0.18 * y + np.cos(0.06 * x) + n)
    if k == "shadow":
        desk += 19 * (x * 0.29 + y < 460)
    if k == "blank":
        desk += patch * 31
    if k == "dark":
        desk[patch] = 55
    if k == "lattice":
        desk += 18 * ((x % 27 < 4) | (y % 27 < 4))
    for j in range(6):
        noise = rng.normal(0, 1 + n % 4, (768, 432))
        image = np.clip(desk + noise, 0, 255).astype(np.uint8)
        yield (
            cv.cvtColor(
                cv.rotate(image, cv.ROTATE_90_COUNTERCLOCKWISE), cv.COLOR_GRAY2RGB
            ),
            None,
        )


def check(job):
    binary, i = job
    if i >= 120:
        k = ["tile", "fleece", "shadow", "blank", "dark", "lattice"][(i - 120) // 20]
        return run(binary, "negative", f"{k}-{i % 20}", patterns(i % 20, k))
    bg = [32, 125, 204][i // 40]
    tilt = [6, 23][(i // 20) % 2]
    dx = [1, 3][(i // 10) % 2]
    name = f"{bg}-{tilt}-{dx}-{i}"
    return run(binary, "upright", name, camera(i, bg, tilt, dx))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("binary", type=Path)
    parser.add_argument("--out", type=Path, required=True)
    args = parser.parse_args()
    with args.out.open("w", newline="") as f, ProcessPoolExecutor(3) as pool:
        w = csv.DictWriter(f, COLUMNS, lineterminator="\n")
        w.writeheader()
        failures = 0
        for row in pool.map(check, [(args.binary.resolve(), i) for i in range(240)]):
            w.writerow(row)
            failures += row["extra"] + row["incorrect"]
    if failures:
        raise SystemExit("Unexpected crop or duplicate in portrait replay.")


if __name__ == "__main__":
    main()
