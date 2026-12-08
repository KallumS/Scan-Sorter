#if canImport(CoreImage) && canImport(Vision)
import Foundation
import CoreGraphics
import CoreImage

public struct ProcessingOptions: Codable, Equatable, Sendable {
    public var detection = DetectionSettings()
    /// Rotate each photo upright automatically.
    public var autoOrient = true
    /// Level photos that were placed on the scanner at a slight angle.
    public var straighten = true
    /// File format photos are saved in.
    public var format = OutputFormat.jpeg
    /// Quality for lossy formats (JPEG, HEIC, JPEG 2000, WebP, AVIF), 0...1.
    public var jpegQuality = 0.95
    /// Keep 16 bits a channel from a 48-bit scan, in formats that can hold it (PNG, TIFF).
    public var keepHighBitDepth = true

    public init() {}

    /// Anything missing or unreadable in saved settings goes back to its default.
    public init(from decoder: Decoder) throws {
        self.init()
        let c = try decoder.container(keyedBy: CodingKeys.self)
        detection = (try? c.decodeIfPresent(DetectionSettings.self, forKey: .detection)) ?? detection
        autoOrient = (try? c.decodeIfPresent(Bool.self, forKey: .autoOrient)) ?? autoOrient
        straighten = (try? c.decodeIfPresent(Bool.self, forKey: .straighten)) ?? straighten
        format = (try? c.decodeIfPresent(OutputFormat.self, forKey: .format)) ?? format
        jpegQuality = min(max((try? c.decodeIfPresent(Double.self, forKey: .jpegQuality)) ?? jpegQuality, 0.5), 1)
        keepHighBitDepth = (try? c.decodeIfPresent(Bool.self, forKey: .keepHighBitDepth)) ?? keepHighBitDepth
    }
}

public struct AnalyzedPhoto: @unchecked Sendable {
    public var quad: Quad
    public var detection: DetectedPhoto?
    public var orientation: OrientationGuess
    /// Straightened, un-rotated crop for display.
    public var thumbnail: CGImage?
}

public struct ScanAnalysis: @unchecked Sendable {
    public var thumbnail: CGImage?
    public var photos: [AnalyzedPhoto]
    public var backgroundIsWhite: Bool
}

public struct PhotoExportRequest: Sendable {
    public var quad: Quad
    public var quarterTurns: Int
    /// Without extension: the format's is added.
    public var baseName: String

    public init(quad: Quad, quarterTurns: Int, baseName: String) {
        self.quad = quad
        self.quarterTurns = quarterTurns
        self.baseName = baseName
    }
}

public enum ScanProcessor {
    /// Resolution of the in-memory preview used for detection, orientation and display.
    public static let previewMaxPixelSize = 2400
    public static let thumbnailMaxPixelSize = 360

    /// Detects every photo on a scan and works out its orientation.
    public static func analyze(source: ScanSource, options: ProcessingOptions) throws -> ScanAnalysis {
        let preview = try ImageSupport.loadPreview(source, maxPixelSize: previewMaxPixelSize)
        return analyze(preview: preview, options: options)
    }

    public static func analyze(preview: CGImage, options: ProcessingOptions) -> ScanAnalysis {
        guard let rgba = ImageSupport.rgbaImage(from: preview, maxDimension: options.detection.analysisMaxDimension) else {
            return ScanAnalysis(thumbnail: nil, photos: [], backgroundIsWhite: true)
        }
        let result = PhotoDetector.detect(rgba, settings: options.detection)
        let ci = CIImage(cgImage: preview)
        let photos = result.photos.map { det -> AnalyzedPhoto in
            var p = analyzeRegion(ci, quad: det.quad, options: options)
            p.detection = det
            return p
        }
        return ScanAnalysis(thumbnail: ImageSupport.downscaled(preview, maxDimension: 240),
                            photos: photos,
                            backgroundIsWhite: result.backgroundIsWhite)
    }

    /// Crops one region of a preview, makes its thumbnail and guesses its orientation.
    public static func analyzeRegion(_ preview: CIImage, quad: Quad, options: ProcessingOptions) -> AnalyzedPhoto {
        let crop = PhotoExtractor.extract(from: preview, quad: quad, straighten: options.straighten)
        let visionImage = ImageSupport.render(crop, maxDimension: 1024)
        let orientation: OrientationGuess
        if !options.autoOrient {
            orientation = .asScanned
        } else if let visionImage {
            orientation = OrientationDetector.detect(visionImage)
        } else {
            orientation = .unknown
        }
        let thumb = visionImage.flatMap { ImageSupport.downscaled($0, maxDimension: thumbnailMaxPixelSize) }
        return AnalyzedPhoto(quad: quad, detection: nil, orientation: orientation, thumbnail: thumb)
    }

    /// Saves photos from a scan at full resolution, in the chosen format. Returns the written files.
    public static func export(source: ScanSource, photos: [PhotoExportRequest], to folder: URL, options: ProcessingOptions) throws -> [URL] {
        let format = options.format
        guard ImageSupport.canWrite(format) else { throw ScanSorterError.formatUnavailable(format) }
        let full = try ImageSupport.loadFullImage(source)
        let sixteen = options.keepHighBitDepth && format.supportsHighBitDepth && full.bitsPerComponent > 8
        var written: [URL] = []
        for photo in photos {
            let img = PhotoExtractor.extract(from: full.image, quad: photo.quad, straighten: options.straighten, quarterTurns: photo.quarterTurns)
            guard let cg = ImageSupport.renderForExport(img, sixteenBit: sixteen, colorSpace: full.colorSpace) else {
                throw ScanSorterError.cannotRender
            }
            let url = folder.appendingPathComponent(photo.baseName).appendingPathExtension(format.fileExtension)
            try ImageSupport.write(cg, to: url, format: format, quality: options.jpegQuality, dpi: full.dpi)
            written.append(url)
        }
        return written
    }
}
#endif
