import AppKit
import SwiftUI
import UniformTypeIdentifiers

@main
struct LetsHearItApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var library = LibraryModel()

    var body: some Scene {
        WindowGroup {
            MainWindow()
                .environmentObject(library)
                .frame(minWidth: 760, minHeight: 520)
                .onAppear { appDelegate.library = library }
        }
        .commands {
            CommandGroup(after: .textEditing) {
                Button("Play / Pause") { library.togglePlayback() }
                    .keyboardShortcut(.space, modifiers: [])
                Button("Previous sentence") { library.seek(to: max(0, library.currentSentence - 1)) }
                    .keyboardShortcut(.leftArrow, modifiers: [.command])
                Button("Next sentence") { library.seek(to: library.currentSentence + 1) }
                    .keyboardShortcut(.rightArrow, modifiers: [.command])
            }
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    weak var library: LibraryModel?

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationWillTerminate(_ notification: Notification) {
        library?.quit()
    }
}

private struct MainWindow: View {
    @EnvironmentObject private var library: LibraryModel
    @State private var showingImporter = false
    @State private var pendingDelete: Book?
    @State private var isDropTargeted = false

    var body: some View {
        NavigationSplitView {
            sidebar
        } detail: {
            if let book = library.selectedBook {
                ReaderView(book: book)
            } else {
                WelcomeView(showingImporter: $showingImporter)
            }
        }
        .navigationSplitViewStyle(.balanced)
        .onDrop(of: [UTType.fileURL], isTargeted: $isDropTargeted, perform: importDrop)
        .overlay {
            if isDropTargeted {
                RoundedRectangle(cornerRadius: 18)
                    .strokeBorder(.indigo, style: StrokeStyle(lineWidth: 3, dash: [10]))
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
        .toolbar { ToolbarItem(placement: .primaryAction) { importButton } }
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

    private var sidebar: some View {
        VStack(spacing: 0) {
            HStack {
                Image(systemName: "waveform").font(.title2.weight(.semibold)).foregroundStyle(.indigo)
                Text("Listen").font(.title3.weight(.semibold))
                Spacer()
                Button(action: { showingImporter = true }) { Image(systemName: "plus") }
                    .buttonStyle(.borderless).help("Import a book").accessibilityLabel("Import a book")
                    .disabled(library.isImporting)
            }
            .padding(.horizontal, 16).padding(.vertical, 15)

            if library.isImporting {
                ProgressView("Preparing book…")
                    .controlSize(.small)
                    .padding(.horizontal, 16).padding(.bottom, 10)
            }

            if library.books.isEmpty {
                ContentUnavailableView("Your library is empty", systemImage: "books.vertical",
                                       description: Text("Import an EPUB or text-based PDF to get started."))
            } else {
                List(selection: Binding(get: { library.selectedBookID }, set: { id in
                    if let id, let book = library.books.first(where: { $0.id == id }) { library.select(book) }
                })) {
                    Section("Library") {
                        ForEach(library.books) { book in
                            LibraryRow(book: book)
                                .tag(book.id)
                                .contextMenu { Button("Delete Book", role: .destructive) { pendingDelete = book } }
                        }
                    }
                }
                .listStyle(.sidebar)
            }

            Divider()
            VStack(alignment: .leading, spacing: 9) {
                Label(library.worker.state, systemImage: library.worker.isReady ? "checkmark.circle.fill" : "waveform")
                    .font(.caption).foregroundStyle(.secondary).lineLimit(2)
                if let progress = library.worker.transferProgress, !library.worker.isReady {
                    ProgressView(value: progress)
                    Text("\(Int(progress * 100))%")
                        .font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
                }
                if !library.worker.isReady {
                    if library.worker.isInstallingRuntime || library.worker.state.hasPrefix("Downloading") ||
                        library.worker.state.hasPrefix("Loading") {
                        ProgressView().controlSize(.small)
                    }
                    HStack {
                        if !library.worker.isRuntimeInstalled {
                            Button("Set up speech") { library.worker.installRuntime() }
                                .buttonStyle(.bordered).controlSize(.small)
                        }
                        Button(library.worker.isModelInstalled ? "Load voice" : "Download voice") {
                            if library.worker.isModelInstalled { library.worker.loadModel() }
                            else { library.worker.downloadModel() }
                        }
                            .buttonStyle(.borderedProminent).controlSize(.small)
                            .disabled(!library.worker.isRuntimeInstalled && !library.worker.isModelInstalled)
                    }
                    .disabled(library.worker.isInstallingRuntime ||
                              library.worker.state == "Checking local voice model…" ||
                              library.worker.state.hasPrefix("Downloading voice model") ||
                              library.worker.state.hasPrefix("Loading local voice"))
                    if !library.worker.isModelInstalled {
                        Text("Set up the local engine, then download the ~389 MB voice. Narration runs offline; books stay on this Mac.")
                            .font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                    Text("Kokoro\(library.worker.isModelInstalled ? "" : " download") · \(ByteCountFormatter.string(fromByteCount: library.worker.modelSizeBytes, countStyle: .file))")
                        .font(.caption2).foregroundStyle(.secondary)
                    Text(library.worker.modelLocationLabel)
                        .font(.caption2).foregroundStyle(.secondary).lineLimit(2).help(library.worker.modelDestination)
                }
                Menu {
                    Section("Audio cache limit") {
                        ForEach([1.0, 2.0, 5.0], id: \.self) { limit in
                            Button("\(Int(limit)) GB") { library.setCacheLimit(limit) }
                        }
                    }
                    Button("Clear generated audio") { library.clearAudioCache() }
                } label: {
                    Label("Audio cache · \(ByteCountFormatter.string(fromByteCount: library.cachedAudioBytes, countStyle: .file)) / \(Int(library.cacheLimitGB)) GB", systemImage: "internaldrive")
                        .font(.caption).foregroundStyle(.secondary)
                        .lineLimit(1).truncationMode(.tail)
                }
                .menuStyle(.borderlessButton)
            }
            .padding(14).frame(maxWidth: .infinity, alignment: .leading)
        }
        .navigationSplitViewColumnWidth(min: 230, ideal: 270, max: 330)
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

private struct LibraryRow: View {
    let book: Book
    var body: some View {
        HStack(spacing: 10) {
            if let coverPath = book.coverPath, let cover = NSImage(contentsOfFile: coverPath) {
                Image(nsImage: cover)
                    .resizable().aspectRatio(contentMode: .fill)
                    .frame(width: 38, height: 50).clipShape(RoundedRectangle(cornerRadius: 5))
            } else {
                RoundedRectangle(cornerRadius: 5).fill(.quaternary)
                    .frame(width: 38, height: 50)
                    .overlay { Image(systemName: "book.closed.fill").foregroundStyle(.secondary) }
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(BookTitle.truncated(book.title)).font(.body.weight(.medium)).lineLimit(1).truncationMode(.tail)
                Text(book.author.isEmpty ? book.format : "\(book.author) · \(book.format)")
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                ProgressView(value: Double(book.progress), total: Double(max(book.sentences.count, 1)))
                    .tint(.indigo)
            }
        }
        .padding(.vertical, 5)
        .accessibilityElement(children: .combine)
    }
}

private struct WelcomeView: View {
    @EnvironmentObject private var library: LibraryModel
    @Binding var showingImporter: Bool
    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "book.closed.fill").font(.system(size: 42)).foregroundStyle(.indigo)
            Text("Make time for a good book").font(.title2.weight(.semibold))
            Text("Your books and narration stay on this Mac.").foregroundStyle(.secondary)
            Button("Import a book") { showingImporter = true }
                .buttonStyle(.borderedProminent).disabled(library.isImporting)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: .windowBackgroundColor))
    }
}

private struct ReaderView: View {
    @EnvironmentObject private var library: LibraryModel
    @State private var hasManuallyScrolled = false
    @State private var returnToCurrentSentence = false
    let book: Book

    var body: some View {
        let sentences = book.sentences
        let chapterBySentence = Dictionary(uniqueKeysWithValues: book.chapterStarts.enumerated().map { ($0.element, $0.offset) })
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ZStack(alignment: .bottomTrailing) {
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 13) {
                            Text(BookTitle.truncated(book.title)).font(.largeTitle.weight(.semibold))
                                .lineLimit(1).truncationMode(.tail).padding(.bottom, 10)
                            if !book.author.isEmpty { Text(book.author).font(.title3).foregroundStyle(.secondary) }
                            ForEach(Array(sentences.enumerated()), id: \.offset) { index, sentence in
                                if let chapterIndex = chapterBySentence[index] {
                                    Text(book.chapters[chapterIndex].title)
                                        .font(.title2.weight(.semibold))
                                        .foregroundStyle(.primary)
                                        .padding(.top, chapterIndex == 0 ? 20 : 34)
                                        .padding(.bottom, 3)
                                        .accessibilityAddTraits(.isHeader)
                                }
                                Button { library.seek(to: index) } label: {
                                    Text(sentence)
                                        .font(.system(size: 19, weight: index == library.currentSentence ? .medium : .regular, design: .serif))
                                        .lineSpacing(6)
                                        .foregroundStyle(index == library.currentSentence ? Color.primary : Color.secondary)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .padding(.horizontal, 10).padding(.vertical, 4)
                                        .background(index == library.currentSentence ? Color.indigo.opacity(0.10) : .clear,
                                                    in: RoundedRectangle(cornerRadius: 7))
                                }
                                .buttonStyle(.plain).id(index)
                                .accessibilityLabel("Sentence \(index + 1): \(sentence)")
                            }
                        }
                        .frame(maxWidth: 740, alignment: .leading)
                        .padding(.horizontal, 24).padding(.top, 32).padding(.bottom, 160)
                        .frame(maxWidth: .infinity)
                    }
                    if returnToCurrentSentence, sentences.indices.contains(library.currentSentence) {
                        Button {
                            withAnimation(.easeInOut(duration: 0.2)) {
                                proxy.scrollTo(library.currentSentence, anchor: .center)
                            }
                            hasManuallyScrolled = false
                            returnToCurrentSentence = false
                        } label: {
                            Label("Return to current sentence", systemImage: "arrow.uturn.down.circle.fill")
                        }
                        .buttonStyle(.borderedProminent)
                        .padding(18)
                        .accessibilityHint("Scrolls the reader to the current sentence.")
                    }
                }
                .onChange(of: library.currentSentence) { _, index in
                    guard sentences.indices.contains(index) else { return }
                    if hasManuallyScrolled {
                        returnToCurrentSentence = true
                        return
                    }
                    returnToCurrentSentence = false
                    withAnimation(.easeInOut(duration: 0.2)) { proxy.scrollTo(index, anchor: .center) }
                }
                .onScrollPhaseChange { _, phase in
                    if phase == .tracking || phase == .interacting || phase == .decelerating {
                        hasManuallyScrolled = true
                        returnToCurrentSentence = sentences.indices.contains(library.currentSentence)
                    }
                }
                .onAppear {
                    guard sentences.indices.contains(library.currentSentence) else { return }
                    DispatchQueue.main.async {
                        proxy.scrollTo(library.currentSentence, anchor: .center)
                    }
                }
                .onChange(of: book.id) { _, _ in
                    hasManuallyScrolled = false
                    returnToCurrentSentence = false
                    let index = library.currentSentence
                    guard sentences.indices.contains(index) else { return }
                    DispatchQueue.main.async { proxy.scrollTo(index, anchor: .center) }
                }
            }
            playerBar
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .navigationTitle(navigationBookTitle)
    }

    private var navigationBookTitle: String {
        BookTitle.truncated(book.title)
    }

    private var playerBar: some View {
        VStack(spacing: 10) {
            Divider()
            ViewThatFits(in: .horizontal) {
                widePlayerControls
                compactPlayerControls
            }
            .padding(.horizontal, 16).padding(.vertical, 8)
        }
        .background(.regularMaterial)
    }

    private var widePlayerControls: some View {
            HStack(spacing: 18) {
                Button { library.seek(to: max(0, library.currentSentence - 1)) } label: { Image(systemName: "backward.end.fill") }
                    .help("Previous sentence").accessibilityLabel("Previous sentence")
                Button { library.togglePlayback() } label: {
                    Image(systemName: library.isPreparing ? "ellipsis" : (library.player.isPlaying ? "pause.fill" : "play.fill"))
                        .font(.title2).frame(width: 42, height: 42).background(.indigo, in: Circle()).foregroundStyle(.white)
                }
                .buttonStyle(.plain).help(library.isPreparing || library.player.isPlaying ? "Pause" : "Play")
                .accessibilityLabel(library.isPreparing || library.player.isPlaying ? "Pause playback" : "Play playback")
                Button { library.seek(to: library.currentSentence + 1) } label: { Image(systemName: "forward.end.fill") }
                    .help("Next sentence").accessibilityLabel("Next sentence")
                VStack(alignment: .leading, spacing: 4) {
                    Text(BookTitle.truncated(book.title)).font(.caption.weight(.medium)).lineLimit(1).truncationMode(.tail)
                    Text(library.isPreparing ? "Preparing audio…" : "Sentence \(min(library.currentSentence + 1, max(1, book.sentences.count))) of \(book.sentences.count)")
                        .font(.caption2).foregroundStyle(.secondary)
                }.frame(maxWidth: 210, alignment: .leading)
                chapterMenu(maxWidth: 125)
                Spacer(minLength: 8)
                voicePicker(width: 150)
                previewVoiceButton
                speedControl(sliderWidth: 100)
                sleepTimerMenu
            }
    }

    private var compactPlayerControls: some View {
        VStack(spacing: 8) {
            HStack(spacing: 14) {
                playbackButtons
                VStack(alignment: .leading, spacing: 4) {
                    Text(BookTitle.truncated(book.title)).font(.caption.weight(.medium)).lineLimit(1).truncationMode(.tail)
                    sentenceProgress.font(.caption2).foregroundStyle(.secondary)
                }
                Spacer(minLength: 4)
                sleepTimerMenu
            }
            HStack(spacing: 10) {
                chapterMenu(maxWidth: 115)
                Spacer(minLength: 2)
                voicePicker(width: 125)
                previewVoiceButton
                speedControl(sliderWidth: 66)
            }
        }
    }

    private var playbackButtons: some View {
        HStack(spacing: 14) {
            Button { library.seek(to: max(0, library.currentSentence - 1)) } label: { Image(systemName: "backward.end.fill") }
                .help("Previous sentence").accessibilityLabel("Previous sentence")
            Button { library.togglePlayback() } label: {
                Image(systemName: library.isPreparing ? "ellipsis" : (library.player.isPlaying ? "pause.fill" : "play.fill"))
                    .font(.title2).frame(width: 42, height: 42).background(.indigo, in: Circle()).foregroundStyle(.white)
            }
            .buttonStyle(.plain).help(library.isPreparing || library.player.isPlaying ? "Pause" : "Play")
            .accessibilityLabel(library.isPreparing || library.player.isPlaying ? "Pause playback" : "Play playback")
            Button { library.seek(to: library.currentSentence + 1) } label: { Image(systemName: "forward.end.fill") }
                .help("Next sentence").accessibilityLabel("Next sentence")
        }
    }

    private var sentenceProgress: Text {
        Text(library.isPreparing ? "Preparing audio…" : "Sentence \(min(library.currentSentence + 1, max(1, book.sentences.count))) of \(book.sentences.count)")
    }

    private func chapterMenu(maxWidth: CGFloat) -> some View {
        Menu {
            ForEach(Array(book.chapters.enumerated()), id: \.offset) { chapterIndex, chapter in
                Button(chapter.title) {
                    let starts = book.chapterStarts
                    library.seek(to: starts[chapterIndex])
                }
            }
        } label: {
            Label(currentChapterTitle(book), systemImage: "list.bullet")
                .lineLimit(1).frame(maxWidth: maxWidth, alignment: .leading)
        }
        .menuStyle(.borderlessButton).fixedSize()
    }

    private func voicePicker(width: CGFloat) -> some View {
        Picker("Voice", selection: Binding(get: { book.voice }, set: { library.changeVoice($0) })) {
            ForEach(library.voices, id: \.self) { Text(voiceLabel($0)).tag($0) }
        }
        .frame(width: width).disabled(!library.worker.isReady)
    }

    private var previewVoiceButton: some View {
        Button { library.previewVoice(book.voice) } label: { Image(systemName: "speaker.wave.2") }
            .buttonStyle(.borderless).help("Preview selected voice")
            .accessibilityLabel("Preview selected voice").disabled(!library.worker.isReady)
    }

    private func speedControl(sliderWidth: CGFloat) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "speedometer").foregroundStyle(.secondary)
            Slider(value: Binding(get: { Double(library.speed) }, set: { library.changeSpeed(Float($0)) }), in: 0.75...2.0, step: 0.05)
                .frame(width: sliderWidth)
                .accessibilityLabel("Playback speed")
            Text(String(format: "%.2g×", library.speed)).monospacedDigit().frame(width: 40, alignment: .trailing)
        }
        .font(.caption)
    }

    private var sleepTimerMenu: some View {
        Menu {
            Button("Off") { library.startSleepTimer(minutes: nil) }
            Divider()
            ForEach([15, 30, 60], id: \.self) { minutes in
                Button("\(minutes) minutes") { library.startSleepTimer(minutes: minutes) }
            }
        } label: {
            Label(library.sleepMinutes.map { "\($0)m" } ?? "Timer", systemImage: "moon.zzz")
        }
        .menuStyle(.borderlessButton).fixedSize()
        .accessibilityLabel(library.sleepMinutes.map { "Sleep timer, \($0) minutes" } ?? "Sleep timer")
    }

    private func voiceLabel(_ voice: String) -> String {
        switch voice {
        case "af_heart": "Heart · American"
        case "af_bella": "Bella · American"
        case "af_nicole": "Nicole · American"
        case "am_adam": "Adam · American"
        case "bf_emma": "Emma · British"
        default: "George · British"
        }
    }

    private func currentChapterTitle(_ book: Book) -> String {
        guard let chapter = book.chapterStarts.lastIndex(where: { $0 <= library.currentSentence }),
              book.chapters.indices.contains(chapter) else { return book.chapters.first?.title ?? "Book" }
        return book.chapters[chapter].title
    }
}

private struct PreviewSheet: View {
    @EnvironmentObject private var library: LibraryModel
    @Environment(\.dismiss) private var dismiss
    @State private var showingFullText = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Check extracted text").font(.title2.weight(.semibold))
            if let preview = library.extractionPreview {
                Text("\(BookTitle.truncated(preview.title))\(preview.author.isEmpty ? "" : " · \(preview.author)")")
                    .foregroundStyle(.secondary).lineLimit(1).truncationMode(.tail)
                ScrollView {
                    Text(showingFullText ? preview.text : String(preview.text.prefix(6000)))
                        .font(.system(size: 14, design: .serif)).textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading).padding()
                }
                .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
                HStack {
                    Text("\(preview.text.split(whereSeparator: \.isWhitespace).count.formatted()) words")
                        .font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Button("Cancel") { library.cancelImportPreview(); dismiss() }
                    Button("Add to Library") { library.confirmImport(); dismiss() }.buttonStyle(.borderedProminent)
                }
            }
        }
        .padding(22).frame(width: 660, height: 520)
        .onAppear { showingFullText = (library.extractionPreview?.text.count ?? 0) <= 6000 }
    }
}
