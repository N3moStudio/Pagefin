# Pagefin for iPhone · Build 14

The [iPhone 17 run](https://github.com/N3moStudio/Pagefin/actions/runs/52433495704) used synthetic pages and a local profile. Tap any screenshot for the full image. The sample document deliberately has a missing third page. The reader screenshot shows a double-tap zoom.

<p>
  <a href="../design/native/build14/batch.png"><img src="../design/native/build14/batch.png" width="220" alt="Review a two-page scan and check for a missing third page"></a>
  <a href="../design/native/build14/reader.png"><img src="../design/native/build14/reader.png" width="220" alt="Read a magnified section of page two"></a>
  <a href="../design/native/build14/search.png"><img src="../design/native/build14/search.png" width="220" alt="A corrected text match on page one in Extract text"></a>
</p>
<p>
  <a href="../design/native/build14/account.png"><img src="../design/native/build14/account.png" width="220" alt="Edit the local profile name"></a>
  <a href="../design/native/build14/faceid.png"><img src="../design/native/build14/faceid.png" width="220" alt="Set a duration for Face ID"></a>
  <a href="../design/native/build14/settings.png"><img src="../design/native/build14/settings.png" width="220" alt="Compact settings with Apple Scanner selected"></a>
</p>

## Read a scan

Tap the page in review. Double-tap a line to enlarge it, pinch to change the scale or pan to follow a long receipt. Double-tap again to fit the page. Use the arrows for the adjacent page. **Done** returns to review on that page. VoiceOver users can adjust zoom on **Scanned page**.

Pagefin decodes smaller previews separately from the larger reading view. Preview size never changes the saved image or the PDF export. A missing thumbnail can be rebuilt in memory from the current page. If the current image is missing, the reader offers a retry and leaves other versions alone.

## Find a page

In Library or a tool, type a phrase from the document. The result shows the first matching page number and thumbnail. Open the row to go directly to that page. **Next match** moves to the next matching page in review. Title, category and tag matches still work when the phrase is absent from the pages. Locked items remain excluded.

## Recover from interruptions

- If camera access is off, tap **Open Settings** and return after granting permission. For a temporary failure use **Retry camera**. Pagefin Experimental keeps staged captures so you can finish them or keep scanning. Apple’s scanner controls its own unsaved pages until it hands them to Pagefin.
- A closed or relocked editor cannot overwrite a newly opened draft. Cleanup waits for ongoing work to finish. A shared import that stops before publication can be retried. If interrupted, look in **Continue scanning** for the last saved version. Changes that never reached storage may be lost.
- **Settings → Appearance → Hide app preview** covers the Pagefin window while inactive. It starts on. This controls the app switcher preview. Use a password to restrict access to a scan or folder.

## Private Web

Choose **… → Edit account** for a local profile name, to clear its sign-in or remove an extra profile. The website determines sign-in and service availability. Pagefin updates display filters in place when the page remains available, and offers **Retry** on a failed load. Changing accounts, excluding the current page or leaving the app can still discard an unfinished message. [Face ID, PIN and account controls](PRIVATE-WEB.md)

## Performance checks

| Synthetic test | Earlier path | Updated path |
| --- | ---: | ---: |
| Filtering a 450-page library, median of seven Linux runs | 318 ms | 84 ms |
| Post checks for 64 updates in one display frame, WebKit | 64 | 1 |

The search fixture has 75 scans. Both paths returned 25 results and the new path found page four in each. Timing includes filtering and grouping only. It excludes the 120 ms wait for the user to finish typing, screen drawing and storage access. It cannot predict a particular iPhone’s speed.

The web test uses intercepted HTML. WebKit and Chromium each passed all eight filter settings. The test changed display options repeatedly, kept one style sheet active, restored the original controls and kept a draft field through the updates with a single page load. It also exercised count labels that changed in place. No real accounts, network content or private scans were used.

Run the following from the repository root with Swift, Node and Playwright installed.

~~~sh
mkdir -p build
swiftc -O Pagefin/Core/*.swift scripts/search-benchmark/main.swift -o build/search-check
build/search-check
node scripts/test-instagram-view.cjs
~~~

## Remaining device checks

The simulator cannot establish Face ID matching, optics, autofocus, real interruptions during a scan or actual switcher thumbnails. The offline browser fixtures do not establish compatibility with every live website change. Apple Scanner remains the default. The most recent [400 document replays](../scripts/replay/live/BUILD12.md) measured the experimental detector under controlled input. ID cards remain its largest gap.
