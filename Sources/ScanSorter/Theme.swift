import ScanSorterCore
import SwiftUI

// The house scheme (docs/COLOUR.md) and Apple's HIG Foundations, as Good Idea applies them
// (its decisions 0030 and 0031): 13-point system text, controls 28 points tall and 12 apart,
// every line of text at least 7:1 on the ground, a chosen control marked by more than colour,
// and a View → Text Size setting that everything scales with.

extension Color {
    init(house c: HouseColor) {
        self.init(.sRGB, red: Double(c.red) / 255, green: Double(c.green) / 255, blue: Double(c.blue) / 255, opacity: 1)
    }
}

extension NSColor {
    convenience init(house c: HouseColor) {
        self.init(srgbRed: CGFloat(c.red) / 255, green: CGFloat(c.green) / 255, blue: CGFloat(c.blue) / 255, alpha: 1)
    }
}

enum Theme {
    static let accent = Color(house: HousePalette.accent)
    static let control = Color(house: HousePalette.control)
    static let ground = Color(house: HousePalette.ground)
    static let ink = Color(house: HousePalette.ink)
    static let canvas = Color(house: HousePalette.canvas)
    static let sunken = Color(house: HousePalette.sunken)
    static let bar = Color(house: HousePalette.bar)
    static let raised = Color(house: HousePalette.raised)
    static let rule = Color(house: HousePalette.rule)
    static let edge = Color(house: HousePalette.edge)
    static let text = Color(house: HousePalette.text)
    static let textDim = Color(house: HousePalette.textDim)
    static let textNumber = Color(house: HousePalette.textNumber)
    static let warn = Color(house: HousePalette.warn)
    static let warnText = Color(house: HousePalette.warnText)
    static let focus = Color(house: HousePalette.focus)

    /// Text Size choices: 100% is the Mac's default 13 points.
    static let textSizes: [Double] = [1, 1.25, 1.5, 2]
}

// MARK: - Text size

private struct TextScaleKey: EnvironmentKey {
    static let defaultValue: CGFloat = 1
}

extension EnvironmentValues {
    /// View → Text Size, 1 to 2. Every font and fixed size goes through it.
    var textScale: CGFloat {
        get { self[TextScaleKey.self] }
        set { self[TextScaleKey.self] = newValue }
    }
}

enum TextRole {
    case body, strong, caption, title, number

    var size: CGFloat {
        switch self {
        case .body, .strong, .number: return 13
        case .caption: return 11
        case .title: return 20
        }
    }

    var weight: Font.Weight {
        switch self {
        case .strong, .number, .title: return .semibold
        default: return .regular
        }
    }
}

extension View {
    /// The system font at a house size, scaled by Text Size.
    func houseFont(_ role: TextRole = .body) -> some View { modifier(HouseFont(role: role)) }

    /// Text in body colour at a house size.
    func houseText(_ role: TextRole = .body, color: Color = Theme.text) -> some View {
        houseFont(role).foregroundStyle(color)
    }
}

private struct HouseFont: ViewModifier {
    @Environment(\.textScale) private var scale
    let role: TextRole
    func body(content: Content) -> some View {
        content.font(.system(size: role.size * scale, weight: role.weight))
    }
}

/// A fixed size, scaled by Text Size (Good Idea's `px()`).
struct Px {
    let scale: CGFloat
    func callAsFunction(_ v: CGFloat) -> CGFloat { v * scale }
    /// Apple's Mac control height.
    var control: CGFloat { 28 * scale }
    /// Apple's Mac spacing between controls.
    var gap: CGFloat { 12 * scale }
}

// MARK: - Buttons

/// A raised grey button lettered in ink. `chosen` makes it the accent, with an ink bar under the
/// label, so a chosen button is not told by colour alone.
struct HouseButtonStyle: ButtonStyle {
    var chosen = false
    var square = false

    func makeBody(configuration: Configuration) -> some View {
        HouseButtonBody(configuration: configuration, chosen: chosen, square: square)
    }
}

private struct HouseButtonBody: View {
    let configuration: ButtonStyleConfiguration
    let chosen: Bool
    let square: Bool
    @Environment(\.isEnabled) private var enabled
    @Environment(\.textScale) private var scale
    @State private var hovering = false

    var body: some View {
        let px = Px(scale: scale)
        configuration.label
            .font(.system(size: 13 * scale, weight: chosen ? .semibold : .regular))
            .lineLimit(1)
            .fixedSize()
            .foregroundStyle(enabled ? Theme.ink : Color(house: HousePalette.edge))
            .padding(.horizontal, square ? 0 : px(12))
            .frame(minWidth: square ? px.control : nil, minHeight: px.control)
            .background(RoundedRectangle(cornerRadius: px(6)).fill(fill))
            .overlay(alignment: .bottom) {
                if chosen {
                    Capsule().fill(Theme.ink).frame(height: px(2)).padding(.horizontal, px(8)).padding(.bottom, px(3))
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: px(6)))
            .onHover { hovering = $0 }
    }

    private var fill: Color {
        guard enabled else { return Theme.rule }
        if chosen {
            if configuration.isPressed { return Color(house: HousePalette.accentHeld) }
            return hovering ? Color(house: HousePalette.accentHover) : Theme.accent
        }
        if configuration.isPressed { return Color(house: HousePalette.controlHeld) }
        return hovering ? Color(house: HousePalette.controlHover) : Theme.control
    }
}

/// A tick box: an edged sunken square, ticked in the accent with an ink mark.
struct HouseCheckboxStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        HouseCheckbox(configuration: configuration)
    }
}

private struct HouseCheckbox: View {
    let configuration: ToggleStyleConfiguration
    @Environment(\.textScale) private var scale
    @Environment(\.isEnabled) private var enabled

    var body: some View {
        let px = Px(scale: scale)
        Button {
            configuration.$isOn.wrappedValue.toggle()
        } label: {
            HStack(spacing: px(6)) {
                ZStack {
                    RoundedRectangle(cornerRadius: px(3))
                        .fill(configuration.isOn ? Theme.accent : Theme.sunken)
                    RoundedRectangle(cornerRadius: px(3))
                        .strokeBorder(configuration.isOn ? Theme.accent : Theme.edge, lineWidth: 1)
                    if configuration.isOn {
                        Image(systemName: "checkmark")
                            .font(.system(size: 10 * scale, weight: .bold))
                            .foregroundStyle(Theme.ink)
                    }
                }
                .frame(width: px(16), height: px(16))
                configuration.label
                    .houseText(.body, color: enabled ? Theme.text : Theme.edge)
            }
            .frame(minHeight: px.control)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(configuration.isOn ? .isSelected : [])
    }
}

/// A row of buttons, one per value, the chosen one in the accent (Good Idea's rows of choices).
struct ChoiceRow<Value: Hashable>: View {
    let values: [Value]
    @Binding var selection: Value
    let label: (Value) -> String
    var help: (Value) -> String? = { _ in nil }
    @Environment(\.textScale) private var scale

    var body: some View {
        FlowRow(spacing: Px(scale: scale)(8)) {
            ForEach(values, id: \.self) { v in
                Button(label(v)) { selection = v }
                    .buttonStyle(HouseButtonStyle(chosen: v == selection))
                    .help(help(v) ?? "")
                    .accessibilityAddTraits(v == selection ? .isSelected : [])
            }
        }
    }
}

/// Lays its children out left to right, wrapping at the edge, so nothing runs off at 200%.
struct FlowRow: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0, widest: CGFloat = 0
        for s in subviews {
            let size = s.sizeThatFits(.unspecified)
            if x > 0 && x + size.width > width { x = 0; y += rowHeight + spacing; rowHeight = 0 }
            x += size.width + spacing
            widest = max(widest, x - spacing)
            rowHeight = max(rowHeight, size.height)
        }
        return CGSize(width: min(widest, width), height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowHeight: CGFloat = 0
        for s in subviews {
            let size = s.sizeThatFits(.unspecified)
            if x > bounds.minX && x + size.width > bounds.maxX { x = bounds.minX; y += rowHeight + spacing; rowHeight = 0 }
            s.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}

/// A one-pixel line from the ramp.
struct Rule: View {
    var vertical = false
    var body: some View {
        Rectangle().fill(Theme.rule).frame(width: vertical ? 1 : nil, height: vertical ? nil : 1)
    }
}
