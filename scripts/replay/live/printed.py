"""Replay the fictional field sheets as padded 1080p images.

This separate diagnostic uses Poppler, OpenCV and Tesseract. It exercises the
real Pagefin downsampling, outline and shutter code. Rectification and OCR are
external proxies. Neither Apple's camera nor iOS image processing runs here.
"""

import argparse
import csv
import os
import re
import subprocess
import tempfile
from collections import Counter
from pathlib import Path

import cv2 as cv
import numpy as np

from conditions import grade

PDF = Path(__file__).resolve().parents[3] / "docs/scanner-pilot/Pagefin-field-test.pdf"
W, H = 1080, 1920
MM = 72 / 25.4
KEYS = {"A": ("A68421", "428.60"), "B": ("0427", "B61590"),
        "C": ("C48207", "32.80"), "D": ("D73916", "5804"),
        "E": ("E51627", "8629"), "F1": ("F31082",), "F2": ("F79361",)}
DESKS = ("plain", "pale", "busy", "dim")


def targets(pdf):
    with tempfile.TemporaryDirectory() as tmp:
        out = Path(tmp) / "page"
        subprocess.run(["pdftoppm", "-f", "3", "-l", "8", "-r", "144", str(pdf), str(out)],
                       check=True)
        pages = [cv.imread(str(f)) for f in sorted(Path(tmp).glob("page-*.ppm"))]
    a, b, cut, e, f1, f2 = pages

    def crop(x, y, w, h):
        # Cut just inside the dotted lines on a 2-pixel-per-point raster.
        return cut[y*2+2:round(2*(y+h))-2, x*2+2:round(2*(x+w))-2]

    return {"A": a, "B": b, "C": crop(35, 53, 75*MM, 255*MM),
            "D": crop(304, 92, 86*MM, 54*MM), "E": e, "F1": f1, "F2": f2}


def rect(w, h):
    return np.float32([[0, 0], [w - 1, 0], [w - 1, h - 1], [0, h - 1]])


def scene(target, desk, pages):
    canvas = np.full((H, W, 3), 216 if desk == "pale" else 65, np.uint8)
    if desk == "busy":
        for y in range(0, H, 117):
            for x in range(0, W, 160):
                cv.rectangle(canvas, (x, y), (x + 142, y + 101), (121,) * 3, -1)
                cv.putText(canvas, str(x + y), (x + 10, y + 50), cv.FONT_HERSHEY_SIMPLEX,
                           1, (42,) * 3, 2, cv.LINE_AA)
    outline = None
    if target == "partial":
        # A visible interior parcel label and reference on an off-screen sheet.
        canvas = cv.resize(pages["B"][48:1540, 182:1021], (W, H))
    elif target in pages:
        source = pages[target]
        h, w = source.shape[:2]
        scale = min(.78 * W / w, .79 * H / h)
        transform = cv.getRotationMatrix2D((w/2, h/2), 3.5, scale)
        outline = cv.transform(rect(w, h)[None], transform)[0] + np.float32([(W-w)/2, (H-h)/2])
        outline += np.float32([[5, 6], [-5, -2], [3, 0], [-3, -4]])
        cv.warpPerspective(source, cv.getPerspectiveTransform(rect(w, h), outline),
                           (W, H), dst=canvas, borderMode=cv.BORDER_TRANSPARENT)
    canvas = cv.convertScaleAbs(canvas, alpha=.50 if desk == "dim" else .92)
    return cv.GaussianBlur(canvas, (5, 5), 1.05), outline


def inspect(binary, image):
    # A stationary framing with small translations. Use the actual saved
    # frame, including a sharper prior frame selected by the Swift shutter.
    moves = [(0, 0), (1, -1), (-1, 0), (1, 1), (0, 1), (-2, -1), (1, -2), (0, 0)]
    results = []
    pixels = np.full((H, W + 8, 4), 255, np.uint8)
    base = cv.cvtColor(image, cv.COLOR_BGR2BGRA)
    with subprocess.Popen([binary, "--hd"], stdin=subprocess.PIPE, stdout=subprocess.PIPE) as p:
        for i, (dx, dy) in enumerate(moves):
            pixels[:, :W] = np.roll(base, (dy, dx), axis=(0, 1))
            p.stdin.write(pixels.tobytes())
            p.stdin.flush()
            row = p.stdout.readline().split()
            if len(row) not in (8, 16) or row[0] not in (b"0", b"1", b"2"):
                raise ValueError("Incomplete HD response")
            if row[0] == b"0":
                continue
            saved = i - int(row[0] == b"2")
            if saved < 0:
                raise ValueError("No prior image")
            quad = np.float32(row[8:]).reshape(4, 2) * np.float32([W, H])
            # Undo the exact translation for scoring and reading the original.
            results.append((saved + 1, quad - np.float32(moves[saved])))
        p.stdin.close()
        if p.wait():
            raise RuntimeError("HD replay failed")
    return results


def read_keys(image, quad, keys):
    sides = np.linalg.norm(quad - np.roll(quad, -1, axis=0), axis=1)
    w, h = round(max(sides[0::2])), round(max(sides[1::2]))
    corrected = cv.warpPerspective(image, cv.getPerspectiveTransform(quad, rect(w, h)), (w, h))
    data = cv.imencode(".png", cv.cvtColor(corrected, cv.COLOR_BGR2GRAY))[1].tobytes()
    ocr = subprocess.run(["tesseract", "stdin", "stdout", "-l", "eng", "--psm", "6"],
                         input=data, stdout=subprocess.PIPE, check=True,
                         env=dict(os.environ, OMP_THREAD_LIMIT="1")).stdout.decode()
    return sum(bool(re.search(r"\b" + re.escape(k) + r"\b", ocr)) for k in keys)


def normalized(quad):
    return [(float(y) / H, 1 - float(x) / W) for x, y in quad]


def replay(binary, pdf, output):
    pages = targets(pdf)
    fields = ["desk", "target", "captures", "saved_frame", "result", "iou",
              "fields", "read_from_reference", "read_from_capture"]
    counts = Counter()
    with output.open("w", newline="") as stream:
        writer = csv.DictWriter(stream, fields, lineterminator="\n")
        writer.writeheader()
        for desk in DESKS:
            for name in (*KEYS, "empty", "partial"):
                # The cropped dispatch slip fills the preview. Changing the
                # hidden desk would duplicate the exact same pixels.
                if name == "partial" and desk in ("pale", "busy"):
                    continue
                image, truth = scene(name, desk, pages)
                shots = inspect(binary, image)
                row = dict(desk=desk, target=name, captures=len(shots))
                if truth is None:
                    row["result"] = "false" if shots else "clear"
                else:
                    row.update(result="skipped", fields=len(KEYS[name]),
                               read_from_reference=read_keys(image, truth, KEYS[name]))
                    if shots:
                        saved, crop = shots[0]
                        row["result"], row["iou"] = grade(normalized(crop), normalized(truth))
                        row.update(saved_frame=saved, read_from_capture=read_keys(image, crop, KEYS[name]))
                counts[row["result"]] += 1
                counts["extra"] += max(0, len(shots) - 1)
                writer.writerow(row)
                stream.flush()
    print(dict(counts))


if __name__ == "__main__":
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("binary", type=Path)
    cli.add_argument("--pdf", type=Path, default=PDF)
    cli.add_argument("--out", type=Path, required=True)
    args = cli.parse_args()
    replay(args.binary.resolve(), args.pdf, args.out)
