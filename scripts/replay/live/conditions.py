"""Paired generated scenes. The executable sees pixels only, never labels or seeds."""

import argparse
import csv
from collections import Counter
from pathlib import Path

import cv2 as cv
import numpy as np

from contrast import sequence
from faint_cards import panel
from replay import COLUMNS, run, score
from tabletop import H, W, paper


def grade(prediction, truth):
    # In addition to 90% IoU, require every corner of the printable area.
    # A narrow strip of missing content can still produce a high IoU.
    result, overlap = score(prediction, truth)
    actual = np.float32(prediction)
    sheet = np.float32([[0, 0], [1, 0], [1, 1], [0, 1]])
    transform = cv.getPerspectiveTransform(sheet, np.float32(truth))
    for point in cv.perspectiveTransform((.03 + .94 * sheet)[None], transform)[0]:
        if cv.pointPolygonTest(actual, tuple(point), False) < 0:
            return "clipped", overlap
    return result, overlap


GAPS = (-90, -52, -36, -27, -18, -9, 9, 18, 27)
PANEL_SEEDS = range(300, 308)


def panel_cases():
    # Broader contrast range, new positions and lines beyond the proposed crop.
    for gap in GAPS:
        for seed in PANEL_SEEDS:
            card = list(sequence(seed, gap, True, False))
            name = f"{gap:+d}-{seed}"
            yield "standalone-card", name, card
            yield "panel-edge", name, panel(card, seed % 4)
            yield "panel-lines", name, extra_lines(card)


def extra_lines(samples):
    for image, _ in samples:
        image = cv.rotate(image, cv.ROTATE_90_CLOCKWISE)
        for row in range(1, 4):
            cv.putText(image, "REFERENCE 0513", (32, 20 + row * 32),
                       cv.FONT_HERSHEY_SIMPLEX, .65, (38, 38, 38), 2, cv.LINE_AA)
        yield cv.rotate(image, cv.ROTATE_90_COUNTERCLOCKWISE), None


def receipt():
    strip = np.full((610, 180), 232, np.uint8)
    for i, line in enumerate(["HARBOUR MART", "Slip 824105", "2026-02-12"] +
                             [f"Item {j:02}   1.95" for j in range(1, 15)] +
                             ["Total     27.30", "Order 194632"]):
        cv.putText(strip, line, (11, 30 + 30 * i), cv.FONT_HERSHEY_SIMPLEX,
                   .50, 28, 1, cv.LINE_AA)
    return strip


def samples(kind, seed):
    # Paired conditions share a base position, rotation and noise pattern.
    rng = np.random.default_rng(seed)
    page = receipt() if kind.startswith("receipt") else paper.copy()
    if kind.startswith("receipt-medium"):
        page = cv.resize(page, (254, 610))
    elif kind.startswith("receipt-wide"):
        page = cv.resize(page, (304, 610))
    if kind.endswith("-blank"):
        page.fill(232)
    height, width = page.shape
    src = np.float32([[0, 0], [width - 1, 0], [width - 1, height - 1], [0, height - 1]])
    transform = cv.getRotationMatrix2D((width / 2, height / 2),
                                       rng.uniform(-6, 6), rng.uniform(.82, .96))
    target = cv.transform(src[None], transform)[0]
    target += np.float32([(W - width) / 2, (H - height) / 2]) + rng.uniform(-7, 7, (4, 2))
    if kind == "tilt":
        target += np.float32([[30, 15], [-30, 15], [0, 0], [0, 0]])
    if kind == "partial":
        target[:, 1] -= 218
    base = np.full((H, W), 217 if kind == "pale" else 72, np.uint8)
    if kind in ("busy", "empty"):
        for y in range(0, H, 47):
            for x in range(0, W, 64):
                cv.rectangle(base, (x, y), (x + 57, y + 40), 121, -1)
                cv.putText(base, str(x + y), (x + 6, y + 21), cv.FONT_HERSHEY_SIMPLEX,
                           .39, 42, 1, cv.LINE_AA)
    for i in range(12):
        quad = (target + rng.uniform(-1.8, 1.8, (4, 2))).astype(np.float32)
        if kind == "motion" and i < 5:
            quad[:, 0] += (-1) ** i * 15
        if kind == "empty":
            image = base.copy()
        else:
            matrix = cv.getPerspectiveTransform(src, quad)
            image = cv.warpPerspective(page, matrix, (W, H), dst=base.copy(),
                                       borderMode=cv.BORDER_TRANSPARENT)
        # Only score a capture after the obstruction has cleared.
        blocked = kind in CONTROLS or (kind == "motion" and i < 5)
        if kind == "shadow":
            shade = np.ones_like(image, np.float32)
            cv.fillConvexPoly(shade, np.int32([[0, 0], [W, 0], [W, 245], [0, 527]]), .60)
            image = np.uint8(image * cv.GaussianBlur(shade, (21, 21), 8))
        if kind in ("dim", "dark"):
            image = np.uint8(image * (.52 if kind == "dim" else .20))
        if kind == "glare" or (kind == "reflection" and i < 6):
            image = np.uint8(image * .84)
            cv.circle(image, (207, 350), 65, 255, -1)
            blocked = True
        sigma = 6 if kind == "defocus" else .65
        image = cv.GaussianBlur(image, (0, 0), sigma)
        noise = rng.normal(0, 3 if kind == "dim" else 1.5, (H, W))
        image = np.clip(image + noise, 0, 255).astype(np.uint8)
        if not blocked:
            assert np.all(quad >= 0) and np.all(quad < [W, H])
        truth = None if blocked else [(y / H, 1 - x / W) for x, y in quad]
        yield cv.cvtColor(cv.rotate(image, cv.ROTATE_90_COUNTERCLOCKWISE),
                          cv.COLOR_GRAY2RGB), truth


TARGETS = ("even", "pale", "busy", "dim", "shadow", "tilt", "motion",
           "reflection", "receipt", "receipt-medium", "receipt-wide")
BLOCKED = ("glare", "dark", "defocus", "empty", "partial", "receipt-blank",
           "receipt-medium-blank", "receipt-wide-blank")
CONTROLS = BLOCKED + ("panel-edge", "panel-lines")
# Track individual misses. Finding an easier target cannot cancel a regression.
KNOWN_MISSES = {"receipt/610", "standalone-card/-90-302", "standalone-card/-90-305",
                "standalone-card/-52-302", "standalone-card/-52-305"}


def cases(offset=0):
    for kind in TARGETS + BLOCKED:
        for seed in range(600 + offset, 612 + offset):
            yield kind, str(seed), samples(kind, seed)
    if not offset:
        yield from panel_cases()


def check_results(rows, offset):
    problems = []
    expected = {f"{kind}/{seed}": 12 for kind in TARGETS + BLOCKED
                for seed in range(600 + offset, 612 + offset)}
    if not offset:
        expected.update({f"{kind}/{gap:+d}-{seed}": 7
                         for kind in ("standalone-card", "panel-edge", "panel-lines")
                         for gap in GAPS for seed in PANEL_SEEDS})
    if len(rows) != len(expected) or {r["clip"]: r["samples"] for r in rows} != expected:
        raise ValueError("Incomplete or duplicate scene list")
    for row in rows:
        name = row["clip"]
        control = name.split("/")[0] in CONTROLS
        missed = (row["result"] == "skipped" and row["captures"] == 0
                  and (offset != 0 or name in KNOWN_MISSES))
        if control:
            ok = row["result"] == "clear" and row["captures"] == 0
        else:
            ok = (row["result"] == "good" and row["captures"] == 1) or missed
        if not ok or row["incorrect"] or row["extra"]:
            problems.append(name)
    if problems:
        raise ValueError("Unexpected captures or missed targets in " + ", ".join(problems))


def main():
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("binary", type=Path)
    cli.add_argument("--out", type=Path, required=True)
    cli.add_argument("--offset", type=int, default=0, help="Fresh seed offset, omit the fixed panel suite")
    args = cli.parse_args()
    totals = {}
    rows = []
    args.out.parent.mkdir(parents=True, exist_ok=True)
    with args.out.open("w", newline="") as stream:
        writer = csv.DictWriter(stream, COLUMNS, lineterminator="\n")
        writer.writeheader()
        for kind, name, frames in cases(args.offset):
            source = "negative" if kind in CONTROLS else "target"
            row = run(args.binary.resolve(), source, kind + "/" + name, frames, grade=grade)
            writer.writerow(row)
            stream.flush()
            totals.setdefault(kind, Counter())[row["result"]] += 1
            rows.append(row)
    for group, counts in totals.items():
        print(group, dict(counts))
    check_results(rows, args.offset)


if __name__ == "__main__":
    main()
