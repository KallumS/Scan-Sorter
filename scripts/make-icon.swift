// Draws the app icon into an .iconset folder: swift scripts/make-icon.swift <output.iconset>
import AppKit

let out = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "AppIcon.iconset")
try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)

func draw(size: Int) -> Data {
    let s = CGFloat(size)
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                               bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let ctx = NSGraphicsContext.current!.cgContext

    // Background: scanner-glass blue squircle.
    let inset = s * 0.1
    let bg = CGRect(x: inset, y: inset, width: s - 2 * inset, height: s - 2 * inset)
    let bgPath = CGPath(roundedRect: bg, cornerWidth: s * 0.18, cornerHeight: s * 0.18, transform: nil)
    ctx.addPath(bgPath)
    ctx.clip()
    let colors = [CGColor(red: 0.16, green: 0.35, blue: 0.75, alpha: 1), CGColor(red: 0.08, green: 0.16, blue: 0.4, alpha: 1)] as CFArray
    let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 1])!
    ctx.drawLinearGradient(grad, start: CGPoint(x: 0, y: s), end: CGPoint(x: 0, y: 0), options: [])

    // Three photos, slightly tilted.
    let photos: [(CGFloat, CGFloat, CGFloat, CGColor)] = [
        (0.36, 0.62, -8, CGColor(red: 0.95, green: 0.65, blue: 0.3, alpha: 1)),
        (0.64, 0.58, 6, CGColor(red: 0.4, green: 0.75, blue: 0.45, alpha: 1)),
        (0.5, 0.33, -2, CGColor(red: 0.55, green: 0.7, blue: 0.95, alpha: 1)),
    ]
    for (cx, cy, angle, color) in photos {
        ctx.saveGState()
        ctx.translateBy(x: cx * s, y: cy * s)
        ctx.rotate(by: angle * .pi / 180)
        let w = s * 0.3, h = s * 0.22
        ctx.setShadow(offset: CGSize(width: 0, height: -s * 0.01), blur: s * 0.03, color: CGColor(gray: 0, alpha: 0.5))
        ctx.setFillColor(CGColor(gray: 1, alpha: 1))
        ctx.fill(CGRect(x: -w / 2, y: -h / 2, width: w, height: h))
        ctx.setShadow(offset: .zero, blur: 0, color: nil)
        let b = s * 0.018
        ctx.setFillColor(color)
        ctx.fill(CGRect(x: -w / 2 + b, y: -h / 2 + b, width: w - 2 * b, height: h - 2 * b))
        ctx.restoreGState()
    }
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

for base in [16, 32, 128, 256, 512] {
    try! draw(size: base).write(to: out.appendingPathComponent("icon_\(base)x\(base).png"))
    try! draw(size: base * 2).write(to: out.appendingPathComponent("icon_\(base)x\(base)@2x.png"))
}
