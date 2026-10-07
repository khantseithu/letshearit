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
                .frame(minWidth: 760, minHeight: 560)
                .tint(ListeningStyle.accent)
                .onAppear { appDelegate.library = library }
        }
        .windowStyle(.hiddenTitleBar)
        .windowBackgroundDragBehavior(.enabled)
        .defaultSize(width: 1320, height: 860)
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
    @State private var ui = WindowUI()
    @State private var showingImporter = false
    @State private var isDropTargeted = false

    var body: some View {
        @Bindable var ui = ui
        HStack(spacing: 0) {
            if ui.showsSidebar {
                SidebarView(showingImporter: $showingImporter)
                    .frame(width: 272)
                    .transition(.move(edge: .leading))
                Divider().ignoresSafeArea()
            }
            Group {
                if ui.route == .nowPlaying, let book = library.selectedBook {
                    ReaderView(book: book)
                } else {
                    LibraryPage(showingImporter: $showingImporter)
                }
            }
            .frame(minWidth: 480, maxWidth: .infinity, maxHeight: .infinity)
            if ui.route == .nowPlaying, ui.showsInspector, let book = library.selectedBook {
                Divider().ignoresSafeArea()
                InspectorView(book: book)
                    .frame(width: 290)
                    .transition(.move(edge: .trailing))
            }
        }
        .environment(ui)
        .animation(.easeInOut(duration: 0.2), value: ui.showsSidebar)
        .animation(.easeInOut(duration: 0.2), value: ui.showsInspector)
        .navigationTitle(windowTitle)
        .background {
            Group {
                Button("Toggle Sidebar") { ui.showsSidebar.toggle() }
                    .keyboardShortcut("s", modifiers: [.control, .command])
                Button("Toggle Inspector") { ui.showsInspector.toggle() }
                    .keyboardShortcut("i", modifiers: [.option, .command])
                Button("Import Book") { showingImporter = true }
                    .keyboardShortcut("o", modifiers: [.command])
                    .disabled(library.isImporting)
                Button("Toggle Bookmark") { library.toggleBookmark() }
                    .keyboardShortcut("d", modifiers: [.command])
                Button("Library") { ui.showLibrary() }
                    .keyboardShortcut("1", modifiers: [.command])
                Button("Now Playing") { if library.selectedBook != nil { ui.route = .nowPlaying } }
                    .keyboardShortcut("2", modifiers: [.command])
                if ui.route != .library {
                    Button("Search Books") { ui.wantsSearchFocus = true; ui.route = .library }
                        .keyboardShortcut("k", modifiers: [.command])
                }
            }
            .opacity(0).frame(width: 0, height: 0).accessibilityHidden(true)
        }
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
        .fileImporter(isPresented: $showingImporter,
                      allowedContentTypes: [.pdf, UTType(filenameExtension: "epub") ?? .data],
                      allowsMultipleSelection: false) { result in
            if case let .success(urls) = result, let url = urls.first { library.importBook(url) }
            if case let .failure(error) = result { library.errorMessage = error.localizedDescription }
        }
        .sheet(item: $ui.editingPlaylist) { PlaylistEditor(playlist: $0) }
        .sheet(item: $library.extractionPreview, onDismiss: { library.cancelImportPreview() }) { _ in PreviewSheet() }
        .alert("Let’s Hear It", isPresented: Binding(
            get: { library.errorMessage != nil }, set: { if !$0 { library.errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) { library.errorMessage = nil }
        } message: { Text(library.errorMessage ?? "") }
        .confirmationDialog("Delete this book and its cached audio?", isPresented: Binding(
            get: { ui.pendingDelete != nil }, set: { if !$0 { ui.pendingDelete = nil } }
        )) {
            if let book = ui.pendingDelete {
                Button("Delete Book", role: .destructive) { library.delete(book); ui.pendingDelete = nil }
                Button("Cancel", role: .cancel) { ui.pendingDelete = nil }
            }
        }
    }

    private var windowTitle: String {
        library.selectedBook.map { BookTitle.truncated($0.title) } ?? "Let’s Hear It"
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
