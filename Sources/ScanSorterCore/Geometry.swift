import Foundation

/// A 2D point in image space (x right, y down).
public struct Point: Hashable, Codable, Sendable {
    public var x: Double
    public var y: Double

    public init(_ x: Double, _ y: Double) {
        self.x = x
        self.y = y
    }

    static func + (a: Point, b: Point) -> Point { Point(a.x + b.x, a.y + b.y) }
    static func - (a: Point, b: Point) -> Point { Point(a.x - b.x, a.y - b.y) }
    static func * (a: Point, s: Double) -> Point { Point(a.x * s, a.y * s) }
}

/// Four corners of a photo, ordered as they appear when the photo is upright
/// (before any quarter-turn rotation): top-left, top-right, bottom-right, bottom-left.
/// Coordinates are normalized to 0...1 of the scan, origin at the top-left.
public struct Quad: Hashable, Codable, Sendable {
    public var topLeft: Point
    public var topRight: Point
    public var bottomRight: Point
    public var bottomLeft: Point

    public init(topLeft: Point, topRight: Point, bottomRight: Point, bottomLeft: Point) {
        self.topLeft = topLeft
        self.topRight = topRight
        self.bottomRight = bottomRight
        self.bottomLeft = bottomLeft
    }

    /// Axis-aligned quad from a normalized rectangle.
    public init(x: Double, y: Double, width: Double, height: Double) {
        self.init(topLeft: Point(x, y), topRight: Point(x + width, y),
                  bottomRight: Point(x + width, y + height), bottomLeft: Point(x, y + height))
    }

    public var corners: [Point] { [topLeft, topRight, bottomRight, bottomLeft] }

    public var center: Point {
        Point((topLeft.x + topRight.x + bottomRight.x + bottomLeft.x) / 4,
              (topLeft.y + topRight.y + bottomRight.y + bottomLeft.y) / 4)
    }

    public var minX: Double { corners.map(\.x).min()! }
    public var maxX: Double { corners.map(\.x).max()! }
    public var minY: Double { corners.map(\.y).min()! }
    public var maxY: Double { corners.map(\.y).max()! }

    /// Tilt of the top edge in degrees, measured in a frame with the given aspect (width / height).
    public func angleDegrees(aspect: Double) -> Double {
        let dx = (topRight.x - topLeft.x) * aspect
        let dy = topRight.y - topLeft.y
        return atan2(dy, dx) * 180 / .pi
    }

    /// Clamps all corners into the unit square.
    public func clamped() -> Quad {
        func c(_ p: Point) -> Point { Point(min(max(p.x, 0), 1), min(max(p.y, 0), 1)) }
        return Quad(topLeft: c(topLeft), topRight: c(topRight), bottomRight: c(bottomRight), bottomLeft: c(bottomLeft))
    }
}

/// A rectangle with arbitrary rotation, in pixel space.
public struct RotatedRect: Equatable, Sendable {
    public var center: Point
    /// Extent along the rect's own x axis.
    public var width: Double
    /// Extent along the rect's own y axis.
    public var height: Double
    /// Rotation of the rect's x axis from the image x axis, radians. Normalized to (-π/4, π/4].
    public var angle: Double

    public init(center: Point, width: Double, height: Double, angle: Double) {
        self.center = center
        self.width = width
        self.height = height
        self.angle = angle
        normalize()
    }

    /// Re-expresses the same rectangle so that |angle| <= 45°, i.e. its axes are as close to
    /// the image axes as possible. Rotating the frame by 90° swaps width and height.
    private mutating func normalize() {
        let quarter = Double.pi / 2
        while angle > quarter / 2 { angle -= quarter; swap(&width, &height) }
        while angle <= -quarter / 2 { angle += quarter; swap(&width, &height) }
    }

    public var area: Double { width * height }

    /// Corners ordered TL, TR, BR, BL (image coordinates, y down).
    public var corners: [Point] {
        let u = Point(cos(angle), sin(angle))
        let v = Point(-sin(angle), cos(angle))
        let a = width / 2, b = height / 2
        return [center - u * a - v * b,
                center + u * a - v * b,
                center + u * a + v * b,
                center - u * a + v * b]
    }

    public func insetBy(_ d: Double) -> RotatedRect {
        RotatedRect(center: center, width: max(1, width - 2 * d), height: max(1, height - 2 * d), angle: angle)
    }
}

public enum Geometry {
    /// Convex hull (Andrew's monotone chain). Returns points counter-clockwise in a y-up frame.
    public static func convexHull(_ input: [Point]) -> [Point] {
        let pts = Array(Set(input)).sorted { $0.x == $1.x ? $0.y < $1.y : $0.x < $1.x }
        guard pts.count > 2 else { return pts }
        func cross(_ o: Point, _ a: Point, _ b: Point) -> Double {
            (a.x - o.x) * (b.y - o.y) - (a.y - o.y) * (b.x - o.x)
        }
        var lower: [Point] = []
        for p in pts {
            while lower.count >= 2 && cross(lower[lower.count - 2], lower[lower.count - 1], p) <= 0 { lower.removeLast() }
            lower.append(p)
        }
        var upper: [Point] = []
        for p in pts.reversed() {
            while upper.count >= 2 && cross(upper[upper.count - 2], upper[upper.count - 1], p) <= 0 { upper.removeLast() }
            upper.append(p)
        }
        lower.removeLast()
        upper.removeLast()
        return lower + upper
    }

    /// Minimum-area enclosing rectangle of a convex hull (rotating calipers over hull edges).
    public static func minimumAreaRect(hull: [Point]) -> RotatedRect? {
        guard hull.count >= 3 else { return nil }
        var best: (area: Double, rect: RotatedRect)?
        for i in 0..<hull.count {
            let p = hull[i], q = hull[(i + 1) % hull.count]
            let ex = q.x - p.x, ey = q.y - p.y
            let len = (ex * ex + ey * ey).squareRoot()
            guard len > 1e-9 else { continue }
            let ux = ex / len, uy = ey / len
            var minU = Double.infinity, maxU = -Double.infinity
            var minV = Double.infinity, maxV = -Double.infinity
            for h in hull {
                let u = h.x * ux + h.y * uy
                let v = -h.x * uy + h.y * ux
                minU = min(minU, u); maxU = max(maxU, u)
                minV = min(minV, v); maxV = max(maxV, v)
            }
            let area = (maxU - minU) * (maxV - minV)
            if best == nil || area < best!.area {
                let cu = (minU + maxU) / 2, cv = (minV + maxV) / 2
                let center = Point(cu * ux - cv * uy, cu * uy + cv * ux)
                best = (area, RotatedRect(center: center, width: maxU - minU, height: maxV - minV, angle: atan2(uy, ux)))
            }
        }
        return best?.rect
    }
}
