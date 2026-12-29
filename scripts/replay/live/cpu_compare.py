"""Linux/macOS replay CPU diagnostic only. Set PYTHONPATH=scripts/replay/live."""
import argparse
import csv
from pathlib import Path
import resource
from statistics import median
import subprocess
import time

import cv2 as cv
import numpy as np

from buffer_frames import cases


def cost(binary, hd, data, n):
    def cpu():
        used = resource.getrusage(resource.RUSAGE_CHILDREN)
        return used.ru_utime+used.ru_stime
    wall = time.monotonic()
    start = cpu()
    output = subprocess.run([str(binary)] + (["--hd"] if hd else []),
                            input=data, stdout=subprocess.PIPE, check=True)
    cpu_ms = 1000*(cpu()-start)/n
    wall_ms = 1000*(time.monotonic()-wall)/n
    if len(output.stdout.splitlines()) != n:
        raise ValueError("Incomplete frame count")
    return cpu_ms, wall_ms


def preview(rgb, hd):
    pixels = cv.rotate(rgb, cv.ROTATE_90_CLOCKWISE)
    if not hd:
        return cv.cvtColor(pixels, cv.COLOR_RGB2BGRA).tobytes()
    frame = np.full((1920, 1088, 4), 255, np.uint8)
    frame[:, :1080] = cv.cvtColor(cv.resize(pixels, (1080, 1920)), cv.COLOR_RGB2BGRA)
    return frame.tobytes()


def benchmark(before, after, file):
    # Discard startup/warm-up runs. Retain all measured trials.
    frames = [rgb for rgb, _ in cases()]
    out = csv.writer(file, lineterminator="\n")
    out.writerow(["group", "arm", "round", "frames", "cpu_ms_per_frame", "elapsed_ms_per_frame"])
    for hd, name in [(False, "portrait"), (True, "padded_hd")]:
        sample = frames[::4] if hd else frames
        data = b"".join(preview(image, hd) for image in sample)
        arms = [("build14", before), ("candidate", after)]
        for _, binary in arms:
            cost(binary, hd, data, len(sample))
        values = {k: [] for k,_ in arms}
        for i in range(6):
            for label,binary in (arms if i % 2 == 0 else arms[::-1]):
                cpu, wall = cost(binary, hd, data, len(sample))
                values[label].append(cpu)
                out.writerow([name, label, i+1, len(sample), f"{cpu:.5f}", f"{wall:.5f}"])
                file.flush()
        for label, rates in values.items():
            print(name, label, "median", round(median(rates), 3), "CPU ms/frame", flush=True)


if __name__ == "__main__":
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("baseline", type=Path)
    cli.add_argument("candidate", type=Path)
    cli.add_argument("--out", type=Path, required=True)
    args = cli.parse_args()
    with args.out.open("w", newline="") as f:
        benchmark(args.baseline.resolve(), args.candidate.resolve(), f)
