import EInkKit
import SwiftUI

/// Placeholder until the reader lands.
struct ReaderWindowView: View {
    let bookID: BookID

    var body: some View {
        Text(bookID.rawValue)
    }
}
