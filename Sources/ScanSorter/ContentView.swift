import ScanSorterCore
import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.textScale) private var scale
    @State private var dropTargeted = false

    var body: some View {
        let px = Px(scale: scale)
        VStack(spacing: 0) {
            TopBar()
            Rule()
            if let notice = model.notice {
                NoticeBar(notice: notice)
                Rule()
            }
            HStack(spacing: 0) {
                SidebarView()
                    .frame(width: px(280))
                Rule(vertical: true)
                Group {
                    if let scan = model.selectedScan {
                        ScanDetailView(scan: scan)
                    } else {
                        EmptyStateView()
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(Theme.ground)
        .background(WindowStyler())
        .dropDestination(for: URL.self) { urls, _ in
            model.add(urls)
            return true
        } isTargeted: { dropTargeted = $0 }
        .overlay {
            if dropTargeted {
                RoundedRectangle(cornerRadius: px(12))
                    .strokeBorder(Theme.focus, style: StrokeStyle(lineWidth: px(3), dash: [px(10), px(6)]))
                    .padding(px(6))
                    .allowsHitTesting(false)
            }
        }
        .onExitCommand { model.escape() }
    }
}

/// Dark title bar in the ground's colour.
private struct WindowStyler: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async {
            guard let window = view.window else { return }
            window.backgroundColor = NSColor(house: HousePalette.ground)
            window.titlebarAppearsTransparent = true
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {}
}

/// Actions and progress, at the top where Apple's layout guidance puts what matters.
struct TopBar: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.textScale) private var scale

    var body: some View {
        let px = Px(scale: scale)
        HStack(spacing: px.gap) {
            Button("Add Scans…") { model.showOpenPanel() }
                .buttonStyle(HouseButtonStyle())
                .help("Add scanned images, PDFs or whole folders (⌘O).")
            Button("Detect All Again") { model.redetectAll() }
                .buttonStyle(HouseButtonStyle())
                .help("Find the photos on every scan again with the current settings.")
                .disabled(model.scans.isEmpty)

            status
                .frame(maxWidth: .infinity)

            Button(model.outputFolder.map { "Save to “\($0.lastPathComponent)”…" }
                   ?? (model.settings.exportNextToScans ? "Save Next to Scans…" : "Choose Folder…")) {
                model.chooseOutputFolder()
            }
            .buttonStyle(HouseButtonStyle())
            .help(model.outputFolder?.path ?? "Choose where photos are saved.")
            Button("Export All Photos") { model.exportAll() }
                .buttonStyle(HouseButtonStyle())
                .help("Save every photo marked Save as \(model.settings.processing.format.name) (⌘E).")
                .disabled(model.exportableScans.isEmpty || model.exportProgress != nil)
        }
        .padding(.horizontal, px.gap)
        .padding(.vertical, px(8))
        .background(Theme.bar)
    }

    @ViewBuilder private var status: some View {
        let px = Px(scale: scale)
        HStack(spacing: px(8)) {
            if let progress = model.exportProgress {
                ProgressView(value: progress).frame(width: px(120))
                Text("Exporting… \(Int(progress * 100))%").houseText(.body, color: Theme.textDim)
            } else if model.isProcessing {
                ProgressView(value: Double(model.processedCount), total: Double(max(model.scans.count, 1)))
                    .frame(width: px(120))
                Text("Finding photos — \(model.processedCount) of \(model.scans.count) scans")
                    .houseText(.body, color: Theme.textDim)
            } else if !model.scans.isEmpty {
                Text("\(model.scans.count) scan\(model.scans.count == 1 ? "" : "s"), \(model.totalPhotoCount) photo\(model.totalPhotoCount == 1 ? "" : "s")")
                    .houseText(.body, color: Theme.textDim)
                if model.reviewCount > 0 {
                    Button {
                        model.selectNextNeedingReview()
                    } label: {
                        Label("\(model.reviewCount) to check", systemImage: "exclamationmark.triangle.fill")
                    }
                    .buttonStyle(HouseButtonStyle())
                    .help("Show the next scan with something worth checking (⇧⌘R).")
                }
            }
        }
        .lineLimit(1)
    }
}

/// The message: what happened and what to do, until dismissed or replaced.
struct NoticeBar: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.textScale) private var scale
    let notice: Notice

    var body: some View {
        let px = Px(scale: scale)
        HStack(alignment: .center, spacing: px.gap) {
            if notice.warn {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(Theme.warn)
                    .houseFont(.body)
                    .accessibilityLabel("Warning")
            }
            Text(notice.text)
                .houseText(.body, color: notice.warn ? Theme.warnText : Theme.text)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .textSelection(.enabled)
            if let undo = notice.undo {
                Button("Undo") { undo() }
                    .buttonStyle(HouseButtonStyle())
                    .help("Put back what this changed (⌘Z).")
            }
            Button("Dismiss") { model.notice = nil }
                .buttonStyle(HouseButtonStyle())
        }
        .padding(.horizontal, px.gap)
        .padding(.vertical, px(8))
        .background(Theme.bar)
    }
}

struct EmptyStateView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.textScale) private var scale

    var body: some View {
        let px = Px(scale: scale)
        VStack(spacing: px(16)) {
            Image(systemName: "photo.stack")
                .font(.system(size: 56 * scale))
                .foregroundStyle(Theme.textDim)
                .accessibilityHidden(true)
            Text("Drop Scans Here").houseText(.title)
            Text("Scan several photos at once on a white or black background. Scan Sorter finds each photo, straightens it, turns it the right way up and saves it as a file of its own.")
                .houseText(.body, color: Theme.textDim)
                .multilineTextAlignment(.center)
                .frame(maxWidth: px(460))
            Text("Images (JPEG, TIFF, PNG, HEIC, WebP, RAW and more) and PDFs. Each page of a PDF or multi-page TIFF is a scan of its own.")
                .houseText(.caption, color: Theme.textDim)
                .multilineTextAlignment(.center)
                .frame(maxWidth: px(460))
            Button("Add Scans…") { model.showOpenPanel() }
                .buttonStyle(HouseButtonStyle())
        }
        .padding(px(40))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - Sidebar

struct SidebarView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.textScale) private var scale

    var body: some View {
        let px = Px(scale: scale)
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(model.scans) { scan in
                            ScanRow(scan: scan, selected: scan.id == model.selectedScanID)
                                .id(scan.id)
                                .contextMenu {
                                    Button("Detect Photos Again") { model.redetect([scan.id]) }
                                    Button("Export This Scan") { model.export([scan.id]) }
                                        .disabled(!scan.isReady || scan.includedPhotos.isEmpty)
                                    Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([scan.url]) }
                                    Divider()
                                    Button("Remove from List") { model.remove([scan.id]) }
                                }
                        }
                    }
                }
                .onChange(of: model.selectedScanID) { id in
                    if let id { withAnimation(nil) { proxy.scrollTo(id) } }
                }
            }
            .overlay {
                if model.scans.isEmpty {
                    Text("No scans yet.").houseText(.body, color: Theme.textDim)
                }
            }
            if model.scans.contains(where: { $0.status == .exported }) {
                Rule()
                Button("Clear Exported Scans") { model.removeExported() }
                    .buttonStyle(HouseButtonStyle())
                    .help("Take scans you’ve exported off the list. The files stay where they are.")
                    .padding(px(8))
            }
        }
        .background(Theme.sunken)
        .onDeleteCommand {
            if let id = model.selectedScanID, model.selectedPhotoID == nil { model.remove([id]) }
        }
    }
}

struct ScanRow: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.textScale) private var scale
    let scan: ScanItem
    let selected: Bool
    @State private var hovering = false

    var body: some View {
        let px = Px(scale: scale)
        Button {
            model.selectedScanID = scan.id
        } label: {
            HStack(spacing: px(10)) {
                ZStack {
                    if let thumb = scan.thumbnail {
                        Image(decorative: thumb, scale: 1)
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                    } else {
                        RoundedRectangle(cornerRadius: px(3)).fill(Theme.raised)
                    }
                }
                .frame(width: px(40), height: px(48))

                VStack(alignment: .leading, spacing: px(2)) {
                    Text(scan.source.displayName)
                        .houseText(selected ? .strong : .body)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    statusLine
                }
                Spacer(minLength: 0)
            }
            .padding(.vertical, px(6))
            .padding(.leading, px(12))
            .padding(.trailing, px(8))
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(selected ? Color(house: HousePalette.frameHover) : (hovering ? Color(house: HousePalette.rowHover) : Color.clear))
            .overlay(alignment: .leading) {
                // The selected scan: the accent, and a bar, not colour alone.
                if selected { Rectangle().fill(Theme.accent).frame(width: px(4)) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    @ViewBuilder private var statusLine: some View {
        let px = Px(scale: scale)
        switch scan.status {
        case .pending:
            Text("Waiting…").houseText(.caption, color: Theme.textDim)
        case .processing:
            Text("Finding photos…").houseText(.caption, color: Theme.textDim)
        case .ready, .exported:
            HStack(spacing: px(4)) {
                let n = scan.includedPhotos.count
                Text(n == 0 ? "No photos found" : "\(n) photo\(n == 1 ? "" : "s")")
                    .houseText(.caption, color: Theme.textDim)
                if scan.status == .exported {
                    Label("Exported", systemImage: "checkmark")
                        .houseText(.caption, color: Theme.textDim)
                }
                if scan.reviewCount > 0 {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(Theme.warn)
                        .houseFont(.caption)
                        .accessibilityHidden(true)
                    Text("\(scan.reviewCount) to check")
                        .houseText(.caption, color: Theme.warnText)
                }
            }
        case .failed(let error):
            Text(error)
                .houseText(.caption, color: Theme.warnText)
                .lineLimit(3)
        }
    }
}
