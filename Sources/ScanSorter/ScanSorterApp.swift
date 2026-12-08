import AppKit
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Needed when launched as a bare executable (e.g. `swift run`) rather than an .app bundle.
        NSApp.setActivationPolicy(.regular)
        // Always dark: the house scheme, and Apple allows it for apps built around photos.
        NSApp.appearance = NSAppearance(named: .darkAqua)
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

@main
struct ScanSorterApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var model = AppModel()

    var body: some Scene {
        Window("Scan Sorter", id: "main") {
            ContentView()
                .environmentObject(model)
                .environment(\.textScale, CGFloat(model.settings.textSize))
                .preferredColorScheme(.dark)
                .tint(Theme.control)
                .frame(minWidth: 400 * model.settings.textSize + 500, minHeight: 300 * model.settings.textSize + 300)
        }
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Add Scans…") { model.showOpenPanel() }
                    .keyboardShortcut("o")
                Divider()
                Button("Export All Photos") { model.exportAll() }
                    .keyboardShortcut("e")
                    .disabled(model.exportableScans.isEmpty || model.exportProgress != nil)
                Button("Choose a Folder for Photos…") { model.chooseOutputFolder() }
            }
            CommandGroup(replacing: .undoRedo) {
                Button("Undo") { model.notice?.undo?() }
                    .keyboardShortcut("z", modifiers: .command)
                    .disabled(model.notice?.undo == nil)
            }
            CommandGroup(after: .toolbar) {
                Picker("Text Size", selection: $model.settings.textSize) {
                    ForEach(Theme.textSizes, id: \.self) { s in
                        Text("\(Int(s * 100))%").tag(s)
                    }
                }
                Button("Make Text Bigger") { model.changeTextSize(by: 1) }
                    .keyboardShortcut("=", modifiers: .command)
                Button("Make Text Smaller") { model.changeTextSize(by: -1) }
                    .keyboardShortcut("-", modifiers: .command)
                Button("Actual Text Size") { model.settings.textSize = 1 }
                    .keyboardShortcut("0", modifiers: .command)
                Divider()
            }
            CommandMenu("Photo") {
                Button("Turn Anticlockwise") { model.rotateSelected(by: -1) }
                    .keyboardShortcut("[", modifiers: .command)
                Button("Turn Clockwise") { model.rotateSelected(by: 1) }
                    .keyboardShortcut("]", modifiers: .command)
                Button("Save or Skip Photo") { model.toggleSelectedIncluded() }
                    .keyboardShortcut("i", modifiers: .command)
                Button("Remove Photo") { model.deleteSelectedPhoto() }
                    .keyboardShortcut(.delete, modifiers: .command)
                Divider()
                Button("Next Photo") { model.selectAdjacentPhoto(1) }
                    .keyboardShortcut(.rightArrow, modifiers: .command)
                Button("Previous Photo") { model.selectAdjacentPhoto(-1) }
                    .keyboardShortcut(.leftArrow, modifiers: .command)
                Button("Next Scan") { model.selectAdjacentScan(1) }
                    .keyboardShortcut(.downArrow, modifiers: .command)
                Button("Previous Scan") { model.selectAdjacentScan(-1) }
                    .keyboardShortcut(.upArrow, modifiers: .command)
                Button("Next Scan to Check") { model.selectNextNeedingReview() }
                    .keyboardShortcut("r", modifiers: [.command, .shift])
                Divider()
                Button("Detect Photos Again") {
                    if let id = model.selectedScanID { model.redetect([id]) }
                }
                .keyboardShortcut("d", modifiers: [.command, .shift])
                .disabled(model.selectedScanID == nil)
            }
        }

        Settings {
            SettingsView()
                .environmentObject(model)
                .environment(\.textScale, CGFloat(model.settings.textSize))
                .preferredColorScheme(.dark)
                .tint(Theme.control)
        }
    }
}
