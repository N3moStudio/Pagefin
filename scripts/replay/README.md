# Replaying document detection

[Build 7 portrait replay](live/README.md) exercises the scanner available under Settings → Scanner → Pagefin Experimental. Apple Scanner remains the default. Earlier offline camera profiles below have different shutter policies.

[Card recovery](RECOVERY.md) covers 120 ID and passport clips, a motion check and a separate audit of narrow reflections. Enable the additional motion check with `--recover` on MIDV.

The [card, passport and receipt report](FORMAT_TESTS.md) compares 100 ID videos, 47 mixed-document clips and five distraction videos. The two additional profiles run offline.

[Motion checks and independent footage](FIELD_TESTS.md) covers the ten recovered late starts and 117 new videos. The updated shutter is available with `--motion`. The iPhone app continues to use VisionKit.

The 10 unmodified test JPEGs and normalized corner coordinates in PagefinTests/Replay come from [SmartDoc 2015 Challenge 1 v2](https://github.com/jchazalon/smartdoc15-ch1-dataset/releases/tag/v2.0.0) under [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). They are frames 15 and 45 of datasheet001 on each background. Original images remain the property of their respective authors.

Jean-Christophe Burie, Joseph Chazalon, Mickaël Coustaty, Sébastien Eskenazi, Muhammad Muzzamil Luqman, Maroua Mehri, Nibal Nayef, Jean-Marc OGIER, Sophea Prum and Marçal Rusinol. “ICDAR2015 Competition on Smartphone Document Capture and OCR (SmartDoc)”, ICDAR 2015.

The Xcode test target replays these stills through Pagefin's import path. They are excluded from the iPhone app. The scripts here measure different steps. Neither approach operates Apple's live document scanner.

## Reproduce a full run

Install Swift, Python 3, Pillow and optionally opencv-python-headless. From the repository root, run the following in a temporary directory with at least 3 GB free. A full run processes 24,889 frames. Add --stride 10 for a quicker sample.

~~~sh
root="$PWD"
dir="$(mktemp -d)"
cd "$dir"
curl -fLO https://github.com/jchazalon/smartdoc15-ch1-dataset/releases/download/v2.0.0/frames.tar.gz
echo "3acb8be143fc86c507d90d298097cba762e91a3abf7e2d35ccd5303e13a79eae  frames.tar.gz" | shasum -a 256 --check
tar xzf frames.tar.gz
python3 "$root/scripts/replay/run.py" . --out simple.csv
python3 "$root/scripts/replay/run.py" . --contour --out swift.csv
python3 "$root/scripts/replay/run.py" . --opencv --out contours.csv
~~~

The portable detector checks long bright-to-dark transitions and requires three supported sides. The second command isolates Pagefin’s local contrast detector. The third uses an experimental OpenCV contour finder outside the shipped app. All three see identical 384 by 216 grayscale images. We measure how much the proposed and labeled regions overlap, divided by the area covered by either one, in camera coordinates. SmartDoc's official score also corrects perspective. Treat this as an internal regression check. The many adjacent frames are correlated. A clip with one good frame does not guarantee a successful automatic capture.

## Grayscale baselines

| Scene | Frames | Outline found | At least 90% overlap |
| --- | ---: | ---: | ---: |
| Warm tabletop | 6,180 | 5,592 | 5,280 |
| Diagonal shadow | 6,011 | 5,949 | 5,920 |
| Bright side light | 5,952 | 5,952 | 5,951 |
| Pale surface | 4,169 | 1,644 | 961 |
| Cluttered desk | 2,577 | 0 | 0 |
| **All** | **24,889** | **19,137** | **18,112** |

The table describes the experimental OpenCV contour detector, using Pillow 13.0.0 and opencv-python-headless 5.1.0.95. The original Swift brightness check returned no outlines on the full set. It expects a centered bright sheet against a darker desk. Pagefin also consults Vision when the brightness check fails. Apple’s live camera runs separately.

109 of 150 clips had at least one strong frame. A simulated shutter that takes the first group of four consecutive outlines where each corner stays within six pixels of the latest estimate chose 100 good crops, 6 poor crops and skipped 44 clips. These are first attempts, with one capture allowed per clip. The trigger never sees the labels. A real shutter would also need focus checks, exposure, a cooldown and duplicate prevention.

The added Swift detector measures local edge contrast and checks for a brighter interior along all four sides. It found 14,124 outlines, of which 14,113 met the same 90% threshold. It returned no outline for 10,765 frames. Its first steady capture was good in 87 clips and deferred in 63, with no poor first captures in this set. It missed every case in the cluttered scene. This detector supplements photo imports. Pagefin runs additional shape checks and Vision fallbacks on iPhone. The full benchmark isolates the detector.

Run the two additional scripts with the same environment.

~~~sh
python3 "$root/scripts/replay/controls.py"
python3 "$root/scripts/replay/report.py" contours.csv swift.csv Pagefin-scanner-replay.html
~~~

The controls include 40 synthetic bright sheets and 200 non-paper frames. All three grayscale detectors found the 40 sheets and ignored flat, rippled, shadowed and tiled backgrounds. Only the OpenCV detector chose all 40 dark rectangles, an undesirable result if the camera is pointed toward a screen. These simple controls do not estimate real-world false capture rates.

## Color and printed-line experiment

Pagefin's camera still opens VisionKit. The offline C++17 prototype in [experimental](experimental) accepts only an RGB buffer. It receives no filenames, labels, timestamps or prior frames. It finds lines by voting on signed brightness and color changes, checks that the lines end at corners and ranks the four sides together. On uncertain outlines, it estimates the direction of printing and looks for narrow shadows where two pages overlap. This uses the alignment of strokes without recognizing or storing words.

We froze the detector, thresholds and replay code in [74a6bb9](https://github.com/N3moStudio/Pagefin/commit/74a6bb9) before running the new detector on the reserved documents. Six document types each have five examples photographed on five backgrounds. All views of examples 001–004 were available for development. All views of 005 were held aside for this experiment. The older baseline runs had used all 150 clips. The scenes, lens and document proportions are shared across splits.

| Detector | Good first captures | Below 90% | Skipped |
| --- | ---: | ---: | ---: |
| Swift local contrast | 87 | 0 | 63 |
| OpenCV contours | 100 | 6 | 44 |
| [Color and printed lines](results/color.csv) | 149 | 0 | 1 |
| [Color with tracking](results/tracked.csv) | 150 | 0 | 0 |

The initial run passed 120/120 development and 29/30 reserved clips. We inspected the one skip, `background05/patent005`, and found one corner jumping between sheets. The follow-up uses all 150 clips as development data. It is a regression test. A future independent evaluation needs new footage.

For uncertain print-guided outlines the tracker uses the median corner displacement. It can repair a single corner for at most three frames when the other three agree on a small motion, the fourth jumps, and the projected shape improves. It tightens the skew limit from about five degrees to four. A missing detection clears the track. It never supplies an entire page when the detector has no outline. On the skipped clip the first capture now comes on frame 4 with 96.5% overlap.

The color experiment uses 768 × 432 RGB input. The two baselines use 384 × 216 grayscale. The larger input preserves fine seams and type. The difference in scores includes the benefit of extra pixels and color. The shutter rule and scoring grid are identical. Four consecutive detections are required, with all corners in the prior three frames within six pixels of the latest prediction on a 384 × 216 grid. A missed detection resets the history. Only the first eligible frame counts as the capture. A good result requires intersection over union of at least 0.90 against the annotated page on a 768 × 432 mask.

The original color detector found 24,315 outlines, 24,153 of which passed. One of its 11,482 eligible frames scored below threshold later in a clip. Each eligible frame satisfies the same four-frame rule, including after the first capture. The tracked version found 24,174 outlines. Of those, 24,023 passed the threshold and 151 fell short. All 11,366 eligible frames passed. For first captures the median overlap was 98.75% and the lowest was 92.83%. The median first capture was on frame 4, with the latest on frame 77. The repeated frames are correlated, so the effective sample is much smaller than the frame count.

For a sensitivity check we reset the tracker and shutter after removing the first 10%, 25% or 50% of each clip. We replayed the recorded color predictions through the same native tracker. The three starts yielded 148, 145 and 140 good first captures, respectively. The remaining 2, 5 and 10 clips were skipped, with no below-threshold captures. These are correlated reruns. To reproduce a late start from source images, add `--start-fraction 0.5` to the tracked command, omit `--require-clean` and give the outputs new names.

This protocol measures a single page outline. It can reward a page partly covered by a pen, and 90% overlap can still clip text. The geometry check assumes flat, upright sheets with approximately A-series proportions and an estimated focal length. Small receipts, curved books, shiny displays, portrait phone video, real camera exposure and repeated pages need separate tests. The clips all contain a page. In the separate controls, the color detector outlined 40/40 synthetic pages and ignored 200/200 synthetic backgrounds including dark screens. Neither test measures a real iPhone false-trigger rate.

### Run the experiment

Use Python 3.10+, Pillow and clang++ with C++17. The recorded run used Pillow 13.0.0 and Clang 17. The quick test needs only the repository. For the rest, use the dataset directory and baseline CSVs from the instructions above. The full output includes every prediction. The smaller table has one row per clip. To run either partition separately, pass `--split dev` or `--split holdout` with distinct output paths.

~~~sh
python3 "$root/scripts/replay/test_experiment.py"
python3 "$root/scripts/replay/experiment.py" . --jobs 3 --out color.csv --summary color-captures.csv
python3 "$root/scripts/replay/experiment.py" . --track --jobs 3 --out tracked.csv --summary tracked-captures.csv --require-clean
python3 "$root/scripts/replay/report.py" contours.csv swift.csv lab.html --color color.csv --tracked tracked.csv --dataset .
~~~

The split labels in the tracked CSV refer to the original partition. Only the color-only run used an untouched test partition for the new detector.

The interactive report embeds the original JPEGs of the first captures, ordered from lowest overlap to highest. Omit `--dataset .` for a smaller report with just the ten fixed comparisons. Keep the SmartDoc credit and license with any redistributed images.

## Decision

Keep one-tap Scan on VisionKit. Run the large replay offline when the detection algorithm changes and the lightweight checks with the iPhone workflow. A future experiment should add independent footage of receipts, bent books, screens and hand movements. Gate any replacement on a repeatable advantage over the existing camera on physical phones. Do not treat this benchmark as a score for Apple or CamScanner.

- [WeScan’s test suite](https://github.com/WeTransferArchive/WeScan/tree/master/Tests/WeScanTests) separates image fixtures, mock device behavior and capture stability. See [RectangleFeaturesFunnelTests](https://github.com/WeTransferArchive/WeScan/blob/master/Tests/WeScanTests/RectangleFeaturesFunnelTests.swift).
- [OpenCV’s sample](https://docs.opencv.org/doc/doxygen/html/d2/d64/samples_2python_2snippets_2squares_8py-example.html) shows contour approximation. [OpenCV Document Scanner](https://github.com/andrewdcampbell/OpenCV-Document-Scanner) demonstrates batch document processing.
- [SmartDoc’s evaluation guide](https://smartdoc.univ-lr.fr/smartdoc-2015-challenge-1/smartdoc-2015-challenge-1-evaluation/) explains the official per-frame metric.
- [Apple’s document camera](https://developer.apple.com/documentation/visionkit/vndocumentcameraviewcontroller) gives the app the completed pages. [Apple’s camera sample](https://developer.apple.com/documentation/avfoundation/avcam-building-a-camera-app) describes the hardware requirement.
