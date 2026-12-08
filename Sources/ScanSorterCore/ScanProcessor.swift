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
    /// JPEG quality, 0...1.
    public var jpegQuality = 0.95

    public init() {}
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
    public var fileName: String

    public init(quad: Quad, quarterTurns: Int, fileName: String) {
        self.quad = quad
        self.quarterTurns = quarterTurns
        self.fileName = fileName
    }
}

public enum ScanProcessor {
    /// Resolution of the in-memory preview used for detection, orientation and display.
    public static let previewMaxPixelSize = 2400
    public static let thumbnailMaxPixelSize = 360

    /// Detects every photo on a scan and works out its orientation.
    public static func analyze(url: URL, options: ProcessingOptions) throws -> ScanAnalysis {
        let preview = try ImageSupport.loadPreview(url, maxPixelSize: previewMaxPixelSize)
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

    /// Exports photos from a scan at full resolution. Returns the written files.
    public static func export(scanURL: URL, photos: [PhotoExportRequest], to folder: URL, options: ProcessingOptions) throws -> [URL] {
        let full = try ImageSupport.loadFullImage(scanURL)
        let dpi = ImageSupport.dpi(of: scanURL)
        var colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
        if let cs = full.colorSpace, cs.model == .rgb { colorSpace = cs }
        var written: [URL] = []
        for photo in photos {
            let img = PhotoExtractor.extract(from: full, quad: photo.quad, straighten: options.straighten, quarterTurns: photo.quarterTurns)
            guard let cg = ImageSupport.render(img, colorSpace: colorSpace) else { throw ScanSorterError.cannotRender }
            let url = folder.appendingPathComponent(photo.fileName)
            try ImageSupport.writeJPEG(cg, to: url, quality: options.jpegQuality, dpi: dpi)
            written.append(url)
        }
        return written
    }
}
#endif
