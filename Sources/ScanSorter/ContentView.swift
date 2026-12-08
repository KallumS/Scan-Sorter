import ScanSorterCore
import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var model: AppModel
    @State private var dropTargeted = false

    var body: some View {
        NavigationSplitView {
            SidebarView()
                .navigationSplitViewColumnWidth(min: 220, ideal: 260, max: 360)
        } detail: {
            Group {
                if let scan = model.selectedScan {
                    ScanDetailView(scan: scan)
                } else {
                    EmptyStateView()
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) { StatusBar() }
        }
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Button { model.showOpenPanel() } label: {
                    Label("Add Scans", systemImage: "plus")
                }
                .help("Add scanned images or folders (⌘O)")

                Button { model.redetectAll() } label: {
                    Label("Re-detect All", systemImage: "arrow.clockwise")
                }
                .help("Detect photos again on every scan using the current settings")
                .disabled(model.scans.isEmpty)

                Button { model.chooseOutputFolder() } label: {
                    Label(model.outputFolder?.lastPathComponent ?? "Output Folder", systemImage: "folder")
                }
                .help(model.outputFolder?.path ?? "Choose where exported photos are saved")

                Button { model.exportAll() } label: {
                    Label("Export All", systemImage: "square.and.arrow.up")
                }
                .help("Save every included photo as a JPEG (⌘E)")
                .disabled(model.exportableScans.isEmpty || model.exportProgress != nil)
            }
        }
        .dropDestination(for: URL.self) { urls, _ in
            model.add(urls)
            return true
        } isTargeted: { dropTargeted = $0 }
        .overlay {
            if dropTargeted {
                RoundedRectangle(cornerRadius: 12)
                    .strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 4, dash: [10, 6]))
                    .padding(6)
                    .allowsHitTesting(false)
            }
        }
        .alert("Scan Sorter", isPresented: Binding(get: { model.message != nil }, set: { if !$0 { model.message = nil } })) {
            Button("OK") { model.message = nil }
        } message: {
            Text(model.message ?? "")
        }
    }
}

struct EmptyStateView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "photo.stack")
                .font(.system(size: 64))
                .foregroundStyle(.secondary)
            Text("Drop scans here")
                .font(.title)
            Text("Scan several photos at once on a white or black background.\nScan Sorter finds each photo, straightens it, turns it the right way up\nand saves it as its own JPEG.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
            Button("Add Scans…") { model.showOpenPanel() }
                .controlSize(.large)
                .keyboardShortcut(.defaultAction)
        }
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct StatusBar: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        HStack(spacing: 12) {
            if let progress = model.exportProgress {
                ProgressView(value: progress)
                    .frame(width: 160)
                Text("Exporting… \(Int(progress * 100))%")
            } else if model.isProcessing {
                ProgressView(value: Double(model.processedCount), total: Double(max(model.scans.count, 1)))
                    .frame(width: 160)
                Text("Detecting photos… \(model.processedCount) of \(model.scans.count) scans")
            } else if !model.scans.isEmpty {
                let review = model.scans.reduce(0) { $0 + $1.reviewCount }
                Text("\(model.scans.count) scans · \(model.totalPhotoCount) photos")
                if review > 0 {
                    Button("\(review) to check") { model.selectNextNeedingReview() }
                        .buttonStyle(.link)
                        .foregroundStyle(.orange)
                        .help("Jump to the next scan with something worth checking (⇧⌘R)")
                }
            }
            Spacer()
            if let folder = model.outputFolder {
                Text("Saving to \(folder.path)")
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .foregroundStyle(.secondary)
            } else if model.settings.exportNextToScans {
                Text("Saving next to each scan").foregroundStyle(.secondary)
            }
        }
        .font(.callout)
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(.bar)
    }
}

// MARK: - Sidebar

struct SidebarView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        List(selection: $model.selectedScanID) {
            ForEach(model.scans) { scan in
                ScanRow(scan: scan)
                    .tag(scan.id)
                    .contextMenu {
                        Button("Re-detect Photos") { model.redetect([scan.id]) }
                        Button("Export This Scan") { model.export([scan.id]) }
                            .disabled(!scan.isReady || scan.includedPhotos.isEmpty)
                        Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([scan.url]) }
                        Divider()
                        Button("Remove from List") { model.remove([scan.id]) }
                    }
            }
            .onDelete { offsets in model.remove(Set(offsets.map { model.scans[$0].id })) }
        }
        .listStyle(.sidebar)
        .overlay {
            if model.scans.isEmpty {
                Text("No scans yet").foregroundStyle(.secondary)
            }
        }
        .safeAreaInset(edge: .bottom) {
            if model.scans.contains(where: { $0.status == .exported }) {
                Button("Clear Exported Scans") { model.removeExported() }
                    .buttonStyle(.borderless)
                    .padding(8)
            }
        }
        .onDeleteCommand {
            if let id = model.selectedScanID, model.selectedPhotoID == nil { model.remove([id]) }
        }
    }
}

struct ScanRow: View {
    let scan: ScanItem

    var body: some View {
        HStack(spacing: 10) {
            ZStack {
                if let thumb = scan.thumbnail {
                    Image(decorative: thumb, scale: 1)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                } else {
                    RoundedRectangle(cornerRadius: 4).fill(.quaternary)
                }
            }
            .frame(width: 40, height: 48)

            VStack(alignment: .leading, spacing: 2) {
                Text(scan.name).lineLimit(1).truncationMode(.middle)
                statusText.font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            if scan.reviewCount > 0 {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                    .help("\(scan.reviewCount) photo(s) worth checking")
            } else if scan.status == .exported {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
            }
        }
        .padding(.vertical, 2)
    }

    @ViewBuilder private var statusText: some View {
        switch scan.status {
        case .pending: Text("Waiting…")
        case .processing: Text("Detecting…")
        case .ready, .exported:
            let n = scan.includedPhotos.count
            Text(n == 0 ? "No photos found" : "\(n) photo\(n == 1 ? "" : "s")\(scan.status == .exported ? " · exported" : "")")
        case .failed(let error): Text(error).foregroundStyle(.red)
        }
    }
}
