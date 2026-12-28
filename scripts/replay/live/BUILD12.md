# Pagefin Experimental · Build 12

[Using the scanner](../../../docs/BUILD12.md) · [Previous results](BUILD9.md) · [Device and simulator checks](../../../docs/TESTING.md#build-12-verification)

## Recorded scenes

The two 150-clip groups use the same inputs and scoring as the [build 9 comparison](BUILD9.md#camera-replays). Every recording counts. A skip means you would need to reframe or tap the shutter. Two new groups of 50 ID clips and four new background videos are scored separately.

| Group | Frames | Earlier | Correct or idle | Skipped | Wrong | Extra |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| [Paper, every frame](build12-paper.csv) | 24,889 | 122/150 | **146/150** | 4 | 0 | 0 |
| [Same paper, every third frame](build12-stride.csv) | 8,346 | 117/150 | 123/150 | 27 | 0 | 0 |
| [Original IDs and passports](build12-ids.csv) | 4,500 | 77/150 | **82/150** | 68 | 0 | 0 |
| [Five new ID designs](build12-held.csv) | 1,500 | — | 27/50 | 23 | 0 | 0 |
| [Five additional ID designs](build12-bonus.csv) | 1,500 | — | 29/50 | 21 | 0 | 0 |
| [SmartDoc 2017 stills, five repeats each](build12-control.csv) | 235 | 7/47 | 8/47 | 39 | 0 | 0 |
| [OpenCV backgrounds](build12-control.csv) | 818 | 5/5 | 5/5 idle | — | 0 | 0 |
| [New OpenCV backgrounds](build12-extra.csv) | 463 | — | 4/4 idle | — | 0 | 0 |

The portable test compiles the [camera detector](../../../Pagefin/PaperDetector.cpp), [frame analysis](../../../Pagefin/LiveAnalysis.swift) and [automatic shutter](../../../Pagefin/Core/LiveShutter.swift) used on the phone. The detector receives only pixels. Each clip starts from an empty tracker. The first capture must overlap the annotated page by at least 90% intersection over union. If the previous frame is saved for sharpness, the scorer checks that image against its own annotation. Later shots cannot replace an error. The replay keeps counting through the final frame.

**Limits.** The test plays a sequence of 432 × 768 BGRA buffers at a simulated eight observations per second. Source frame spacing varies. These results cover geometry and trigger decisions. They cannot tell whether every letter survived, whether OCR is accurate or whether a phone is faster than Apple Scanner. The independent Vision check and higher-resolution photo path require iOS. The physical lens, focus, torch, delays and page turns in real hands need a device.

## What changed

* On a cluttered tabletop, printed lines can give a better estimate of a sheet than its faint edges. Pagefin requires a quiet margin or dense print and checks the shape before accepting that estimate.
* A card can sit above or below center. The shutter checks for a consistent color or brightness change on all four edges at two distances. Only a wide card spanning most of the preview can bypass vertical centering. A shorter three-observation window requires strong evidence on each frame, steady exposure and at least 200 ms.
* The earlier automatic shutter could substitute a sharper image of a previous page if the next sheet occupied the same rectangle. The new comparison also checks the print. A brief interruption resets an unfinished page turn and preserves the saved reference.
* During development, a loose centering rule mistook an illustration in `sample01` for the page. The next revision skipped `paper02` because a higher-contrast image displaced the outer sheet. The final detector preserves an enclosing sheet when the inner rectangle occupies less than half its area and the sheet already passes the shape and edge checks. Both historical mistakes, `sample01` and `sample04`, wait. The corrected `paper02` capture scores 94.6% overlap. Comparing every clip by name caught the regression even when the overall count stayed the same.

## A card held by one corner

On the second group of 50 new ID clips, the [first revision](https://github.com/N3moStudio/Pagefin/commit/c413092) took 29 correct first shots, skipped 20 clips and made one incorrect crop. On frame 27 of `07_chl_id/HA` it placed the left edge across the portrait. The error was about 40–46 pixels horizontally at the 432-pixel preview width. The overlap was 87.6%.

The [corrected detector](https://github.com/N3moStudio/Pagefin/commit/c7caffa) checks whether the long edges continue past the proposed corners at two distances. An early version also rejected three original captures and one new one. Background objects, including keyboard rows, can line up with real card edges. Requiring a continuous light surface beyond the proposed corner recovered all four. The scanner rejects a strong continuation or one at a single distance with a weak end. Auto waits. A manual tap can save the uncropped frame. The follow-up replay kept all 29 correct shots and skipped the disputed clip. The new [synthetic test](test_live.py) also checks both sides on three desk and card combinations. Both new video groups are now regression data. The second group informed the fix, so its final score includes a retest.

## Remaining gaps

All four full-rate paper misses are on the fifth background, where the score rose from 2/30 to 26/30. The skips are magazine005, patent005, tax002 and tax005. At the lower sampling rate Pagefin has fewer opportunities to find consistent outlines. A frame-by-frame replay is a more generous test.

Of the 150 original ID clips, 13 never show all four annotated corners in the image, six show them together for at most two frames and two show them for at most three. These counts use the longest consecutive run with all normalized coordinates in the closed interval from zero to one. All 21 clips remain in the denominator. They were skipped, along with 47 others with longer fully visible stretches. In 50 of the 68 skips, the most frequent instruction was to fit the page inside the frame. Reflection was most frequent in 11. A suggestion alone cannot prove the cause. The smallest overlap on a saved original ID shot was 95.2%.

## Generated scenes

The [GitHub camera workflow](https://github.com/N3moStudio/Pagefin/actions/runs/52375750777) checks 120 generated upright pages, 90 generated cards, ten labeled paper stills and 210 backgrounds. Results were 107, 90 and nine correct shots respectively, with all backgrounds idle. All 144 shaded desk scenes passed, including 12/12 pale cards and 12/12 pages at just six gray levels of contrast. The build 9 run captured seven of those 12 cards. Linux also passed all 120 stronger-noise scenes and the 72 faint card, blank and panel checks. The generated scenes are separate from the video counts.

## Sources and reproduction

The [data guide](README.md#reproduce) covers layouts, dependencies and sources. Use [SmartDoc 2015](https://github.com/jchazalon/smartdoc15-ch1-dataset) for the paper recordings and [SmartDoc 2017](../FORMAT_TESTS.md) for the repeated reference stills. The ID data comes from [MIDV-500](https://arxiv.org/abs/1807.05786) via the [Kaggle mirror](https://www.kaggle.com/datasets/kontheeboonmeeprakob/midv500). Use original designs 01, 04, 06, 09, 11, 14, 18, 21, 23, 25, 26, 31, 41, 45 and 48. The two additional sets use 02, 16, 32, 38 and 44 followed by 07, 22, 29, 34 and 46. There are ten clips per design, so the new groups contain ten distinct documents. Keeping all 25 designs in the same MIDV folder is fine. TIFFs can be read from verified archive ranges or unpacked on disk. Only aggregate outcomes and per-clip measurements are stored here.

In addition to the five [original OpenCV controls](../distractors.py), place these four files in the controls folder. The shorter 768 × 576 clip duplicates the opening of the street scene and is excluded.

* [Toys on a table](https://github.com/opencv/opencv_extra/blob/ebb4b9942af3e7ba064cc0b357e40baf9cc9ec37/testdata/cv/video/1920x1080.avi)
* [Animation](https://github.com/opencv/opencv_extra/blob/ebb4b9942af3e7ba064cc0b357e40baf9cc9ec37/testdata/highgui/video/big_buck_bunny.avi)
* [Number sequence](https://github.com/opencv/opencv_extra/blob/ebb4b9942af3e7ba064cc0b357e40baf9cc9ec37/testdata/cv/shared/video_for_test.avi)
* [Street scene](https://github.com/opencv/opencv/blob/c88a05074307ca2d9e74aa720bde86207390da87/samples/data/vtest.avi)

To audit the saved reports without the footage, run the following in Bash from the repo root.

~~~sh
p="$PWD/scripts/replay/live"
python3 "$p/test_audit.py"
python3 "$p/audit.py" "$p"/build12-{paper,ids,held,bonus,control,extra}.csv
python3 "$p/audit.py" --sampled "$p"/build12-{stride,ids,held,bonus,control,extra}.csv
~~~

To generate fresh reports, point the environment variables at the data folders described above.

~~~sh
p="$PWD/scripts/replay/live"
out="$PWD/build/replay12"
mkdir -p "$out"
bash "$p/build.sh" "$out/portrait"
python3 "$p/replay.py" "$out/portrait" --stride 1 --pages "$SMARTDOC15" --out "$out/paper.csv"
python3 "$p/replay.py" "$out/portrait" --stride 3 --pages "$SMARTDOC15" --out "$out/stride.csv"
python3 "$p/replay.py" "$out/portrait" --ids "$MIDV" --out "$out/ids.csv"
python3 "$p/replay.py" "$out/portrait" --negative "$OPENCV" \
  --empty-scene "$OPENCV/1920x1080.avi" --empty-scene "$OPENCV/big_buck_bunny.avi" \
  --empty-scene "$OPENCV/video_for_test.avi" --empty-scene "$OPENCV/vtest.avi" \
  --stills "$SMARTDOC17/smartdoc17_testset" --stills "$SMARTDOC17/smartdoc17-dataset-sample" \
  --out "$out/controls.csv"
python3 "$p/audit.py" "$out/paper.csv" "$out/ids.csv" "$out/controls.csv"
python3 "$p/audit.py" --sampled "$out/stride.csv" "$out/ids.csv" "$out/controls.csv"
~~~

The audit checks clip identity, frame counts, first-shot timing, overlap, prior captures, incorrect shots and duplicates. It rejects missing and repeated clips. For the generated scenes and the independent turn tests, run `bash scripts/test-portable.sh`.
