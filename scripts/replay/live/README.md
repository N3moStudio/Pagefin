# Pagefin Experimental

[Local scanner results and reproduction](../../../docs/SCANNER-RESULTS.md) · [Paired iPhone comparison with Apple Scanner](../../../docs/SCANNER-COMPARISON.md)

[Build 12 camera results](BUILD12.md) · [Build 12 user guide](../../../docs/BUILD12.md)

[Build 9 results and reproduction instructions](BUILD9.md) · [Build 9 user guide](../../../docs/BUILD9.md)

## Build 7

[Build 8 results and card tests](BUILD8.md) · Use commit `0b4aa6b` to reproduce the build 7 measurements below.

The default scanner remains Apple Scanner. The experimental option uses [PaperDetector.cpp](../../../Pagefin/PaperDetector.cpp), the [Swift adapter](../../../Pagefin/LiveAnalysis.swift) and [LiveShutter.swift](../../../Pagefin/Core/LiveShutter.swift). These are the same files the command-line replay compiles. The earlier landscape detector and the OpenCV motion and card experiments use different inputs and policies. Their scores do not describe this build.

## Video results

The first automatic capture must overlap the labeled document by at least 90% intersection over union in the 768 × 432 image. A later shot cannot replace an earlier mistake. The replay continues through the entire clip, checking for repeat shots and any incorrect later capture. A skip means the user would have to reframe or press the shutter.

| Input | Samples | Correct first shots | Skips | Incorrect shots | Extra shots |
| --- | ---: | ---: | ---: | ---: | ---: |
| SmartDoc 2015, every third frame | 8,346 | 117/150 | 33 | 0 | 0 |
| Same videos, every frame | 24,889 | 122/150 | 28 | 0 | 0 |
| MIDV-500, 12 ID and passport designs | 3,600 | 30/120 | 90 | 0 | 0 |
| OpenCV, five scenes without a target page | 818 | 0 | — | 0 | 0 |

[Per-clip results](video-results.csv) · [All paper frames](all-frames.csv)

On the sampled paper run, the number of correct first captures on the five backgrounds was 30, 30, 29, 28 and 0 out of 30 respectively. On the denser run the corresponding counts were 30, 30, 30, 30 and 2. Cluttered backgrounds and ID cards remain weaknesses. The manual shutter is available in Auto. It keeps the full frame if the proposed crop fails the geometry or edge checks.

## Upright paper on different desks

[120 synthetic scenes](portrait-results.csv) use upright paper at different scales, tilts and rotations with noise and frame-to-frame movement. The shutter correctly captured 35 of 40 on dark desks, 38 of 40 on midtone desks and none of the 40 pale desks. There were no extra or incorrect shots in this sweep. A contrasting surface helps. Press the shutter if Auto waits on a pale background.

The same file records a further 120 negative scenes with tile and fabric patterns, shadows, blank patches, dark rectangles and grids. None fired the shutter. A trial contrast adjustment for pale desks recovered 34 sheets but triggered on 10 noisy blank patches. It stays out of build 7.

## Extra still-image check

The 47 SmartDoc 2017 reference stills have individual quadrilateral labels. Each still was repeated for five frames to isolate the crop on a stationary scene. Four passed, 41 deferred, and two missed the overlap threshold. The first failure cut off the bottom of a green illustration in sample01 (83.9% overlap). The other extended beyond the annotated target in sample04 (74.7%). A stricter 32-point check along each edge stopped both, but cut sampled paper successes from 117 to 88, so it was excluded. [All reference results](reference-results.csv)

## Interpretation

These are regression checks on known data. Each scene starts with an empty tracker. The executable receives pixels only. The harness rotates the landscape source clockwise and supplies 432 × 768 BGRA buffers in sequence at a simulated eight observations per second. This tests the portrait memory layout and corner mapping. The effective frame spacing changes with source and stride. A denser replay can give the shutter more opportunities on the same recording. The tests cannot measure real capture latency, iPhone focus, preview frame rate, OCR accuracy, or superiority to Apple Scanner. Guidance code 9 means the shutter is waiting for the previous page to leave the view. See the [measurement key](../../../docs/TESTING.md#camera-measurements).

## Reproduce

Use Swift, clang++ with C++17, Python 3, Pillow, NumPy, OpenCV and ffmpeg. See [SmartDoc 2015](../README.md), [SmartDoc 2017 and OpenCV](../FORMAT_TESTS.md) and [MIDV-500](../RECOVERY.md) for source details and layouts. For MIDV use only document numbers 01, 04, 06, 09, 11, 18, 21, 25, 26, 31, 41 and 48. The original run decoded some TIFFs directly from archive ranges to reduce local disk usage. The pixel preparation and label normalization are shared with the unpacked reader.

~~~sh
p="$PWD/scripts/replay/live"
bash "$p/build.sh" /tmp/pagefin-live
python3 "$p/test_live.py"
python3 "$p/tabletop.py" /tmp/pagefin-live --out upright.csv
python3 "$p/replay.py" /tmp/pagefin-live --pages "$SMARTDOC15" --ids "$MIDV" --negative "$OPENCV" --out videos.csv
python3 "$p/replay.py" /tmp/pagefin-live --pages "$SMARTDOC15" --stride 1 --out dense.csv
python3 "$p/replay.py" /tmp/pagefin-live --stills "$SMARTDOC17/smartdoc17_testset" \
  --stills "$SMARTDOC17/smartdoc17-dataset-sample" --out stills.csv
~~~

The harness exits with an error on any bad crop, false trigger or duplicate. The final command therefore reports the two known failures. It still writes the CSV for investigation. The standalone tests exercise blank scenes, multiple desk tones, a moving sheet, glare, darkness, blur, a brief interruption and a real page turn in synthetic frames.
