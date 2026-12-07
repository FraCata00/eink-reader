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
        // Each book remembers its page; bringing back every full-screen reader at
        // launch would cost a full set of panel surfaces per window.
        .restorationBehavior(.disabled)

        Settings {
            SettingsView()
                .environment(model)
        }
    }
}
