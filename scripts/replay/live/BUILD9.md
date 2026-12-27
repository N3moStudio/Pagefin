# Pagefin Experimental · build 9

**Keep Apple Scanner as the default.** Pagefin captured five more ID sequences than build 8, retained all previously correct first shots in the recorded sets and waited on both of the previously miscropped stills. Waiting can still mean a lot of manual work. A shot can pass the overlap threshold and cut off letters or lose sharpness.

[User guide](../../../docs/BUILD9.md) · [Detector source](https://github.com/N3moStudio/Pagefin/tree/7481e6e/Pagefin) · [Build 8 comparison](BUILD8.md)

## Camera replays

The production C++ detector, Swift frame analysis and automatic shutter see the pixels in order. The replay passes a first capture at 90% or higher intersection over union with the annotated quadrilateral. It grades the previous image when Pagefin uses that sharper frame and keeps checking the remaining sequence for wrong or extra shots. A skip means the user needs to adjust the angle, change the background or tap the shutter.

| Sequence | Samples | Correct first shots | Skipped | Wrong | Extra |
| --- | ---: | ---: | ---: | ---: | ---: |
| [SmartDoc 2015 paper videos, every third frame](build9-video.csv) | 8,346 | 117/150 | 33 | 0 | 0 |
| [Same videos, every frame](build9-all-frames.csv) | 24,889 | 122/150 | 28 | 0 | 0 |
| [MIDV-500, original 12 ID and passport designs](build9-video.csv) | 3,600 | 62/120 | 58 | 0 | 0 |
| [MIDV-500, three additional designs](build9-additional-ids.csv) | 900 | 15/30 | 15 | 0 | 0 |
| [Five OpenCV videos without a target document](build9-video.csv) | 818 | All five stayed idle | — | 0 | 0 |
| [SmartDoc 2017 stills, each repeated five times](build9-reference.csv) | 235 | 7/47 | 40 | 0 | 0 |

The two paper runs share the same 150 recordings. At the denser sampling rate, all 28 skips were on the fifth background. The other four backgrounds were each 30/30. The two former still failures, sample01 and sample04, now wait. A small off-center target can be an illustration. An uncertain wide outline near the edge can include part of a desk.

After fixing the scanner code at 7481e6e, we evaluated [MIDV-500](https://arxiv.org/abs/1807.05786) designs 14, 23 and 45 for the first time in these tests. There were four correct captures of the German ID, five of the Finnish driving licence and six of the Ukrainian passport across ten clips per design. The 30 clips show three distinct documents, so this is a small independent check. The total across both ID sets is **77/150**. It is separate from the 150 paper videos.

## Pale surfaces and accidental shots

The [430-scene GitHub run](https://github.com/N3moStudio/Pagefin/actions/runs/52074432648) passed with 106/120 generated upright pages, 90/90 generated cards and 8/10 labeled stills. No shot fired in the 210 negative scenes. No wrong or extra shots were recorded. Median latency on this Linux runner was 10.67 ms per frame and p95 was 10.89 ms, including the pipe to the replay. Device performance can differ.

A new [shaded desk test](contrast.py) pairs each printed card or page with its blank counterpart. The digital desk has a starting gray level of 222/255. A light gradient, camera movement, blur and sensor noise affect both scenes in the pair. Changing the gap varies the edge contrast. The 12 placements repeat at each gap. These are synthetic scenes, and the scale is an input to the generator.

| Brightness gap before shading | Card | Upright sheet | Blank controls ignored |
| --- | ---: | ---: | ---: |
| 6/255 | 0/12 | 0/12 | 24/24 |
| 12/255 | 12/12 | 12/12 | 24/24 |
| 24/255 | 12/12 | 12/12 | 24/24 |

[All 144 outcomes](build9-contrast.csv). The expanded GitHub workflow checks both sets and rejects a lost baseline capture, a wrong crop, a false trigger or an extra shot. The most useful future checks are faint boundaries, cluttered desks, continuous capture of different pages, and keeping all printed material inside the crop.

## Reproduce

Use the [data layout and commands](README.md#reproduce) with the build 9 source. The older README describes build 7 results. Use only MIDV directories 14, 23 and 45 for the separate additional-ID run. The historical extra still failures do not apply to build 9. The new scripts require no external dataset download for the following checks.

~~~sh
p="$PWD/scripts/replay/live"
bash "$p/build.sh" /tmp/pagefin-live
python3 "$p/test_live.py"
python3 "$p/benchmark.py" /tmp/pagefin-live --out /tmp/pagefin-camera
python3 "$p/contrast.py" /tmp/pagefin-live --out /tmp/pagefin-camera/contrast.csv
~~~

A new process starts for each sequence. The Swift tests separately check the book mode against disrupted, changed and unchanged patterns. Focus, camera latency, page turns in the hand, glare, OCR correctness and comparison with Apple Scanner still need real devices.
