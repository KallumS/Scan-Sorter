#if canImport(CoreImage) && canImport(ImageIO)
import Foundation
import CoreGraphics
import CoreImage
import ImageIO
import UniformTypeIdentifiers

public enum ScanSorterError: LocalizedError {
    case cannotRead(URL)
    case cannotRender
    case cannotWrite(URL)
    case formatUnavailable(OutputFormat)

    public var errorDescription: String? {
        switch self {
        case .cannotRead(let url):
            return "Couldn’t read “\(url.lastPathComponent)”. Check that it’s an image or PDF, then add it again."
        case .cannotRender:
            return "Couldn’t make the photo. Try Detect Again, or draw the photo’s box by hand."
        case .cannotWrite(let url):
            return "Couldn’t save “\(url.lastPathComponent)”. Check there’s space and that you can write to the folder, or choose another folder."
        case .formatUnavailable(let f):
            return "This Mac can’t save \(f.name) files. Choose another format in Settings."
        }
    }
}

/// Clockwise quarter turns (0...3) as an EXIF orientation: the orientation that displays
/// an image rotated that many times clockwise.
public func exifOrientation(clockwiseQuarterTurns k: Int) -> CGImagePropertyOrientation {
    switch ((k % 4) + 4) % 4 {
    case 1: return .right
    case 2: return .down
    case 3: return .left
    default: return .up
    }
}

/// A scan at full resolution, ready to cut photos from.
public struct FullImage {
    public var image: CIImage
    public var dpi: (Double, Double)?
    /// 8, or 16 for a 48-bit scan.
    public var bitsPerComponent: Int
    public var colorSpace: CGColorSpace
}

public enum ImageSupport {
    /// Shared, thread-safe Core Image context.
    public static let context = CIContext(options: [.cacheIntermediates: false])

    // MARK: - Reading

    /// Every type ImageIO can read on this Mac (JPEG, PNG, TIFF, HEIC, WebP, AVIF, JPEG 2000,
    /// GIF, BMP, PSD, OpenEXR, camera RAW, ...), plus PDF.
    public static let readableTypes: [UTType] = {
        let ids = (CGImageSourceCopyTypeIdentifiers() as? [String]) ?? []
        return ids.compactMap { UTType($0) } + [.pdf]
    }()

    public static func isSupported(_ url: URL) -> Bool {
        guard let type = UTType(filenameExtension: url.pathExtension.lowercased()) else { return false }
        if type.conforms(to: .pdf) { return true }
        return readableTypes.contains { type == $0 || type.conforms(to: $0) } && type.conforms(to: .image)
    }

    static func isPDF(_ url: URL) -> Bool {
        UTType(filenameExtension: url.pathExtension.lowercased())?.conforms(to: .pdf) ?? false
    }

    static func isTIFF(_ url: URL) -> Bool {
        UTType(filenameExtension: url.pathExtension.lowercased())?.conforms(to: .tiff) ?? false
    }

    /// One source per scan in the file: each page of a PDF or multi-page TIFF, else just the file.
    public static func sources(for url: URL) -> [ScanSource] {
        var count = 1
        if isPDF(url) {
            count = CGPDFDocument(url as CFURL)?.numberOfPages ?? 1
        } else if isTIFF(url), let src = CGImageSourceCreateWithURL(url as CFURL, nil) {
            count = max(1, CGImageSourceGetCount(src))
        }
        return (0..<count).map { ScanSource(url: url, page: $0, pageCount: count) }
    }

    /// Downscaled, orientation-corrected version of the scan (never upscaled).
    public static func loadPreview(_ source: ScanSource, maxPixelSize: Int) throws -> CGImage {
        if isPDF(source.url) {
            let page = try pdfPage(source)
            let box = pageSize(page)
            let scale = min(pdfNativeScale(page), CGFloat(maxPixelSize) / max(box.width, box.height))
            guard let img = renderPDF(page, scale: scale) else { throw ScanSorterError.cannotRead(source.url) }
            return img
        }
        guard let src = CGImageSourceCreateWithURL(source.url as CFURL, nil) else { throw ScanSorterError.cannotRead(source.url) }
        let opts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
            kCGImageSourceShouldCacheImmediately: true,
        ]
        guard let img = CGImageSourceCreateThumbnailAtIndex(src, source.page, opts as CFDictionary) else {
            throw ScanSorterError.cannotRead(source.url)
        }
        return img
    }

    /// The scan at full resolution with its orientation applied.
    public static func loadFullImage(_ source: ScanSource) throws -> FullImage {
        let sRGB = CGColorSpace(name: CGColorSpace.sRGB)!
        if isPDF(source.url) {
            let page = try pdfPage(source)
            let scale = pdfNativeScale(page)
            guard let cg = renderPDF(page, scale: scale) else { throw ScanSorterError.cannotRead(source.url) }
            let dpi = Double(scale * 72)
            return FullImage(image: CIImage(cgImage: cg), dpi: (dpi, dpi), bitsPerComponent: 8, colorSpace: sRGB)
        }
        guard let src = CGImageSourceCreateWithURL(source.url as CFURL, nil),
              let cg = CGImageSourceCreateImageAtIndex(src, source.page, nil) else {
            throw ScanSorterError.cannotRead(source.url)
        }
        let props = CGImageSourceCopyPropertiesAtIndex(src, source.page, nil) as? [CFString: Any] ?? [:]
        var image = CIImage(cgImage: cg)
        if let raw = (props[kCGImagePropertyOrientation] as? NSNumber)?.uint32Value,
           let orientation = CGImagePropertyOrientation(rawValue: raw), orientation != .up {
            image = image.oriented(orientation)
        }
        var dpi: (Double, Double)?
        if let x = (props[kCGImagePropertyDPIWidth] as? NSNumber)?.doubleValue,
           let y = (props[kCGImagePropertyDPIHeight] as? NSNumber)?.doubleValue, x > 0, y > 0 {
            dpi = (x, y)
        }
        var cs = sRGB
        if let own = cg.colorSpace, own.model == .rgb { cs = own }
        return FullImage(image: image, dpi: dpi, bitsPerComponent: cg.bitsPerComponent >= 16 ? 16 : 8, colorSpace: cs)
    }

    // MARK: PDF

    static func pdfPage(_ source: ScanSource) throws -> CGPDFPage {
        guard let doc = CGPDFDocument(source.url as CFURL), let page = doc.page(at: source.page + 1) else {
            throw ScanSorterError.cannotRead(source.url)
        }
        return page
    }

    /// Page size in points, after the page's own rotation.
    static func pageSize(_ page: CGPDFPage) -> CGSize {
        let box = page.getBoxRect(.cropBox)
        let turned = abs(page.rotationAngle) % 180 == 90
        return turned ? CGSize(width: box.height, height: box.width) : box.size
    }

    /// Pixels per point that reproduce the largest image embedded on the page (a scanner's
    /// PDF holds one image per page), so nothing is lost by re-rendering. 300 dpi if none.
    static func pdfNativeScale(_ page: CGPDFPage) -> CGFloat {
        var largest: CGFloat = 0
        if let dict = page.dictionary {
            var resources: CGPDFDictionaryRef?
            var xobjects: CGPDFDictionaryRef?
            if CGPDFDictionaryGetDictionary(dict, "Resources", &resources), let res = resources,
               CGPDFDictionaryGetDictionary(res, "XObject", &xobjects), let xo = xobjects {
                CGPDFDictionaryApplyBlock(xo, { _, object, _ in
                    var stream: CGPDFStreamRef?
                    guard CGPDFObjectGetValue(object, .stream, &stream), let s = stream,
                          let sd = CGPDFStreamGetDictionary(s) else { return true }
                    var subtype: UnsafePointer<CChar>?
                    guard CGPDFDictionaryGetName(sd, "Subtype", &subtype), let st = subtype,
                          String(cString: st) == "Image" else { return true }
                    var w: CGPDFInteger = 0, h: CGPDFInteger = 0
                    _ = CGPDFDictionaryGetInteger(sd, "Width", &w)
                    _ = CGPDFDictionaryGetInteger(sd, "Height", &h)
                    largest = max(largest, CGFloat(max(w, h)))
                    return true
                }, nil)
            }
        }
        let size = pageSize(page)
        let longest = max(size.width, size.height, 1)
        let scale = largest > 0 ? largest / longest : 300.0 / 72
        // Between 150 and 1200 dpi, and no more than 14,000 pixels on the long side.
        return min(max(scale, 150.0 / 72), 1200.0 / 72, 14000 / longest)
    }

    static func renderPDF(_ page: CGPDFPage, scale: CGFloat) -> CGImage? {
        let size = pageSize(page)
        let w = max(1, Int((size.width * scale).rounded())), h = max(1, Int((size.height * scale).rounded()))
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        ctx.interpolationQuality = .high
        ctx.scaleBy(x: scale, y: scale)
        ctx.concatenate(page.getDrawingTransform(.cropBox, rect: CGRect(origin: .zero, size: size), rotate: 0, preserveAspectRatio: true))
        ctx.drawPDFPage(page)
        return ctx.makeImage()
    }

    // MARK: - Pixels

    /// Draws the image into an sRGB RGBA buffer no larger than `maxDimension` on its long side.
    public static func rgbaImage(from cg: CGImage, maxDimension: Int) -> RGBAImage? {
        let scale = min(1, Double(maxDimension) / Double(max(cg.width, cg.height)))
        let w = max(1, Int((Double(cg.width) * scale).rounded()))
        let h = max(1, Int((Double(cg.height) * scale).rounded()))
        var pixels = [UInt8](repeating: 0, count: w * h * 4)
        let ok = pixels.withUnsafeMutableBytes { buf -> Bool in
            guard let ctx = CGContext(data: buf.baseAddress, width: w, height: h, bitsPerComponent: 8,
                                      bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return false }
            ctx.interpolationQuality = .high
            ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        return ok ? RGBAImage(width: w, height: h, pixels: pixels) : nil
    }

    /// Renders a Core Image image into a CGImage, optionally downscaled.
    public static func render(_ image: CIImage, maxDimension: Int? = nil, colorSpace: CGColorSpace? = nil) -> CGImage? {
        var img = image
        if let maxDim = maxDimension {
            let longest = max(img.extent.width, img.extent.height)
            if longest > CGFloat(maxDim) {
                let s = CGFloat(maxDim) / longest
                img = img.applyingFilter("CILanczosScaleTransform", parameters: [kCIInputScaleKey: s, kCIInputAspectRatioKey: 1])
            }
        }
        img = img.transformed(by: CGAffineTransform(translationX: -img.extent.minX, y: -img.extent.minY))
        let rect = CGRect(x: 0, y: 0, width: img.extent.width.rounded(.down), height: img.extent.height.rounded(.down))
        guard rect.width >= 1, rect.height >= 1 else { return nil }
        let cs = colorSpace ?? CGColorSpace(name: CGColorSpace.sRGB)!
        return context.createCGImage(img, from: rect, format: .RGBA8, colorSpace: cs)
    }

    /// Renders an opaque image (no alpha channel) at 8 or 16 bits a channel, for saving.
    public static func renderForExport(_ image: CIImage, sixteenBit: Bool, colorSpace: CGColorSpace) -> CGImage? {
        let img = image.transformed(by: CGAffineTransform(translationX: -image.extent.minX, y: -image.extent.minY))
        let w = Int(img.extent.width.rounded(.down)), h = Int(img.extent.height.rounded(.down))
        guard w >= 1, h >= 1 else { return nil }
        let bytesPerPixel = sixteenBit ? 8 : 4
        let rowBytes = w * bytesPerPixel
        var data = Data(count: rowBytes * h)
        data.withUnsafeMutableBytes { buf in
            context.render(img, toBitmap: buf.baseAddress!, rowBytes: rowBytes,
                           bounds: CGRect(x: 0, y: 0, width: w, height: h),
                           format: sixteenBit ? .RGBA16 : .RGBA8, colorSpace: colorSpace)
        }
        guard let provider = CGDataProvider(data: data as CFData) else { return nil }
        var info = CGImageAlphaInfo.noneSkipLast.rawValue
        if sixteenBit { info |= CGBitmapInfo.byteOrder16Little.rawValue }
        return CGImage(width: w, height: h, bitsPerComponent: sixteenBit ? 16 : 8, bitsPerPixel: bytesPerPixel * 8,
                       bytesPerRow: rowBytes, space: colorSpace, bitmapInfo: CGBitmapInfo(rawValue: info),
                       provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }

    public static func downscaled(_ cg: CGImage, maxDimension: Int) -> CGImage? {
        render(CIImage(cgImage: cg), maxDimension: maxDimension)
    }

    public static func rotated(_ cg: CGImage, clockwiseQuarterTurns k: Int) -> CGImage? {
        if k % 4 == 0 { return cg }
        return render(CIImage(cgImage: cg).oriented(exifOrientation(clockwiseQuarterTurns: k)))
    }

    // MARK: - Writing

    /// Whether this Mac can save the format (WebP and AVIF depend on the macOS version).
    public static func canWrite(_ format: OutputFormat) -> Bool {
        if format == .pdf { return true }
        let ids = (CGImageDestinationCopyTypeIdentifiers() as? [String]) ?? []
        return ids.contains(format.typeIdentifier)
    }

    public static var writableFormats: [OutputFormat] { OutputFormat.allCases.filter(canWrite) }

    /// Saves an image. `quality` (0...1) applies to lossy formats; TIFF is LZW-compressed.
    public static func write(_ cg: CGImage, to url: URL, format: OutputFormat, quality: Double, dpi: (Double, Double)?) throws {
        if format == .pdf {
            try writePDF(cg, to: url, dpi: dpi)
            return
        }
        guard canWrite(format) else { throw ScanSorterError.formatUnavailable(format) }
        guard let dest = CGImageDestinationCreateWithURL(url as CFURL, format.typeIdentifier as CFString, 1, nil) else {
            throw ScanSorterError.cannotWrite(url)
        }
        var props: [CFString: Any] = [:]
        if format.isLossy { props[kCGImageDestinationLossyCompressionQuality] = quality }
        if format == .tiff { props[kCGImagePropertyTIFFDictionary] = [kCGImagePropertyTIFFCompression: 5] }
        if let dpi {
            props[kCGImagePropertyDPIWidth] = dpi.0
            props[kCGImagePropertyDPIHeight] = dpi.1
        }
        CGImageDestinationAddImage(dest, cg, props as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { throw ScanSorterError.cannotWrite(url) }
    }

    /// One page, the size of the photo at its scanned resolution.
    static func writePDF(_ cg: CGImage, to url: URL, dpi: (Double, Double)?) throws {
        let d = dpi ?? (300, 300)
        var box = CGRect(x: 0, y: 0, width: Double(cg.width) * 72 / d.0, height: Double(cg.height) * 72 / d.1)
        guard let ctx = CGContext(url as CFURL, mediaBox: &box, nil) else { throw ScanSorterError.cannotWrite(url) }
        ctx.beginPDFPage(nil)
        ctx.interpolationQuality = .high
        ctx.draw(cg, in: box)
        ctx.endPDFPage()
        ctx.closePDF()
    }
}

public enum PhotoExtractor {
    /// Cuts one photo out of a scan. With `straighten`, a tilted photo is rotated level
    /// (perspective-corrected from its four corners); otherwise its bounding box is cropped.
    /// Then the photo is turned `quarterTurns` times clockwise.
    public static func extract(from image: CIImage, quad: Quad, straighten: Bool, quarterTurns: Int = 0) -> CIImage {
        let ext = image.extent
        func p(_ pt: Point) -> CGPoint {
            CGPoint(x: ext.minX + pt.x * ext.width, y: ext.minY + (1 - pt.y) * ext.height)
        }
        let angle = quad.angleDegrees(aspect: ext.width / max(ext.height, 1))
        var out: CIImage
        if !straighten || abs(angle) < 0.1 {
            // Pure crop: no resampling, so no loss of sharpness.
            let r = CGRect(x: ext.minX + quad.minX * ext.width,
                           y: ext.minY + (1 - quad.maxY) * ext.height,
                           width: (quad.maxX - quad.minX) * ext.width,
                           height: (quad.maxY - quad.minY) * ext.height).integral.intersection(ext)
            out = image.cropped(to: r)
        } else {
            out = image.applyingFilter("CIPerspectiveCorrection", parameters: [
                "inputTopLeft": CIVector(cgPoint: p(quad.topLeft)),
                "inputTopRight": CIVector(cgPoint: p(quad.topRight)),
                "inputBottomRight": CIVector(cgPoint: p(quad.bottomRight)),
                "inputBottomLeft": CIVector(cgPoint: p(quad.bottomLeft)),
            ])
        }
        if quarterTurns % 4 != 0 {
            out = out.oriented(exifOrientation(clockwiseQuarterTurns: quarterTurns))
        }
        return out.transformed(by: CGAffineTransform(translationX: -out.extent.minX, y: -out.extent.minY))
    }
}
#endif
