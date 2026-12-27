# Can Pagefin replace my everyday scanner?

[Build 9](BUILD9.md) adds page markup and redaction, bulk filing, text actions, receipt summaries and optional backup. Apple Scanner remains the default.

This comparison uses the developers’ published feature descriptions and the Pagefin source. It does not establish comparative camera or OCR accuracy. Pagefin stays free, works without an account and excludes hosted review links and subscription plans.

## What works today

| Task | Build 9 | Where to look |
| --- | --- | --- |
| Capture a stack | Scan from any tab, Apple or experimental camera, automatic and manual shutter, retake and reorder | [Camera](../Pagefin/Camera.swift), [Review](../Pagefin/Editor.swift) |
| Find text | OCR after finishing capture, searchable PDF, library text search, uncertainty flags, corrections and recognition retry | [Recognition](../Pagefin/Recognition.swift), [Transcript](../Pagefin/Transcript.swift) |
| Check the batch | Review image quality, similar pages and printed page numbers. Warnings can miss a problem. | [Processing](../Pagefin/Processing.swift), [Checks](../Pagefin/Core/Analysis.swift) |
| Fix and sign | Adjust corners with an offset magnifier, reduce noise, apply filters, straighten curved book pages and draw a signature | [Page editing](../Pagefin/ImageCleanup.swift), [Editor](../Pagefin/Editor.swift) |
| Scan special items | ID front and back on one sheet, passport layout, QR from camera or photo | [Scan modes](../Pagefin/ScanModes.swift) |
| File and protect | Folders, name suggestions, library access locks and password-protected PDF export. Library locks control access inside the app. Regular Share sends a copy without a PDF password. | [Library](../Pagefin/Library.swift), [Export](../Pagefin/Export.swift) |
| Send and print | System share sheet, Files providers, printing and PDF review copies with local comments | [Export](../Pagefin/Export.swift), [User guide](../README.md#free-document-tools) |
| Convert | Size-limited PDF, searchable PDF, JPEG, PNG, TXT, editable paragraphs in DOCX and reviewed tables in XLSX. Office-to-PDF support has layout limitations. | [Tools](../README.md#choosing-a-tool), [Converter](../Pagefin/DocumentConverter.swift) |
| Repeat an export | Favorite format, folder or share sheet, filename patterns, PDF size cap and optional OCR rules | [Filing](../Pagefin/Favorites.swift), [Guide](../README.md#faster-filing-in-build-8) |
| Launch quickly | Widgets on the Home and Lock Screens, foreground Shortcuts and a long press on Scan | [Widgets](../PagefinWidgets/PagefinWidgets.swift), [Shortcuts](../Pagefin/ScanShortcuts.swift) |
| Reuse a mark | Biometric keychain signatures, custom text, colors and dated stamps | [Signature storage](../Pagefin/SignatureVault.swift), [Stamps](../Pagefin/Stamp.swift) |
| Edit a copy | Merge, split, mark up, watermark, number, redact or fill PDFKit-compatible forms | [Markup](../Pagefin/Markup.swift), [Organizer](../Pagefin/Organizer.swift) |
| Triage a library | Tag, find duplicate image sets, inspect space used, restore deleted scans and export selections by batch | [Organizer](../Pagefin/Organizer.swift) |
| Read difficult text | Override OCR language for one retry or turn off spelling correction. Review suggested receipt amounts, including tip, and check uncertain numbers. | [Transcript](../Pagefin/Transcript.swift), [Page details](../Pagefin/Insights.swift) |
| Share into Pagefin | Send images or PDFs from the share sheet and confirm import when opening Pagefin | [Share extension](../PagefinShare/ShareController.swift) |
| Recover a scan | Opt in to versioned snapshots in a chosen folder. Open scans, drafts, protected items and private originals stay local. | [Backup and sync](BUILD9.md#optional-backup-and-sync) |

## What would save the most time next?

[QuickScan](https://www.quickscanapp.com/) describes automation, saved export destinations, widgets, signatures and stamps. Pagefin’s first implementation relies on Files providers. A favorite exports all pages without a PDF password. An explicit page range or password still needs the regular Export flow. The next useful checks are repeated use with a provider offline, folder access after relaunch, and changing biometric enrollment.

[CamScanner](https://apps.apple.com/us/app/camscanner-pdf-scanner-app/id388627783) lists document conversion, cloud delivery and printing. The most important remaining comparisons are Office layout and rendering on actual printers. The [Office fallback](../Pagefin/OfficeLayout.swift) can retain sheet and slide boundaries and sparse columns. It cannot reproduce charts or embedded images. Verify delivery through the installed provider before discarding a source document.

## The camera decision

Keep Apple as the default while developing the alternative. The [build 9 replays](../scripts/replay/live/BUILD9.md) test ID cards, pale desks, paper and unrelated footage. Automatic capture still misses pages, particularly on busy or low-contrast surfaces. A high overall percentage can hide those failures.

For a future default change, compare both scanners on the same pages and device. Count lost text, accidental photos, missed pages, duplicated pages, time until a stable capture, manual corrections and wrong OCR on names, totals and dates. Include low contrast, receipts, colored footers, books, glossy cards, poor light, busy desks and scenes with no document. The simulator covers app behavior. Only the device can validate the camera and user experience side by side.
