import XCTest
import ScanSorterCore

/// A photo to paint onto a synthetic scan.
struct FakePhoto {
    var cx: Double, cy: Double, width: Double, height: Double
    var angleDegrees: Double
    var seed: Double = 1
    /// Fraction of the photo's height at the top painted as bright "sky".
    var sky: Double = 0.2
    /// Width of a near-white print border, in pixels.
    var border: Double = 0
}

/// Deterministic pseudo-random noise.
struct LCG {
    var state: UInt64
    mutating func next() -> Int {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return Int((state >> 33) % 7) - 3
    }
}

func makeScan(width: Int, height: Int, background: (UInt8, UInt8, UInt8), photos: [FakePhoto],
              extras: ((inout RGBAImage) -> Void)? = nil) -> RGBAImage {
    var img = RGBAImage(width: width, height: height, fill: background)
    for ph in photos {
        let a = ph.angleDegrees * .pi / 180
        let ux = cos(a), uy = sin(a)
        let reach = (ph.width + ph.height) / 2 + 2
        let x0 = max(0, Int(ph.cx - reach)), x1 = min(width - 1, Int(ph.cx + reach))
        let y0 = max(0, Int(ph.cy - reach)), y1 = min(height - 1, Int(ph.cy + reach))
        guard x0 <= x1, y0 <= y1 else { continue }
        for y in y0...y1 {
            for x in x0...x1 {
                let dx = Double(x) + 0.5 - ph.cx, dy = Double(y) + 0.5 - ph.cy
                let u = dx * ux + dy * uy, v = -dx * uy + dy * ux
                guard abs(u) <= ph.width / 2, abs(v) <= ph.height / 2 else { continue }
                let lu = u + ph.width / 2, lv = v + ph.height / 2
                var c: (Double, Double, Double)
                if lu < ph.border || lv < ph.border || lu > ph.width - ph.border || lv > ph.height - ph.border {
                    c = (246, 244, 238)
                } else if lv - ph.border < (ph.height - 2 * ph.border) * ph.sky {
                    c = (232, 235, 240)
                } else {
                    c = (90 + 70 * sin(lu / (13 + ph.seed * 3)) * cos(lv / 17),
                         80 + 60 * sin(lv / (11 + ph.seed)) ,
                         70 + 50 * cos((lu + lv) / (19 + ph.seed * 2)))
                }
                let i = (y * width + x) * 4
                img.pixels[i] = UInt8(max(0, min(255, c.0)))
                img.pixels[i + 1] = UInt8(max(0, min(255, c.1)))
                img.pixels[i + 2] = UInt8(max(0, min(255, c.2)))
            }
        }
    }
    extras?(&img)
    var rng = LCG(state: 42)
    for i in 0..<(width * height) {
        for c in 0..<3 {
            img.pixels[i * 4 + c] = UInt8(max(0, min(255, Int(img.pixels[i * 4 + c]) + rng.next())))
        }
    }
    return img
}

final class PhotoDetectorTests: XCTestCase {
    let W = 1000, H = 1400

    let threePhotos = [
        FakePhoto(cx: 280, cy: 250, width: 420, height: 280, angleDegrees: 3, seed: 1),
        FakePhoto(cx: 740, cy: 420, width: 280, height: 420, angleDegrees: -6, seed: 2),
        FakePhoto(cx: 500, cy: 1050, width: 600, height: 400, angleDegrees: 0.5, seed: 3),
    ]

    /// Detected width/height in pixels.
    func size(_ d: DetectedPhoto, _ w: Int, _ h: Int) -> (Double, Double) {
        func dist(_ a: Point, _ b: Point) -> Double {
            let dx = (a.x - b.x) * Double(w), dy = (a.y - b.y) * Double(h)
            return (dx * dx + dy * dy).squareRoot()
        }
        return (dist(d.quad.topLeft, d.quad.topRight), dist(d.quad.topLeft, d.quad.bottomLeft))
    }

    func assertMatches(_ detected: [DetectedPhoto], _ expected: [FakePhoto], file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(detected.count, expected.count, "photo count", file: file, line: line)
        guard detected.count == expected.count else { return }
        for (d, e) in zip(detected, expected) {
            XCTAssertEqual(d.quad.center.x * Double(W), e.cx, accuracy: 4, "centre x", file: file, line: line)
            XCTAssertEqual(d.quad.center.y * Double(H), e.cy, accuracy: 4, "centre y", file: file, line: line)
            XCTAssertEqual(d.angleDegrees, e.angleDegrees, accuracy: 0.8, "angle", file: file, line: line)
            let (w, h) = size(d, W, H)
            // Detected slightly smaller than the photo because of the edge trim.
            XCTAssertEqual(w, e.width, accuracy: e.width * 0.03 + 3, "width", file: file, line: line)
            XCTAssertEqual(h, e.height, accuracy: e.height * 0.03 + 3, "height", file: file, line: line)
            XCTAssertLessThanOrEqual(w, e.width + 1, file: file, line: line)
            XCTAssertLessThanOrEqual(h, e.height + 1, file: file, line: line)
        }
    }

    func testThreePhotosOnWhite() {
        let scan = makeScan(width: W, height: H, background: (250, 250, 250), photos: threePhotos)
        let result = PhotoDetector.detect(scan)
        XCTAssertTrue(result.backgroundIsWhite)
        assertMatches(result.photos, threePhotos)
        XCTAssertFalse(result.photos.contains { $0.touchesEdge })
    }

    func testThreePhotosOnBlack() {
        let scan = makeScan(width: W, height: H, background: (8, 8, 8), photos: threePhotos)
        let result = PhotoDetector.detect(scan)
        XCTAssertFalse(result.backgroundIsWhite)
        assertMatches(result.photos, threePhotos)
    }

    func testForcedBackgroundMode() {
        let scan = makeScan(width: W, height: H, background: (8, 8, 8), photos: threePhotos)
        var settings = DetectionSettings()
        settings.background = .black
        assertMatches(PhotoDetector.detect(scan, settings: settings).photos, threePhotos)
    }

    func testBrightSkyIsNotCutOff() {
        // Sky (232-240) is close to the white lid (250) but the photo must still be found whole.
        let photos = [FakePhoto(cx: 500, cy: 500, width: 600, height: 400, angleDegrees: 2, seed: 4, sky: 0.35)]
        let scan = makeScan(width: W, height: H, background: (250, 250, 250), photos: photos)
        assertMatches(PhotoDetector.detect(scan).photos, photos)
    }

    func testPhotoInCornerTouchingEdges() {
        // Placed hard against the scanner's corner, as people often do.
        let photos = [FakePhoto(cx: 300, cy: 200, width: 600, height: 400, angleDegrees: 0, seed: 5),
                      FakePhoto(cx: 600, cy: 900, width: 500, height: 350, angleDegrees: 10, seed: 6)]
        let scan = makeScan(width: W, height: H, background: (250, 250, 250), photos: photos)
        let result = PhotoDetector.detect(scan)
        assertMatches(result.photos, photos)
        XCTAssertEqual(result.photos.map(\.touchesEdge), [true, false])
    }

    func testWhiteBorderedPrintAtHighSensitivity() {
        let photos = [FakePhoto(cx: 500, cy: 600, width: 500, height: 360, angleDegrees: -4, seed: 7, sky: 0.3, border: 20)]
        // A faint grey outline, like the shadow along a print's edge on a real scan.
        let scan = makeScan(width: W, height: H, background: (250, 250, 250), photos: photos) { img in
            let ph = photos[0]
            let a = ph.angleDegrees * .pi / 180
            for t in stride(from: 0.0, to: 1.0, by: 0.0005) {
                for (u, v) in [(-0.5 + t, -0.5), (-0.5 + t, 0.5), (-0.5, -0.5 + t), (0.5, -0.5 + t)] {
                    let lx = u * ph.width, ly = v * ph.height
                    let x = Int(ph.cx + lx * cos(a) - ly * sin(a)), y = Int(ph.cy + lx * sin(a) + ly * cos(a))
                    guard x >= 0, y >= 0, x < img.width, y < img.height else { continue }
                    for c in 0..<3 { img.pixels[(y * img.width + x) * 4 + c] = 215 }
                }
            }
        }
        var settings = DetectionSettings()
        settings.sensitivity = 0.9
        assertMatches(PhotoDetector.detect(scan, settings: settings).photos, photos)
    }

    func testIgnoresDustAndLidEdgeLine() {
        let photos = [threePhotos[2]]
        let scan = makeScan(width: W, height: H, background: (250, 250, 250), photos: photos) { img in
            // Dark line along the top edge of the scan and a few specks of dust.
            for y in 0..<3 { for x in 0..<img.width { for c in 0..<3 { img.pixels[(y * img.width + x) * 4 + c] = 40 } } }
            for (sx, sy) in [(100, 600), (850, 200), (300, 800), (900, 1300)] {
                for y in sy..<(sy + 4) { for x in sx..<(sx + 4) { for c in 0..<3 { img.pixels[(y * img.width + x) * 4 + c] = 30 } } }
            }
            // A hair.
            for x in 100..<400 { let y = 700 + x / 10; for c in 0..<3 { img.pixels[(y * img.width + x) * 4 + c] = 60 } }
        }
        assertMatches(PhotoDetector.detect(scan).photos, photos)
    }

    func testEmptyScan() {
        let scan = makeScan(width: W, height: H, background: (250, 250, 250), photos: [])
        XCTAssertTrue(PhotoDetector.detect(scan).photos.isEmpty)
    }

    func testSmallPhotoKeptTinyBlobDropped() {
        // ~ a passport photo on an A4 scan (about 17% of the short side).
        let photos = [FakePhoto(cx: 300, cy: 300, width: 170, height: 220, angleDegrees: 0, seed: 8, sky: 0)]
        let scan = makeScan(width: W, height: H, background: (250, 250, 250), photos: photos + [
            FakePhoto(cx: 700, cy: 1000, width: 30, height: 30, angleDegrees: 0, seed: 9, sky: 0),
        ])
        assertMatches(PhotoDetector.detect(scan).photos, photos)
    }

    func testReadingOrder() {
        let photos = [
            FakePhoto(cx: 750, cy: 260, width: 360, height: 300, angleDegrees: 0, seed: 1),
            FakePhoto(cx: 250, cy: 250, width: 360, height: 300, angleDegrees: 0, seed: 2),
            FakePhoto(cx: 500, cy: 900, width: 600, height: 400, angleDegrees: 0, seed: 3),
        ]
        let result = PhotoDetector.detect(makeScan(width: W, height: H, background: (250, 250, 250), photos: photos))
        XCTAssertEqual(result.photos.count, 3)
        XCTAssertEqual(result.photos.map { Int($0.quad.center.x * Double(W) / 100) }, [2, 7, 5])
    }
}

final class GeometryTests: XCTestCase {
    func testMinimumAreaRectOfRotatedRectangle() {
        let truth = RotatedRect(center: Point(50, 40), width: 30, height: 10, angle: 0.3)
        let hull = Geometry.convexHull(truth.corners + [Point(50, 40), Point(45, 41)])
        XCTAssertEqual(hull.count, 4)
        let r = Geometry.minimumAreaRect(hull: hull)!
        XCTAssertEqual(r.center.x, 50, accuracy: 1e-6)
        XCTAssertEqual(r.center.y, 40, accuracy: 1e-6)
        XCTAssertEqual(r.width, 30, accuracy: 1e-6)
        XCTAssertEqual(r.height, 10, accuracy: 1e-6)
        XCTAssertEqual(r.angle, 0.3, accuracy: 1e-6)
    }

    func testAngleNormalizationSwapsSides() {
        let r = RotatedRect(center: Point(0, 0), width: 10, height: 20, angle: .pi / 2 + 0.1)
        XCTAssertEqual(r.angle, 0.1, accuracy: 1e-9)
        XCTAssertEqual(r.width, 20, accuracy: 1e-9)
        XCTAssertEqual(r.height, 10, accuracy: 1e-9)
        let c = r.corners
        XCTAssertLessThan(c[0].x, c[1].x) // TL left of TR
        XCTAssertLessThan(c[0].y, c[3].y) // TL above BL
    }

    func testMorphologyKeepsShapesAtBorder() {
        let w = 20, h = 20
        var m = [UInt8](repeating: 0, count: w * h)
        for y in 0..<8 { for x in 0..<8 { m[y * w + x] = 1 } }
        let opened = Morphology.dilate(Morphology.erode(m, w, h, 2), w, h, 2)
        XCTAssertEqual(opened, m)
    }

    func testFillHoles() {
        let w = 9, h = 9
        var m = [UInt8](repeating: 0, count: w * h)
        for i in 2...6 { m[2 * w + i] = 1; m[6 * w + i] = 1; m[i * w + 2] = 1; m[i * w + 6] = 1 }
        let filled = Morphology.fillHoles(m, w, h)
        XCTAssertEqual(filled[4 * w + 4], 1)
        XCTAssertEqual(filled[0], 0)
    }
}
