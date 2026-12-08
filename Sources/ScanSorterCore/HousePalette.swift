import Foundation

/// The house colour scheme, shared with Good Idea, Midi Catalogue, Starting Blocks and the rest
/// of the family (see docs/COLOUR.md): a dark cool-grey ground, light grey controls lettered in
/// dark ink, and one yellow for whatever is switched on.
///
/// Kept here, outside the window code, so tests can hold its rules: every grey blue-shifted
/// (R < G < B), every colour used for words at least 7:1 on the ground.
public struct HouseColor: Hashable, Sendable {
    public let red: UInt8, green: UInt8, blue: UInt8

    public init(_ hex: UInt32) {
        red = UInt8((hex >> 16) & 0xFF)
        green = UInt8((hex >> 8) & 0xFF)
        blue = UInt8(hex & 0xFF)
    }

    public var hex: String { String(format: "#%02X%02X%02X", red, green, blue) }

    /// WCAG relative luminance.
    public var luminance: Double {
        func lin(_ c: UInt8) -> Double {
            let s = Double(c) / 255
            return s <= 0.03928 ? s / 12.92 : pow((s + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * lin(red) + 0.7152 * lin(green) + 0.0722 * lin(blue)
    }

    public func contrast(with other: HouseColor) -> Double {
        let a = luminance, b = other.luminance
        return (max(a, b) + 0.05) / (min(a, b) + 0.05)
    }

    public var isBlueShiftedGrey: Bool { red < green && green < blue }
}

public enum HousePalette {
    // The four that carry it.
    /// Whatever is switched on: a chosen button, a ticked box, the selected photo. Nothing else.
    public static let accent = HouseColor(0xFFF200)
    public static let accentHover = HouseColor(0xFFF42E)
    public static let accentHeld = HouseColor(0xD1C600)
    /// Buttons, raised off the ground.
    public static let control = HouseColor(0xA9AFBA)
    public static let controlHover = HouseColor(0xC0C6CF)
    public static let controlHeld = HouseColor(0x8F96A2)
    /// The window behind everything.
    public static let ground = HouseColor(0x23272E)
    /// The text on every button, chosen or not.
    public static let ink = HouseColor(0x14171C)

    // The ramp.
    /// Behind the scan, where the photos are shown (the piano roll's ground in Good Idea).
    public static let canvas = HouseColor(0x111419)
    /// Sunken frames: the scan list, fields, scrollbar track.
    public static let sunken = HouseColor(0x1A1D23)
    /// The top bar and the message under it.
    public static let bar = HouseColor(0x1B1F25)
    /// The selected scan in the list.
    public static let frameHover = HouseColor(0x22262D)
    /// A scan in the list under the pointer (the roll's beat lines in Good Idea).
    public static let rowHover = HouseColor(0x1E2228)
    /// A step lighter than the window: placeholder thumbnails.
    public static let raised = HouseColor(0x2A2F37)
    /// Separators, a disabled button.
    public static let rule = HouseColor(0x3A404A)
    public static let scrollThumb = HouseColor(0x6D7581)
    /// The edge of a tick box (4.7:1). Never words, but for disabled text.
    public static let edge = HouseColor(0x8A919C)
    /// Secondary text: hints, labels, the status line (7.4:1).
    public static let textDim = HouseColor(0xB0B6C0)
    /// Numbers on photos and the keys in a menu (8.6:1).
    public static let textNumber = HouseColor(0xBFC5CE)
    /// Body text (11.4:1).
    public static let text = HouseColor(0xDDE1E7)
    /// The keyboard's focus ring. Not the accent: yellow means on, and a focused control need not be.
    public static let focus = HouseColor(0xF2F4F7)

    // Off the ramp.
    /// Marks a warning (an outline, an icon). It marks; it does not letter: 3.4:1.
    public static let warn = HouseColor(0xD2483F)
    /// A warning's words (7.6:1).
    public static let warnText = HouseColor(0xFF9E96)

    public static let greys: [HouseColor] = [
        canvas, ink, sunken, bar, rowHover, frameHover, ground, raised, rule, scrollThumb, edge,
        controlHeld, control, textDim, textNumber, controlHover, text, focus,
    ]

    /// Colours that letter words on the ground.
    public static let wordColors: [HouseColor] = [text, textDim, textNumber, warnText]
}
