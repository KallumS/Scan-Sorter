import AppKit
import CoreImage
import ScanSorterCore
import SwiftUI

struct PhotoItem: Identifiable {
    let id = UUID()
    var quad: Quad
    var quarterTurns: Int
    var orientation: OrientationGuess
    var detection: DetectedPhoto?
    var included = true
    var isManual = false
    /// Straightened crop before rotation.
    var baseThumbnail: CGImage?
    /// Crop as it will be exported (rotated).
    var thumbnail: CGImage?

    var warnings: [String] {
        var w: [String] = []
        if let d = detection {
            if d.looksSuspicious { w.append("Odd shape: may be two photos touching, or partly missed") }
            if d.touchesEdge { w.append("Touches the edge of the scan: may be cut off") }
        }
        return w
    }

    var orientationNote: String? {
        if quarterTurns != orientation.quarterTurns { return "Rotated by you" }
        switch orientation.confidence {
        case .high: return nil
        case .low: return "Check orientation (\(orientation.reason))"
        case .none: return "Orientation not detected"
        }
    }

    var needsReview: Bool {
        guard included else { return false }
        let orientationUnsure = quarterTurns == orientation.quarterTurns && orientation.confidence == .low
        return orientationUnsure || !warnings.isEmpty
    }
}

enum ScanStatus: Equatable {
    case pending, processing, ready, exported
    case failed(String)
}

struct ScanItem: Identifiable {
    let id = UUID()
    let url: URL
    var status: ScanStatus = .pending
    var thumbnail: CGImage?
    var photos: [PhotoItem] = []

    var name: String { url.deletingPathExtension().lastPathComponent }
    var includedPhotos: [PhotoItem] { photos.filter(\.included) }
    var reviewCount: Int { photos.filter(\.needsReview).count }
    var isReady: Bool { status == .ready || status == .exported }
    var isFinished: Bool { status != .pending && status != .processing }
}

struct AppSettings: Codable, Equatable {
    var processing = ProcessingOptions()
    var outputFolderPath: String?
    var revealAfterExport = true
    /// Use the scan's own folder when no output folder is chosen.
    var exportNextToScans = false
}

@MainActor
final class AppModel: ObservableObject {
    @Published var scans: [ScanItem] = []
    @Published var selectedScanID: ScanItem.ID? {
        didSet { if oldValue != selectedScanID { selectedPhotoID = nil } }
    }
    @Published var selectedPhotoID: PhotoItem.ID?
    @Published var preview: (scanID: UUID, image: CGImage)?
    @Published var settings: AppSettings {
        didSet { saveSettings() }
    }
    @Published var exportProgress: Double?
    @Published var message: String?

    private var processingTask: Task<Void, Never>?
    private static let settingsKey = "ScanSorterSettings"
    private static let maxConcurrent = max(2, min(4, ProcessInfo.processInfo.activeProcessorCount / 2))

    init() {
        if let data = UserDefaults.standard.data(forKey: Self.settingsKey),
           let s = try? JSONDecoder().decode(AppSettings.self, from: data) {
            settings = s
        } else {
            settings = AppSettings()
        }
    }

    private func saveSettings() {
        if let data = try? JSONEncoder().encode(settings) {
            UserDefaults.standard.set(data, forKey: Self.settingsKey)
        }
    }

    // MARK: - Lookup

    var selectedScan: ScanItem? { scans.first { $0.id == selectedScanID } }

    var outputFolder: URL? { settings.outputFolderPath.map { URL(fileURLWithPath: $0, isDirectory: true) } }

    var isProcessing: Bool { scans.contains { $0.status == .pending || $0.status == .processing } }

    var processedCount: Int { scans.filter(\.isFinished).count }

    var totalPhotoCount: Int { scans.filter(\.isReady).reduce(0) { $0 + $1.includedPhotos.count } }

    var exportableScans: [ScanItem] { scans.filter { $0.status == .ready && !$0.includedPhotos.isEmpty } }

    private func index(of id: UUID) -> Int? { scans.firstIndex { $0.id == id } }

    private func updatePhoto(_ photoID: UUID, in scanID: UUID, _ change: (inout PhotoItem) -> Void) {
        guard let s = index(of: scanID), let p = scans[s].photos.firstIndex(where: { $0.id == photoID }) else { return }
        change(&scans[s].photos[p])
        if scans[s].status == .exported { scans[s].status = .ready }
    }

    // MARK: - Adding scans

    func showOpenPanel() {
        let panel = NSOpenPanel()
        panel.title = "Add Scans"
        panel.prompt = "Add"
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = true
        panel.allowedContentTypes = [.image, .folder]
        if panel.runModal() == .OK { add(panel.urls) }
    }

    func add(_ urls: [URL]) {
        var files: [URL] = []
        let fm = FileManager.default
        for url in urls {
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: url.path, isDirectory: &isDir) else { continue }
            if isDir.boolValue {
                let items = fm.enumerator(at: url, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])?
                    .compactMap { $0 as? URL } ?? []
                files += items.filter(ImageSupport.isSupportedImage)
                    .sorted { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
            } else if ImageSupport.isSupportedImage(url) {
                files.append(url)
            }
        }
        let existing = Set(scans.map { $0.url.standardizedFileURL })
        let new = files.filter { !existing.contains($0.standardizedFileURL) }.map { ScanItem(url: $0) }
        guard !new.isEmpty else {
            if !files.isEmpty { message = "Those scans are already in the list." }
            return
        }
        scans += new
        if selectedScanID == nil { selectedScanID = new.first?.id }
        startProcessing()
    }

    func remove(_ ids: Set<UUID>) {
        scans.removeAll { ids.contains($0.id) }
        if let sel = selectedScanID, ids.contains(sel) { selectedScanID = scans.first?.id }
    }

    func removeExported() {
        remove(Set(scans.filter { $0.status == .exported }.map(\.id)))
    }

    // MARK: - Processing

    func redetect(_ ids: Set<UUID>) {
        for i in scans.indices where ids.contains(scans[i].id) && scans[i].status != .processing {
            scans[i].status = .pending
        }
        startProcessing()
    }

    func redetectAll() { redetect(Set(scans.map(\.id))) }

    func startProcessing() {
        guard processingTask == nil else { return }
        processingTask = Task { [weak self] in
            await self?.runQueue()
            self?.processingTask = nil
            // Anything queued while the last batch was finishing.
            if self?.scans.contains(where: { $0.status == .pending }) == true { self?.startProcessing() }
        }
    }

    private func runQueue() async {
        await withTaskGroup(of: (UUID, Result<ScanAnalysis, Error>).self) { group in
            var running = 0
            func launchNext() -> Bool {
                guard let i = scans.firstIndex(where: { $0.status == .pending }) else { return false }
                scans[i].status = .processing
                let id = scans[i].id, url = scans[i].url, options = settings.processing
                group.addTask {
                    (id, Result { try ScanProcessor.analyze(url: url, options: options) })
                }
                return true
            }
            while running < Self.maxConcurrent && launchNext() { running += 1 }
            while let next = await group.next() {
                let (id, result) = next
                running -= 1
                apply(result, to: id)
                while running < Self.maxConcurrent && launchNext() { running += 1 }
            }
        }
    }

    private func apply(_ result: Result<ScanAnalysis, Error>, to id: UUID) {
        guard let i = index(of: id) else { return }
        // Scan was re-queued while it was being processed: let the newer run win.
        guard scans[i].status == .processing else { return }
        switch result {
        case .success(let analysis):
            scans[i].thumbnail = analysis.thumbnail
            scans[i].photos = analysis.photos.map(makePhotoItem)
            scans[i].status = .ready
            if selectedScanID == id { selectedPhotoID = nil }
        case .failure(let error):
            scans[i].status = .failed(error.localizedDescription)
        }
    }

    private func makePhotoItem(_ a: AnalyzedPhoto) -> PhotoItem {
        let turns = settings.processing.autoOrient ? a.orientation.quarterTurns : 0
        var item = PhotoItem(quad: a.quad, quarterTurns: turns, orientation: a.orientation, detection: a.detection,
                             baseThumbnail: a.thumbnail)
        item.thumbnail = a.thumbnail.flatMap { ImageSupport.rotated($0, clockwiseQuarterTurns: turns) }
        return item
    }

    // MARK: - Preview of the selected scan

    func loadPreview(for scanID: UUID) async {
        if preview?.scanID == scanID { return }
        guard let scan = scans.first(where: { $0.id == scanID }) else { return }
        let url = scan.url
        let image = await Task.detached(priority: .userInitiated) {
            try? ImageSupport.loadPreview(url, maxPixelSize: ScanProcessor.previewMaxPixelSize)
        }.value
        if let image, selectedScanID == scanID { preview = (scanID, image) }
    }

    // MARK: - Editing photos

    func rotate(_ photoID: UUID, in scanID: UUID, by delta: Int) {
        updatePhoto(photoID, in: scanID) { p in
            p.quarterTurns = ((p.quarterTurns + delta) % 4 + 4) % 4
            p.thumbnail = p.baseThumbnail.flatMap { ImageSupport.rotated($0, clockwiseQuarterTurns: p.quarterTurns) }
        }
    }

    func toggleIncluded(_ photoID: UUID, in scanID: UUID) {
        updatePhoto(photoID, in: scanID) { $0.included.toggle() }
    }

    func deletePhoto(_ photoID: UUID, in scanID: UUID) {
        guard let s = index(of: scanID) else { return }
        scans[s].photos.removeAll { $0.id == photoID }
        if scans[s].status == .exported { scans[s].status = .ready }
        if selectedPhotoID == photoID { selectedPhotoID = nil }
    }

    func rotateSelected(by delta: Int) {
        guard let scanID = selectedScanID else { return }
        guard let photoID = selectedPhotoID else {
            // No photo selected: rotate every photo on this scan.
            for p in selectedScan?.photos ?? [] { rotate(p.id, in: scanID, by: delta) }
            return
        }
        rotate(photoID, in: scanID, by: delta)
    }

    func toggleSelectedIncluded() {
        guard let scanID = selectedScanID, let photoID = selectedPhotoID else { return }
        toggleIncluded(photoID, in: scanID)
    }

    func deleteSelectedPhoto() {
        guard let scanID = selectedScanID, let photoID = selectedPhotoID else { return }
        deletePhoto(photoID, in: scanID)
    }

    func selectAdjacentScan(_ offset: Int) {
        guard !scans.isEmpty else { return }
        let current = selectedScanID.flatMap(index(of:)) ?? (offset > 0 ? -1 : scans.count)
        let next = min(max(current + offset, 0), scans.count - 1)
        selectedScanID = scans[next].id
    }

    func selectNextNeedingReview() {
        guard !scans.isEmpty else { return }
        let start = selectedScanID.flatMap(index(of:)) ?? -1
        for step in 1...scans.count {
            let i = (start + step) % scans.count
            if scans[i].reviewCount > 0 || scans[i].status == .ready && scans[i].photos.isEmpty {
                selectedScanID = scans[i].id
                return
            }
        }
        message = "Nothing needs reviewing."
    }

    /// Adds a photo the detector missed, from a rectangle drawn on the preview.
    func addManualPhoto(quad: Quad, to scanID: UUID) {
        guard let preview, preview.scanID == scanID else { return }
        let image = preview.image, options = settings.processing
        Task {
            let analyzed = await Task.detached(priority: .userInitiated) {
                ScanProcessor.analyzeRegion(CIImage(cgImage: image), quad: quad, options: options)
            }.value
            guard let s = index(of: scanID) else { return }
            var item = makePhotoItem(analyzed)
            item.isManual = true
            scans[s].photos.append(item)
            scans[s].photos.sort { a, b in
                let pa = a.quad.center, pb = b.quad.center
                return abs(pa.y - pb.y) > 0.1 ? pa.y < pb.y : pa.x < pb.x
            }
            if scans[s].status == .exported { scans[s].status = .ready }
            selectedPhotoID = item.id
        }
    }

    // MARK: - Export

    func chooseOutputFolder() {
        let panel = NSOpenPanel()
        panel.title = "Choose Output Folder"
        panel.prompt = "Choose"
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        if panel.runModal() == .OK, let url = panel.url {
            settings.outputFolderPath = url.path
            settings.exportNextToScans = false
        }
    }

    func exportAll() { export(exportableScans.map(\.id)) }

    func export(_ ids: [UUID]) {
        guard exportProgress == nil else { return }
        if outputFolder == nil && !settings.exportNextToScans {
            chooseOutputFolder()
            guard outputFolder != nil else { return }
        }
        let jobs = ids.compactMap { id in scans.first { $0.id == id } }.filter { $0.isReady && !$0.includedPhotos.isEmpty }
        guard !jobs.isEmpty else { message = "Nothing to export yet."; return }

        let options = settings.processing
        let outputFolder = self.outputFolder
        let nextToScans = settings.exportNextToScans
        var usedNames = Set<String>()
        var work: [(UUID, URL, URL, [PhotoExportRequest])] = []
        for scan in jobs {
            let folder = (nextToScans || outputFolder == nil) ? scan.url.deletingLastPathComponent() : outputFolder!
            let photos = scan.includedPhotos
            let requests = photos.enumerated().map { (n, p) -> PhotoExportRequest in
                var name = photos.count == 1 ? "\(scan.name).jpg" : String(format: "%@_%02d.jpg", scan.name, n + 1)
                var k = 2
                while usedNames.contains(folder.appendingPathComponent(name).path.lowercased()) {
                    name = String(format: "%@_%02d (%d).jpg", scan.name, n + 1, k); k += 1
                }
                usedNames.insert(folder.appendingPathComponent(name).path.lowercased())
                return PhotoExportRequest(quad: p.quad, quarterTurns: p.quarterTurns, fileName: name)
            }
            work.append((scan.id, scan.url, folder, requests))
        }

        exportProgress = 0
        Task {
            var done = 0, written = 0
            var failures: [String] = []
            var lastFolder: URL?
            await withTaskGroup(of: (UUID, Result<[URL], Error>).self) { group in
                var queue = work[...]
                func launch() {
                    guard let job = queue.popFirst() else { return }
                    group.addTask {
                        (job.0, Result { try ScanProcessor.export(scanURL: job.1, photos: job.3, to: job.2, options: options) })
                    }
                }
                for _ in 0..<2 { launch() }
                while let next = await group.next() {
                    let (id, result) = next
                    done += 1
                    exportProgress = Double(done) / Double(work.count)
                    switch result {
                    case .success(let urls):
                        written += urls.count
                        lastFolder = urls.first?.deletingLastPathComponent()
                        if let i = index(of: id) { scans[i].status = .exported }
                    case .failure(let error):
                        let name = scans.first { $0.id == id }?.url.lastPathComponent ?? "scan"
                        failures.append("\(name): \(error.localizedDescription)")
                    }
                    launch()
                }
            }
            exportProgress = nil
            message = failures.isEmpty
                ? "Exported \(written) photo\(written == 1 ? "" : "s")."
                : "Exported \(written) photos. \(failures.count) failed:\n" + failures.joined(separator: "\n")
            if settings.revealAfterExport, let folder = lastFolder {
                NSWorkspace.shared.open(folder)
            }
        }
    }
}
