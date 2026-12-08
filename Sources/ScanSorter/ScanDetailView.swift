import ScanSorterCore
import SwiftUI

struct ScanDetailView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.textScale) private var scale
    let scan: ScanItem

    var body: some View {
        VStack(spacing: 0) {
            header
            Rule()
            ScanPreview(scan: scan)
                .padding(Px(scale: scale)(16))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Theme.canvas)
            Rule()
            PhotoStrip(scan: scan)
        }
        .task(id: scan.id) { await model.loadPreview(for: scan.id) }
    }

    private var header: some View {
        let px = Px(scale: scale)
        return HStack(spacing: px.gap) {
            VStack(alignment: .leading, spacing: px(2)) {
                Text(scan.source.displayName)
                    .houseText(.strong)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text(hint)
                    .houseText(.caption, color: isFailed ? Theme.warnText : Theme.textDim)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Button("Detect Again") { model.redetect([scan.id]) }
                .buttonStyle(HouseButtonStyle())
                .help("Find the photos on this scan again with the current settings (⇧⌘D).")
                .disabled(scan.status == .processing)
            Button("Export This Scan") { model.export([scan.id]) }
                .buttonStyle(HouseButtonStyle())
                .help("Save this scan’s photos as \(model.settings.processing.format.name).")
                .disabled(!scan.isReady || scan.includedPhotos.isEmpty || model.exportProgress != nil)
        }
        .padding(.horizontal, px.gap)
        .padding(.vertical, px(8))
    }

    private var isFailed: Bool {
        if case .failed = scan.status { return true }
        return false
    }

    private var hint: String {
        switch scan.status {
        case .pending, .processing: return "Finding photos…"
        case .failed(let e): return e
        default:
            return "Click a photo to select it. Drag across the scan to add a photo that was missed."
        }
    }
}

/// The whole scan with each photo outlined and numbered.
struct ScanPreview: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.textScale) private var scale
    let scan: ScanItem
    @State private var dragStart: CGPoint?
    @State private var dragEnd: CGPoint?

    private var image: CGImage? {
        if let p = model.preview, p.scanID == scan.id { return p.image }
        return scan.thumbnail
    }

    private var canDraw: Bool { model.preview?.scanID == scan.id && scan.isReady }

    private var isFailed: Bool {
        if case .failed = scan.status { return true }
        return false
    }

    var body: some View {
        if let image {
            Image(decorative: image, scale: 1)
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: .fit)
                .overlay { GeometryReader { geo in annotations(size: geo.size) } }
                .overlay {
                    if !scan.isFinished {
                        ProgressView().controlSize(.large)
                    }
                }
                .accessibilityElement(children: .contain)
                .accessibilityLabel("Scan with \(scan.photos.count) photos marked")
        } else if isFailed {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 40 * scale))
                .foregroundStyle(Theme.warn)
        } else {
            ProgressView()
        }
    }

    private func path(for quad: Quad, in size: CGSize) -> Path {
        Path { p in
            let pts = quad.corners.map { CGPoint(x: $0.x * size.width, y: $0.y * size.height) }
            p.addLines(pts)
            p.closeSubpath()
        }
    }

    /// Outline colours: the selected photo takes the accent; one to check is marked in the
    /// warning red; one not being saved is dashed in the edge grey; the rest the controls' grey.
    private func outline(for photo: PhotoItem, selected: Bool) -> Color {
        if selected { return Theme.accent }
        if !photo.included { return Theme.edge }
        return photo.needsReview ? Theme.warn : Theme.control
    }

    @ViewBuilder private func annotations(size: CGSize) -> some View {
        let px = Px(scale: scale)
        ZStack(alignment: .topLeading) {
            Color.clear.contentShape(Rectangle())

            ForEach(Array(scan.photos.enumerated()), id: \.element.id) { index, photo in
                let selected = model.selectedPhotoID == photo.id
                let color = outline(for: photo, selected: selected)
                if selected {
                    path(for: photo.quad, in: size).fill(Theme.accent.opacity(0.12))
                }
                path(for: photo.quad, in: size)
                    .stroke(color, style: StrokeStyle(lineWidth: selected ? px(4) : px(2), dash: photo.included ? [] : [px(6), px(4)]))
                if selected {
                    // Corner marks: the selection is shown by shape as well as colour.
                    ForEach(0..<4, id: \.self) { i in
                        let c = photo.quad.corners[i]
                        Rectangle().fill(Theme.accent)
                            .frame(width: px(10), height: px(10))
                            .position(x: c.x * size.width, y: c.y * size.height)
                    }
                }
                PhotoBadge(number: index + 1, photo: photo, selected: selected)
                    .position(x: photo.quad.center.x * size.width, y: photo.quad.center.y * size.height)
            }

            if let a = dragStart, let b = dragEnd {
                let r = CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y))
                Rectangle()
                    .path(in: r)
                    .stroke(Theme.focus, style: StrokeStyle(lineWidth: px(2), dash: [px(6), px(4)]))
            }
        }
        .onTapGesture(coordinateSpace: .local) { location in
            let hit = scan.photos.last { path(for: $0.quad, in: size).contains(location) }
            model.selectedPhotoID = hit?.id
        }
        .gesture(
            DragGesture(minimumDistance: 6, coordinateSpace: .local)
                .onChanged { value in
                    guard canDraw else { return }
                    dragStart = clamp(value.startLocation, size)
                    dragEnd = clamp(value.location, size)
                }
                .onEnded { _ in
                    defer { dragStart = nil; dragEnd = nil }
                    guard canDraw, let a = dragStart, let b = dragEnd, size.width > 0, size.height > 0 else { return }
                    let x0 = min(a.x, b.x) / size.width, x1 = max(a.x, b.x) / size.width
                    let y0 = min(a.y, b.y) / size.height, y1 = max(a.y, b.y) / size.height
                    guard x1 - x0 > 0.02, y1 - y0 > 0.02 else { return }
                    model.addManualPhoto(quad: Quad(x: x0, y: y0, width: x1 - x0, height: y1 - y0), to: scan.id)
                }
        )
    }

    private func clamp(_ p: CGPoint, _ size: CGSize) -> CGPoint {
        CGPoint(x: min(max(p.x, 0), size.width), y: min(max(p.y, 0), size.height))
    }
}

/// A photo's number, with an arrow when it will be turned and a mark when it needs checking.
struct PhotoBadge: View {
    @Environment(\.textScale) private var scale
    let number: Int
    let photo: PhotoItem
    let selected: Bool

    var body: some View {
        let px = Px(scale: scale)
        HStack(spacing: px(4)) {
            if photo.needsReview {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Theme.warn)
            }
            Text("\(number)").fontWeight(.bold)
            if photo.quarterTurns != 0 {
                Image(systemName: turnSymbol(photo.quarterTurns))
            }
        }
        .font(.system(size: 13 * scale))
        .foregroundStyle(Theme.ink)
        .padding(.horizontal, px(8))
        .frame(minHeight: px(24))
        .background(Capsule().fill(selected ? Theme.accent : (photo.included ? Theme.control : Theme.edge)))
        .help(turnDescription(photo.quarterTurns))
    }
}

func turnSymbol(_ turns: Int) -> String {
    switch turns {
    case 1: return "arrow.clockwise"
    case 2: return "arrow.up.arrow.down"
    case 3: return "arrow.counterclockwise"
    default: return "arrow.up"
    }
}

func turnDescription(_ turns: Int) -> String {
    switch turns {
    case 1: return "Will be turned 90° clockwise."
    case 2: return "Will be turned upside down."
    case 3: return "Will be turned 90° anticlockwise."
    default: return "Already the right way up."
    }
}

/// The photos as they will be saved.
struct PhotoStrip: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.textScale) private var scale
    let scan: ScanItem

    var body: some View {
        let px = Px(scale: scale)
        Group {
            if scan.isReady && scan.photos.isEmpty {
                VStack(spacing: px(6)) {
                    Text("No photos were found on this scan.").houseText(.body)
                    Text("Drag across the scan to mark a photo, or change Background and Sensitivity in Settings (⌘,), then click Detect Again.")
                        .houseText(.caption, color: Theme.textDim)
                        .multilineTextAlignment(.center)
                }
                .padding(px.gap)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView(.horizontal) {
                    HStack(alignment: .top, spacing: px.gap) {
                        ForEach(Array(scan.photos.enumerated()), id: \.element.id) { index, photo in
                            PhotoCard(number: index + 1, photo: photo, scanID: scan.id,
                                      selected: model.selectedPhotoID == photo.id)
                        }
                    }
                    .padding(px.gap)
                }
            }
        }
        .frame(height: px(290))
        .background(Theme.ground)
    }
}

struct PhotoCard: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.textScale) private var scale
    let number: Int
    let photo: PhotoItem
    let scanID: UUID
    let selected: Bool

    var body: some View {
        let px = Px(scale: scale)
        VStack(spacing: px(8)) {
            Button {
                model.selectedPhotoID = photo.id
            } label: {
                ZStack(alignment: .topLeading) {
                    Group {
                        if let thumb = photo.thumbnail {
                            Image(decorative: thumb, scale: 1)
                                .resizable()
                                .interpolation(.high)
                                .aspectRatio(contentMode: .fit)
                        } else {
                            ProgressView()
                        }
                    }
                    .frame(width: px(170), height: px(140))
                    .opacity(photo.included ? 1 : 0.35)

                    PhotoBadge(number: number, photo: photo, selected: selected)
                        .padding(px(4))
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel(accessibilityText)
            .accessibilityAddTraits(selected ? .isSelected : [])

            HStack(spacing: px(8)) {
                Button { model.rotate(photo.id, in: scanID, by: -1) } label: {
                    Image(systemName: "rotate.left").accessibilityLabel("Turn Anticlockwise")
                }
                .buttonStyle(HouseButtonStyle(square: true))
                .help("Turn anticlockwise (⌘[).")
                Button { model.rotate(photo.id, in: scanID, by: 1) } label: {
                    Image(systemName: "rotate.right").accessibilityLabel("Turn Clockwise")
                }
                .buttonStyle(HouseButtonStyle(square: true))
                .help("Turn clockwise (⌘]).")
                Toggle("Save", isOn: Binding(get: { photo.included }, set: { _ in model.toggleIncluded(photo.id, in: scanID) }))
                    .toggleStyle(HouseCheckboxStyle())
                    .help("Save this photo when you export (⌘I).")
                Button { model.deletePhoto(photo.id, in: scanID) } label: {
                    Image(systemName: "trash").accessibilityLabel("Remove Photo")
                }
                .buttonStyle(HouseButtonStyle(square: true))
                .help("Remove this photo from the scan. You can undo it.")
            }

            if let note = notes {
                Text(note)
                    .houseText(.caption, color: photo.needsReview ? Theme.warnText : Theme.textDim)
                    .multilineTextAlignment(.center)
                    .lineLimit(4)
                    .frame(width: px(190))
            }
        }
        .padding(px(8))
        .background(RoundedRectangle(cornerRadius: px(8)).fill(Color.clear))
        .overlay(RoundedRectangle(cornerRadius: px(8)).strokeBorder(selected ? Theme.accent : Color.clear, lineWidth: px(2)))
    }

    private var notes: String? {
        var parts: [String] = []
        if photo.isManual { parts.append("Added by you.") }
        if let o = photo.orientationNote { parts.append(o) }
        parts += photo.warnings
        return parts.isEmpty ? nil : parts.joined(separator: "\n")
    }

    private var accessibilityText: String {
        var t = "Photo \(number). \(turnDescription(photo.quarterTurns))"
        if !photo.included { t += " Not being saved." }
        if let n = notes { t += " " + n.replacingOccurrences(of: "\n", with: " ") }
        return t
    }
}
