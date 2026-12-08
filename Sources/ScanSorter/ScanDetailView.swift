import ScanSorterCore
import SwiftUI

struct ScanDetailView: View {
    @EnvironmentObject private var model: AppModel
    let scan: ScanItem

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            ScanPreview(scan: scan)
                .padding(16)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color(nsColor: .underPageBackgroundColor))
            Divider()
            PhotoStrip(scan: scan)
        }
        .task(id: scan.id) { await model.loadPreview(for: scan.id) }
    }

    private var header: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(scan.url.lastPathComponent).font(.headline)
                Text(hint).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Button("Re-detect") { model.redetect([scan.id]) }
                .disabled(scan.status == .processing)
            Button("Export This Scan") { model.export([scan.id]) }
                .disabled(!scan.isReady || scan.includedPhotos.isEmpty || model.exportProgress != nil)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    private var hint: String {
        switch scan.status {
        case .pending, .processing: return "Detecting photos…"
        case .failed(let e): return e
        default:
            return "Click a photo to select it. Drag on the scan to add a photo that was missed."
        }
    }
}

/// The whole scan with each detected photo outlined and numbered.
struct ScanPreview: View {
    @EnvironmentObject private var model: AppModel
    let scan: ScanItem
    @State private var dragStart: CGPoint?
    @State private var dragEnd: CGPoint?

    private var image: CGImage? {
        if let p = model.preview, p.scanID == scan.id { return p.image }
        return scan.thumbnail
    }

    private var canDraw: Bool { model.preview?.scanID == scan.id && scan.isReady }

    var body: some View {
        if let image {
            Image(decorative: image, scale: 1)
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: .fit)
                .shadow(radius: 3)
                .overlay { GeometryReader { geo in annotations(size: geo.size) } }
                .overlay {
                    if scan.status == .processing || scan.status == .pending {
                        ProgressView().controlSize(.large)
                    }
                }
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

    @ViewBuilder private func annotations(size: CGSize) -> some View {
        ZStack(alignment: .topLeading) {
            Color.clear.contentShape(Rectangle())

            ForEach(Array(scan.photos.enumerated()), id: \.element.id) { index, photo in
                let selected = model.selectedPhotoID == photo.id
                let color: Color = !photo.included ? .gray : (photo.needsReview ? .orange : .accentColor)
                path(for: photo.quad, in: size)
                    .fill(color.opacity(selected ? 0.25 : 0.08))
                path(for: photo.quad, in: size)
                    .stroke(color, style: StrokeStyle(lineWidth: selected ? 4 : 2, dash: photo.included ? [] : [6, 4]))
                badge(index + 1, photo: photo, color: color)
                    .position(x: photo.quad.center.x * size.width, y: photo.quad.center.y * size.height)
            }

            if let a = dragStart, let b = dragEnd {
                let r = CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y))
                Rectangle()
                    .path(in: r)
                    .stroke(Color.accentColor, style: StrokeStyle(lineWidth: 2, dash: [6, 4]))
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

    private func badge(_ number: Int, photo: PhotoItem, color: Color) -> some View {
        HStack(spacing: 4) {
            Text("\(number)").fontWeight(.bold)
            if photo.quarterTurns != 0 {
                Image(systemName: photo.quarterTurns == 2 ? "arrow.up.arrow.down"
                      : photo.quarterTurns == 1 ? "arrow.clockwise" : "arrow.counterclockwise")
            }
        }
        .font(.callout)
        .foregroundStyle(.white)
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(Capsule().fill(color))
        .help(photo.quarterTurns == 0 ? "Already upright" : "Will be turned \(photo.quarterTurns == 2 ? "180°" : photo.quarterTurns == 1 ? "90° clockwise" : "90° anticlockwise")")
    }
}

/// The individual photos as they will be saved.
struct PhotoStrip: View {
    @EnvironmentObject private var model: AppModel
    let scan: ScanItem

    var body: some View {
        Group {
            if scan.isReady && scan.photos.isEmpty {
                VStack(spacing: 6) {
                    Text("No photos found on this scan.")
                    Text("Drag on the scan to mark one, or adjust Background and Sensitivity in Settings (⌘,) and Re-detect.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
            } else {
                ScrollView(.horizontal) {
                    HStack(alignment: .top, spacing: 12) {
                        ForEach(Array(scan.photos.enumerated()), id: \.element.id) { index, photo in
                            PhotoCard(number: index + 1, photo: photo, scanID: scan.id,
                                      selected: model.selectedPhotoID == photo.id)
                        }
                    }
                    .padding(12)
                }
            }
        }
        .frame(height: 250)
    }
}

struct PhotoCard: View {
    @EnvironmentObject private var model: AppModel
    let number: Int
    let photo: PhotoItem
    let scanID: UUID
    let selected: Bool

    var body: some View {
        VStack(spacing: 6) {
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
                .frame(width: 170, height: 150)
                .opacity(photo.included ? 1 : 0.3)

                Text("\(number)")
                    .font(.caption.bold())
                    .foregroundStyle(.white)
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(Capsule().fill(photo.needsReview ? Color.orange : Color.accentColor))
                    .padding(4)
            }
            .contentShape(Rectangle())
            .onTapGesture { model.selectedPhotoID = photo.id }

            HStack(spacing: 2) {
                Button { model.rotate(photo.id, in: scanID, by: -1) } label: { Image(systemName: "rotate.left") }
                    .help("Rotate anticlockwise (⌘[)")
                Button { model.rotate(photo.id, in: scanID, by: 1) } label: { Image(systemName: "rotate.right") }
                    .help("Rotate clockwise (⌘])")
                Toggle("Save", isOn: Binding(get: { photo.included }, set: { _ in model.toggleIncluded(photo.id, in: scanID) }))
                    .toggleStyle(.checkbox)
                    .help("Include this photo when exporting (⌘I)")
                Button(role: .destructive) { model.deletePhoto(photo.id, in: scanID) } label: { Image(systemName: "trash") }
                    .help("Remove this detection")
            }
            .buttonStyle(.borderless)

            if let note = notes {
                Text(note)
                    .font(.caption2)
                    .foregroundStyle(photo.needsReview ? .orange : .secondary)
                    .multilineTextAlignment(.center)
                    .lineLimit(3)
                    .frame(width: 170)
            }
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 8).fill(selected ? Color.accentColor.opacity(0.18) : Color.clear))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(selected ? Color.accentColor : Color.clear, lineWidth: 2))
    }

    private var notes: String? {
        var parts: [String] = []
        if photo.isManual { parts.append("Added by you") }
        if let o = photo.orientationNote { parts.append(o) }
        parts += photo.warnings
        return parts.isEmpty ? nil : parts.joined(separator: "\n")
    }
}
