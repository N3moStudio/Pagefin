"""Replay OpenCV sample videos as shutter stress tests, with no labeled crop."""

import argparse
import csv
from pathlib import Path
from subprocess import PIPE, Popen
from urllib.request import urlretrieve

import cv2 as cv
import numpy as np

from capture_profiles import Shutter, detect
from card_recovery import CardRecovery

REVISION = "ebb4b9942af3e7ba064cc0b357e40baf9cc9ec37"
ROOT = f"https://raw.githubusercontent.com/opencv/opencv_extra/{REVISION}/testdata"
CLIPS = {
    "highgui/video/VID00003-20100701-2204.avi": "fireworks",
    "superres/car.avi": "traffic",
    "cv/tracking/david/data/david.webm": "room",
    "cv/tracking/dudek/data/dudek.webm": "monitor",
    "cv/tracking/faceocc2/data/faceocc2.webm": "book occlusion",
}


def frames(path):
    # Match the camera aspect by cropping the center, preserving object shapes.
    filters = "fps=5,scale=768:432:force_original_aspect_ratio=increase,crop=768:432"
    command = [
        "ffmpeg",
        "-nostdin",
        "-loglevel",
        "error",
        "-threads",
        "1",
        "-i",
        str(path),
        "-filter_threads",
        "1",
        "-vf",
        filters,
        "-threads",
        "1",
        "-pix_fmt",
        "rgb24",
        "-f",
        "rawvideo",
        "-",
    ]
    with Popen(command, stdout=PIPE) as process:
        while data := process.stdout.read(768 * 432 * 3):
            yield np.frombuffer(data, np.uint8).reshape(432, 768, 3)
        if process.wait():
            raise ValueError(f"Decoding failed for {path}")


def run(path, scene, recover=False):
    recovery = CardRecovery() if recover else None
    shutters = {profile: Shutter(profile) for profile in ("card", "wide")}
    row = {"clip": path.name, "scene": scene, "frames": 0}
    for n, im in enumerate(frames(path), 1):
        row["frames"] = n
        for profile, h in shutters.items():
            if recovery is not None and profile == "card":
                _, decision = recovery.read(im)
            else:
                decision = h.observe(detect(im, profile))
            if decision == "capture":
                row.setdefault(profile + "_first", n)
    if not row["frames"]:
        raise ValueError(f"No frames in {path}")
    return row


def main():
    cv.setNumThreads(1)
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("dataset", type=Path)
    parser.add_argument(
        "--download", action="store_true", help="Fetch missing samples from opencv_extra"
    )
    parser.add_argument("--out", type=Path, required=True)
    parser.add_argument("--recover", action="store_true", help="Enable extra card recovery checks")
    args = parser.parse_args()
    with args.out.open("w", newline="") as f:
        writer = csv.DictWriter(
            f, ["clip", "scene", "frames", "card_first", "wide_first"], lineterminator="\n"
        )
        writer.writeheader()
        for source, scene in CLIPS.items():
            path = args.dataset / Path(source).name
            if args.download and not path.exists():
                path.parent.mkdir(parents=True, exist_ok=True)
                urlretrieve(f"{ROOT}/{source}", path)
            row = run(path, scene, args.recover)
            writer.writerow(row)
            print(row, flush=True)


if __name__ == "__main__":
    main()
