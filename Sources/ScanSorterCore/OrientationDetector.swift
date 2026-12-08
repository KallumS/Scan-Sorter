#if canImport(Vision)
import Foundation
import CoreGraphics
import ImageIO
import Vision

public struct OrientationGuess: Equatable, Sendable {
    public enum Confidence: String, Sendable { case high, low, none }

    /// Clockwise quarter turns needed to make the photo upright.
    public var quarterTurns: Int
    public var confidence: Confidence
    /// What the guess was based on, for display ("2 faces", "text", ...).
    public var reason: String

    public static let unknown = OrientationGuess(quarterTurns: 0, confidence: .none, reason: "No faces, people or text found")
    /// Used when automatic orientation is switched off: keep the photo as scanned, nothing to flag.
    public static let asScanned = OrientationGuess(quarterTurns: 0, confidence: .high, reason: "Auto-orient off")
}

/// Works out which way up a photo is by looking for upright faces, people and text in each
/// of the four orientations and choosing the one where they read best.
public enum OrientationDetector {

    public static func detect(_ image: CGImage) -> OrientationGuess {
        // Faces are the strongest signal in family photos.
        let faces = (0..<4).map { faceScore(image, turns: $0) }
        if let pick = choose(faces.map { $0.score }, minimum: 0.4) {
            let count = faces[pick.index].count
            return OrientationGuess(quarterTurns: pick.index,
                                    confidence: pick.margin > 0.5 ? .high : .low,
                                    reason: count == 1 ? "1 face" : "\(count) faces")
        }

        // People seen from further away: check that the body points head-up.
        let bodies = (0..<4).map { bodyScore(image, turns: $0) }
        if let pick = choose(bodies, minimum: 0.3) {
            return OrientationGuess(quarterTurns: pick.index,
                                    confidence: pick.margin > 0.5 ? .high : .low,
                                    reason: "people")
        }

        // Text (signs, captions) only recognises well when upright.
        let text = (0..<4).map { textScore(image, turns: $0) }
        if let pick = choose(text, minimum: 0.5) {
            return OrientationGuess(quarterTurns: pick.index,
                                    confidence: pick.margin > 0.6 ? .high : .low,
                                    reason: "text")
        }
        return .unknown
    }

    /// Best index if its score clears `minimum`; margin is how far ahead of the runner-up it is (0...1).
    static func choose(_ scores: [Double], minimum: Double) -> (index: Int, margin: Double)? {
        guard let best = scores.indices.max(by: { scores[$0] < scores[$1] }), scores[best] >= minimum else { return nil }
        let runnerUp = scores.indices.filter { $0 != best }.map { scores[$0] }.max() ?? 0
        return (best, 1 - runnerUp / scores[best])
    }

    static func perform(_ request: VNRequest, on image: CGImage, turns: Int) -> Bool {
        let handler = VNImageRequestHandler(cgImage: image, orientation: exifOrientation(clockwiseQuarterTurns: turns), options: [:])
        do { try handler.perform([request]); return true } catch { return false }
    }

    static func faceScore(_ image: CGImage, turns: Int) -> (score: Double, count: Int) {
        let request = VNDetectFaceRectanglesRequest()
        guard perform(request, on: image, turns: turns), let faces = request.results else { return (0, 0) }
        var score = 0.0, count = 0
        for face in faces {
            // Newer detectors also find tilted faces and report their roll; only count upright ones.
            let roll = face.roll?.doubleValue ?? 0
            let upright = cos(roll)
            guard upright > 0.5 else { continue }
            let size = Double(face.boundingBox.width * face.boundingBox.height)
            score += Double(face.confidence) * upright * (0.5 + min(size * 20, 1))
            count += 1
        }
        return (score, count)
    }

    static func bodyScore(_ image: CGImage, turns: Int) -> Double {
        let request = VNDetectHumanBodyPoseRequest()
        guard perform(request, on: image, turns: turns), let bodies = request.results else { return 0 }
        var score = 0.0
        for body in bodies {
            guard let points = try? body.recognizedPoints(.all) else { continue }
            let top = [points[.neck], points[.nose]].compactMap { $0 }.filter { $0.confidence > 0.3 }.first
            let bottom = [points[.root], points[.leftHip], points[.rightHip]].compactMap { $0 }.filter { $0.confidence > 0.3 }.first
            guard let t = top, let b = bottom else { continue }
            // Vision coordinates have y pointing up.
            let dx = Double(t.location.x - b.location.x), dy = Double(t.location.y - b.location.y)
            let len = (dx * dx + dy * dy).squareRoot()
            guard len > 0.02 else { continue }
            score += max(0, dy / len) * Double(min(t.confidence, b.confidence))
        }
        return score
    }

    static func textScore(_ image: CGImage, turns: Int) -> Double {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        guard perform(request, on: image, turns: turns), let results = request.results else { return 0 }
        var score = 0.0
        for obs in results {
            guard let c = obs.topCandidates(1).first else { continue }
            let letters = c.string.filter(\.isLetter).count
            guard letters >= 3 else { continue }
            score += Double(c.confidence) * min(Double(letters) / 10, 1)
        }
        return score
    }
}
#endif
