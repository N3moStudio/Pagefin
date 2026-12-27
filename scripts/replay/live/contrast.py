"""Matched portrait card, paper and blank sequences on softly shaded pale desks.

The card and paper are in the middle of a 432 x 768 portrait frame. Each
blank has the same corners, desk, illumination and sensor noise as its paired
printed target. No fixture names or ground truth enter the detector.
"""
import argparse
import csv
import os
from collections import Counter
from pathlib import Path

import cv2 as cv
import numpy as np
from replay import COLUMNS, run

W, H = 432, 768
DESK = 222


def target(width, height, card, tone, variant, blank):
    image = np.full((height, width), tone, np.uint8)
    if blank:
        return image
    ink = (32, 65, 100)[variant]
    lines = ["SAMPLE", "Employee 0148", "Example only", "NOT A VALID ID"] if card else [
        "Marina Studio", "Expense report", "Date    2026-11-20",
        "Tripod           $20", "Camera           $50", "Lights           $30",
        "Total           $100", "Page 1 of 1"]
    start = 99 if card and variant == 0 else 17
    for i, line in enumerate(lines):
        cv.putText(image, line, (start, 37 + i * (40 if card else 52)),
                   cv.FONT_HERSHEY_SIMPLEX, .48 if card else .61, ink, 1, cv.LINE_AA)
    if card and variant == 0:
        cv.rectangle(image, (10, 24), (86, 162), 170, -1)
        cv.circle(image, (47, 70), 25, ink, -1)
        cv.ellipse(image, (47, 157), (36, 48), 0, 180, 360, ink, -1)
    if variant == 1:
        for i in range(20):
            x = width - 81 + 3 * i
            cv.line(image, (x, 23), (x, 103), ink, 1 + int(i % 3 == 0))
    return image


def sequence(seed, gap, card, blank):
    rng = np.random.default_rng(seed + 219052)
    w, h = (310, 194) if card else (302, 427)
    image = target(w, h, card, DESK + gap, seed % 3, blank)
    src = np.float32([[0, 0], [w - 1, 0], [w - 1, h - 1], [0, h - 1]])
    rotation = cv.getRotationMatrix2D((w / 2, h / 2), rng.uniform(-7, 7), rng.uniform(.85, 1.01))
    base = cv.transform(src[None], rotation)[0] + ((W - w) / 2, (H - h) / 2)
    base += rng.uniform(-12, 12, 2) + rng.uniform(-5.0, 5.0, (4, 2))
    y, x = np.mgrid[:H, :W].astype(np.float32)
    # Simulate illumination across the whole desk and page together.
    shade = -rng.uniform(10, 37) * (x / W * .7 + y / H * .3)
    for _ in range(7):
        quad = np.float32(base + rng.uniform(-1.2, 1.2, (4, 2)))
        assert np.all(quad >= 0) and np.all(quad < [W, H])
        rendered = cv.warpPerspective(image, cv.getPerspectiveTransform(src, quad),
                                      (W, H), borderValue=DESK)
        frame = cv.GaussianBlur(rendered, (3, 3), .75)
        noisy = np.clip(frame + shade + rng.normal(0, 2, frame.shape), 0, 255).astype(np.uint8)
        truth = None if blank else [(y / H, 1 - x / W) for x, y in quad]
        yield cv.cvtColor(cv.rotate(noisy, cv.ROTATE_90_COUNTERCLOCKWISE), cv.COLOR_GRAY2RGB), truth


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("binary", type=Path)
    parser.add_argument("--out", type=Path, required=True)
    args = parser.parse_args()
    cv.setNumThreads(1)
    with Path(__file__).with_name("build9-contrast.csv").open() as file:
        known = {row["clip"] for row in csv.DictReader(file) if row["result"] == "good"}
    failed = 0
    counts = Counter()
    lost = []
    with args.out.open("w", newline="") as file:
        writer = csv.DictWriter(file, COLUMNS, lineterminator="\n")
        writer.writeheader()
        for card in (True, False):
            for gap in (6, 12, 24):
                for i in range(12):
                    for blank in (False, True):
                        group = "card" if card else "page"
                        name = f"{group}-{gap:02d}-{i:02d}"
                        row = run(args.binary.resolve(), "negative" if blank else group,
                                  name, sequence(i, gap, card, blank))
                        writer.writerow(row)
                        file.flush()
                        failed += int(bool(row["incorrect"] or row["extra"]))
                        if blank:
                            counts[gap, "clear"] += int(row["captures"] == 0)
                        elif row["result"] == "good":
                            counts[gap, group] += 1
                        elif name in known or (card and gap == 6):
                            lost.append(name)
    lines = ["## Pale desks with an illumination gradient", "",
             "| Brightness gap | Cards correct | Pages correct | Blanks ignored |",
             "|---|---:|---:|---:|"]
    for gap in (6, 12, 24):
        lines.append(f"| {gap}/255 | {counts[gap, 'card']}/12 | {counts[gap, 'page']}/12 | "
                     f"{counts[gap, 'clear']}/24 |")
    lines.extend(["", f"{failed} scenes with wrong or extra captures. "
                  f"{len(lost)} required captures missed."])
    report = "\n".join(lines) + "\n"
    print(report)
    if os.environ.get("GITHUB_STEP_SUMMARY"):
        with open(os.environ["GITHUB_STEP_SUMMARY"], "a") as summary:
            summary.write("\n" + report)
    if lost:
        raise SystemExit("Missing required captures in " + ", ".join(lost))
    if failed:
        raise SystemExit(f"Check {failed} scenes with incorrect or extra captures.")


if __name__ == "__main__":
    main()
