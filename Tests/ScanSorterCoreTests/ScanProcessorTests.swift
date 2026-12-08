#if canImport(CoreImage) && canImport(Vision)
import CoreGraphics
import ImageIO
import ScanSorterCore
import UniformTypeIdentifiers
import XCTest

final class ScanProcessorTests: XCTestCase {

    func cgImage(_ img: RGBAImage) -> CGImage {
        let data = Data(img.pixels) as CFData
        return CGImage(width: img.width, height: img.height, bitsPerComponent: 8, bitsPerPixel: 32,
                       bytesPerRow: img.width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                       provider: CGDataProvider(data: data)!, decode: nil, shouldInterpolate: false,
                       intent: .defaultIntent)!
    }

    func testAnalyzeAndExportEndToEnd() throws {
        // A "600 dpi" scan of three photos, larger than the analysis resolution.
        let photos = [
            FakePhoto(cx: 560, cy: 500, width: 840, height: 560, angleDegrees: 3, seed: 1),
            FakePhoto(cx: 1480, cy: 840, width: 560, height: 840, angleDegrees: -6, seed: 2),
            FakePhoto(cx: 1000, cy: 2100, width: 1200, height: 800, angleDegrees: 0, seed: 3),
        ]
        let scan = makeScan(width: 2000, height: 2800, background: (250, 250, 250), photos: photos)
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let scanURL = dir.appendingPathComponent("scan.png")
        let dest = CGImageDestinationCreateWithURL(scanURL as CFURL, UTType.png.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(dest, cgImage(scan), [kCGImagePropertyDPIWidth: 600, kCGImagePropertyDPIHeight: 600] as CFDictionary)
        XCTAssertTrue(CGImageDestinationFinalize(dest))

        var options = ProcessingOptions()
        options.autoOrient = false
        let analysis = try ScanProcessor.analyze(url: scanURL, options: options)
        XCTAssertEqual(analysis.photos.count, 3)
        XCTAssertNotNil(analysis.thumbnail)
        XCTAssertTrue(analysis.photos.allSatisfy { $0.thumbnail != nil })

        let requests = analysis.photos.enumerated().map { i, p in
            PhotoExportRequest(quad: p.quad, quarterTurns: i == 1 ? 1 : 0, fileName: "photo_\(i + 1).jpg")
        }
        let written = try ScanProcessor.export(scanURL: scanURL, photos: requests, to: dir, options: options)
        XCTAssertEqual(written.count, 3)

        for (i, url) in written.enumerated() {
            let src = try XCTUnwrap(CGImageSourceCreateWithURL(url as CFURL, nil))
            XCTAssertEqual(CGImageSourceGetType(src) as String?, UTType.jpeg.identifier)
            let props = try XCTUnwrap(CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any])
            let w = try XCTUnwrap(props[kCGImagePropertyPixelWidth] as? Int)
            let h = try XCTUnwrap(props[kCGImagePropertyPixelHeight] as? Int)
            var (ew, eh) = (photos[i].width, photos[i].height)
            if i == 1 { swap(&ew, &eh) } // turned a quarter
            XCTAssertEqual(Double(w), ew, accuracy: ew * 0.03 + 4, "width of photo \(i + 1)")
            XCTAssertEqual(Double(h), eh, accuracy: eh * 0.03 + 4, "height of photo \(i + 1)")
            XCTAssertEqual((props[kCGImagePropertyDPIWidth] as? NSNumber)?.intValue, 600)

            // No background left along the edges: the outermost rows/columns are photo, not white lid.
            let img = try XCTUnwrap(CGImageSourceCreateImageAtIndex(src, 0, nil))
            let edgeWhite = whiteFractionAlongEdges(img)
            XCTAssertLessThan(edgeWhite, 0.02, "background showing along the edges of photo \(i + 1)")
        }
    }

    /// Fraction of edge pixels that look like the white scanner lid (excluding the sky band).
    func whiteFractionAlongEdges(_ img: CGImage) -> Double {
        let w = img.width, h = img.height
        var px = [UInt8](repeating: 0, count: w * h * 4)
        let ctx = CGContext(data: &px, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        ctx.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
        var white = 0, total = 0
        func check(_ x: Int, _ y: Int) {
            let i = (y * w + x) * 4
            total += 1
            if px[i] > 246 && px[i + 1] > 246 && px[i + 2] > 246 { white += 1 }
        }
        for x in 0..<w { check(x, 0); check(x, h - 1) }
        for y in 0..<h { check(0, y); check(w - 1, y) }
        return Double(white) / Double(total)
    }

    func testRealPhotoOrientationIsHandledWithoutCrashing() throws {
        // Vision may find nothing in synthetic content; it must still return a sane answer.
        let scan = makeScan(width: 600, height: 400, background: (250, 250, 250), photos: [])
        let guess = OrientationDetector.detect(cgImage(scan))
        XCTAssertTrue((0..<4).contains(guess.quarterTurns))
    }
}
#endif
