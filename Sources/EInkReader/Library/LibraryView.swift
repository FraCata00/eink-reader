import AppKit
import EInkKit
import SwiftUI
import UniformTypeIdentifiers

struct LibraryView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow

    private static let coverSize = CGSize(width: 140, height: 210)
    private let columns = [GridItem(.adaptive(minimum: coverSize.width + 24), spacing: 24, alignment: .top)]

    var body: some View {
        Group {
            if model.settings.libraryFolder == nil && model.books.isEmpty {
                emptyState
            } else {
                ScrollView {
                    LazyVGrid(columns: columns, alignment: .leading, spacing: 32) {
                        ForEach(model.books) { record in tile(record) }
                    }
                    .padding(32)
                }
            }
        }
        .frame(minWidth: 520, minHeight: 400)
        .background(PaperStyle.paper)
        .foregroundStyle(PaperStyle.ink)
        // Paper is light whatever the system appearance; a dark title bar over
        // it would look like a hole in the page.
        .preferredColorScheme(.light)
        .toolbar {
            ToolbarItemGroup {
                Button("Choose Folder…", systemImage: "folder", action: chooseFolder)
                Button("Open…", systemImage: "book", action: openFiles)
                Button("Rescan", systemImage: "arrow.clockwise") { Task { await model.rescan() } }
                    .disabled(model.settings.libraryFolder == nil || model.isScanning)
            }
        }
        .dropDestination(for: URL.self) { urls, _ in
            open(urls.filter { BookFormat(url: $0) != nil })
            return true
        }
        .onAppear {
            model.openReader = { id in openWindow(id: "reader", value: id) }
        }
        .task { await model.rescan() }
    }

    private var emptyState: some View {
        VStack(spacing: 16) {
            Text("Choose a folder with your EPUB and PDF books.")
                .font(PaperStyle.body(17))
            Button("Choose Folder…", action: chooseFolder)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func tile(_ record: BookRecord) -> some View {
        let available = model.isAvailable(record.id)
        return VStack(alignment: .leading, spacing: 6) {
            CoverView(record: record, size: Self.coverSize)
            Text(record.title)
                .font(PaperStyle.title(13))
                .lineLimit(2)
            Text(record.isDamaged ? "Can't be read" : available ? (record.author ?? " ") : "File not found")
                .font(PaperStyle.body(12))
                .foregroundStyle(PaperStyle.secondaryInk)
                .lineLimit(1)
        }
        .frame(width: Self.coverSize.width, alignment: .leading)
        .opacity(available ? 1 : 0.4)
        .contentShape(Rectangle())
        .onTapGesture { if available { model.show(record.id) } }
        .contextMenu {
            if available { Button("Read") { model.show(record.id) } }
            Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([record.url]) }
                .disabled(!FileManager.default.fileExists(atPath: record.url.path))
            Divider()
            Button("Remove from Library") { model.remove(record.id) }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = "Choose"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        model.settings.libraryFolder = url
        Task { await model.rescan() }
    }

    private func openFiles() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.epub, .pdf]
        panel.allowsMultipleSelection = true
        guard panel.runModal() == .OK else { return }
        open(panel.urls)
    }

    private func open(_ urls: [URL]) {
        Task {
            for url in urls {
                if let id = await model.open(url) { model.show(id) }
            }
        }
    }
}
