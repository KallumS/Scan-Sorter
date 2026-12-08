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

    public var errorDescription: String? {
        switch self {
        case .cannotRead(let url): return "Couldn't read \(url.lastPathComponent)."
        case .cannotRender: return "Couldn't render the image."
        case .cannotWrite(let url): return "Couldn't write \(url.lastPathComponent)."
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

public enum ImageSupport {
    /// Shared, thread-safe Core Image context.
    public static let context = CIContext(options: [.cacheIntermediates: false])

    public static let supportedTypes: [UTType] = [.jpeg, .png, .tiff, .heic, .heif, .bmp, .image]

    public static func isSupportedImage(_ url: URL) -> Bool {
        guard let type = UTType(filenameExtension: url.pathExtension) else { return false }
        return type.conforms(to: .image) && type != .pdf && !type.conforms(to: .svg)
    }

    /// Downscaled, orientation-corrected version of the image (never upscaled).
    public static func loadPreview(_ url: URL, maxPixelSize: Int) throws -> CGImage {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil) else { throw ScanSorterError.cannotRead(url) }
        let opts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
            kCGImageSourceShouldCacheImmediately: true,
        ]
        guard let img = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) else {
            throw ScanSorterError.cannotRead(url)
        }
        return img
    }

    /// Full-resolution image with EXIF orientation applied.
    public static func loadFullImage(_ url: URL) throws -> CIImage {
        guard let img = CIImage(contentsOf: url, options: [.applyOrientationProperty: true]) else {
            throw ScanSorterError.cannotRead(url)
        }
        return img
    }

    /// Horizontal and vertical resolution of the source file, if recorded.
    public static func dpi(of url: URL) -> (Double, Double)? {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
              let x = (props[kCGImagePropertyDPIWidth] as? NSNumber)?.doubleValue,
              let y = (props[kCGImagePropertyDPIHeight] as? NSNumber)?.doubleValue,
              x > 0, y > 0 else { return nil }
        return (x, y)
    }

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

    public static func downscaled(_ cg: CGImage, maxDimension: Int) -> CGImage? {
        render(CIImage(cgImage: cg), maxDimension: maxDimension)
    }

    public static func rotated(_ cg: CGImage, clockwiseQuarterTurns k: Int) -> CGImage? {
        if k % 4 == 0 { return cg }
        return render(CIImage(cgImage: cg).oriented(exifOrientation(clockwiseQuarterTurns: k)))
    }

    /// Writes a JPEG with the given quality (0...1) and resolution metadata.
    public static func writeJPEG(_ cg: CGImage, to url: URL, quality: Double, dpi: (Double, Double)?) throws {
        guard let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.jpeg.identifier as CFString, 1, nil) else {
            throw ScanSorterError.cannotWrite(url)
        }
        var props: [CFString: Any] = [kCGImageDestinationLossyCompressionQuality: quality]
        if let dpi {
            props[kCGImagePropertyDPIWidth] = dpi.0
            props[kCGImagePropertyDPIHeight] = dpi.1
        }
        CGImageDestinationAddImage(dest, cg, props as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { throw ScanSorterError.cannotWrite(url) }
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
