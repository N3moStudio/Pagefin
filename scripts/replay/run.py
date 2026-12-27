"""Replay SmartDoc 2015 video frames through Pagefin's portable edge detector."""
import argparse
import csv
import gzip
import math
import pathlib
import subprocess
from collections import defaultdict, deque
from PIL import Image, ImageDraw

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("--opencv",action="store_true")
parser.add_argument("--contour",action="store_true")
parser.add_argument("dataset", type=pathlib.Path, help="Unpacked SmartDoc frames.tar.gz")
parser.add_argument("--stride", type=int, default=1)
parser.add_argument("--out", type=pathlib.Path, default=pathlib.Path("replay.csv"))
args = parser.parse_args()
if args.stride < 1:
    parser.error("stride must be positive")
root = pathlib.Path(__file__).resolve().parents[2]
binary = args.out.resolve().parent / "pagefin-detector"
command = [binary] + (["--contour"] if args.contour else [])
if args.opencv:
    import sys
    command = [sys.executable, root / "scripts/replay/contours.py"]
else:
    subprocess.run(["swiftc", "-O", root / "Pagefin/Core/PaperEdges.swift",
                root / "scripts/replay/main.swift", "-o", binary], check=True)

# IoU on a raster in the camera coordinate space. This is not the official
# competition score, which first projects both polygons into page coordinates.
def mask(points):
    image = Image.new("1", (768, 432))
    ImageDraw.Draw(image).polygon([(round(x*768), round(y*432)) for x,y in points], 1)
    return int.from_bytes(image.tobytes(), "big")

def steady(buffer):
    """Use only previous predictions. Never use ground truth to pick the shutter frame."""
    if len(buffer) < 4:
        return False
    return all(math.hypot((x-u)*384, (y-v)*216) <= 6
               for previous in list(buffer)[:-1]
               for (x,y),(u,v) in zip(previous,buffer[-1]))

history = defaultdict(lambda: deque(maxlen=4))
shutter = {}
scores = defaultdict(list)
sequences = defaultdict(list)
with gzip.open(args.dataset / "metadata.csv.gz", "rt") as f, args.out.open("w") as out, \
     subprocess.Popen(command, stdin=subprocess.PIPE, stdout=subprocess.PIPE) as proc:
    report = csv.writer(out)
    report.writerow(["frame", "found", "iou", "max_corner_error_384px", "shutter", "corner_pairs"])
    for row in csv.DictReader(f):
        if (int(row["frame_index"]) - 1) % args.stride:
            continue
        name = row["image_path"]
        path = (args.dataset / name).resolve()
        assert path.is_relative_to(args.dataset.resolve())
        truth = [(float(row[p+"_x"])/1920, float(row[p+"_y"])/1080) for p in ("tl","tr","br","bl")]
        with Image.open(path) as im:
            assert im.size == (1920,1080)
            im.draft("L", (384,216))
            proc.stdin.write(im.convert("L").resize((384,216), Image.Resampling.BILINEAR).tobytes())
            proc.stdin.flush()
        result = proc.stdout.readline().decode().strip()
        found = result != "-"
        iou, error = 0., None
        if found:
            coords = list(map(float, result.split()))
            assert len(coords) == 8
            corners = list(zip(coords[::2],coords[1::2]))
            a,b = mask(corners),mask(truth)
            iou = (a & b).bit_count() / (a | b).bit_count()
            error = min(max(math.hypot((x-u)*384,(y-v)*216) for (x,y),(u,v) in zip(corners,truth[i:]+truth[:i])) for i in range(4))
        clip = (row["bg_name"], row["model_name"])
        trigger = False
        if found:
            history[clip].append(corners)
            if clip not in shutter and steady(history[clip]):
                shutter[clip] = iou
                trigger = True
        else:
            history[clip].clear()
        report.writerow([name,int(found),round(iou,7),error,int(trigger),result])
        for group in (row["bg_name"], "all"):
            scores[group].append((found, iou))
        sequences[(row["bg_name"], row["model_name"])].append(iou)
    proc.stdin.close()
    assert proc.wait() == 0
for group in sorted(scores):
    rows = scores[group]
    print(f"{group}: {len(rows)} frames, {sum(ok for ok,_ in rows)} outlines, "
          f"{sum(i >= .9 for _,i in rows)} with overlap >= 90%")
print(f"{sum(max(v) >= .90 for v in sequences.values())}/{len(sequences)} clips had at least one good frame")
print(f"First steady capture: {len(shutter)}/{len(sequences)} triggered, "
      f"{sum(s >= 0.90 for s in shutter.values())} with overlap >= 90%, "
      f"{sum(s < 0.90 for s in shutter.values())} below threshold")
