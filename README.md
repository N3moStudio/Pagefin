<p align="center"><img src="design/icons/Crease.png" alt="Pagefin, a folded white P on graphite" width="104"></p>

<h1 align="center">Pagefin</h1>

<p align="center">An iPhone PDF scanner by N3moStudio</p>

**Native developer build · iPhone · iOS 26+**

Pagefin scans paper with VisionKit, recognizes text on the device with Vision, and stores documents in a local library. The app works without signing in. It can import images and PDFs, then export a searchable PDF, editable Word document, plain text, JPEG or PNG.

[![Pagefin iPhone tests](https://github.com/N3moStudio/Pagefin/actions/workflows/ios.yml/badge.svg)](https://github.com/N3moStudio/Pagefin/actions/workflows/ios.yml)

[**Feature list**](FEATURES.md) · [**Build plan**](docs/PLAN.md) · [**Interface guide**](docs/INTERFACE.md) · [**Scanner comparison**](docs/RESEARCH.md)

![Library, Tools and Settings on iPhone Simulator](design/native/tabs.png)

## Run the iPhone app

Open [Pagefin.xcodeproj](Pagefin.xcodeproj) in Xcode 26 or later. Select the **Pagefin** scheme and an **iPhone running iOS 26 or later**. Press **⌘R** to run or **⌘U** to test. For a physical iPhone choose your team in Signing & Capabilities. The project has no external packages or signing credentials.

- In **Simulator**, tap Scan and choose the generated Marina Studio pages in Debug. Choose 1 and 3, then Review. Tap **Insert here** and choose 2. These pages run through the same recognition code as imports.
- On **iPhone**, tap the scan icon on any main tab to open Apple’s document camera. Save the batch in the camera to bring it into Pagefin. The app saves each processed page as a draft. Pages still inside the system camera have not yet reached Pagefin.
- Hold **Scan** and choose **Add to last scan**. Hold a library row for **Add pages** or choose **Import** for a new document. Open a scan and choose **Edit → Document tools**, or start in Tools with a one-off copy from Files or Photos.
- In **Review**, drag a thumbnail onto another to reorder. Tap Retake, choose the source, compare the images at the same zoom and keep either. Use **Undo retake** before leaving the editor. Change a suggested title in **Edit → Rename**. Closing a draft keeps it under **Continue scanning**. Save moves it into Recent.
- In **Export**, choose PDF and a size limit, prepare the file and check its actual size in the result. Inspect the PDF before sharing. Use a smaller page range if the limit is too low. Word and plain text use edited text. PDF search uses machine recognition of the page image.
- In **Settings**, Appearance defaults to Porcelain, Liquid Glass and Ultra compact. Open About Pagefin to copy a diagnostic summary without including a scan, its name or its transcript.

![A missing page, retake comparison and PDF output in the native app](design/native/review.png)

[See Appearance and About](design/native/preferences.png) · [See Word export](design/native/word.png)

## Test automation

[GitHub Actions](https://github.com/N3moStudio/Pagefin/actions/workflows/ios.yml) runs the shared scheme on a macOS runner when app, project or test files change on main or in a pull request. You can also run it manually. Run `bash scripts/test-ios.sh` on a Mac for the same checks. Set `SIMULATOR_ID` to select a specific installed device. Results include the Xcode log, test bundle and screenshots from synthetic scans. The UI tests use a separate library. See [test coverage and device checks](docs/TESTING.md).

## First-build limits

- Imported PDFs become scanned image copies with fresh OCR. Original files are untouched. Forms, signatures, links and vector layout are not retained in the copy. DOCX output is editable text with page breaks.
- Missing-page detection is a suggestion for one skipped number between explicit page markers like “Page 1 of 3” and “Page 3 of 3”. It never inserts or reorders a page on its own.
- Test focus, perspective, glare, camera permissions, interruptions and sharing with installed apps on an actual iPhone. This is development software. Keep original documents backed up. Deleting a scan is permanent after confirmation.

## Explore the earlier web prototype

[Download the iPhone walkthrough](design/preview.html) or [the interactive roadmap](roadmap.html) and open either HTML file in a browser. Both work as standalone files. In GitHub use **Download raw file**. The walkthrough simulates scanning, recognition, compression, conversion and sharing. The file picker uses the names, types and sizes of selected files locally. Nothing is uploaded.

- [Scan from any main tab](design/scan-options.png). A circular icon sits above the right end of the bottom bar in Library, Tools and Settings. Close the camera before capturing a page to return to that tab.
- Open [Settings → About Pagefin](design/about.png) and tap **Copy diagnostics** to include the preview build and display settings in a bug report. The report excludes documents and file names.
- Tap the scan icon at bottom right. Capture three sheets in a row and tap **Review**. Tap **View** on the blur warning, retake page two, then add or arrange pages before exporting.
- In the camera or Review, hold a thumbnail until it lifts, slide it into the highlighted gap and release. A quick swipe scrolls the strip. For a long document, pause near either edge while dragging.
- [Watch the three-page scan and reordering in both screens](design/quick-scan.mp4). In the desktop walkthrough, **3 pages** jumps straight into a scan in progress.
- Slide the bottom bar to **Settings → Appearance**. Tap the document preview to choose a theme. Try Solid and the size slider above the tab bar. Reset returns it to Ultra compact at the minimum stop.
- The first run uses **Ultra compact**, Liquid Glass and Porcelain. Your appearance choices stay in this browser.

![The Pagefin Settings card, Appearance controls and Ion theme](design/appearance.png)

### Prototype document tools

- **From Library**, open a saved scan and tap the grid icon. The tool uses that document, including the page order and any text corrections.
- **From Tools**, choose Compress PDF, Convert to Word, Extract text or Export images. Search saved scans or choose a PDF or image from Files or multiple images from Photos. You can use a tool without adding the file to Library.
- To keep a selection in the demo until you reload, choose **Library → Import → Add to Library**. This adds a temporary entry with file details. The walkthrough never reads the file contents.

![Using Compress PDF with a saved scan, a file or photos and adjusting image quality](design/tools.png)

### Design scenario

Imagine submitting a two-page rental agreement from a desk at the end of an appointment.

1. Tap **Scan**. Capture both pages in a single session.
2. Pagefin flags a blurry second page. Replace just that page before leaving.
3. Open **Text**, find the booking reference, correct one character and copy it.
4. Choose **Searchable PDF** to keep the page appearance or **Word** for editable paragraphs. See the final size before sharing.
5. Save to Files or choose a compatible app in the iPhone share sheet. Find the agreement again by searching for the booking reference.

![Library with lower-right Scan, camera with three captured pages and review](design/scanning.png)

## Design decisions

- **iPhone only.** Native SwiftUI with Liquid Glass for controls. Keep the page surface opaque, sharp and color accurate.
- **Crease is the app icon.** [Editable vector](design/icons/Crease.svg) · [1024 × 1024 PNG](design/icons/Crease.png). Keep the white and slate paper folds on graphite. Let iOS mask the square corners.
- **Privacy by default.** Keep document storage and text recognition local. Any later cloud service requires a deliberate choice.

The web walkthrough illustrates additional planned interactions, including blur warnings and a custom live camera strip.

## Track the work

The [145-item checklist](FEATURES.md) covers 13 areas. **First** is the first working build, **Launch** adds release requirements, **Next** adds specialist tools and **Explore** needs validation. These are proposed priorities. Start with the two-page OCR and export test in the [plan](docs/PLAN.md).

The interactive roadmap filters by area, stage and progress. Checkmarks stay in the browser. Export the visible items to CSV to keep a snapshot. To update the shared plan, edit `FEATURES.md`, run `python3 scripts/build_tracker.py` and commit the refreshed `roadmap.html`.

## Test the walkthrough

With Node, Playwright and its Chromium and WebKit browsers installed, run `node scripts/test_preview.cjs`. The test loads the standalone HTML locally. It checks Scan on all three tabs, a three-page retake, text edits, compression estimates and the exact fields in a diagnostic report. The clipboard is simulated during this test.

The web tests run separately from the Xcode test suite.
