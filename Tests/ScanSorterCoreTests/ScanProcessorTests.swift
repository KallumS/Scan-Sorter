#if canImport(CoreImage) && canImport(Vision)
import CoreGraphics
import ImageIO
import ScanSorterCore
import UniformTypeIdentifiers
import XCTest

func cgImage(_ img: RGBAImage) -> CGImage {
    let data = Data(img.pixels) as CFData
    return CGImage(width: img.width, height: img.height, bitsPerComponent: 8, bitsPerPixel: 32,
                   bytesPerRow: img.width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                   bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                   provider: CGDataProvider(data: data)!, decode: nil, shouldInterpolate: false,
                   intent: .defaultIntent)!
}

/// The same scan as a 16-bit image (each 8-bit value spread over 16 bits).
func cgImage16(_ img: RGBAImage) -> CGImage {
    var px = [UInt16](repeating: 0, count: img.width * img.height * 4)
    for i in 0..<px.count { px[i] = UInt16(img.pixels[i]) * 257 }
    let data = px.withUnsafeBytes { Data($0) } as CFData
    return CGImage(width: img.width, height: img.height, bitsPerComponent: 16, bitsPerPixel: 64,
                   bytesPerRow: img.width * 8, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                   bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue | CGBitmapInfo.byteOrder16Little.rawValue),
                   provider: CGDataProvider(data: data)!, decode: nil, shouldInterpolate: false,
                   intent: .defaultIntent)!
}

class ScanTestCase: XCTestCase {
    var dir: URL!

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: dir)
    }

    /// A "600 dpi" scan of three photos, larger than the analysis resolution.
    let photos = [
        FakePhoto(cx: 560, cy: 500, width: 840, height: 560, angleDegrees: 3, seed: 1),
        FakePhoto(cx: 1480, cy: 840, width: 560, height: 840, angleDegrees: -6, seed: 2),
        FakePhoto(cx: 1000, cy: 2100, width: 1200, height: 800, angleDegrees: 0, seed: 3),
    ]

    lazy var scan = makeScan(width: 2000, height: 2800, background: (250, 250, 250), photos: photos)

    func write(_ images: [CGImage], as type: UTType, name: String, dpi: Int = 600) -> URL {
        let url = dir.appendingPathComponent(name)
        let dest = CGImageDestinationCreateWithURL(url as CFURL, type.identifier as CFString, images.count, nil)!
        for img in images {
            CGImageDestinationAddImage(dest, img, [kCGImagePropertyDPIWidth: dpi, kCGImagePropertyDPIHeight: dpi] as CFDictionary)
        }
        XCTAssertTrue(CGImageDestinationFinalize(dest))
        return url
    }

    var options: ProcessingOptions {
        var o = ProcessingOptions()
        o.autoOrient = false
        return o
    }

    func exportAll(_ source: ScanSource, options: ProcessingOptions, prefix: String = "photo") throws -> [URL] {
        let analysis = try ScanProcessor.analyze(source: source, options: options)
        XCTAssertEqual(analysis.photos.count, 3, "photos found on \(source.displayName)")
        let requests = analysis.photos.enumerated().map { i, p in
            PhotoExportRequest(quad: p.quad, quarterTurns: i == 1 ? 1 : 0, baseName: "\(prefix)_\(i + 1)")
        }
        return try ScanProcessor.export(source: source, photos: requests, to: dir, options: options)
    }

    func props(_ url: URL) throws -> [CFString: Any] {
        let src = try XCTUnwrap(CGImageSourceCreateWithURL(url as CFURL, nil))
        return try XCTUnwrap(CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any])
    }

    func checkSizes(_ urls: [URL], file: StaticString = #filePath, line: UInt = #line) throws {
        XCTAssertEqual(urls.count, 3, file: file, line: line)
        for (i, url) in urls.enumerated() {
            let p = try props(url)
            let w = try XCTUnwrap(p[kCGImagePropertyPixelWidth] as? Int, file: file, line: line)
            let h = try XCTUnwrap(p[kCGImagePropertyPixelHeight] as? Int, file: file, line: line)
            var (ew, eh) = (photos[i].width, photos[i].height)
            if i == 1 { swap(&ew, &eh) } // turned a quarter
            XCTAssertEqual(Double(w), ew, accuracy: ew * 0.03 + 4, "width of \(url.lastPathComponent)", file: file, line: line)
            XCTAssertEqual(Double(h), eh, accuracy: eh * 0.03 + 4, "height of \(url.lastPathComponent)", file: file, line: line)
        }
    }
}

final class ScanProcessorTests: ScanTestCase {

    func testAnalyzeAndExportEndToEnd() throws {
        let url = write([cgImage(scan)], as: .png, name: "scan.png")
        let source = try XCTUnwrap(ImageSupport.sources(for: url).first)
        let analysis = try ScanProcessor.analyze(source: source, options: options)
        XCTAssertNotNil(analysis.thumbnail)
        XCTAssertTrue(analysis.photos.allSatisfy { $0.thumbnail != nil })

        let written = try exportAll(source, options: options)
        XCTAssertEqual(written.map(\.lastPathComponent), ["photo_1.jpg", "photo_2.jpg", "photo_3.jpg"])
        try checkSizes(written)
        for url in written {
            let src = try XCTUnwrap(CGImageSourceCreateWithURL(url as CFURL, nil))
            XCTAssertEqual(CGImageSourceGetType(src) as String?, UTType.jpeg.identifier)
            XCTAssertEqual((try props(url)[kCGImagePropertyDPIWidth] as? NSNumber)?.intValue, 600)
            // No background left along the edges: the outermost rows and columns are photo, not lid.
            let img = try XCTUnwrap(CGImageSourceCreateImageAtIndex(src, 0, nil))
            XCTAssertLessThan(whiteFractionAlongEdges(img), 0.02, "background along the edges of \(url.lastPathComponent)")
        }
    }

    /// Fraction of edge pixels that look like the white scanner lid (the sky band is darker).
    func whiteFractionAlongEdges(_ img: CGImage) -> Double {
        let w = img.width, h = img.height
        var px = [UInt8](repeating: 0, count: w * h * 4)
        px.withUnsafeMutableBytes { buf in
            let ctx = CGContext(data: buf.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
            ctx.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
        }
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

    func testOrientationOnBlankImageIsSane() {
        let blank = makeScan(width: 600, height: 400, background: (250, 250, 250), photos: [])
        let guess = OrientationDetector.detect(cgImage(blank))
        XCTAssertTrue((0..<4).contains(guess.quarterTurns))
    }

    func testOldOrBrokenSettingsFallBackToDefaults() throws {
        let json = #"{"detection": {"sensitivity": 7, "background": "purple"}, "format": "nonsense", "jpegQuality": 0.9}"#
        let o = try JSONDecoder().decode(ProcessingOptions.self, from: Data(json.utf8))
        XCTAssertEqual(o.detection.sensitivity, 1)          // clamped
        XCTAssertEqual(o.detection.background, .auto)       // unknown -> default
        XCTAssertEqual(o.detection.minimumPhotoSize, DetectionSettings().minimumPhotoSize)
        XCTAssertEqual(o.format, .jpeg)                     // unknown -> default
        XCTAssertEqual(o.jpegQuality, 0.9)
        XCTAssertTrue(o.autoOrient)                         // missing -> default
        let round = try JSONDecoder().decode(ProcessingOptions.self, from: JSONEncoder().encode(o))
        XCTAssertEqual(round, o)
    }
}
#endif
