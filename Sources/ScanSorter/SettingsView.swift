import ScanSorterCore
import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        Form {
            Section {
                Picker("Background", selection: $model.settings.processing.detection.background) {
                    ForEach(BackgroundMode.allCases) { Text($0.label).tag($0) }
                }
                LabeledContent("Sensitivity") {
                    VStack(alignment: .leading, spacing: 2) {
                        Slider(value: $model.settings.processing.detection.sensitivity, in: 0...1)
                        Text("Raise if parts of photos (bright skies, white borders) are missed; lower if dust or lid marks are picked up.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                LabeledContent("Smallest photo") {
                    VStack(alignment: .leading, spacing: 2) {
                        Slider(value: $model.settings.processing.detection.minimumPhotoSize, in: 0.02...0.3)
                        Text("\(Int(model.settings.processing.detection.minimumPhotoSize * 100))% of the scan's shorter side")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                LabeledContent("Edge trim") {
                    VStack(alignment: .leading, spacing: 2) {
                        Slider(value: $model.settings.processing.detection.edgeTrim, in: 0...0.03)
                        Text(String(format: "%.1f%% trimmed from each edge so no background shows", model.settings.processing.detection.edgeTrim * 100))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            } header: {
                Text("Detection")
            } footer: {
                Text("Changes apply to scans added from now on. Use Re-detect to apply them to scans already in the list.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section("Photos") {
                Toggle("Turn photos the right way up automatically", isOn: $model.settings.processing.autoOrient)
                Toggle("Straighten photos placed at an angle", isOn: $model.settings.processing.straighten)
            }

            Section("Export") {
                LabeledContent("JPEG quality") {
                    HStack {
                        Slider(value: $model.settings.processing.jpegQuality, in: 0.7...1.0)
                        Text("\(Int((model.settings.processing.jpegQuality * 100).rounded()))%")
                            .monospacedDigit()
                            .frame(width: 44, alignment: .trailing)
                    }
                }
                LabeledContent("Output folder") {
                    HStack {
                        Text(model.outputFolder?.path ?? "Not chosen")
                            .lineLimit(1).truncationMode(.middle)
                            .foregroundStyle(.secondary)
                        Button("Choose…") { model.chooseOutputFolder() }
                    }
                }
                Toggle("Save next to each scan instead", isOn: Binding(
                    get: { model.settings.exportNextToScans },
                    set: { on in
                        model.settings.exportNextToScans = on
                        if on { model.settings.outputFolderPath = nil }
                    }))
                Toggle("Show the folder in Finder after exporting", isOn: $model.settings.revealAfterExport)
            }

            HStack {
                Button("Restore Defaults") {
                    let folder = model.settings.outputFolderPath
                    model.settings = AppSettings()
                    model.settings.outputFolderPath = folder
                }
                Spacer()
                Button("Re-detect All Scans") { model.redetectAll() }
                    .disabled(model.scans.isEmpty)
            }
        }
        .formStyle(.grouped)
        .frame(width: 540)
        .fixedSize(horizontal: false, vertical: true)
    }
}
