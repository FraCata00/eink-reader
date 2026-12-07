import EInkKit
import SwiftUI

/// A reader window: the panel, filling the window, in full screen by default.
struct ReaderWindowView: View {
    let bookID: BookID
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        PanelRepresentable(
            bookID: bookID,
            settings: model.settings,
            openLibrary: { openWindow(id: "library") },
            openSettings: { openSettings() })
            .ignoresSafeArea()
            .navigationTitle(model.record(bookID)?.title ?? "Reader")
            .frame(minWidth: 480, minHeight: 600)
    }
}

private struct PanelRepresentable: NSViewRepresentable {
    let bookID: BookID
    let settings: ReaderSettings
    let openLibrary: () -> Void
    let openSettings: () -> Void

    final class Coordinator {
        var controller: ReaderController?
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> PanelView {
        let view = PanelView(frame: .zero)
        context.coordinator.controller = ReaderController(
            bookID: bookID, model: AppModel.shared, view: view,
            openLibrary: openLibrary, openSettings: openSettings)
        return view
    }

    func updateNSView(_ view: PanelView, context: Context) {
        context.coordinator.controller?.apply(settings)
    }
}
