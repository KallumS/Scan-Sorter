# Scan Sorter

A macOS app (Apple Silicon, macOS 13 or later) for digitising family photos in batches.
Scan several prints at once, drop the scans in, and Scan Sorter:

1. **finds each photo** on the scan (white or black background),
2. **straightens** photos that were placed at an angle,
3. **turns each one the right way up** (using faces, people and text),
4. **saves each photo as its own high-quality JPEG**, at the scan's full resolution and DPI.

Everything runs on your Mac. No photos leave it.

## Install

### Option A: download the build
Every push builds the app on GitHub Actions. Open the repository's **Actions** tab, pick the latest
green run of *Build and test*, and download **ScanSorter-app** at the bottom. Unzip it and move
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

1. **Add scans**: drag image files or whole folders onto the window, or press ⌘O.
   JPEG, TIFF, PNG and HEIC all work. Detection starts straight away.
2. **Review**: each scan shows its photos outlined and numbered, with the cropped results underneath.
   Anything worth a look is marked orange in the list. Press ⇧⌘R to jump to the next one.
   - Rotate a photo with the buttons under it, or select it and press ⌘[ / ⌘].
     With no photo selected, ⌘[ / ⌘] turns every photo on the scan.
   - Untick **Save** to skip a photo, or delete a wrong detection with the bin.
   - Missed a photo? Drag a box around it on the scan.
3. **Export**: choose an output folder, then click **Export All** (⌘E).
   Files are named after the scan: `Scan 12_01.jpg`, `Scan 12_02.jpg`, …
   (a scan with only one photo keeps the scan's name). Existing files with the same name are replaced.

### Settings (⌘,)
| Setting | What it does |
|---|---|
| Background | Automatic, or force White / Black if detection guesses wrong. |
| Sensitivity | Raise if bright skies or white print borders get cut off; lower if dust or lid marks become "photos". |
| Smallest photo | Ignore anything smaller than this. |
| Edge trim | Shaves a little off each edge so no background shows. |
| Turn photos the right way up | Automatic orientation. Off keeps photos as scanned. |
| Straighten | Levels tilted photos. Off crops a straight box around them instead. |
| JPEG quality | 95% by default: visually lossless, and much smaller files than 100%. |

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

Cropping uses Core Image on the **full-resolution** original: a pure crop when the photo is level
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
corner, dust, white-bordered prints) and check what's detected, then run a full analyse-and-export
round trip.

## License

GPL-3.0. See [LICENSE](LICENSE).
