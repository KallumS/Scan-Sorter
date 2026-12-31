import XCTest
@testable import ScanSorterCore

/// Exporting again must not quietly write over photos already saved (and perhaps edited since).
final class ExportNamesTests: XCTestCase {
    let folder = URL(fileURLWithPath: "/photos")
    let scanFile = URL(fileURLWithPath: "/scans/Scan 1.jpg")

    func names(_ existing: ExportNames.Existing, there: [String], photos: Int = 2, scanFile: URL? = nil) -> ([String], [String]) {
        var n = ExportNames(fileExtension: "jpg", existing: existing) { there.contains($0.lastPathComponent) }
        let given = n.names(scan: "Scan 1", scanFile: scanFile ?? self.scanFile, photos: photos, folder: folder)
        return (given, n.replaced.map(\.lastPathComponent))
    }

    func testNothingThere() {
        XCTAssertEqual(names(.replace, there: []).0, ["Scan 1_01", "Scan 1_02"])
        XCTAssertEqual(names(.replace, there: []).1, [])
        XCTAssertEqual(names(.replace, there: [], photos: 1).0, ["Scan 1"])
    }

    func testWhatWouldBeWrittenOverIsSaidFirst() {
        let (given, replaced) = names(.replace, there: ["Scan 1_02.jpg", "Holiday.jpg"])
        XCTAssertEqual(given, ["Scan 1_01", "Scan 1_02"])
        XCTAssertEqual(replaced, ["Scan 1_02.jpg"])
    }

    func testKeepBothFindsAFreeNumber() {
        let (given, replaced) = names(.keepBoth, there: ["Scan 1_01.jpg", "Scan 1_01 (2).jpg"])
        XCTAssertEqual(given, ["Scan 1_01 (3)", "Scan 1_02"])
        XCTAssertEqual(replaced, [])
    }

    func testNeverTheScanItselfNorTheSameNameTwice() {
        let beside = folder.appendingPathComponent("Scan 1.jpg")
        XCTAssertEqual(names(.replace, there: ["Scan 1.jpg"], photos: 1, scanFile: beside).0, ["Scan 1 (2)"])
        var n = ExportNames(fileExtension: "jpg", existing: .replace) { _ in false }
        XCTAssertEqual(n.names(scan: "A", scanFile: scanFile, photos: 1, folder: folder), ["A"])
        XCTAssertEqual(n.names(scan: "a", scanFile: scanFile, photos: 1, folder: folder), ["a (2)"])
    }
}
