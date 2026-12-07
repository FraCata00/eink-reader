import EInkKit
import SwiftUI

@main
struct EInkReaderApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var model = AppModel.shared

    var body: some Scene {
        Window("Library", id: "library") {
            LibraryView()
                .environment(model)
        }
        .defaultSize(width: 980, height: 680)

        WindowGroup("Reader", id: "reader", for: BookID.self) { $bookID in
            if let bookID {
                ReaderWindowView(bookID: bookID)
                    .environment(model)
            }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 900, height: 1100)

        Settings {
            SettingsView()
                .environment(model)
        }
    }
}
