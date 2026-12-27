"""Test faint cards and lookalike panels on a larger, cropped printed sheet."""

import argparse
import csv
from collections import Counter
from itertools import chain
from pathlib import Path

import cv2 as cv

from contrast import sequence
from replay import COLUMNS, run


def panel(samples, side):
    # The camera sees only part of a larger page. Printing outside the
    # shaded rectangle would be clipped by an automatic card crop.
    for rgb, _ in samples:
        image = rgb.copy() if side % 2 else cv.rotate(rgb, cv.ROTATE_90_CLOCKWISE)
        h, w = image.shape[:2]
        x = (w - 200) // 2
        y = 23 if side < 2 else h - 10
        cv.putText(image, "REFERENCE 0427", (x, y), cv.FONT_HERSHEY_SIMPLEX,
                   .62, (63, 63, 63), 2, cv.LINE_AA)
        if not side % 2:
            image = cv.rotate(image, cv.ROTATE_90_COUNTERCLOCKWISE)
        yield image, None


def scenes(stress):
    gaps = (5, -5, 6, -6, 12, -12, 24, -24) if stress else (-6, 6)
    seeds = range(221, 229) if stress else range(120, 132)
    for gap in gaps:
        for seed in seeds:
            label = f"{gap:+d}-{seed}"
            # The 5-level gap probes the detection limit. A miss here is
            # recorded separately. Wrong and duplicate captures always fail.
            kind = "probe" if abs(gap) == 5 else "card"
            yield kind, label, sequence(seed, gap, True, False)
            yield "blank", label, sequence(seed, gap, True, True)
            yield "panel", label, panel(sequence(seed, gap, True, False), seed % 4)

    if stress:
        # After saving a card, print appearing beyond its edge must not
        # simulate removal and re-arm the shutter on the same card.
        for gap in (-6, 6):
            for seed in range(120, 132):
                before = sequence(seed, gap, True, False)
                outside = panel(sequence(seed, gap, True, False), seed % 4)
                longer = panel(sequence(seed, gap, True, False), seed % 4)
                after = sequence(seed, gap, True, False)
                yield "return", f"{gap:+d}-{seed}", chain(before, outside, longer, after)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("binary", type=Path)
    parser.add_argument("--out", type=Path, required=True)
    parser.add_argument("--stress", action="store_true", help="Run additional placements and interruptions")
    args = parser.parse_args()
    cv.setNumThreads(1)
    totals = Counter()
    failed = []
    with args.out.open("w", newline="") as file:
        writer = csv.DictWriter(file, COLUMNS, lineterminator="\n")
        writer.writeheader()
        for kind, name, samples in scenes(args.stress):
            target = kind not in ("panel", "blank")
            row = run(args.binary.resolve(), "card" if target else "negative", kind + name, samples)
            writer.writerow(row)
            totals[kind, row["result"]] += 1
            missed = row["result"] != ("good" if target else "clear") and kind != "probe"
            late = kind == "return" and row.get("first", 8) > 7
            if row["incorrect"] or row["extra"] or missed or late:
                failed.append(row["clip"])
    for (kind, result), count in sorted(totals.items()):
        print(f"{kind} {result} {count}")
    if failed:
        raise SystemExit("Check faint card scenes " + ", ".join(failed))


if __name__ == "__main__":
    main()
