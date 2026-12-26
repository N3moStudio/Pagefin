<p align="center"><img src="design/icons/Crease.png" alt="Pagefin, a folded white P on graphite" width="104"></p>

<h1 align="center">Pagefin</h1>

<p align="center">An iPhone PDF scanner by N3moStudio</p>

**Planning stage.** Pagefin will turn paper, photos and existing PDFs into documents you can search, edit and share. The first release should work without an account or a connection.

## What should feel easy

Imagine submitting a two-page rental agreement from a desk at the end of an appointment.

1. Tap **Scan**. Capture both pages in a single session.
2. Pagefin flags a blurry second page. Replace just that page before leaving.
3. Open **Text**, find the booking reference, correct one character and copy it.
4. Choose **Searchable PDF** to keep the page appearance or **Word** for editable paragraphs. See the final size before sharing.
5. Save to Files or choose a compatible app in the iPhone share sheet. Find the agreement again by searching for the booking reference.

## Design decisions

- **iPhone only.** Native SwiftUI with Liquid Glass for controls. Keep the page surface opaque, sharp and color accurate.
- **Crease is the app icon.** [Editable vector](design/icons/Crease.svg) · [1024 × 1024 PNG](design/icons/Crease.png). Keep the white and slate paper folds on graphite. Let iOS mask the square corners.
- **Privacy by default.** Plan for local document storage and text recognition. Any later cloud service requires a deliberate choice.

This repository holds product and design work. There is no installable build yet.
