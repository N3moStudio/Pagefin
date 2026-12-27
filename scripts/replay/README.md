# Replaying document detection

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

## What the December replay measured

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

The controls include 40 synthetic bright sheets and 200 non-paper frames. All three detectors found the 40 sheets and ignored flat, rippled, shadowed and tiled backgrounds. Only the OpenCV detector chose all 40 dark rectangles, an undesirable result if the camera is pointed toward a screen. These simple controls do not estimate real-world false capture rates.

## Decision

Keep one-tap Scan on VisionKit. Run the large replay offline when the detection algorithm changes and the lightweight checks with the iPhone workflow. A future experiment should add independent footage of receipts, bent books, screens and hand movements. Gate any replacement on a repeatable advantage over the existing camera on physical phones. Do not treat this benchmark as a score for Apple or CamScanner.

- [WeScan’s test suite](https://github.com/WeTransferArchive/WeScan/tree/master/Tests/WeScanTests) separates image fixtures, mock device behavior and capture stability. See [RectangleFeaturesFunnelTests](https://github.com/WeTransferArchive/WeScan/blob/master/Tests/WeScanTests/RectangleFeaturesFunnelTests.swift).
- [OpenCV’s sample](https://docs.opencv.org/doc/doxygen/html/d2/d64/samples_2python_2snippets_2squares_8py-example.html) shows contour approximation. [OpenCV Document Scanner](https://github.com/andrewdcampbell/OpenCV-Document-Scanner) demonstrates batch document processing.
- [SmartDoc’s evaluation guide](https://smartdoc.univ-lr.fr/smartdoc-2015-challenge-1/smartdoc-2015-challenge-1-evaluation/) explains the official per-frame metric.
- [Apple’s document camera](https://developer.apple.com/documentation/visionkit/vndocumentcameraviewcontroller) gives the app the completed pages. [Apple’s camera sample](https://developer.apple.com/documentation/avfoundation/avcam-building-a-camera-app) describes the hardware requirement.
