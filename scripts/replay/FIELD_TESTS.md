# Automatic capture across three datasets

The app still opens Apple’s document camera. The shutter in this directory is an offline prototype. It has never been benchmarked against a physical iPhone camera. A pass means the first captured outline reaches 90% intersection over union with a labeled page on a 768 × 432 camera-space mask. This score allows some margin loss. It does not measure legibility, glare, blur, OCR or occlusion.

## Starting partway through a scan

We restarted with an empty tracker after dropping the specified fraction of each SmartDoc 2015 clip, rounded down. All 150 videos are development data. The 600 starts are correlated repeats on the same 30 document designs and five backgrounds.

| Start | Previous good | Previous skipped | Updated good | Updated skipped | Updated poor |
| --- | ---: | ---: | ---: | ---: | ---: |
| Beginning | 150 | 0 | 150 | 0 | 0 |
| 10% | 148 | 2 | 150 | 0 | 0 |
| 25% | 145 | 5 | 150 | 0 | 0 |
| 50% | 140 | 10 | 150 | 0 | 0 |

Both shutters had zero below-threshold first attempts on this set. [Paired results](results/start-times.csv) give original one-based frame numbers, measured overlaps and the rule that triggered each capture. The lowest updated first overlap across all starts was 91.64%. We also reran the ten missed second halves directly from their 422 source frames. Each first capture scored between 94.09% and 98.72%. All subsequent eligible frames in those ten runs also cleared the threshold.

The previous shutter required every corner to remain within six pixels of its current position over four consecutive frames on a 384 × 216 grid. The new version keeps the four detections and the same scoring threshold, but changes how camera movement is handled. It checks visible margins, geometry, contrast and evidence of content continuing beyond a proposed edge. It uses sparse Lucas–Kanade optical flow to align prior frames with the current view. Edge fits need close agreement after alignment. For print-guided fits, the shutter can also tolerate one outlying frame or a single corrected corner if the other three corners agree and page geometry improves. It only saves the current frame. A miss clears history.

For efficiency we reused the frame-independent detector's raw predictions and the original RGB frames. The native corner tracker and new shutter were reset and run from each start. Replaying directly from JPEGs on the ten original misses gave the same frame numbers and overlaps. The thresholds were tuned on this material.

## New videos

We assessed the original detector and tracker from [b291780](https://github.com/N3moStudio/Pagefin/commit/b291780) first. The first 50 MIDV clips and the 47 SmartDoc 2017 videos then informed safety checks. We froze the updated code in [4046bb5](https://github.com/N3moStudio/Pagefin/commit/4046bb5) before running the final 20 ID clips.

| MIDV-500 run | Good first captures | Poor first captures | Skipped |
| --- | ---: | ---: | ---: |
| [Original, first 50](results/midv-before.csv) | 12 | 0 | 38 |
| [Updated, same 50](results/midv-motion.csv) | 11 | 0 | 39 |
| [Updated, 20 reserved](results/midv-reserved.csv) | 2 | 0 | 18 |

[MIDV-500](https://arxiv.org/abs/1807.05786) by V. V. Arlazarov et al. supplies video sequences of identity documents. We used the TIFF frames and quadrilateral labels from the [dataset mirror](https://www.kaggle.com/datasets/kontheeboonmeeprakob/midv500), with ten clips per document and 30 frames per clip. Our initial IDs were 01, 11, 21, 31 and 41. Reserved IDs were 06 and 26. All clips were retained. Only 1,362 of 2,100 frames had all four corners inside the view. Portrait frames and their labels were rotated together. IoU uses the visible portion of the labeled polygon. The updated shutter passed 13 of 70 first attempts and skipped the other 57. Many raw detections were wrong. Of 849 proposed outlines only 583 passed. The ID results make a strong case for dedicated card framing and handling partial views.

[SmartDoc 2017](https://smartdoc.univ-lr.fr/smartdoc-2017-task/smartdoc-2017-downloads/) includes posters, receipts, printed pages, cards, slides and screens. The benchmark aims to restore a document from video. It provides one labeled reference image per clip. On those 47 stills the unchanged outline detector produced **4 good, 6 poor and 37 missing**. The reference-only test runs without prior frame history. The capture rules do not change those scores.

For actual video we measured whether and when the shutter fired. The [original shutter](results/smartdoc17-before.csv) fired in 15 of 47 videos. Visual inspection showed failures including a logo, a table and fragments of a poster. The [updated shutter](results/smartdoc17-motion.csv) fired only in samples 04 and 34 and skipped 45. Both triggered on frame 4, while the provided labels describe the initial frame. These two captures remain unscored. The 2017 CSVs count processed frames up to the first capture or the end. We reused cached predictions and grayscale frames for the updated rule. Clips with fewer than four detections cannot trigger either rule.

No ID images, OCR text or third-party footage are committed. The next independent test should include more handheld, full-page scans and empty scenes. High skip rates make this prototype unsuitable as a replacement for VisionKit.

## Reproduction

Use the [SmartDoc 2015 instructions](README.md) to set up the dataset, Python 3.10+, Pillow and clang++. Install NumPy and opencv-python-headless for these experiments. Our run used Pillow 13.0.0, OpenCV 5.1.0 and Clang 17. Run the following from a working directory with the replay scripts in `$root/scripts/replay` and the 2015 frames in `$sd15`.

~~~sh
tools="$root/scripts/replay"
python3 "$tools/test_motion.py"
python3 "$tools/test_experiment.py"
for fraction in 0 0.1 0.25 0.5; do
  for mode in track motion; do
    python3 "$tools/experiment.py" "$sd15" "--$mode" --start-fraction "$fraction" \
      --out "$mode-$fraction-frames.csv" --summary "$mode-$fraction-clips.csv"
  done
done
~~~

Use the original MIDV folder layout under `midv500`, such as `01_alb_id/images/CA` and `01_alb_id/ground_truth/CA`. Only the seven listed document folders are required. Each has ten image sequences and matching per-frame JSON files. Unpack both SmartDoc 2017 archives in the working directory, preserving the original folder names. These commands operate locally and can be run independently.

~~~sh
python3 "$tools/external.py" midv500 --source midv --out midv-before.csv
python3 "$tools/external.py" midv500 --source midv --motion --out midv-motion.csv
python3 "$tools/external.py" midv500 --source midv --motion --ids 6 26 --out midv-reserved.csv

curl -fLO https://github.com/smartdoc2017-competition/sample_dataset/releases/download/1.0/smartdoc17-dataset-sample_v1.0.tar.gz
curl -fLO https://github.com/smartdoc2017-competition/test_dataset/releases/download/v1.0/smartdoc17_testset.tar.gz
echo "1043a77f1247c6abdf9926f50846fddad53779de3253371f357a9fbb8222cf3b  smartdoc17-dataset-sample_v1.0.tar.gz" | shasum -a 256 --check
echo "8a732013417b7917a61823c9685bb977bb584df449c12ec0eaae808045edfb39  smartdoc17_testset.tar.gz" | shasum -a 256 --check
tar xzf smartdoc17-dataset-sample_v1.0.tar.gz
tar xzf smartdoc17_testset.tar.gz
python3 "$tools/external.py" . --source smartdoc17 --out smartdoc17-before.csv
python3 "$tools/external.py" . --source smartdoc17 --motion --out smartdoc17-motion.csv
~~~
