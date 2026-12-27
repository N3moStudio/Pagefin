# Can Pagefin replace my everyday scanner?

Build 7 covers a multipage scan from capture through sharing. Apple Scanner remains the default. A user who regularly files documents in several places would still spend extra time naming, routing and exporting them in Pagefin.

This comparison uses the developers’ published feature descriptions and the Pagefin source. It does not establish comparative camera or OCR accuracy. Pagefin stays free, works without an account and excludes hosted review links and subscription plans.

## What works today

| Task | Build 7 | Where to look |
| --- | --- | --- |
| Capture a stack | Scan from any tab, Apple or experimental camera, automatic and manual shutter, retake and reorder | [Camera](../Pagefin/Camera.swift), [Review](../Pagefin/Editor.swift) |
| Find text | OCR after finishing capture, searchable PDF, library text search, uncertainty flags, corrections and recognition retry | [Recognition](../Pagefin/Recognition.swift), [Transcript](../Pagefin/Transcript.swift) |
| Check the batch | Review image quality, similar pages and printed page numbers. Warnings can miss a problem. | [Processing](../Pagefin/Processing.swift), [Checks](../Pagefin/Core/Analysis.swift) |
| Fix and sign | Adjust corners with an offset magnifier, reduce noise, apply filters, straighten curved book pages and draw a signature | [Page editing](../Pagefin/ImageCleanup.swift), [Editor](../Pagefin/Editor.swift) |
| Scan special items | ID front and back on one sheet, passport layout, QR from camera or photo | [Scan modes](../Pagefin/ScanModes.swift) |
| File and protect | Folders, name suggestions, library access locks and password-protected PDF export. Library locks control access inside the app. Regular Share sends a copy without a PDF password. | [Library](../Pagefin/Library.swift), [Export](../Pagefin/Export.swift) |
| Send and print | System share sheet, Files providers, printing and PDF review copies with local comments | [Export](../Pagefin/Export.swift), [User guide](../README.md#free-document-tools) |
| Convert | Size-limited PDF, searchable PDF, JPEG, PNG, TXT, editable paragraphs in DOCX and reviewed tables in XLSX. Office-to-PDF support has layout limitations. | [Tools](../README.md#choosing-a-tool), [Converter](../Pagefin/DocumentConverter.swift) |

## What would save the most time next?

QuickScan describes saved export destinations, automatic filing based on scanned text, Shortcuts, widgets, protected signatures and stamps. [QuickScan feature guide](https://www.quickscanapp.com/)

1. **Export favorites.** Save a preset named Receipts with searchable PDF, a date and merchant filename, a size limit and a chosen Files folder. Test that a second scan reuses those choices, resolves filename collisions and keeps the draft if the destination is unavailable.
2. **Shortcuts and widgets.** Launch a favorite from the Lock Screen or Shortcuts, scan multiple pages and use Done once. Cancellation must leave the destination untouched. The default Scan button should stay simple.
3. **Optional filing rules.** Preview a destination suggested by OCR. Let the user correct it. Ambiguous cases stay in Review. Never send a document to a remote service without a destination and permission chosen by the user.
4. **Reusable signatures and stamps.** Let users explicitly save a signature, require device authentication before reuse, and delete it. Keep one-off signing available. Add reusable Paid and Received stamps.

CamScanner advertises ID and passport layouts, QR capture, document conversion, signing, folders, filters, cloud delivery and printing. It also lists online shared review. [CamScanner iPhone listing](https://apps.apple.com/us/app/camscanner-pdf-scanner-app/id388627783)

5. **Document fidelity and delivery.** Test text, tables, images, charts and page breaks separately when converting Office files. Provide a preview and warn before flattening. Verify output through actual installed destinations, including Files providers and printers, on an iPhone.

## The camera decision

Keep Apple as the default while developing the alternative. The [build 7 tests](../scripts/replay/live/README.md) show skips on pale desks and ID cards, plus two bad static crops. A high overall percentage can hide those failures.

For a future default change, compare both scanners on the same pages and device. Count lost text, accidental photos, missed pages, duplicated pages, time until a stable capture, manual corrections and wrong OCR on names, totals and dates. Include low contrast, receipts, colored footers, books, glossy cards, poor light, busy desks and scenes with no document. The simulator covers app behavior. Only the device can validate the camera and user experience side by side.
