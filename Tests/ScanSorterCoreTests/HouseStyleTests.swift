import Foundation
import ScanSorterCore
import XCTest

/// The house rules from Good Idea's docs/COLOUR.md and decisions 0030 and 0031, held by tests.
final class HouseStyleTests: XCTestCase {

    // MARK: Colour

    func testEveryGreyIsBlueShifted() {
        for c in HousePalette.greys {
            XCTAssertTrue(c.isBlueShiftedGrey, "\(c.hex) should have R < G < B")
        }
    }

    func testWordsAreSevenToOneOnTheGround() {
        for c in HousePalette.wordColors {
            XCTAssertGreaterThanOrEqual(c.contrast(with: HousePalette.ground), 7, "\(c.hex) on the ground")
        }
        // The same words everywhere else they sit: the bars, the list and its rows, behind the scan.
        for c in HousePalette.wordColors {
            for ground in [HousePalette.bar, HousePalette.sunken, HousePalette.rowHover, HousePalette.frameHover, HousePalette.canvas] {
                XCTAssertGreaterThanOrEqual(c.contrast(with: ground), 7, "\(c.hex) on \(ground.hex)")
            }
        }
    }

    func testInkReadsOnEveryButton() {
        for fill in [HousePalette.control, HousePalette.controlHover, HousePalette.accent,
                     HousePalette.accentHover, HousePalette.accentHeld] {
            XCTAssertGreaterThanOrEqual(HousePalette.ink.contrast(with: fill), 7, "ink on \(fill.hex)")
        }
        // Held only while the mouse is down: Apple's 4.5:1 minimum.
        XCTAssertGreaterThanOrEqual(HousePalette.ink.contrast(with: HousePalette.controlHeld), 4.5)
    }

    func testMarksAreVisibleButNotForWords() {
        // Non-text marks need 3:1 (Apple, WCAG); the house red and the edge grey are marks only.
        XCTAssertGreaterThanOrEqual(HousePalette.warn.contrast(with: HousePalette.ground), 3)
        XCTAssertGreaterThanOrEqual(HousePalette.edge.contrast(with: HousePalette.ground), 3)
        XCTAssertFalse(HousePalette.wordColors.contains(HousePalette.warn))
        XCTAssertFalse(HousePalette.wordColors.contains(HousePalette.edge))
    }

    func testTheValuesMatchTheHouseScheme() {
        XCTAssertEqual(HousePalette.accent.hex, "#FFF200")
        XCTAssertEqual(HousePalette.control.hex, "#A9AFBA")
        XCTAssertEqual(HousePalette.ground.hex, "#23272E")
        XCTAssertEqual(HousePalette.ink.hex, "#14171C")
        XCTAssertEqual(HousePalette.textDim.hex, "#B0B6C0")
        XCTAssertEqual(HousePalette.warnText.hex, "#FF9E96")
        XCTAssertEqual(HousePalette.focus.hex, "#F2F4F7")
    }

    // MARK: Writing (Apple's writing guidelines, Good Idea's 0030)

    /// Every string literal the user can read: the window's code, the error messages and the format hints.
    func userFacingStrings() throws -> [(file: String, line: Int, text: String)] {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let files = try FileManager.default.contentsOfDirectory(at: root.appendingPathComponent("Sources/ScanSorter"),
                                                                includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "swift" }
            + ["ImageSupport.swift", "Formats.swift", "OrientationDetector.swift"]
            .map { root.appendingPathComponent("Sources/ScanSorterCore/\($0)") }
        XCTAssertGreaterThan(files.count, 5)
        var found: [(String, Int, String)] = []
        let literal = try NSRegularExpression(pattern: #""((?:[^"\\]|\\.)*)""#)
        for file in files {
            let lines = try String(contentsOf: file).components(separatedBy: "\n")
            for (n, line) in lines.enumerated() {
                let code = line.trimmingCharacters(in: .whitespaces)
                if code.hasPrefix("//") || code.hasPrefix("///") || code.hasPrefix("import") { continue }
                let ns = line as NSString
                for m in literal.matches(in: line, range: NSRange(location: 0, length: ns.length)) {
                    let text = ns.substring(with: m.range(at: 1))
                    // Words only: skip identifiers, symbol names, key paths and format strings.
                    guard text.contains(" ") || text.hasSuffix("…") || text.first?.isUppercase == true else { continue }
                    if text.hasPrefix("%") || text.contains("public.") || text.contains(".fill") { continue }
                    found.append((file.lastPathComponent, n + 1, text))
                }
            }
        }
        return found
    }

    func testEllipsisIsOneCharacter() throws {
        for s in try userFacingStrings() where s.text.contains("...") {
            XCTFail("\(s.file):\(s.line) uses three full stops; use “…”: \(s.text)")
        }
    }

    func testApostrophesAndQuotesAreCurly() throws {
        for s in try userFacingStrings() {
            if s.text.contains("'") { XCTFail("\(s.file):\(s.line) has a straight apostrophe; use ’: \(s.text)") }
            if s.text.contains(#"\""#) { XCTFail("\(s.file):\(s.line) has straight quotes; use “ ”: \(s.text)") }
        }
    }

    func testDashesBetweenPhrasesAreEmDashes() throws {
        for s in try userFacingStrings() where s.text.contains(" - ") || s.text.contains(" -- ") {
            XCTFail("\(s.file):\(s.line) uses a hyphen as a dash; use “—”: \(s.text)")
        }
    }

    func testButtonsAreTitleStyle() throws {
        // Button("…") labels: every word capitalised but short articles, conjunctions and prepositions.
        let small: Set<String> = ["a", "an", "the", "and", "or", "but", "to", "of", "in", "on", "at", "by", "for", "from", "as", "up"]
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let dir = root.appendingPathComponent("Sources/ScanSorter")
        let pattern = try NSRegularExpression(pattern: #"(?:Button|Toggle)\("([^"\\]+)""#)
        var checked = 0
        for file in try FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) where file.pathExtension == "swift" {
            let text = try String(contentsOf: file)
            let ns = text as NSString
            for m in pattern.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
                let label = ns.substring(with: m.range(at: 1))
                let words = label.replacingOccurrences(of: "…", with: "").split(separator: " ").map(String.init)
                for (i, w) in words.enumerated() {
                    guard let first = w.first, first.isLetter else { continue }
                    let isEdge = i == 0 || i == words.count - 1
                    if isEdge || !small.contains(w.lowercased()) {
                        XCTAssertTrue(first.isUppercase, "\(file.lastPathComponent): “\(label)” — “\(w)” should be capitalised")
                    } else {
                        XCTAssertTrue(first.isLowercase, "\(file.lastPathComponent): “\(label)” — “\(w)” should be lower case")
                    }
                }
                checked += 1
            }
        }
        XCTAssertGreaterThan(checked, 20)
    }

    func testMessagesEndWithAFullStop() throws {
        // say("…") messages are whole sentences.
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let text = try String(contentsOf: root.appendingPathComponent("Sources/ScanSorter/AppModel.swift"))
        let lines = text.components(separatedBy: "\n").filter { $0.contains("say(\"") }
        XCTAssertGreaterThan(lines.count, 5)
        for line in lines {
            // A message continued with + carries on in the next literal, ending in an error's own full stop.
            XCTAssertTrue(line.contains(".\"") || line.contains("— \""), "Message should end with a full stop: \(line)")
        }
    }
}
