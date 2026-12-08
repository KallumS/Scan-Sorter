#if canImport(CoreImage) && canImport(Vision)
import CoreGraphics
import ImageIO
import ScanSorterCore
import UniformTypeIdentifiers
import XCTest

final class FormatTests: ScanTestCase {

    // MARK: Reading

    func testCommonFormatsAreRecognised() {
        for ext in ["jpg", "JPEG", "png", "tif", "tiff", "heic", "heif", "gif", "bmp", "jp2", "webp", "pdf", "dng", "psd"] {
            XCTAssertTrue(ImageSupport.isSupported(URL(fileURLWithPath: "/x/scan.\(ext)")), ext)
        }
        for ext in ["txt", "docx", "mp4", "svg", ""] {
            XCTAssertFalse(ImageSupport.isSupported(URL(fileURLWithPath: "/x/scan.\(ext)")), ext)
        }
    }

    func testEveryReadableFormatImports() throws {
        // Write the scan in each format this Mac can write, and read the photos back out of it.
        let lossless: [UTType] = [.png, .tiff, .bmp]
        let lossy: [UTType] = [.jpeg, .heic]
        for type in lossless + lossy {
            // HEIC needs the Mac's video encoder, which virtual machines may lack: skip if it can't be made.
            let url = dir.appendingPathComponent("scan-in.\(type.preferredFilenameExtension!)")
            guard let dest = CGImageDestinationCreateWithURL(url as CFURL, type.identifier as CFString, 1, nil) else { continue }
            CGImageDestinationAddImage(dest, cgImage(scan), nil)
            guard CGImageDestinationFinalize(dest) else { print("Couldn't write \(type.identifier) here; skipped."); continue }
            let sources = ImageSupport.sources(for: url)
            XCTAssertEqual(sources.count, 1, type.identifier)
            let analysis = try ScanProcessor.analyze(source: sources[0], options: options)
            XCTAssertEqual(analysis.photos.count, 3, "photos found in a \(type.identifier) scan")
        }
    }

    func testMultiPageTIFFIsOneScanPerPage() throws {
        let second = makeScan(width: 2000, height: 2800, background: (8, 8, 8), photos: photos)
        let url = write([cgImage(scan), cgImage(second)], as: .tiff, name: "pages.tif")
        let sources = ImageSupport.sources(for: url)
        XCTAssertEqual(sources.map(\.page), [0, 1])
        XCTAssertEqual(sources[1].baseName, "pages page 2")
        XCTAssertEqual(sources[1].displayName, "pages.tif — page 2 of 2")
        for s in sources {
            let analysis = try ScanProcessor.analyze(source: s, options: options)
            XCTAssertEqual(analysis.photos.count, 3, s.displayName)
        }
        let bg = try ScanProcessor.analyze(source: sources[1], options: options).backgroundIsWhite
        XCTAssertFalse(bg, "page 2 is the black-background scan")
    }

    /// A scanner's PDF: one 600 dpi image per page.
    func makePDF(pages: Int) throws -> URL {
        let url = dir.appendingPathComponent("scans.pdf")
        let img = cgImage(scan)
        var box = CGRect(x: 0, y: 0, width: Double(img.width) * 72 / 600, height: Double(img.height) * 72 / 600)
        let ctx = try XCTUnwrap(CGContext(url as CFURL, mediaBox: &box, nil))
        for _ in 0..<pages {
            ctx.beginPDFPage(nil)
            ctx.draw(img, in: box)
            ctx.endPDFPage()
        }
        ctx.closePDF()
        return url
    }

    func testPDFPagesAreScansAtTheirOwnResolution() throws {
        let url = try makePDF(pages: 2)
        let sources = ImageSupport.sources(for: url)
        XCTAssertEqual(sources.count, 2)
        let full = try ImageSupport.loadFullImage(sources[1])
        // Rendered at the embedded image's resolution, not the page's 72 points an inch.
        XCTAssertEqual(full.image.extent.width, 2000, accuracy: 4)
        XCTAssertEqual(full.image.extent.height, 2800, accuracy: 4)
        XCTAssertEqual(full.dpi?.0 ?? 0, 600, accuracy: 2)

        let written = try exportAll(sources[1], options: options)
        try checkSizes(written)
    }

    // MARK: Writing

    func testEveryWritableFormatExports() throws {
        let url = write([cgImage(scan)], as: .png, name: "scan.png")
        let source = ImageSupport.sources(for: url)[0]
        let writable = ImageSupport.writableFormats
        // The formats every supported macOS can write.
        for f in [OutputFormat.jpeg, .heic, .png, .tiff, .jpeg2000, .gif, .bmp, .pdf] {
            XCTAssertTrue(writable.contains(f), "\(f.name) should be writable")
        }
        for format in writable {
            var o = options
            o.format = format
            let written: [URL]
            do {
                written = try exportAll(source, options: o, prefix: "as-\(format.rawValue)")
            } catch where [.heic, .avif].contains(format) {
                // These need the Mac's video encoder, which virtual machines may lack.
                print("Couldn't save \(format.name) here (\(error)); skipped.")
                continue
            }
            XCTAssertEqual(written.count, 3)
            for file in written {
                XCTAssertEqual(file.pathExtension, format.fileExtension)
                if format == .pdf {
                    let doc = try XCTUnwrap(CGPDFDocument(file as CFURL), "\(file.lastPathComponent) is a PDF")
                    XCTAssertEqual(doc.numberOfPages, 1)
                } else {
                    let src = try XCTUnwrap(CGImageSourceCreateWithURL(file as CFURL, nil))
                    XCTAssertEqual(CGImageSourceGetType(src) as String?, format.typeIdentifier, file.lastPathComponent)
                }
            }
            if format != .pdf { try checkSizes(written) }
        }
    }

    func testSixteenBitScanStaysSixteenBitInTIFFAndPNG() throws {
        let url = write([cgImage16(scan)], as: .tiff, name: "deep.tif")
        let source = ImageSupport.sources(for: url)[0]
        XCTAssertEqual(try ImageSupport.loadFullImage(source).bitsPerComponent, 16)
        for format in [OutputFormat.tiff, .png, .jpeg] {
            var o = options
            o.format = format
            let written = try exportAll(source, options: o, prefix: "deep-\(format.rawValue)")
            let depth = (try props(written[0])[kCGImagePropertyDepth] as? NSNumber)?.intValue
            XCTAssertEqual(depth, format == .jpeg ? 8 : 16, format.name)
            o.keepHighBitDepth = false
            if format != .jpeg {
                let eight = try exportAll(source, options: o, prefix: "eight-\(format.rawValue)")
                XCTAssertEqual((try props(eight[0])[kCGImagePropertyDepth] as? NSNumber)?.intValue, 8, format.name)
            }
        }
    }

    func testQualityChangesLossyFileSize() throws {
        let url = write([cgImage(scan)], as: .png, name: "scan.png")
        let source = ImageSupport.sources(for: url)[0]
        var o = options
        o.jpegQuality = 1
        let high = try exportAll(source, options: o, prefix: "high")
        o.jpegQuality = 0.7
        let low = try exportAll(source, options: o, prefix: "low")
        let size = { (u: URL) in (try? u.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0 }
        XCTAssertGreaterThan(size(high[2]), size(low[2]))
    }
}
#endif
