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
    /// Crop as it will be saved (rotated).
    var thumbnail: CGImage?

    var warnings: [String] {
        var w: [String] = []
        if let d = detection {
            if d.looksSuspicious { w.append("Odd shape — may be two photos touching, or part of one.") }
            if d.touchesEdge { w.append("Touches the edge of the scan — may be cut off.") }
        }
        return w
    }

    var orientationNote: String? {
        if quarterTurns != orientation.quarterTurns { return "Turned by you." }
        switch orientation.confidence {
        case .high: return nil
        case .low: return "Check which way up (\(orientation.reason))."
        case .none: return "Couldn’t tell which way up."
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
    let source: ScanSource
    var status: ScanStatus = .pending
    var thumbnail: CGImage?
    var photos: [PhotoItem] = []

    var url: URL { source.url }
    var name: String { source.baseName }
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
    /// View → Text Size: 1, 1.25, 1.5 or 2.
    var textSize: Double = 1

    init() {}

    /// Anything missing or unreadable goes back to its default.
    init(from decoder: Decoder) throws {
        self.init()
        let c = try decoder.container(keyedBy: CodingKeys.self)
        processing = (try? c.decodeIfPresent(ProcessingOptions.self, forKey: .processing)) ?? processing
        outputFolderPath = (try? c.decodeIfPresent(String.self, forKey: .outputFolderPath)) ?? nil
        revealAfterExport = (try? c.decodeIfPresent(Bool.self, forKey: .revealAfterExport)) ?? revealAfterExport
        exportNextToScans = (try? c.decodeIfPresent(Bool.self, forKey: .exportNextToScans)) ?? exportNextToScans
        let size = (try? c.decodeIfPresent(Double.self, forKey: .textSize)) ?? 1
        textSize = Theme.textSizes.contains(size) ? size : 1
    }
}

/// The message at the top of the window: what happened, and what to do. Stays until dismissed
/// or replaced. A change that loses work carries an Undo.
struct Notice: Identifiable {
    let id = UUID()
    var text: String
    var warn = false
    var undo: (() -> Void)?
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
    @Published var notice: Notice?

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
        if !ImageSupport.canWrite(settings.processing.format) { settings.processing.format = .jpeg }
    }

    private func saveSettings() {
        if let data = try? JSONEncoder().encode(settings) {
            UserDefaults.standard.set(data, forKey: Self.settingsKey)
        }
    }

    func say(_ text: String, warn: Bool = false, undo: (() -> Void)? = nil) {
        notice = Notice(text: text, warn: warn, undo: undo)
    }

    // MARK: - Lookup

    var selectedScan: ScanItem? { scans.first { $0.id == selectedScanID } }

    var outputFolder: URL? { settings.outputFolderPath.map { URL(fileURLWithPath: $0, isDirectory: true) } }

    var isProcessing: Bool { scans.contains { !$0.isFinished } }

    var processedCount: Int { scans.filter(\.isFinished).count }

    var totalPhotoCount: Int { scans.filter(\.isReady).reduce(0) { $0 + $1.includedPhotos.count } }

    var reviewCount: Int { scans.reduce(0) { $0 + $1.reviewCount } }

    var exportableScans: [ScanItem] { scans.filter { $0.status == .ready && !$0.includedPhotos.isEmpty } }

    private func index(of id: UUID) -> Int? { scans.firstIndex { $0.id == id } }

    private func updatePhoto(_ photoID: UUID, in scanID: UUID, _ change: (inout PhotoItem) -> Void) {
        guard let s = index(of: scanID), let p = scans[s].photos.firstIndex(where: { $0.id == photoID }) else { return }
        change(&scans[s].photos[p])
        if scans[s].status == .exported { scans[s].status = .ready }
    }

    // MARK: - Text size

    func changeTextSize(by step: Int) {
        let sizes = Theme.textSizes
        let i = sizes.firstIndex(of: settings.textSize) ?? 0
        settings.textSize = sizes[min(max(i + step, 0), sizes.count - 1)]
    }

    // MARK: - Adding scans

    func showOpenPanel() {
        let panel = NSOpenPanel()
        panel.title = "Add Scans"
        panel.message = "Choose scans or folders of scans. Each page of a PDF or multi-page TIFF is a scan of its own."
        panel.prompt = "Add"
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = true
        panel.allowedContentTypes = ImageSupport.readableTypes + [.folder]
        if panel.runModal() == .OK { add(panel.urls) }
    }

    func add(_ urls: [URL]) {
        var files: [URL] = []
        var skipped = 0
        let fm = FileManager.default
        for url in urls {
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: url.path, isDirectory: &isDir) else { skipped += 1; continue }
            if isDir.boolValue {
                let items = fm.enumerator(at: url, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])?
                    .compactMap { $0 as? URL } ?? []
                files += items.filter(ImageSupport.isSupported)
                    .sorted { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
            } else if ImageSupport.isSupported(url) {
                files.append(url)
            } else {
                skipped += 1
            }
        }
        let existing = Set(scans.map(\.source))
        let new = files.flatMap(ImageSupport.sources(for:)).filter { !existing.contains($0) }.map { ScanItem(source: $0) }
        if new.isEmpty {
            if !files.isEmpty {
                say("Those scans are already in the list.")
            } else if skipped > 0 {
                say("Scan Sorter can’t open \(skipped == 1 ? "that file" : "those files"). Add images (JPEG, TIFF, PNG, HEIC and more) or PDFs.", warn: true)
            }
            return
        }
        scans += new
        if selectedScanID == nil { selectedScanID = new.first?.id }
        if skipped > 0 {
            say("Added \(new.count) scan\(new.count == 1 ? "" : "s"). \(skipped) file\(skipped == 1 ? " isn’t an image or PDF and was" : "s aren’t images or PDFs and were") left out.")
        }
        startProcessing()
    }

    /// Removes scans from the list (the files are not touched), with an Undo.
    func remove(_ ids: Set<UUID>) {
        let removed = Array(scans.enumerated().filter { ids.contains($0.element.id) })
        guard !removed.isEmpty else { return }
        let wasSelected = selectedScanID
        scans.removeAll { ids.contains($0.id) }
        if let sel = selectedScanID, ids.contains(sel) { selectedScanID = scans.first?.id }
        let n = removed.count
        say("Removed \(n) scan\(n == 1 ? "" : "s") from the list. The files are still where they were.") { [weak self] in
            guard let self else { return }
            for (offset, scan) in removed {
                self.scans.insert(scan, at: min(offset, self.scans.count))
            }
            self.selectedScanID = wasSelected
            self.notice = nil
        }
    }

    func removeExported() {
        remove(Set(scans.filter { $0.status == .exported }.map(\.id)))
    }

    // MARK: - Processing

    /// Detects photos again with the current settings. Changes made by hand can be undone.
    func redetect(_ ids: Set<UUID>) {
        let before = scans.filter { ids.contains($0.id) && $0.status != .processing }
        guard !before.isEmpty else { return }
        for i in scans.indices where ids.contains(scans[i].id) && scans[i].status != .processing {
            scans[i].status = .pending
        }
        let edited = before.contains { s in
            s.photos.contains { $0.isManual || !$0.included || $0.quarterTurns != $0.orientation.quarterTurns }
        }
        if edited {
            say("Detecting photos again. Your changes to \(before.count == 1 ? "this scan" : "these scans") will be replaced.") { [weak self] in
                guard let self else { return }
                for old in before {
                    if let i = self.index(of: old.id) { self.scans[i] = old }
                }
                self.notice = nil
            }
        }
        startProcessing()
    }

    func redetectAll() { redetect(Set(scans.map(\.id))) }

    func startProcessing() {
        guard processingTask == nil else { return }
        processingTask = Task { [weak self] in
            await self?.runQueue()
            self?.processingTask = nil
            if self?.scans.contains(where: { $0.status == .pending }) == true { self?.startProcessing() }
        }
    }

    private func runQueue() async {
        await withTaskGroup(of: (UUID, Result<ScanAnalysis, Error>).self) { group in
            var running = 0
            while running < Self.maxConcurrent && launchNext(&group) { running += 1 }
            while let next = await group.next() {
                let (id, result) = next
                running -= 1
                apply(result, to: id)
                while running < Self.maxConcurrent && launchNext(&group) { running += 1 }
            }
        }
    }

    /// Starts the next waiting scan, if there is one.
    private func launchNext(_ group: inout TaskGroup<(UUID, Result<ScanAnalysis, Error>)>) -> Bool {
        guard let i = scans.firstIndex(where: { $0.status == .pending }) else { return false }
        scans[i].status = .processing
        let id = scans[i].id, source = scans[i].source, options = settings.processing
        group.addTask {
            (id, Result { try ScanProcessor.analyze(source: source, options: options) })
        }
        return true
    }

    private func apply(_ result: Result<ScanAnalysis, Error>, to id: UUID) {
        guard let i = index(of: id) else { return }
        // Undone, or queued again while running: the newer state wins.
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
        let source = scan.source
        let image = await Task.detached(priority: .userInitiated) {
            try? ImageSupport.loadPreview(source, maxPixelSize: ScanProcessor.previewMaxPixelSize)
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
        guard let s = index(of: scanID), let p = scans[s].photos.firstIndex(where: { $0.id == photoID }) else { return }
        let oldStatus = scans[s].status
        let photo = scans[s].photos.remove(at: p)
        if scans[s].status == .exported { scans[s].status = .ready }
        if selectedPhotoID == photoID { selectedPhotoID = nil }
        say("Removed photo \(p + 1) from “\(scans[s].name)”.") { [weak self] in
            guard let self, let s = self.index(of: scanID) else { return }
            self.scans[s].photos.insert(photo, at: min(p, self.scans[s].photos.count))
            self.scans[s].status = oldStatus
            self.selectedPhotoID = photo.id
            self.notice = nil
        }
    }

    func rotateSelected(by delta: Int) {
        guard let scanID = selectedScanID else { return }
        guard let photoID = selectedPhotoID else {
            // No photo selected: turn every photo on this scan.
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

    func selectAdjacentPhoto(_ offset: Int) {
        guard let photos = selectedScan?.photos, !photos.isEmpty else { return }
        let current = selectedPhotoID.flatMap { id in photos.firstIndex { $0.id == id } } ?? (offset > 0 ? -1 : photos.count)
        selectedPhotoID = photos[min(max(current + offset, 0), photos.count - 1)].id
    }

    func selectNextNeedingReview() {
        guard !scans.isEmpty else { return }
        let start = selectedScanID.flatMap(index(of:)) ?? -1
        for step in 1...scans.count {
            let i = (start + step) % scans.count
            if scans[i].reviewCount > 0 || (scans[i].status == .ready && scans[i].photos.isEmpty) {
                selectedScanID = scans[i].id
                return
            }
        }
        say("Nothing needs checking.")
    }

    /// Esc: lets go of the selected photo first, then the message.
    func escape() {
        if selectedPhotoID != nil { selectedPhotoID = nil } else { notice = nil }
    }

    /// Adds a photo the detector missed, from a box drawn on the scan.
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

    func restoreDefaults() {
        let old = settings
        var fresh = AppSettings()
        fresh.outputFolderPath = old.outputFolderPath
        fresh.exportNextToScans = old.exportNextToScans
        fresh.textSize = old.textSize
        settings = fresh
        say("Settings are back to their defaults. Detect All Again applies them to scans already in the list.") { [weak self] in
            self?.settings = old
            self?.notice = nil
        }
    }

    // MARK: - Export

    func chooseOutputFolder() {
        let panel = NSOpenPanel()
        panel.title = "Choose a Folder for Photos"
        panel.prompt = "Choose"
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        if panel.runModal() == .OK, let url = panel.url {
            settings.outputFolderPath = url.path
            settings.exportNextToScans = false
        }
    }

    /// Photos of these names are already in the folder: what to do with them, or nil to not export.
    func askAboutReplacing(_ files: [URL]) -> ExportNames.Existing? {
        let alert = NSAlert()
        alert.messageText = files.count == 1
            ? "“\(files[0].lastPathComponent)” is already in the folder."
            : "\(files.count) photos of the same names are already in the folder."
        alert.informativeText = "Replacing them can’t be undone. Keep Both saves the new ones with a number after the name."
        alert.addButton(withTitle: "Keep Both")
        alert.addButton(withTitle: "Replace").hasDestructiveAction = true
        alert.addButton(withTitle: "Cancel")
        switch alert.runModal() {
        case .alertFirstButtonReturn: return .keepBoth
        case .alertSecondButtonReturn: return .replace
        default: return nil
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
        guard !jobs.isEmpty else {
            say("There are no photos to export yet. Add scans, and wait for Scan Sorter to find the photos on them.")
            return
        }

        let options = settings.processing
        let ext = options.format.fileExtension
        let outputFolder = self.outputFolder
        let nextToScans = settings.exportNextToScans
        func plan(_ existing: ExportNames.Existing) -> (work: [(UUID, ScanSource, URL, [PhotoExportRequest])], replaced: [URL]) {
            var names = ExportNames(fileExtension: ext, existing: existing)
            let work = jobs.map { scan in
                let folder = (nextToScans || outputFolder == nil) ? scan.url.deletingLastPathComponent() : outputFolder!
                let photos = scan.includedPhotos
                let given = names.names(scan: scan.name, scanFile: scan.url, photos: photos.count, folder: folder)
                return (scan.id, scan.source, folder, zip(photos, given).map { p, name in
                    PhotoExportRequest(quad: p.quad, quarterTurns: p.quarterTurns, baseName: name)
                })
            }
            return (work, names.replaced)
        }
        var (work, replaced) = plan(.replace)
        if !replaced.isEmpty {
            switch askAboutReplacing(replaced) {
            case .replace: break
            case .keepBoth: work = plan(.keepBoth).work
            case nil: return
            }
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
                        (job.0, Result { try ScanProcessor.export(source: job.1, photos: job.3, to: job.2, options: options) })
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
                        let name = scans.first { $0.id == id }?.source.displayName ?? "A scan"
                        failures.append("\(name): \(error.localizedDescription)")
                    }
                    launch()
                }
            }
            exportProgress = nil
            let photos = "\(written) photo\(written == 1 ? "" : "s")"
            if failures.isEmpty {
                say("Saved \(photos) as \(options.format.name).")
            } else {
                say("Saved \(photos). \(failures.count) scan\(failures.count == 1 ? "" : "s") couldn’t be saved — "
                    + failures.joined(separator: " "), warn: true)
            }
            if settings.revealAfterExport, let folder = lastFolder {
                NSWorkspace.shared.open(folder)
            }
        }
    }
}
