"""Run a repeatable, offline regression gate for Pagefin's portrait scanner."""

import argparse
import csv
import json
import os
import statistics
import subprocess
import time
from collections import Counter
from pathlib import Path

import cv2 as cv
import numpy as np
from PIL import Image

from cards import scenes
from replay import COLUMNS, run
from tabletop import camera, patterns

HERE = Path(__file__).resolve().parent
FIXTURES = HERE.parents[2] / "PagefinTests" / "Replay"


def cases():
    for i in range(120):
        bg = [32, 125, 204][i // 40]
        tilt = [6, 23][(i // 20) % 2]
        dx = [1, 3][(i // 10) % 2]
        yield "upright", f"{bg}-{tilt}-{dx}-{i}", camera(i, bg, tilt, dx)
    for pattern in ["tile", "fleece", "shadow", "blank", "dark", "lattice"]:
        for i in range(20):
            yield "negative", f"{pattern}-{i}", patterns(i, pattern)
    for tone in [185, 229, 246]:
        for i in range(30):
            yield "cards", f"{tone}-{i}", scenes(i, tone, False)
            yield "negative", f"empty-{tone}-{i}", scenes(i, tone, True)
    for name, quad in json.loads((FIXTURES / "SmartDoc.json").read_text()).items():
        with Image.open(FIXTURES / (name + ".jpeg")) as image:
            frame = np.asarray(image.convert("RGB").resize((768, 432), Image.Resampling.BILINEAR))
        yield "paper", name, [(frame, quad)] * 6


def timing(binary):
    # Time prebuilt buffers only. Include pipe/serialization, exclude generation.
    buffers = [cv.cvtColor(cv.rotate(im, cv.ROTATE_90_CLOCKWISE), cv.COLOR_RGB2BGRA).tobytes()
               for im, _ in camera(91, 204, 6, 1)]
    samples = []
    with subprocess.Popen([binary], stdin=subprocess.PIPE, stdout=subprocess.PIPE) as proc:
        for i in range(88):
            start = time.perf_counter()
            proc.stdin.write(buffers[i % len(buffers)])
            proc.stdin.flush()
            if not proc.stdout.readline():
                raise RuntimeError("Missing camera result")
            if i >= 8:
                samples.append(1000 * (time.perf_counter() - start))
        proc.stdin.close()
        if proc.wait():
            raise RuntimeError("Camera executable failed")
    return statistics.median(samples), sorted(samples)[75]


def main():
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("binary", type=Path)
    cli.add_argument("--out", type=Path, required=True)
    args = cli.parse_args()
    binary = args.binary.resolve()
    args.out.mkdir(exist_ok=True, parents=True)
    med, p95 = timing(binary)
    rows = []
    with (args.out / "results.csv").open("w", newline="") as file:
        writer = csv.DictWriter(file, COLUMNS, lineterminator="\n")
        writer.writeheader()
        for source, clip, frames in cases():
            row = run(binary, source, clip, frames)
            rows.append(row)
            writer.writerow(row)
    previous = {}
    for source in ["build8-cards", "build8-portrait"]:
        with (HERE / (source + ".csv")).open() as data:
            for r in csv.DictReader(data):
                if r["source"] != "negative":
                    previous[r["source"], r["clip"]] = r["result"]
    lines = ["## Pagefin camera regression", "",
             "| Scenes | Count | Correct / idle | Skipped | Incorrect | Extra | Build 8 correct |",
             "|---|---:|---:|---:|---:|---:|---:|"]
    problems = []
    for group, count in [("upright", 120), ("cards", 90), ("negative", 210), ("paper", 10)]:
        entries = [r for r in rows if r["source"] == group]
        outcomes = Counter(r["result"] for r in entries)
        correct = outcomes["good"] + outcomes["clear"]
        incorrect = sum(r["incorrect"] for r in entries)
        extra = sum(r["extra"] for r in entries)
        baseline = sum(v == "good" for (source, clip), v in previous.items() if source == group)
        threshold = {"negative": 210, "paper": 8}.get(group, baseline)
        if len(entries) != count or incorrect or extra or correct < threshold:
            problems.append(group)
        lines.append(f"| {group} | {len(entries)} | {correct} | {outcomes['skipped']} | "
                     f"{incorrect} | {extra} | {baseline or '—'} |")
    lost = [r["clip"] for r in rows if r["result"] != "good" and
            previous.get((r["source"], r["clip"])) == "good"]
    if lost:
        problems.append("lost prior captures")
        lines.append("\nPreviously correct scenes lost — " + ", ".join(lost))
    lines.extend(["", f"Median {med:.2f} ms per frame · p95 {p95:.2f} ms on the runner including IPC.",
                  "Paper uses 10 labeled SmartDoc stills. Remaining scenes are generated. "
                  "The runner cannot predict the device frame rate."])
    report = "\n".join(lines) + "\n"
    print(report)
    (args.out / "report.md").write_text(report)
    if os.environ.get("GITHUB_STEP_SUMMARY"):
        with open(os.environ["GITHUB_STEP_SUMMARY"], "a") as summary:
            summary.write(report)
    if problems:
        raise SystemExit("Regression in " + ", ".join(problems))


if __name__ == "__main__":
    main()
