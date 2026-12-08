import Foundation

/// One scan: an image file, or one page of a multi-page TIFF or PDF.
public struct ScanSource: Hashable, Codable, Sendable {
    public var url: URL
    /// Zero-based page, for files with more than one.
    public var page: Int
    /// How many pages the file has (1 for most images).
    public var pageCount: Int

    public init(url: URL, page: Int = 0, pageCount: Int = 1) {
        self.url = url
        self.page = page
        self.pageCount = pageCount
    }

    /// Base for exported file names: "Scan 12", or "Scan 12 page 3" for a page of a longer file.
    /// Plain ASCII apart from what the scan's own name holds.
    public var baseName: String {
        let name = url.deletingPathExtension().lastPathComponent
        return pageCount > 1 ? "\(name) page \(page + 1)" : name
    }

    /// For display: "Scan 12.tif", or "Scan 12.pdf — page 3 of 10".
    public var displayName: String {
        pageCount > 1 ? "\(url.lastPathComponent) — page \(page + 1) of \(pageCount)" : url.lastPathComponent
    }
}

/// File formats photos can be saved in.
public enum OutputFormat: String, Codable, CaseIterable, Sendable, Identifiable {
    case jpeg, heic, png, tiff, jpeg2000, webp, avif, gif, bmp, pdf

    public var id: String { rawValue }

    public var name: String {
        switch self {
        case .jpeg: return "JPEG"
        case .heic: return "HEIC"
        case .png: return "PNG"
        case .tiff: return "TIFF"
        case .jpeg2000: return "JPEG 2000"
        case .webp: return "WebP"
        case .avif: return "AVIF"
        case .gif: return "GIF"
        case .bmp: return "BMP"
        case .pdf: return "PDF"
        }
    }

    public var fileExtension: String {
        switch self {
        case .jpeg: return "jpg"
        case .heic: return "heic"
        case .png: return "png"
        case .tiff: return "tif"
        case .jpeg2000: return "jp2"
        case .webp: return "webp"
        case .avif: return "avif"
        case .gif: return "gif"
        case .bmp: return "bmp"
        case .pdf: return "pdf"
        }
    }

    /// Uniform type identifier ImageIO writes it under (PDF is written with Core Graphics).
    public var typeIdentifier: String {
        switch self {
        case .jpeg: return "public.jpeg"
        case .heic: return "public.heic"
        case .png: return "public.png"
        case .tiff: return "public.tiff"
        case .jpeg2000: return "public.jpeg-2000"
        case .webp: return "org.webmproject.webp"
        case .avif: return "public.avif"
        case .gif: return "com.compuserve.gif"
        case .bmp: return "com.microsoft.bmp"
        case .pdf: return "com.adobe.pdf"
        }
    }

    /// The quality setting applies.
    public var isLossy: Bool {
        switch self {
        case .jpeg, .heic, .jpeg2000, .webp, .avif: return true
        case .png, .tiff, .gif, .bmp, .pdf: return false
        }
    }

    /// Can hold 16 bits a channel, so a 48-bit scan keeps all its tones.
    public var supportsHighBitDepth: Bool { self == .png || self == .tiff }

    /// One sentence for the settings window.
    public var hint: String {
        switch self {
        case .jpeg: return "Opens everywhere. The usual choice for sharing and printing."
        case .heic: return "About half the size of JPEG at the same quality. Opens on Apple devices and most recent computers."
        case .png: return "Lossless, larger files. Keeps 16-bit colour from a 48-bit scan."
        case .tiff: return "Lossless (LZW), the archival choice. Keeps 16-bit colour from a 48-bit scan."
        case .jpeg2000: return "Better than JPEG at the same size, but few apps open it."
        case .webp: return "Small files for the web."
        case .avif: return "The smallest files at high quality. Opens in recent browsers and apps."
        case .gif: return "Only 256 colours — not for keeping photos."
        case .bmp: return "Uncompressed and very large. Only for older software that needs it."
        case .pdf: return "One photo per document, for printing or sending."
        }
    }
}
