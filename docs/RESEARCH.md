# Scanner benchmarks

[Follow-up tests on 117 new videos](../scripts/replay/FIELD_TESTS.md) found poor coverage on cards, passports and posters. With camera motion checks the original page test passed at all four starting points. The results below give the earlier baseline.

[Automated scanner replay and results](../scripts/replay/README.md) covers 24,889 labeled frames and 240 synthetic controls. The app retains Apple’s camera. The offline color prototype passed 149/150 first crops and skipped one. After tuning corner tracking on the remaining clip, [the repeated test](../scripts/replay/results/tracked.csv) passed all 150. Starting halfway through the same clips yielded 140 good captures and ten skips. All three runs had zero first captures below 90% page overlap. These are internal replay results on the same scenes.

The table records capabilities described by the publishers. It is a feature survey, with no hands-on comparison of scan accuracy, paid tiers or subscription prices.

| Product | What matters for Pagefin | Decision |
| --- | --- | --- |
| Apple Notes, Files and Preview | Automatic capture, corner correction, signing and PDF editing already handle common scans. [Notes and Files](https://support.apple.com/en-gb/108963) · [Preview](https://support.apple.com/guide/iphone/scan-text-and-documents-iphd81075862/ios) | Put the value in recovering a bad page, finding text later and handing off the right type of file. |
| Adobe Scan | Capture presets for IDs and books plus multi-file editing, compression and additional formats. [Scan modes](https://www.adobe.com/devnet-docs/adobescan/ios/en/scan.html) · [Release notes](https://www.adobe.com/devnet-docs/adobescan/ios/en/releasenotes.html) · [Premium tools](https://www.adobe.com/devnet-docs/adobescan/ios/en/managingsubscriptions.html) | Start with general documents. Add modes only when they change the output or handling. |
| Scanner Pro | Searchable text and saved sequences of filing and sharing actions. [Product](https://readdle.com/scannerpro) · [Workflows](https://support.readdle.com/scannerpro/tips-tricks/workflows) | Prove OCR and export as standalone steps before adding saved sequences. |
| Genius Scan | Batch capture, correction, tags, text layers and archival options. [Scanning and search](https://thegrizzlylabs.com/genius-scan) · [Feature comparison](https://thegrizzlylabs.com/genius-scan/pricing) | Require reliable batch recovery and indexing. Treat archival conformance as a separate validation project. |
| SwiftScan | Document capture, QR and barcode reading, cloud destinations and delivery. [Features](https://swiftscan.app/en/features.html) | Use the iPhone share sheet and Files providers before building cloud-specific connections. |
| CamScanner | OCR and conversion to Word and Excel. [Publisher listing](https://apps.apple.com/gb/app/camscanner-pdf-scanner-app/id388627783) | Test DOCX editability now. Tables need a dedicated correction step before spreadsheet export. |
| iScanner | Converting text, filling forms, signing and language tools. [Publisher listing](https://apps.apple.com/us/app/iscanner-pdf-document-scanner/id1040093707) | Keep the first workflow offline. Investigate document questions and translation separately with explicit data boundaries. |

## Why this sequence

A page that looks clean can still contain a wrong account number, an unsearchable image or an attachment too large to send. The first comparison should use the same two-page document in each scanner. Record the number of steps, whether an individual page can be replaced, whether copied text matches, whether the exported PDF works in a different reader and whether the Word file contains real paragraphs. Use the same lighting, iPhone and connection state. Report uncertainty and failures before claiming an advantage.
