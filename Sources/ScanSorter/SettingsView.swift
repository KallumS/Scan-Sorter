import ScanSorterCore
import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.textScale) private var scale

    private var detection: Binding<DetectionSettings> { $model.settings.processing.detection }
    private var options: ProcessingOptions { model.settings.processing }

    var body: some View {
        let px = Px(scale: scale)
        ScrollView {
            VStack(alignment: .leading, spacing: px(20)) {
                section("Finding Photos") {
                    row("Background") {
                        ChoiceRow(values: BackgroundMode.allCases, selection: detection.background,
                                  label: \.label,
                                  help: { mode in
                                      switch mode {
                                      case .auto: return "Work out the colour behind the photos from the edge of each scan."
                                      case .white: return "The photos were scanned with the white lid down."
                                      case .black: return "The photos were scanned under black card."
                                      }
                                  })
                    }
                    row("Sensitivity", hint: "Raise it if bright skies or white borders get cut off. Lower it if dust or marks on the lid are taken for photos.") {
                        Slider(value: detection.sensitivity, in: 0...1)
                    }
                    row("Smallest photo", hint: "Anything smaller than \(Int(options.detection.minimumPhotoSize * 100))% of the scan’s shorter side is ignored.") {
                        Slider(value: detection.minimumPhotoSize, in: 0.02...0.3)
                    }
                    row("Edge trim", hint: String(format: "%.1f%% is trimmed from each edge so no background shows.", options.detection.edgeTrim * 100)) {
                        Slider(value: detection.edgeTrim, in: 0...0.03)
                    }
                    Text("These apply to scans added from now on. Detect All Again applies them to scans already in the list.")
                        .houseText(.caption, color: Theme.textDim)
                }

                section("Photos") {
                    Toggle("Turn Photos the Right Way Up", isOn: $model.settings.processing.autoOrient)
                        .toggleStyle(HouseCheckboxStyle())
                        .help("Looks for faces, people and writing to tell which way up each photo goes.")
                    Toggle("Straighten Tilted Photos", isOn: $model.settings.processing.straighten)
                        .toggleStyle(HouseCheckboxStyle())
                        .help("Levels photos placed on the glass at a slight angle. Off, a straight box is cut around them.")
                }

                section("Saving") {
                    row("Format", hint: options.format.hint) {
                        ChoiceRow(values: ImageSupport.writableFormats, selection: $model.settings.processing.format,
                                  label: \.name, help: { $0.hint })
                    }
                    row("Quality", hint: options.format.isLossy
                        ? "95% looks the same as the scan, in a much smaller file."
                        : "\(options.format.name) is saved without loss, so there’s no quality to set.") {
                        HStack(spacing: px(8)) {
                            Slider(value: $model.settings.processing.jpegQuality, in: 0.7...1.0)
                            Text("\(Int((options.jpegQuality * 100).rounded()))%")
                                .houseText(.body)
                                .monospacedDigit()
                                .frame(width: px(44), alignment: .trailing)
                        }
                        .disabled(!options.format.isLossy)
                    }
                    Toggle("Keep 16-Bit Colour", isOn: $model.settings.processing.keepHighBitDepth)
                        .toggleStyle(HouseCheckboxStyle())
                        .disabled(!options.format.supportsHighBitDepth)
                        .help("A 48-bit scan keeps all its tones in PNG and TIFF. Other formats hold 8 bits a channel.")
                    row("Folder", hint: folderHint) {
                        Button("Choose Folder…") { model.chooseOutputFolder() }
                            .buttonStyle(HouseButtonStyle())
                    }
                    Toggle("Save Next to Each Scan", isOn: Binding(
                        get: { model.settings.exportNextToScans },
                        set: { on in
                            model.settings.exportNextToScans = on
                            if on { model.settings.outputFolderPath = nil }
                        }))
                        .toggleStyle(HouseCheckboxStyle())
                    Toggle("Show Photos in Finder After Exporting", isOn: $model.settings.revealAfterExport)
                        .toggleStyle(HouseCheckboxStyle())
                }

                section("Text Size") {
                    ChoiceRow(values: Theme.textSizes, selection: $model.settings.textSize,
                              label: { "\(Int($0 * 100))%" })
                    Text("Also in the View menu: ⌘= and ⌘- change it, ⌘0 sets it back.")
                        .houseText(.caption, color: Theme.textDim)
                }

                Rule()
                HStack(spacing: px.gap) {
                    Button("Restore Defaults") { model.restoreDefaults() }
                        .buttonStyle(HouseButtonStyle())
                        .help("Put every setting back as it came. The folder and text size are kept.")
                    Spacer()
                    Button("Detect All Again") { model.redetectAll() }
                        .buttonStyle(HouseButtonStyle())
                        .disabled(model.scans.isEmpty)
                }
            }
            .padding(px(20))
        }
        .frame(width: px(600), height: px(640))
        .background(Theme.ground)
    }

    private var folderHint: String {
        if let f = model.outputFolder { return "Photos are saved in “\(f.path)”." }
        if model.settings.exportNextToScans { return "Photos are saved in the same folder as their scan." }
        return "No folder chosen yet. You’ll be asked when you export."
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        let px = Px(scale: scale)
        return VStack(alignment: .leading, spacing: px(10)) {
            Text(title).houseText(.strong, color: Theme.textNumber)
            content()
        }
    }

    private func row<Control: View>(_ label: String, hint: String? = nil, @ViewBuilder control: () -> Control) -> some View {
        let px = Px(scale: scale)
        return HStack(alignment: .firstTextBaseline, spacing: px.gap) {
            Text(label)
                .houseText(.body, color: Theme.textDim)
                .frame(width: px(110), alignment: .leading)
            VStack(alignment: .leading, spacing: px(4)) {
                control()
                if let hint {
                    Text(hint)
                        .houseText(.caption, color: Theme.textDim)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
