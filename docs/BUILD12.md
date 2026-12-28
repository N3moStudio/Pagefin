# Pagefin for iPhone · Build 12

[Scanner settings](../design/native/build12/scanner.png) · [Extra modes](../design/native/build12/modes.png) · [Auto capture](../design/native/build12/auto.png) · [Manual capture](../design/native/build12/manual.png) · [Expenses](../design/native/build12/receipt.png)

## Start a scan

Tap **Scan** for a document. Hold **Scan** to pick a mode, or open **Tools** for directions. ID card and Passport have their own buttons. The five new options are under **More**.

| Mode | How to capture | What Pagefin does after Done |
| --- | --- | --- |
| ID card | Scan the front, flip the card and scan the back. | Pairs consecutive sides on one white sheet. An unpaired side stays on its own. |
| Passport | Include the whole photo page and both lines at the bottom. | Puts each image on its own white sheet. |
| Book | Center the spine and include both pages. | Splits spreads with a clear gutter from left to right. Keeps a small overlap near the spine and adjusts curvature when the lines support it. |
| Receipt | For a long receipt take two to four shots from the top down. Repeat about a third of each section, at the same distance. | Joins sections only when every adjacent pair has a distinct overlap and the output is legible at the supported size. Otherwise it keeps separate pages. |
| Whiteboard | Step back to include the edges and avoid bright reflections. | Lifts shadows and enhances color for marker strokes. |
| Handwriting | Lay the page flat in even light. | Enhances faint strokes and reads the page using the handwriting setting. Check names and amounts. |
| Batch | Scan consecutive sheets, then finish once. | Stages the pages in order, reads the text together and reviews the batch for filing. |

With Receipt, **Expenses** opens after processing. Reopen it from **Edit → Receipt details**. Tap **View page** to compare the merchant, date and amounts. Zoom in, then go back to the fields without losing your edits. Copy the spreadsheet row before you close Expenses. Changes here apply only to the copied row. Resolve conflicting numbers in the transcript before copying. A stitched receipt has a scaled, untrimmed recovery image containing the whole sequence in order.

<p>
  <img src="../design/native/build12/modes.png" width="220" alt="Tools with all five additional modes visible">
  <img src="../design/native/build12/manual.png" width="220" alt="Two pages captured, with Undo and Done available">
  <img src="../design/native/build12/receipt.png" width="220" alt="Expenses after checking the page and returning to the total">
</p>

The [simulator test](https://github.com/N3moStudio/Pagefin/actions/runs/52380370082) used generated pages and a manually entered total. The receipt screenshot shows the value retained after visiting the scan.

## Experimental camera

Apple Scanner stays selected on a fresh install. Choose **Pagefin Experimental** under **Settings → Scanner** to try the alternate camera. The switch does not change existing documents. Either camera can use the scan modes.

* The outline shows the proposed crop. A red corner needs more room. Yellow can mean the camera is waiting for steady edges. Follow the prompt if there is glare, poor light or too little contrast.
* Auto waits for several consistent measurements. Tap the shutter for a manual shot at any time between captures. If the crop is uncertain, a manual shot can keep the entire frame. The camera stays open for more pages. Tap the thumbnail to undo the last capture.
* Book mode starts with page-turn detection on in Pagefin Experimental. A page turn must interrupt the outline and produce sustained new print. If Auto waits after a page turn, tap the shutter.
* On supported hardware Pagefin tries a higher-resolution still. It must match the selected preview's page, printed content, exposure and sharpness. Otherwise the scanner keeps the verified video frame. Vision can flag a larger outer page or enlarge a crop slightly. It cannot trigger a capture by itself.

## Review and recovery

Text recognition runs on the iPhone after capture ends. Pagefin saves staged pages before OCR so interrupted drafts can be read later. It retries up to two uncertain lines during ordinary recognition and up to four for handwriting or a thorough reread. Review the original line when a word or number looks questionable. OCR can make mistakes even on a clear scan.

The reader uses more pixels on narrow receipts, with a maximum long edge of 7,680 pixels and a maximum of 8.4 megapixels. High-quality PDF export can use that extra resolution. Compression retries keep their size limits. Restoring a saved original reuses its image file and retains comments.

[Camera replay results](../scripts/replay/live/BUILD12.md) · [Test coverage and diagnostic fields](TESTING.md) · [Installation and signing](BUILD9.md#installation-and-testing)
