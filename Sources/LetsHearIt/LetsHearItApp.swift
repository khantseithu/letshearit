import AppKit
import SwiftUI
import UniformTypeIdentifiers

@main
struct LetsHearItApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var library = LibraryModel()
    @StateObject private var updater = AppUpdater()

    var body: some Scene {
        WindowGroup {
            MainWindow()
                .environmentObject(library)
                .frame(minWidth: 760, minHeight: 520)
                .tint(ListeningStyle.accent)
                .onAppear { appDelegate.library = library }
        }
        .defaultSize(width: 1080, height: 760)
        .commands {
            CommandGroup(after: .appInfo) {
                Button("Check for Updates…") { updater.checkForUpdates() }
                    .disabled(!updater.canCheckForUpdates)
            }
            CommandGroup(after: .textEditing) {
                Button("Play / Pause") { library.togglePlayback() }
                    .keyboardShortcut(.space, modifiers: [])
                Button("Previous sentence") { library.seek(to: max(0, library.currentSentence - 1)) }
                    .keyboardShortcut(.leftArrow, modifiers: [.command])
                Button("Next sentence") { library.seek(to: library.currentSentence + 1) }
                    .keyboardShortcut(.rightArrow, modifiers: [.command])
            }
        }
        Settings {
            UpdateSettingsView(updater: updater)
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    weak var library: LibraryModel?

    func applicationDidFinishLaunching(_ notification: Notification) {
        if let iconURL = Bundle.main.url(forResource: "AppIcon", withExtension: "icns") {
            NSApplication.shared.applicationIconImage = NSImage(contentsOf: iconURL)
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationWillTerminate(_ notification: Notification) {
        library?.quit()
    }
}

private struct MainWindow: View {
    @EnvironmentObject private var library: LibraryModel
    @State private var showingSidebar = true
    @State private var showingImporter = false
    @State private var pendingDelete: Book?
    @State private var isDropTargeted = false

    var body: some View {
        HSplitView {
            if showingSidebar {
                sidebar
                    .frame(minWidth: 230, idealWidth: 270, maxWidth: 330, maxHeight: .infinity)
                    .background(.bar)
            }
            Group {
                if let book = library.selectedBook {
                    ReaderView(book: book)
                } else {
                    WelcomeView(showingImporter: $showingImporter)
                }
            }
            .frame(minWidth: 430, maxWidth: .infinity, maxHeight: .infinity)
        }
        .navigationTitle(windowTitle)
        .onDrop(of: [UTType.fileURL], isTargeted: $isDropTargeted, perform: importDrop)
        .overlay {
            if isDropTargeted {
                RoundedRectangle(cornerRadius: 18)
                    .strokeBorder(ListeningStyle.accent, style: StrokeStyle(lineWidth: 2, dash: [8]))
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18))
                    .overlay {
                        Label("Drop an EPUB or PDF to import", systemImage: "books.vertical")
                            .font(.title2.weight(.semibold))
                            .foregroundStyle(.primary)
                    }
                    .padding(20)
                    .allowsHitTesting(false)
                }
        }
        .toolbar(removing: .title)
        .toolbar {
            ToolbarItem(placement: .navigation) {
                Button { showingSidebar.toggle() } label: { Image(systemName: "sidebar.left") }
                    .keyboardShortcut("s", modifiers: [.control, .command])
                    .help(showingSidebar ? "Hide Sidebar" : "Show Sidebar")
                    .accessibilityLabel(showingSidebar ? "Hide Sidebar" : "Show Sidebar")
            }
            ToolbarItem(placement: .principal) {
                Text(windowTitle)
                    .font(.headline).lineLimit(1).truncationMode(.tail)
                    .padding(.horizontal, 12)
                    .frame(maxWidth: 440)
                    .help(library.selectedBook?.title ?? "Let’s Hear It")
            }
            ToolbarItem(placement: .primaryAction) { importButton }
        }
        .fileImporter(isPresented: $showingImporter,
                      allowedContentTypes: [.pdf, UTType(filenameExtension: "epub") ?? .data],
                      allowsMultipleSelection: false) { result in
            if case let .success(urls) = result, let url = urls.first { library.importBook(url) }
            if case let .failure(error) = result { library.errorMessage = error.localizedDescription }
        }
        .sheet(item: $library.extractionPreview, onDismiss: { library.cancelImportPreview() }) { _ in PreviewSheet() }
        .alert("Let’s Hear It", isPresented: Binding(
            get: { library.errorMessage != nil }, set: { if !$0 { library.errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) { library.errorMessage = nil }
        } message: { Text(library.errorMessage ?? "") }
        .confirmationDialog("Delete this book and its cached audio?", isPresented: Binding(
            get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }
        )) {
            if let book = pendingDelete {
                Button("Delete Book", role: .destructive) { library.delete(book); pendingDelete = nil }
                Button("Cancel", role: .cancel) { pendingDelete = nil }
            }
        }
    }

    private var windowTitle: String {
        library.selectedBook.map { BookTitle.truncated($0.title) } ?? "Let’s Hear It"
    }

    private var sidebar: some View {
        List(selection: Binding(get: { library.selectedBookID }, set: { id in
            if let id, let book = library.books.first(where: { $0.id == id }) { library.select(book) }
        })) {
            ForEach(library.books) { book in
                LibraryRow(book: book)
                    .tag(book.id)
                    .contextMenu { Button("Delete Book", role: .destructive) { pendingDelete = book } }
            }
        }
        .listStyle(.sidebar)
        .scrollContentBackground(.hidden)
        .overlay(alignment: .topLeading) {
            if library.books.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Your next good read starts here.")
                        .font(.subheadline.weight(.medium))
                    Text("Add a book to keep your place and listen at your own pace.")
                        .font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, 20).padding(.top, 8)
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .firstTextBaseline) {
                    Text("Library").font(.system(size: 25, weight: .bold))
                    Spacer()
                    Text(library.books.count.formatted())
                        .font(.subheadline.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .accessibilityLabel("\(library.books.count) \(library.books.count == 1 ? "book" : "books")")
                }
                if library.isImporting {
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text("Preparing your book…").font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            .padding(.horizontal, 20).padding(.top, 20).padding(.bottom, 16)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { SpeechStatusView() }
    }

    private var importButton: some View {
        Button { showingImporter = true } label: { Label("Import Book", systemImage: "plus") }
            .keyboardShortcut("o", modifiers: [.command])
            .disabled(library.isImporting)
    }

    private func importDrop(_ providers: [NSItemProvider]) -> Bool {
        guard !library.isImporting,
              let provider = providers.first(where: { $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) }) else { return false }
        provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
            let url: URL?
            if let data = item as? Data { url = URL(dataRepresentation: data, relativeTo: nil) }
            else { url = item as? URL }
            guard let url else { return }
            Task { @MainActor in library.importBook(url) }
        }
        return true
    }
}

enum ListeningStyle {
    static let accent = Color(nsColor: .systemOrange)
    static let canvas = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(calibratedRed: 0.115, green: 0.112, blue: 0.105, alpha: 1)
            : NSColor(calibratedRed: 0.985, green: 0.979, blue: 0.963, alpha: 1)
    })
}
