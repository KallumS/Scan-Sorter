import Foundation

/// 8-bit RGBA pixels, row-major, no padding. Alpha is ignored.
public struct RGBAImage: Sendable {
    public let width: Int
    public let height: Int
    public var pixels: [UInt8]

    public init(width: Int, height: Int, pixels: [UInt8]) {
        precondition(pixels.count == width * height * 4)
        self.width = width
        self.height = height
        self.pixels = pixels
    }

    public init(width: Int, height: Int, fill: (UInt8, UInt8, UInt8)) {
        self.width = width
        self.height = height
        var px = [UInt8](repeating: 255, count: width * height * 4)
        for i in 0..<(width * height) {
            px[i * 4] = fill.0; px[i * 4 + 1] = fill.1; px[i * 4 + 2] = fill.2
        }
        self.pixels = px
    }
}

public enum BackgroundMode: String, Codable, CaseIterable, Sendable, Identifiable {
    case auto, white, black
    public var id: String { rawValue }
    public var label: String {
        switch self {
        case .auto: return "Automatic"
        case .white: return "White"
        case .black: return "Black"
        }
    }
}

public struct DetectionSettings: Codable, Equatable, Sendable {
    /// Colour of the scanner lid / backing behind the photos.
    public var background: BackgroundMode = .auto
    /// 0...1. Higher finds fainter photo edges (e.g. white-bordered prints on a white lid)
    /// but is more likely to pick up dust and lid texture.
    public var sensitivity: Double = 0.6
    /// Smallest photo to keep: its shorter side as a fraction of the scan's shorter side.
    public var minimumPhotoSize: Double = 0.06
    /// Amount trimmed from each edge, as a fraction of the photo's shorter side,
    /// so no slivers of background remain.
    public var edgeTrim: Double = 0.005
    /// Longest side (pixels) of the image the detector works on.
    public var analysisMaxDimension: Int = 1500

    public init() {}

    /// Anything missing or unreadable in saved settings goes back to its default; numbers are kept in range.
    public init(from decoder: Decoder) throws {
        self.init()
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func clamp(_ v: Double?, _ lo: Double, _ hi: Double, _ d: Double) -> Double { min(max(v ?? d, lo), hi) }
        background = (try? c.decodeIfPresent(BackgroundMode.self, forKey: .background)) ?? background
        sensitivity = clamp(try? c.decodeIfPresent(Double.self, forKey: .sensitivity), 0, 1, sensitivity)
        minimumPhotoSize = clamp(try? c.decodeIfPresent(Double.self, forKey: .minimumPhotoSize), 0.02, 0.3, minimumPhotoSize)
        edgeTrim = clamp(try? c.decodeIfPresent(Double.self, forKey: .edgeTrim), 0, 0.03, edgeTrim)
        analysisMaxDimension = Int(clamp((try? c.decodeIfPresent(Int.self, forKey: .analysisMaxDimension)).map(Double.init),
                                         500, 4000, Double(analysisMaxDimension)))
    }
}

public struct DetectedPhoto: Equatable, Sendable {
    /// Normalized corners in the scan (0...1, top-left origin).
    public var quad: Quad
    /// Tilt of the photo on the scanner, degrees (positive = clockwise).
    public var angleDegrees: Double
    /// How much of the bounding rectangle the detected shape fills (1 = perfect rectangle).
    /// Low values usually mean two photos merged or an odd shape: worth a look.
    public var fillRatio: Double
    /// The photo reaches the edge of the scan, so part of it may be cut off.
    public var touchesEdge: Bool

    public var looksSuspicious: Bool { fillRatio < 0.85 }
}

public struct DetectionResult: Sendable {
    public var photos: [DetectedPhoto]
    public var backgroundIsWhite: Bool
    public var backgroundColor: (UInt8, UInt8, UInt8)
    public var colorThreshold: Double
    public var edgeThreshold: Double
}

/// Finds individual photos on a flatbed scan.
///
/// 1. Estimate the background colour (white or black) from the scan's outer band.
/// 2. Mark pixels that differ from the background in colour, or that lie on a strong edge.
/// 3. Close small gaps, fill enclosed holes, then open to remove thin lines and specks.
/// 4. Each remaining connected blob is a photo; fit a minimum-area rotated rectangle.
public enum PhotoDetector {

    public static func detect(_ image: RGBAImage, settings: DetectionSettings = DetectionSettings()) -> DetectionResult {
        let w = image.width, h = image.height, n = w * h
        let sens = min(max(settings.sensitivity, 0), 1)
        let minDim = min(w, h)

        // --- 3x3 box blur of RGB to suppress scanner noise and dust.
        let blurred = boxBlurRGB(image)
        var lum = [UInt8](repeating: 0, count: n)
        for i in 0..<n {
            let r = Int(blurred[i * 3]), g = Int(blurred[i * 3 + 1]), b = Int(blurred[i * 3 + 2])
            lum[i] = UInt8((r * 299 + g * 587 + b * 114) / 1000)
        }

        // --- Background estimation from the outer band.
        let band = max(2, Int(Double(minDim) * 0.03))
        var borderIdx: [Int] = []
        borderIdx.reserveCapacity(2 * band * (w + h))
        for y in 0..<h {
            if y < band || y >= h - band {
                for x in 0..<w { borderIdx.append(y * w + x) }
            } else {
                for x in 0..<band { borderIdx.append(y * w + x) }
                for x in (w - band)..<w { borderIdx.append(y * w + x) }
            }
        }
        let brightCount = borderIdx.reduce(0) { $0 + (lum[$1] >= 160 ? 1 : 0) }
        let darkCount = borderIdx.reduce(0) { $0 + (lum[$1] <= 95 ? 1 : 0) }
        let white: Bool
        switch settings.background {
        case .auto: white = brightCount >= darkCount
        case .white: white = true
        case .black: white = false
        }
        let bgBorder = borderIdx.filter { white ? lum[$0] >= 160 : lum[$0] <= 95 }
        var bg: (Int, Int, Int) = white ? (245, 245, 245) : (10, 10, 10)
        if !bgBorder.isEmpty {
            var hr = [Int](repeating: 0, count: 256), hg = hr, hb = hr
            for i in bgBorder {
                hr[Int(blurred[i * 3])] += 1; hg[Int(blurred[i * 3 + 1])] += 1; hb[Int(blurred[i * 3 + 2])] += 1
            }
            bg = (histogramMedian(hr), histogramMedian(hg), histogramMedian(hb))
        }

        // --- Colour distance from background (max over channels).
        var dist = [UInt8](repeating: 0, count: n)
        for i in 0..<n {
            let dr = abs(Int(blurred[i * 3]) - bg.0)
            let dg = abs(Int(blurred[i * 3 + 1]) - bg.1)
            let db = abs(Int(blurred[i * 3 + 2]) - bg.2)
            dist[i] = UInt8(max(dr, max(dg, db)))
        }

        // --- Sobel gradient magnitude of blurred luminance.
        var mag = [Float](repeating: 0, count: n)
        if w >= 3 && h >= 3 {
            lum.withUnsafeBufferPointer { L in
                for y in 0..<h {
                    let ym = max(y - 1, 0) * w, y0 = y * w, yp = min(y + 1, h - 1) * w
                    for x in 0..<w {
                        let xm = max(x - 1, 0), xp = min(x + 1, w - 1)
                        let gx = (Int(L[ym + xp]) + 2 * Int(L[y0 + xp]) + Int(L[yp + xp]))
                               - (Int(L[ym + xm]) + 2 * Int(L[y0 + xm]) + Int(L[yp + xm]))
                        let gy = (Int(L[yp + xm]) + 2 * Int(L[yp + x]) + Int(L[yp + xp]))
                               - (Int(L[ym + xm]) + 2 * Int(L[ym + x]) + Int(L[ym + xp]))
                        mag[y0 + x] = Float(gx * gx + gy * gy).squareRoot()
                    }
                }
            }
        }

        // --- Noise-adaptive thresholds.
        let colorNoise = median(bgBorder.map { Double(dist[$0]) })
        let edgeNoise = median(bgBorder.map { Double(mag[$0]) })
        let colorThreshold = max(colorNoise * 4 + 4, 24 - 16 * sens)
        let edgeThreshold = max(edgeNoise * 6, 80 - 56 * sens)

        var mask = [UInt8](repeating: 0, count: n)
        let ct = UInt8(min(254, colorThreshold)), et = Float(edgeThreshold)
        for i in 0..<n where dist[i] > ct || mag[i] > et { mask[i] = 1 }

        // --- Morphology: close gaps in outlines, fill enclosed areas, remove thin lines/specks.
        let closeR = max(1, Int((Double(minDim) * 0.002).rounded()))
        let openR = max(2, Int((Double(minDim) * 0.004).rounded()))
        mask = Morphology.erode(Morphology.dilate(mask, w, h, closeR), w, h, closeR)
        mask = Morphology.fillHoles(mask, w, h)
        mask = Morphology.dilate(Morphology.erode(mask, w, h, openR), w, h, openR)

        // --- Connected components -> rotated rectangles.
        let minSide = settings.minimumPhotoSize * Double(minDim)
        let minArea = minSide * minSide
        var photos: [DetectedPhoto] = []
        for comp in Morphology.components(mask, w, h) where Double(comp.area) >= minArea {
            guard let rect = Geometry.minimumAreaRect(hull: Geometry.convexHull(comp.outline)) else { continue }
            let shortSide = min(rect.width, rect.height), longSide = max(rect.width, rect.height)
            guard shortSide >= minSide, longSide / shortSide <= 10 else { continue }

            var r = rect
            if abs(r.angle) < 0.15 * .pi / 180 { r.angle = 0 }
            // The blur and edge filter widen the mask by ~2-3 px on each side; remove that, then the user's trim.
            let trim = 2.5 + settings.edgeTrim * shortSide
            r = r.insetBy(trim)
            let corners = r.corners.map { Point($0.x / Double(w), $0.y / Double(h)) }
            let quad = Quad(topLeft: corners[0], topRight: corners[1], bottomRight: corners[2], bottomLeft: corners[3]).clamped()
            let touches = comp.minX <= 1 || comp.minY <= 1 || comp.maxX >= w - 2 || comp.maxY >= h - 2
            photos.append(DetectedPhoto(quad: quad,
                                        angleDegrees: r.angle * 180 / .pi,
                                        fillRatio: Double(comp.area) / rect.area,
                                        touchesEdge: touches))
        }

        return DetectionResult(photos: readingOrder(photos),
                               backgroundIsWhite: white,
                               backgroundColor: (UInt8(bg.0), UInt8(bg.1), UInt8(bg.2)),
                               colorThreshold: colorThreshold,
                               edgeThreshold: edgeThreshold)
    }

    /// Sorts photos top-to-bottom in rows, left-to-right within a row.
    public static func readingOrder(_ photos: [DetectedPhoto]) -> [DetectedPhoto] {
        let sorted = photos.sorted { $0.quad.minY < $1.quad.minY }
        var rows: [[DetectedPhoto]] = []
        for p in sorted {
            if let last = rows.last, let first = last.first {
                // Same row if this photo's centre lies within the vertical span of the row's first photo.
                if p.quad.center.y < first.quad.maxY && p.quad.center.y > first.quad.minY {
                    rows[rows.count - 1].append(p)
                    continue
                }
            }
            rows.append([p])
        }
        return rows.flatMap { $0.sorted { $0.quad.center.x < $1.quad.center.x } }
    }

    // MARK: - Helpers

    static func boxBlurRGB(_ image: RGBAImage) -> [UInt8] {
        let w = image.width, h = image.height
        var tmp = [UInt16](repeating: 0, count: w * h * 3)
        var out = [UInt8](repeating: 0, count: w * h * 3)
        image.pixels.withUnsafeBufferPointer { P in
            for y in 0..<h {
                for x in 0..<w {
                    let xm = max(x - 1, 0), xp = min(x + 1, w - 1)
                    for c in 0..<3 {
                        tmp[(y * w + x) * 3 + c] = UInt16(P[(y * w + xm) * 4 + c]) + UInt16(P[(y * w + x) * 4 + c]) + UInt16(P[(y * w + xp) * 4 + c])
                    }
                }
            }
        }
        for y in 0..<h {
            let ym = max(y - 1, 0), yp = min(y + 1, h - 1)
            for x in 0..<w {
                for c in 0..<3 {
                    let s = Int(tmp[(ym * w + x) * 3 + c]) + Int(tmp[(y * w + x) * 3 + c]) + Int(tmp[(yp * w + x) * 3 + c])
                    out[(y * w + x) * 3 + c] = UInt8((s + 4) / 9)
                }
            }
        }
        return out
    }

    static func histogramMedian(_ hist: [Int]) -> Int {
        let total = hist.reduce(0, +)
        var acc = 0
        for (v, c) in hist.enumerated() {
            acc += c
            if acc * 2 >= total { return v }
        }
        return 0
    }

    static func median(_ values: [Double]) -> Double {
        guard !values.isEmpty else { return 0 }
        let s = values.sorted()
        return s[s.count / 2]
    }
}

/// Binary morphology on 0/1 masks using square structuring elements.
/// Out-of-bounds pixels are ignored (windows are clipped), so shapes touching the
/// image border are not eaten away.
public enum Morphology {

    public static func dilate(_ m: [UInt8], _ w: Int, _ h: Int, _ r: Int) -> [UInt8] {
        let horiz = windowPass(m, w, h, r, horizontal: true, all: false)
        return windowPass(horiz, w, h, r, horizontal: false, all: false)
    }

    public static func erode(_ m: [UInt8], _ w: Int, _ h: Int, _ r: Int) -> [UInt8] {
        let horiz = windowPass(m, w, h, r, horizontal: true, all: true)
        return windowPass(horiz, w, h, r, horizontal: false, all: true)
    }

    /// Sliding-window any/all along rows or columns, O(n) regardless of r.
    static func windowPass(_ m: [UInt8], _ w: Int, _ h: Int, _ r: Int, horizontal: Bool, all: Bool) -> [UInt8] {
        var out = [UInt8](repeating: 0, count: w * h)
        let lines = horizontal ? h : w
        let len = horizontal ? w : h
        var prefix = [Int](repeating: 0, count: len + 1)
        m.withUnsafeBufferPointer { M in
            for line in 0..<lines {
                for k in 0..<len {
                    let idx = horizontal ? line * w + k : k * w + line
                    prefix[k + 1] = prefix[k] + Int(M[idx])
                }
                for k in 0..<len {
                    let lo = max(0, k - r), hi = min(len - 1, k + r)
                    let sum = prefix[hi + 1] - prefix[lo]
                    let on = all ? (sum == hi - lo + 1) : (sum > 0)
                    let idx = horizontal ? line * w + k : k * w + line
                    out[idx] = on ? 1 : 0
                }
            }
        }
        return out
    }

    /// Sets every background pixel not reachable from the image border to foreground.
    public static func fillHoles(_ m: [UInt8], _ w: Int, _ h: Int) -> [UInt8] {
        var reached = [Bool](repeating: false, count: w * h)
        var stack: [Int] = []
        func seed(_ i: Int) {
            if m[i] == 0 && !reached[i] { reached[i] = true; stack.append(i) }
        }
        for x in 0..<w { seed(x); seed((h - 1) * w + x) }
        for y in 0..<h { seed(y * w); seed(y * w + w - 1) }
        while let i = stack.popLast() {
            let x = i % w, y = i / w
            if x > 0 { seed(i - 1) }
            if x < w - 1 { seed(i + 1) }
            if y > 0 { seed(i - w) }
            if y < h - 1 { seed(i + w) }
        }
        var out = m
        for i in 0..<(w * h) where !reached[i] { out[i] = 1 }
        return out
    }

    public struct Component {
        public var area: Int
        public var minX: Int, minY: Int, maxX: Int, maxY: Int
        /// Pixel-corner points of each row's leftmost and rightmost pixel; enough for the convex hull.
        public var outline: [Point]
    }

    /// 4-connected components of foreground pixels.
    public static func components(_ m: [UInt8], _ w: Int, _ h: Int) -> [Component] {
        var labels = [Int32](repeating: 0, count: w * h)
        var result: [Component] = []
        var stack: [Int] = []
        var next: Int32 = 0
        for start in 0..<(w * h) where m[start] != 0 && labels[start] == 0 {
            next += 1
            labels[start] = next
            stack.append(start)
            var area = 0
            var minX = w, minY = h, maxX = 0, maxY = 0
            while let i = stack.popLast() {
                area += 1
                let x = i % w, y = i / w
                minX = min(minX, x); maxX = max(maxX, x); minY = min(minY, y); maxY = max(maxY, y)
                if x > 0, m[i - 1] != 0, labels[i - 1] == 0 { labels[i - 1] = next; stack.append(i - 1) }
                if x < w - 1, m[i + 1] != 0, labels[i + 1] == 0 { labels[i + 1] = next; stack.append(i + 1) }
                if y > 0, m[i - w] != 0, labels[i - w] == 0 { labels[i - w] = next; stack.append(i - w) }
                if y < h - 1, m[i + w] != 0, labels[i + w] == 0 { labels[i + w] = next; stack.append(i + w) }
            }
            // Row extents (only computed for blobs big enough to matter).
            var outline: [Point] = []
            if area >= 16 {
                for y in minY...maxY {
                    var lo = -1, hi = -1
                    for x in minX...maxX where labels[y * w + x] == next {
                        if lo < 0 { lo = x }
                        hi = x
                    }
                    if lo >= 0 {
                        outline.append(Point(Double(lo), Double(y)))
                        outline.append(Point(Double(hi + 1), Double(y)))
                        outline.append(Point(Double(lo), Double(y + 1)))
                        outline.append(Point(Double(hi + 1), Double(y + 1)))
                    }
                }
            }
            result.append(Component(area: area, minX: minX, minY: minY, maxX: maxX, maxY: maxY, outline: outline))
        }
        return result
    }
}
