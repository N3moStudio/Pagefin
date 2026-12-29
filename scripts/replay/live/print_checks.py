"""Replay dark tickets, bright distractors and paper strips under three exposures.

The scanner only sees the pixels. The known receipt misses below are allowed
individually. No control may fire, and an extra or wrong capture always fails.
"""

import argparse
import csv
from collections import Counter
from itertools import islice
from pathlib import Path

import cv2 as cv
import numpy as np

from conditions import grade, samples
from faint_cards import panel
from replay import COLUMNS, run

W, H = 432, 768
TICKETS = ("framed", "muted", "ink", "bare", "empty", "partial", "blank")
LIGHTS = ("reflection", "gloss", "small_spots", "rim", "clutter", "low_noise")
MISSES = {f"pale/{i}" for i in (7201, 7202, 7203, 7206, 7208, 7210)}


def ticket(kind, seed):
    # Compare a printed inset on a pale card with a dark card on a pale desk.
    rng = np.random.default_rng(seed)
    h, w = 225, 350
    page = np.full((h, w, 3), 226, np.uint8)
    inset = 0 if kind in ("bare", "partial", "empty") else int(rng.integers(8, 14))
    fill = (49, 58, 77) if kind in ("ink", "blank") else (92, 107, 129)
    page[inset:h-inset, inset:w-inset] = fill
    if kind not in ("empty", "blank"):
        for i, label in enumerate(("SPRING MARKET", "South entrance", "Order 18795", "Row G - Ticket 156")):
            cv.putText(page, label, (31, 58+i*37), cv.FONT_HERSHEY_SIMPLEX,
                       .68, (246, 243, 230), 2, cv.LINE_AA)
        cv.rectangle(page, (262, 45), (308, 184), (220, 172, 120), 3, cv.LINE_AA)
        for j in range(52, 180, 8):
            cv.line(page, (270, j), (300, j), (235, 220, 212), 1)
    desk = {"ink": 56, "muted": 160}.get(kind, 211)
    bg = np.full((H, W, 3), desk, np.uint8)
    if kind == "partial":
        cv.putText(bg, "Ticket reference 2041", (72, 110), cv.FONT_HERSHEY_SIMPLEX,
                   .75, (36, 36, 36), 2, cv.LINE_AA)
        cv.putText(bg, "Footer and details", (80, 676), cv.FONT_HERSHEY_SIMPLEX,
                   .76, (46, 46, 46), 2, cv.LINE_AA)
    corners = np.float32([[0, 0], [w-1, 0], [w-1, h-1], [0, h-1]])
    rotation = cv.getRotationMatrix2D((w/2, h/2), rng.uniform(-5, 5), rng.uniform(.84, 1.02))
    base = cv.transform(corners[None], rotation)[0] + np.float32([(W-w)/2, (H-h)/2])
    base += rng.uniform(-6, 6, (4, 2))
    for _ in range(7):
        truth = (base + rng.uniform(-1, 1, (4, 2))).astype(np.float32)
        assert np.all(truth >= 0) and np.all(truth < [W, H])
        img = cv.warpPerspective(page, cv.getPerspectiveTransform(corners, truth), (W, H),
                                 dst=bg.copy(), borderMode=cv.BORDER_TRANSPARENT)
        noisy = cv.GaussianBlur(img, (5, 5), .9).astype(float) + rng.normal(0, 1.25, img.shape)
        rgb = np.clip(noisy, 0, 255).astype(np.uint8)
        label = None if kind in ("empty", "blank", "partial") else [(y/H, 1-x/W) for x, y in truth]
        yield cv.rotate(rgb, cv.ROTATE_90_COUNTERCLOCKWISE), label


def lookalike(kind, seed):
    rng = np.random.default_rng(seed)
    for image, _ in ticket("empty", seed):
        frame = cv.rotate(image, cv.ROTATE_90_CLOCKWISE)
        if kind == "reflection":
            cv.circle(frame, (192, 372), 48, (240,)*3, -1, cv.LINE_AA)
        elif kind == "gloss":
            cv.line(frame, (200, 154), (260, 615), (255,)*3, 33, cv.LINE_AA)
        elif kind == "small_spots":
            for point in [(201, 369), (123, 383), (204, 360), (211, 302), (320, 412), (222, 385)]:
                cv.circle(frame, point, 9, (249,)*3, -1, cv.LINE_AA)
        elif kind == "rim":
            cv.rectangle(frame, (75, 313), (354, 450), (236,)*3, 3, cv.LINE_AA)
        elif kind == "clutter":
            for y in range(300, 462, 23):
                for x in range(96, 340, 28):
                    cv.rectangle(frame, (x, y), (x+17, y+14), (182, 183, 182), -1, cv.LINE_AA)
        elif kind == "low_noise":
            frame = np.uint8(np.clip(frame.astype(float) + rng.normal(0, 12, frame.shape), 0, 255))
        else:
            raise ValueError(kind)
        yield cv.rotate(frame, cv.ROTATE_90_COUNTERCLOCKWISE), None


def adjust(frames, scale, offset):
    for image, truth in frames:
        yield np.uint8(np.clip(image.astype(np.float32) * scale + offset, 0, 255)), truth


def pale_desk(frames, printed):
    # Keep the ink and replace only the desk. The paired blank strip has
    # identical geometry but must still be graded as a negative.
    for (image, truth), (_, mask) in zip(frames, printed, strict=True):
        image = image.copy()
        rim = np.full(image.shape[:2], 255, np.uint8)
        cv.fillConvexPoly(rim, np.int32(np.array(mask) * [H, W]), 0)
        image[rim > 0] = 204
        yield cv.GaussianBlur(image, (3, 3), .65), truth


def cases(group, offset):
    if group == "tickets":
        for kind in TICKETS:
            for seed in range(4400+offset, 4412+offset):
                negative = kind in ("empty", "blank", "partial")
                yield kind, seed, "negative" if negative else "card", ticket(kind, seed)
    elif group == "lights":
        for kind in LIGHTS:
            for seed in range(4910+offset, 4922+offset):
                yield kind, seed, "negative", lookalike(kind, seed)
    elif group == "receipts":
        for i in range(12):
            seed = 7200 + offset + i
            printed = list(islice(samples("receipt", seed), 8))
            blank = list(islice(samples("receipt-blank", seed), 8))
            yield "dim", seed, "paper", adjust(printed, .53, 0)
            yield "dim-blank", seed, "negative", adjust(blank, .53, 0)
            yield "pale", seed, "paper", pale_desk(printed, printed)
            yield "pale-blank", seed, "negative", pale_desk(blank, printed)
            yield "pale-panel", seed, "negative", panel(pale_desk(printed, printed), i % 4)
            yield "mid", seed, "paper", adjust(printed, .48, 105)
            yield "mid-blank", seed, "negative", adjust(blank, .48, 105)
    else:
        raise ValueError(group)


def evaluate(binary, group, offset, out):
    totals = Counter()
    seen = set()
    failed = []
    with out.open("w", newline="") as f:
        writer = csv.DictWriter(f, COLUMNS, lineterminator="\n")
        writer.writeheader()
        for kind, seed, source, sequence in cases(group, offset):
            name = f"{kind}/{seed}"
            row = run(binary, source, name, sequence, grade=grade)
            if name in seen or row["samples"] != (8 if group == "receipts" else 7):
                raise ValueError(f"Repeated or incomplete scene {name}")
            seen.add(name)
            writer.writerow(row)
            f.flush()
            totals[kind, row["result"]] += 1
            expected = "clear" if source == "negative" else "good"
            missed = row["result"] == "skipped" and source != "negative" and (offset or name in MISSES)
            if (row["result"] != expected and not missed) or row["incorrect"] or row["extra"]:
                failed.append(name)
    print(dict(totals))
    if len(seen) != (72 if group == "lights" else 84):
        raise ValueError("Incomplete scene list")
    if failed:
        raise SystemExit("Check printed fixtures " + ", ".join(failed))


if __name__ == "__main__":
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("binary", type=Path)
    cli.add_argument("--group", required=True, choices=["tickets", "lights", "receipts"])
    cli.add_argument("--out", type=Path, required=True)
    cli.add_argument("--offset", type=int, default=0, help="New exploratory poses, report all misses")
    args = cli.parse_args()
    evaluate(args.binary.resolve(), args.group, args.offset, args.out)
