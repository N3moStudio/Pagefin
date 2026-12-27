"""Positive controls and synthetic non-paper scenarios for the replay detectors."""
from pathlib import Path
import subprocess
from collections import Counter
import cv2
import numpy as np
from experiment import compile_detector, predict
from contours import detect, width, height

rng = np.random.default_rng(33)
y, x = np.mgrid[0:height, 0:width]
cases = []
for i in range(40):
    noise = rng.normal(0, 3, (height, width))
    background = 90 + x * 0.10 + noise
    # Rectangles other than paper are the most difficult negative cases.
    cx, cy = int(rng.integers(170,212)), int(rng.integers(90,125))
    rect = (abs(x-cx) < 65) & (abs(y-cy) < 79)
    screen = (abs(x-cx) < 98) & (abs(y-cy) < 64)
    for kind, array in [
        ("plain", background),
        ("shadow", background + 55 * (y > .34 * x)),
        ("ripples", background + 30 * np.sin(y * .21 + np.cos(.07*x) + i)),
        ("tiles", background + 45 * (((x + i)//42 + y//42) % 2)),
        ("dark screen", np.where(screen, 8 + noise, background)),
        ("paper", np.where(rect, 242 + noise, background))]:
        cases.append((kind, np.clip(array, 0, 255).astype("uint8")))

# The Swift detector processes one frame at a time in the same protocol as run.py.
root = Path(__file__).resolve().parents[2]
import tempfile
with tempfile.TemporaryDirectory() as temp:
    dest = Path(temp) / "detector"
    subprocess.run(["swiftc", "-O", root / "Pagefin/Core/PaperEdges.swift",
                    root / "scripts/replay/main.swift", "-o", dest], check=True)
    frames = b"".join(a.tobytes() for _,a in cases)
    results = subprocess.check_output([dest], input=frames).splitlines()
    contour = subprocess.check_output([dest, "--contour"], input=frames).splitlines()
    binary = compile_detector(temp)
    variants = []
    for options in ([], ["--track"]):
        flags = []
        with subprocess.Popen([binary, *options], stdin=subprocess.PIPE, stdout=subprocess.PIPE) as proc:
            for _, frame in cases:
                rgb = cv2.resize(cv2.cvtColor(frame, cv2.COLOR_GRAY2RGB), (768, 432))
                flags.append(bool(predict(proc, rgb.tobytes())[0]))
            proc.stdin.close()
            if proc.wait():
                raise RuntimeError("Color detector failed")
        variants.append(flags)
    color, tracked = variants
assert len(results) == len(contour) == len(color) == len(tracked) == len(cases)
for name,flags in [
    ("Swift", [s!=b"-" for s in results]),
    ("Swift contour", [s!=b"-" for s in contour]),
    ("Color", color),
    ("Tracked", tracked),
    ("OpenCV", [detect(a) is not None for _,a in cases])]:
    counts = Counter(k for (k,_),flag in zip(cases,flags) if flag)
    print(name, "outlines per 40 frames:", {k:counts[k] for k in sorted(set(k for k,_ in cases))})
    assert counts["paper"] == 40
    assert counts["plain"] == 0
    if name in ("Color", "Tracked"):
        assert sum(counts.values()) == 40, "Unexpected outline in a negative control"
