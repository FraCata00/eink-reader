import AppKit
import EInkKit
import SwiftUI

struct SettingsView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        TabView {
            Form { typography($model.settings.typography) }
                .tabItem { Label("Typography", systemImage: "textformat") }
            Form { display($model.settings) }
                .tabItem { Label("Display", systemImage: "circle.lefthalf.filled") }
            Form { library($model.settings) }
                .tabItem { Label("Library", systemImage: "books.vertical") }
        }
        .formStyle(.grouped)
        .frame(width: 480, height: 420)
    }

    @ViewBuilder
    private func typography(_ typography: Binding<Typography>) -> some View {
        Picker("Font", selection: typography.fontFamily) {
            ForEach(Typography.fontFamilies, id: \.self) { family in
                Text(family).font(.custom(family == "New York" ? "Times" : family, size: 13)).tag(family)
            }
        }
        LabeledContent("Size") {
            Stepper(value: typography.fontSize, in: Typography.fontSizeRange, step: 1) {
                Text("\(Int(typography.wrappedValue.fontSize)) pt").monospacedDigit()
            }
        }
        Slider(value: typography.lineHeight, in: Typography.lineHeightRange, step: 0.05) {
            Text("Line height")
        } minimumValueLabel: { Text("Tight") } maximumValueLabel: { Text("Loose") }
        Slider(value: typography.margin, in: Typography.marginRange, step: 4) {
            Text("Margins")
        } minimumValueLabel: { Text("Narrow") } maximumValueLabel: { Text("Wide") }
    }

    @ViewBuilder
    private func display(_ settings: Binding<ReaderSettings>) -> some View {
        Picker("Appearance", selection: settings.appearance) {
            Text("Match System").tag(Appearance.system)
            Text("Light").tag(Appearance.light)
            Text("Dark").tag(Appearance.dark)
        }
        .pickerStyle(.segmented)
        Picker("Look", selection: settings.preset) {
            Text("Faithful").tag(PanelPreset.faithful)
            Text("Pronounced (4 grays)").tag(PanelPreset.pronounced)
            Text("Pronounced (1-bit)").tag(PanelPreset.pronouncedOneBit)
            Text("Custom").tag(PanelPreset.custom)
        }
        if settings.wrappedValue.preset == .custom {
            let panel = settings.customPanel
            Picker("Gray levels", selection: panel.grayLevels) {
                Text("16").tag(GrayLevels.sixteen)
                Text("4").tag(GrayLevels.four)
                Text("2").tag(GrayLevels.two)
            }
            Picker("Panel pixels", selection: panel.pixelScale) {
                Text("Fine (1×)").tag(1)
                Text("Coarse (2×)").tag(2)
            }
            Slider(value: panel.ghostStrength, in: 0...0.25) { Text("Ghosting") }
            LabeledContent("Full refresh") {
                Stepper(value: panel.fullRefreshInterval, in: 1...20) {
                    Text("every \(panel.wrappedValue.fullRefreshInterval) pages").monospacedDigit()
                }
            }
            Slider(value: panel.paperTone, in: 0...1) {
                Text("Paper")
            } minimumValueLabel: { Text("Neutral") } maximumValueLabel: { Text("Warm") }
            Slider(value: panel.grain, in: 0...0.08) { Text("Grain") }
        } else {
            Text(description(of: settings.wrappedValue.preset))
                .font(.callout)
                .foregroundStyle(.secondary)
        }
    }

    private func description(of preset: PanelPreset) -> String {
        switch preset {
        case .faithful: "Sixteen grays at full resolution, like a modern e-reader: crisp text, grain in pictures."
        case .pronounced: "Four grays on coarse pixels: visible dithering everywhere."
        case .pronouncedOneBit: "Black and white only, dithered, on coarse pixels."
        case .custom: ""
        }
    }

    @ViewBuilder
    private func library(_ settings: Binding<ReaderSettings>) -> some View {
        LabeledContent("Folder") {
            HStack {
                Text(settings.wrappedValue.libraryFolder?.path(percentEncoded: false) ?? "None")
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .foregroundStyle(.secondary)
                Button("Choose…") {
                    let panel = NSOpenPanel()
                    panel.canChooseDirectories = true
                    panel.canChooseFiles = false
                    if panel.runModal() == .OK, let url = panel.url {
                        settings.wrappedValue.libraryFolder = url
                        Task { await model.rescan() }
                    }
                }
            }
        }
    }
}
