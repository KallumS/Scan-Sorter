# Scan Sorter

A macOS app (Apple Silicon, macOS 13 or later) for digitising family photos in batches.
Scan several prints at once, drop the scans in, and Scan Sorter:

1. **finds each photo** on the scan (white or black background),
2. **straightens** photos that were placed at an angle,
3. **turns each one the right way up** (using faces, people and text),
4. **saves each photo as a file of its own** — high-quality JPEG by default, or HEIC, PNG,
   TIFF, JPEG 2000, WebP, AVIF, GIF, BMP or PDF — at the scan's full resolution and DPI.

Everything runs on your Mac. No photos leave it.

It reads anything macOS can open: JPEG, TIFF, PNG, HEIC, WebP, AVIF, JPEG 2000, GIF, BMP,
PSD, camera RAW and PDF. **Each page of a PDF or multi-page TIFF is a scan of its own**, and a
PDF page is read at the resolution it was scanned at.

The window is in the same house style as Good Idea and its sister apps: always dark, grey
buttons lettered in ink, yellow only for what is chosen, and Apple's guidelines for text size,
contrast and wording (see `docs/COLOUR.md` and `docs/decisions/`).

## Install

### Option A: download the build
Every push builds the app on GitHub Actions. Open the repository's **Actions** tab, pick the latest
green run of *Build and test*, and download **ScanSorter-app-macos-15-intel** (or **ScanSorter-app-macos-15** if that job ran) at the bottom. Both are the Apple Silicon app. Unzip it and move
`Scan Sorter.app` to Applications.

The app isn't notarised, so the first time macOS will refuse to open it. Either right-click it and
choose **Open**, or run:

```bash
xattr -dr com.apple.quarantine "/Applications/Scan Sorter.app"
```

### Option B: build it yourself
You need the Xcode Command Line Tools (`xcode-select --install`) or Xcode.

```bash
git clone https://github.com/KallumS/Scan-Sorter.git
```

```bash
cd Scan-Sorter && ./scripts/build-app.sh
```

```bash
open "build/Scan Sorter.app"
```

You can also open `Package.swift` in Xcode and press Run.

## Using it

1. **Add scans**: drag images, PDFs or whole folders onto the window, or click **Add Scans…** (⌘O).
   Scan Sorter starts finding photos straight away.
2. **Check**: each scan shows its photos outlined and numbered, with the photos as they will be
   saved underneath. Anything worth a look is marked with a red triangle; click **to check** at
   the top, or press ⇧⌘R, to go to the next one.
   - Turn a photo with the buttons under it, or select it and press ⌘[ or ⌘].
     With no photo selected, ⌘[ and ⌘] turn every photo on the scan.
   - Untick **Save** to leave a photo out, or remove a wrong one with the bin. **Undo** (⌘Z) puts it back.
   - Missed a photo? Drag across it on the scan.
3. **Export**: click **Choose Folder…**, then **Export All Photos** (⌘E).
   Files are named after the scan: `Scan 12_01.jpg`, `Scan 12_02.jpg`, …
   (a scan with only one photo keeps the scan's name; a PDF's pages give `Album page 3_01.jpg`).
   If photos of the same names are already there, Scan Sorter asks: **Keep Both** (the new ones get a number), **Replace** or **Cancel**.

**View → Text Size** makes everything bigger, up to 200% (⌘= and ⌘-, ⌘0 for 100%).

### Settings (⌘,)
| Setting | What it does |
|---|---|
| Background | Automatic, or White or Black if it guesses wrong. |
| Sensitivity | Raise it if bright skies or white borders get cut off; lower it if dust or lid marks are taken for photos. |
| Smallest photo | Anything smaller is ignored. |
| Edge trim | Shaves a little off each edge so no background shows. |
| Turn Photos the Right Way Up | Automatic turning. Off keeps photos as scanned. |
| Straighten Tilted Photos | Levels tilted photos. Off cuts a straight box around them. |
| Format | JPEG, HEIC, PNG, TIFF, JPEG 2000, WebP, AVIF, GIF, BMP or PDF (WebP and AVIF where your Mac can write them). |
| Quality | For JPEG, HEIC, JPEG 2000, WebP and AVIF. 95% looks the same as the scan, in a much smaller file. |
| Keep 16-Bit Colour | A 48-bit scan keeps all its tones in PNG and TIFF. |

For keeping, **TIFF** (lossless, 16-bit) is the archival choice; **JPEG at 95%** is the one
that opens everywhere.

## Scanning tips

- **Scan at 600 dpi** for standard prints (300 dpi is fine for large prints; 1200 dpi for small or slide-sized ones).
  Save as TIFF or maximum-quality JPEG.
- **Leave a gap of at least 5 mm between photos.** Photos that touch are found as one.
  They can touch the edge of the glass.
- **Use a black background for prints with white borders.** On a white lid the border blends in
  and gets trimmed off. Put a sheet of black card over the photos before closing the lid.
- Clean the glass: big specks of dust are ignored, but hairs crossing a gap can join two photos.

## How it works

Detection (`Sources/ScanSorterCore/PhotoDetector.swift`) is plain Swift with no dependencies:

1. The scan is reduced to 1500 px and lightly blurred.
2. The background colour is estimated from the outer band of the scan.
3. Pixels that differ from the background, or sit on a strong edge, are marked as photo.
4. Gaps in outlines are closed and enclosed areas filled, then thin lines and specks are removed.
5. Each remaining blob is fitted with a minimum-area rotated rectangle (convex hull + rotating calipers).

Cropping uses Core Image on the **full-resolution** original (a PDF page is rendered at the
resolution of the image on it): a pure crop when the photo is level
(no resampling), otherwise a perspective correction from the four corners.

Orientation (`OrientationDetector.swift`) uses Apple's Vision framework: each photo is checked in
all four orientations for upright faces, then upright people (head above hips), then readable text.
If none are found the photo is left as scanned and flagged so you can check it.

## Development

```bash
swift build
```

```bash
swift test -c release
```

Tests paint synthetic scans (tilted photos, white and black backgrounds, bright skies, photos in the
corner, dust, white-bordered prints) and check what's detected; round-trip scans through every
format in and out (multi-page TIFF, PDF, 16-bit); and hold the house colours and wording rules.
`CLAUDE.md` describes the code and the rules for new code.

There is no Swift in the Linux container Claude works in, so CI (GitHub Actions on macOS) compiles
and tests every push. `tools/prototype/` holds the detector in Python, where it was worked out.

## The project's notes

| | |
|---|---|
| `CLAUDE.md` | How the code is laid out, the rules for new code, how to test, what has been learned. |
| `docs/HANDOVER.md` | The prompt to start a fresh Claude session with. |
| `docs/decisions/` | Why things are the way they are. |
| `docs/sessions/` | What happened in each session, with the chat itself. |
| `docs/COLOUR.md` | The colour scheme and where each colour goes. |

## License

GPL-3.0. See [LICENSE](LICENSE).
