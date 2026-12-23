import Foundation

/// The names exported photos are saved under, worked out before anything is written:
/// so the app can ask first when a photo of that name is already there.
public struct ExportNames {
    public enum Existing: Sendable {
        /// A file of the same name is written over.
        case replace
        /// It's kept, and the new one gets a number: "Scan 1_01 (2).jpg".
        case keepBoth
    }

    /// Files already there that these names would write over (none with `keepBoth`).
    public private(set) var replaced: [URL] = []

    private let ext: String
    private let existing: Existing
    private let exists: (URL) -> Bool
    private var used = Set<String>()

    public init(fileExtension: String, existing: Existing,
                exists: @escaping (URL) -> Bool = { FileManager.default.fileExists(atPath: $0.path) }) {
        ext = fileExtension
        self.existing = existing
        self.exists = exists
    }

    /// Names for one scan's photos, without the extension: the scan's own name for one photo,
    /// numbered for more. Never the scan's own file, nor a name already given to another photo.
    public mutating func names(scan: String, scanFile: URL, photos: Int, folder: URL) -> [String] {
        (0..<photos).map { n in
            let base = photos == 1 ? scan : String(format: "%@_%02d", scan, n + 1)
            var name = base
            var k = 2
            func file() -> URL { folder.appendingPathComponent(name).appendingPathExtension(ext) }
            func taken() -> Bool {
                let path = file().path.lowercased()
                return used.contains(path) || path == scanFile.path.lowercased() || (existing == .keepBoth && exists(file()))
            }
            while taken() {
                name = "\(base) (\(k))"
                k += 1
            }
            used.insert(file().path.lowercased())
            if existing == .replace && exists(file()) { replaced.append(file()) }
            return name
        }
    }
}
