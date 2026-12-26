<p align="center"><img src="design/icons/Crease.png" alt="Pagefin, a folded white P on graphite" width="104"></p>

<h1 align="center">Pagefin</h1>

<p align="center">An iPhone PDF scanner by N3moStudio</p>

**Planning stage.** Pagefin will turn paper, photos and existing PDFs into documents you can search, edit and share. The first release should work without an account or a connection.

[**Feature list**](FEATURES.md) · [**Build plan**](docs/PLAN.md) · [**Interface guide**](docs/INTERFACE.md) · [**Scanner comparison**](docs/RESEARCH.md)

## Try the design

[Download the iPhone walkthrough](design/preview.html) or [the interactive roadmap](roadmap.html) and open either HTML file in a browser. Both work as standalone files. In GitHub use **Download raw file**. The walkthrough simulates scanning, recognition, compression, conversion and sharing. The file picker uses the names, types and sizes of selected files locally. Nothing is uploaded.

- [Scan from any main tab](design/scan-options.png). A circular icon sits above the right end of the bottom bar in Library, Tools and Settings. Close the camera before capturing a page to return to that tab.
- Open [Settings → About Pagefin](design/about.png) and tap **Copy diagnostics** to include the preview build and display settings in a bug report. The report excludes documents and file names.
- Tap the scan icon at bottom right. Capture three sheets in a row and tap **Review**. Tap **View** on the blur warning, retake page two, then add or arrange pages before exporting.
- In the camera or Review, hold a thumbnail until it lifts, slide it into the highlighted gap and release. A quick swipe scrolls the strip. For a long document, pause near either edge while dragging.
- [Watch the three-page scan and reordering in both screens](design/quick-scan.mp4). In the desktop walkthrough, **3 pages** jumps straight into a scan in progress.
- Slide the bottom bar to **Settings → Appearance**. Tap the document preview to choose a theme. Try Solid and the size slider above the tab bar. Reset returns it to Ultra compact at the minimum stop.
- The first run uses **Ultra compact**, Liquid Glass and Porcelain. Your appearance choices stay in this browser.

![The Pagefin Settings card, Appearance controls and Ion theme](design/appearance.png)

## Use a document you already have

- **From Library**, open a saved scan and tap the grid icon. The tool uses that document, including the page order and any text corrections.
- **From Tools**, choose Compress PDF, Convert to Word, Extract text or Export images. Search saved scans or choose a PDF or image from Files or multiple images from Photos. You can use a tool without adding the file to Library.
- To keep a selection in the demo until you reload, choose **Library → Import → Add to Library**. This adds a temporary entry with file details. The walkthrough never reads the file contents.

![Using Compress PDF with a saved scan, a file or photos and adjusting image quality](design/tools.png)

## What should feel easy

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
- **Privacy by default.** Plan for local document storage and text recognition. Any later cloud service requires a deliberate choice.

This repository holds product and design work. There is no installable build yet.

## Track the work

The [145-item checklist](FEATURES.md) covers 13 areas. **First** is the first working build, **Launch** adds release requirements, **Next** adds specialist tools and **Explore** needs validation. These are proposed priorities. Start with the two-page OCR and export test in the [plan](docs/PLAN.md).

The interactive roadmap filters by area, stage and progress. Checkmarks stay in the browser. Export the visible items to CSV to keep a snapshot. To update the shared plan, edit `FEATURES.md`, run `python3 scripts/build_tracker.py` and commit the refreshed `roadmap.html`.

## Test the walkthrough

With Node, Playwright and its Chromium and WebKit browsers installed, run `node scripts/test_preview.cjs`. The test loads the standalone HTML locally. It checks Scan on all three tabs, a three-page retake, text edits, compression estimates and the exact fields in a diagnostic report. The clipboard is simulated during this test.

Native testing starts when Pagefin has an Xcode project. Use an iPhone Simulator for navigation and imported sample pages, then check camera focus, glare and capture timing on a real iPhone.
