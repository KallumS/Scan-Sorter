# 0002. Every popular format in and out

Taken 2026-12-08. Stands.

## Context

The user asked for import and export of all the popular formats. The first
version read the image types macOS knows by extension and wrote JPEG only.
Scanners save JPEG, TIFF (often multi-page, sometimes 48-bit), PNG, PDF
(multi-page, one image a page) and, from phones, HEIC.

## Decision

**In**: everything ImageIO reads on the Mac it runs on (JPEG, PNG, TIFF,
HEIC/HEIF, WebP, AVIF, JPEG 2000, GIF, BMP, PSD, OpenEXR, camera RAW and DNG),
plus PDF.

- **Each page is a scan**: a multi-page TIFF or a PDF becomes one entry per
  page ("Album.pdf — page 3 of 10"), and its photos are named
  "Album page 3_01" and so on.
- **A PDF page is rendered at the resolution of the image on it**: the
  largest image XObject's pixels over the page's points, between 150 and
  1200 dpi (300 if the page has no image). A scanner's PDF loses nothing.
- EXIF orientation is applied; the file's colour profile and DPI are kept.

**Out**, chosen in Settings, one row of buttons:

| | |
| --- | --- |
| JPEG | the default, quality 95% |
| HEIC | half the size of JPEG |
| PNG | lossless, 16-bit |
| TIFF | lossless (LZW), 16-bit: the archival choice |
| JPEG 2000 | |
| WebP, AVIF | offered only where the Mac can write them (ImageIO's list is asked at run time) |
| GIF | 256 colours; said so in its hint |
| BMP | uncompressed |
| PDF | one photo per document, the page the photo's printed size at its scanned DPI |

- **16 bits a channel** from a 48-bit scan are kept in PNG and TIFF (Keep
  16-Bit Colour, on by default); other formats are 8-bit.
- The quality slider applies to the lossy formats and is disabled, with a
  sentence saying why, for the others.
- A photo is never written over its own scan: a name that would is given
  " (2)".

## Consequences

- `ScanSource` (a file and a page) replaced the URL everywhere a scan is
  named.
- Tests: each writable format is exported and read back (type, size), a
  multi-page TIFF gives a scan per page, a PDF page renders at 600 dpi and its
  photos come out the right size, 16-bit stays 16-bit in TIFF and PNG and
  becomes 8 in JPEG, quality changes a JPEG's size. HEIC and AVIF need the
  Mac's video encoder, which CI's virtual machines may lack, so a failure to
  write them there is reported and skipped, not failed.
- Not done: writing several photos into one multi-page PDF or TIFF (each photo
  is its own file); keeping a scan's EXIF and IPTC metadata beyond DPI and
  colour profile.
