"""Exercise new placements with added sensor noise and both edge polarities."""

import argparse
import csv
from pathlib import Path

import cv2 as cv
import numpy as np

from contrast import sequence
from replay import COLUMNS, run


def noisier(source, seed):
    rng = np.random.default_rng(959 + seed)
    for rgb, truth in source:
        noise = rng.normal(0, 3, rgb.shape[:2]).astype(np.float32)
        yield np.clip(rgb + noise[..., None], 0, 255).astype(np.uint8), truth


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("binary", type=Path)
    parser.add_argument("--out", type=Path, required=True)
    args = parser.parse_args()
    cv.setNumThreads(1)
    bad = []
    with args.out.open("w", newline="") as file:
        writer = csv.DictWriter(file, COLUMNS, lineterminator="\n")
        writer.writeheader()
        for card in (True, False):
            for gap in (-9, 8, 15):
                for seed in range(26, 36):
                    for blank in (True, False):
                        label = "card" if card else "page"
                        name = f"{label}-{gap}-{seed}"
                        samples = noisier(sequence(seed, gap, card, blank), seed)
                        row = run(args.binary.resolve(), "negative" if blank else label,
                                  name, samples)
                        writer.writerow(row)
                        if (row["incorrect"] or row["extra"]
                                or row["result"] != ("clear" if blank else "good")):
                            bad.append(name)
    if bad:
        raise SystemExit("Check noisy scenes " + ", ".join(bad))
    print("60 printed targets captured once each and 60 blank controls ignored.")


if __name__ == "__main__":
    main()
