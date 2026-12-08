import AppKit
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Needed when launched as a bare executable (e.g. `swift run`) rather than an .app bundle.
        NSApp.setActivationPolicy(.regular)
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
                .frame(minWidth: 960, minHeight: 640)
        }
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Add Scans…") { model.showOpenPanel() }
                    .keyboardShortcut("o")
                Divider()
                Button("Export All Photos") { model.exportAll() }
                    .keyboardShortcut("e")
                    .disabled(model.exportableScans.isEmpty || model.exportProgress != nil)
                Button("Choose Output Folder…") { model.chooseOutputFolder() }
            }
            CommandMenu("Photo") {
                Button("Rotate Left") { model.rotateSelected(by: -1) }
                    .keyboardShortcut("[", modifiers: .command)
                Button("Rotate Right") { model.rotateSelected(by: 1) }
                    .keyboardShortcut("]", modifiers: .command)
                Button("Include / Exclude") { model.toggleSelectedIncluded() }
                    .keyboardShortcut("i", modifiers: .command)
                Divider()
                Button("Next Scan") { model.selectAdjacentScan(1) }
                    .keyboardShortcut(.downArrow, modifiers: .command)
                Button("Previous Scan") { model.selectAdjacentScan(-1) }
                    .keyboardShortcut(.upArrow, modifiers: .command)
                Button("Next Scan Needing Review") { model.selectNextNeedingReview() }
                    .keyboardShortcut("r", modifiers: [.command, .shift])
            }
        }

        Settings {
            SettingsView()
                .environmentObject(model)
        }
    }
}
