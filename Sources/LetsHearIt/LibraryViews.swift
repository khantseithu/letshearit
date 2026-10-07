import AppKit
import SwiftUI

struct SidebarView: View {
    @EnvironmentObject private var library: LibraryModel
    @Environment(WindowUI.self) private var ui
    @Binding var showingImporter: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Sits in the title bar, level with the window controls.
            HStack {
                Spacer()
                SidebarToggle()
            }
            .padding(.horizontal, 14)
            .frame(height: 32)
            .padding(.top, -26)

            brandHeader
                .padding(.horizontal, 18).padding(.top, 22).padding(.bottom, 22)

            ScrollView {
                VStack(alignment: .leading, spacing: 3) {
                    SidebarNavRow(title: "Library", symbol: "books.vertical", count: library.books.count,
                                  isSelected: ui.route == .library && ui.filter == .all && ui.playlistID == nil) {
                        ui.showLibrary()
                    }
                    SidebarNavRow(title: "Now Playing", symbol: "play", count: nil, isSelected: ui.route == .nowPlaying) {
                        ui.route = .nowPlaying
                    }
                    .disabled(library.selectedBook == nil)
                    ForEach([LibraryFilter.reading, .finished, .favorites]) { filter in
                        SidebarNavRow(title: filter.rawValue, symbol: filter.symbol, count: count(filter),
                                      isSelected: ui.route == .library && ui.filter == filter && ui.playlistID == nil) {
                            ui.showLibrary(filter)
                        }
                    }
                    SidebarNavRow(title: "Import", symbol: "plus", count: nil, isSelected: false) {
                        showingImporter = true
                    }
                    .disabled(library.isImporting)

                    HStack {
                        Text("Playlists")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .accessibilityAddTraits(.isHeader)
                        Spacer()
                        IconButton(symbol: "plus", label: "New Playlist", size: 13) {
                            ui.editingPlaylist = Playlist(name: "")
                        }
                    }
                    .padding(.leading, 10).padding(.top, 20).padding(.bottom, 2)

                    if library.playlists.isEmpty {
                        Text("Group books by topic or mood. Use + to make your first playlist.")
                            .font(.caption).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.horizontal, 10).padding(.vertical, 4)
                    }
                    ForEach(library.playlists) { playlist in
                        SidebarNavRow(title: playlist.name, symbol: playlist.symbol,
                                      count: library.books.filter { playlist.bookIDs.contains($0.id) }.count,
                                      isSelected: ui.route == .library && ui.playlistID == playlist.id) {
                            ui.showLibrary(playlist: playlist.id)
                        }
                        .contextMenu {
                            Button("Edit Playlist…") { ui.editingPlaylist = playlist }
                            Button("Delete Playlist", role: .destructive) {
                                if ui.playlistID == playlist.id { ui.showLibrary() }
                                library.deletePlaylist(playlist.id)
                            }
                        }
                    }
                }
                .padding(.horizontal, 10)
                .padding(.bottom, 12)
            }
            .scrollIndicators(.never)

            VoiceCard()
                .padding(.horizontal, 12).padding(.bottom, 12).padding(.top, 4)
        }
        .background(VisualEffectBackground().ignoresSafeArea())
    }

    private var brandHeader: some View {
        HStack(spacing: 12) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 46, height: 46)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text("Let’s Hear It")
                    .font(.system(size: 20, weight: .bold))
                    .tracking(-0.3)
                Text("Read. Listen. Learn.")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func count(_ filter: LibraryFilter) -> Int {
        library.books.filter { book in
            switch filter {
            case .all: true
            case .reading: book.isInProgress
            case .finished: book.isFinished
            case .favorites: library.isFavorite(book)
            }
        }.count
    }
}

private struct SidebarNavRow: View {
    @Environment(\.isEnabled) private var isEnabled
    let title: String
    let symbol: String
    let count: Int?
    let isSelected: Bool
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: symbol)
                    .font(.system(size: 15))
                    .frame(width: 22)
                    .foregroundStyle(.primary.opacity(0.75))
                Text(title).font(.system(size: 14)).lineLimit(1)
                Spacer()
                if let count {
                    Text(count.formatted())
                        .font(.system(size: 11.5).monospacedDigit())
                        .foregroundStyle(.secondary)
                        .frame(minWidth: 22, minHeight: 20)
                        .background(.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 6))
                }
            }
            .padding(.horizontal, 10)
            .frame(height: 38)
            .background(.primary.opacity(isSelected ? 0.08 : isHovered && isEnabled ? 0.04 : 0), in: RoundedRectangle(cornerRadius: 9))
            .contentShape(RoundedRectangle(cornerRadius: 9))
            .opacity(isEnabled ? 1 : 0.45)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .accessibilityLabel(count.map { "\(title), \($0) books" } ?? title)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }
}

/// Create or edit a playlist's name and symbol.
struct PlaylistEditor: View {
    @EnvironmentObject private var library: LibraryModel
    @Environment(\.dismiss) private var dismiss
    @State var playlist: Playlist

    private var isNew: Bool { !library.playlists.contains { $0.id == playlist.id } }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text(isNew ? "New Playlist" : "Edit Playlist").font(.title3.weight(.semibold))
            TextField("Name", text: $playlist.name, prompt: Text("Tech, Business, Bedtime…"))
                .textFieldStyle(.roundedBorder)
                .controlSize(.large)
                .onSubmit(save)
            VStack(alignment: .leading, spacing: 8) {
                Text("Icon").font(.callout.weight(.medium))
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(38), spacing: 8), count: 6), spacing: 8) {
                    ForEach(PlaylistSymbols.all, id: \.self) { symbol in
                        Button { playlist.symbol = symbol } label: {
                            Image(systemName: symbol)
                                .font(.system(size: 16))
                                .frame(width: 38, height: 34)
                                .background(playlist.symbol == symbol ? ListeningStyle.accent.opacity(0.15) : Color.primary.opacity(0.05),
                                            in: RoundedRectangle(cornerRadius: 8))
                                .overlay {
                                    RoundedRectangle(cornerRadius: 8)
                                        .strokeBorder(playlist.symbol == symbol ? ListeningStyle.accent : .clear, lineWidth: 1.5)
                                }
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(symbol.replacingOccurrences(of: ".", with: " "))
                        .accessibilityAddTraits(playlist.symbol == symbol ? [.isButton, .isSelected] : .isButton)
                    }
                }
            }
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button(isNew ? "Create" : "Save", action: save)
                    .buttonStyle(.borderedProminent).tint(ListeningStyle.accent)
                    .keyboardShortcut(.defaultAction)
                    .disabled(playlist.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(22)
        .frame(width: 340)
    }

    private func save() {
        guard !playlist.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        library.savePlaylist(playlist)
        dismiss()
    }
}

/// The compact narration summary pinned to the bottom of the sidebar.
struct VoiceCard: View {
    @EnvironmentObject private var library: LibraryModel
    @Environment(WindowUI.self) private var ui
    @State private var showingSettings = false

    private var worker: LocalSpeechWorker { library.worker }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button(action: openSettings) {
                HStack(spacing: 12) {
                    Image(systemName: "waveform")
                        .font(.system(size: 22, weight: .regular))
                        .foregroundStyle(worker.isReady ? Color.primary : Color.secondary)
                        .frame(width: 30)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Voice").font(.system(size: 12.5, weight: .medium))
                        Text(voiceSummary).font(.system(size: 13)).foregroundStyle(.primary.opacity(0.75))
                        Text(NarrationStatus.description(for: worker))
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.secondary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Narration settings")
            .accessibilityLabel("Narration settings, \(voiceSummary), \(NarrationStatus.description(for: worker))")
            .popover(isPresented: $showingSettings, arrowEdge: .trailing) {
                ScrollView { NarrationSettings().padding(16) }
                    .frame(width: 300, height: 460)
            }

            if !worker.isReady { NarrationSetupControls() }
        }
        .padding(12)
        .background(ListeningStyle.control.opacity(0.7), in: RoundedRectangle(cornerRadius: 12))
        .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(.primary.opacity(0.06), lineWidth: 0.5) }
        .shadow(color: .black.opacity(0.04), radius: 3, y: 1)
    }

    private var voiceSummary: String {
        let voice = library.selectedBook?.voice ?? worker.selectedModel.voices[0]
        return worker.selectedModel == .chatterbox ? "Chatterbox Turbo" : "\(VoiceName.short(voice)) · Kokoro"
    }

    private func openSettings() {
        if library.selectedBook != nil { ui.openAudioSettings() } else { showingSettings = true }
    }
}

enum NarrationStatus {
    @MainActor static func isBusy(_ worker: LocalSpeechWorker) -> Bool {
        worker.isInstallingRuntime || worker.state == "Checking local voice model…" ||
        worker.state.hasPrefix("Downloading voice model") || worker.state.hasPrefix("Loading local voice")
    }

    @MainActor static func description(for worker: LocalSpeechWorker) -> String {
        if worker.isReady { return "On-device · MLX Audio" }
        switch worker.state {
        case "Runtime not installed": return "Set up the local engine to get started."
        case "Runtime installed · voice model not downloaded": return "Download a voice to listen offline."
        case "Voice model installed · ready to load": return "Installed and ready to load."
        case "Installing local speech runtime…": return "Setting up the local speech engine…"
        case "Downloading voice model…": return "Downloading the voice for offline use…"
        case "Checking local voice model…", "Runtime installed · checking local voice model…":
            return "Checking for an installed voice…"
        case "Loading local voice…", "Starting local voice…": return "Loading your local voice…"
        default: return worker.state
        }
    }
}

/// Setup, download, and load actions shown until the local voice is ready.
struct NarrationSetupControls: View {
    @EnvironmentObject private var library: LibraryModel

    var body: some View {
        let worker = library.worker
        VStack(alignment: .leading, spacing: 8) {
            if let progress = worker.transferProgress {
                ProgressView(value: progress)
                    .tint(ListeningStyle.accent)
                    .accessibilityLabel("Voice download progress")
                    .accessibilityValue("\(Int(progress * 100)) percent")
                Text("\(Int(progress * 100))% downloaded")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
            } else if worker.isInstallingRuntime || worker.state.hasPrefix("Loading") {
                ProgressView()
                    .controlSize(.small)
                    .accessibilityLabel(worker.isInstallingRuntime ? "Setting up speech" : "Loading voice")
            }
            HStack(spacing: 7) {
                if !worker.isRuntimeInstalled {
                    Button("Set up speech") { worker.installRuntime() }
                        .buttonStyle(.bordered)
                }
                Button(worker.isModelInstalled ? "Load voice" : "Download voice") {
                    if worker.isModelInstalled { worker.loadModel() } else { worker.downloadModel() }
                }
                .buttonStyle(.borderedProminent)
                .tint(ListeningStyle.accent)
                .disabled(!worker.isRuntimeInstalled && !worker.isModelInstalled)
            }
            .controlSize(.small)
            .disabled(NarrationStatus.isBusy(worker))
        }
    }
}

/// Model, voice, engine, and storage settings shared by the inspector and the sidebar popover.
struct NarrationSettings: View {
    @EnvironmentObject private var library: LibraryModel

    private var worker: LocalSpeechWorker { library.worker }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            InspectorCard(title: "Narration") {
                InspectorRow(label: "Model") {
                    Picker("Model", selection: Binding(get: { worker.selectedModel }, set: { library.changeSpeechModel($0) })) {
                        ForEach(LocalSpeechModel.allCases, id: \.self) { Text($0.label).tag($0) }
                    }
                    .labelsHidden().fixedSize()
                    .disabled(NarrationStatus.isBusy(worker))
                }
                if let book = library.selectedBook {
                    InspectorRow(label: "Voice") {
                        Picker("Voice", selection: Binding(get: { book.voice }, set: { library.changeVoice($0) })) {
                            ForEach(library.voices, id: \.self) { Text(VoiceName.full($0)).tag($0) }
                        }
                        .labelsHidden().fixedSize()
                        .disabled(!worker.isReady)
                    }
                    Button { library.previewVoice(book.voice) } label: {
                        Label("Preview Voice", systemImage: "speaker.wave.2")
                            .frame(maxWidth: .infinity)
                    }
                    .controlSize(.large)
                    .disabled(!worker.isReady)
                }
                if worker.selectedModel == .chatterbox {
                    Text("Experimental. Faster playback may pause while audio is prepared.")
                        .font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            InspectorCard(title: "Voice Engine") {
                HStack(alignment: .top, spacing: 8) {
                    Circle()
                        .fill(worker.isReady ? Color.green : Color.secondary.opacity(0.5))
                        .frame(width: 7, height: 7)
                        .padding(.top, 5)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(worker.isReady ? "Ready · works offline" : NarrationStatus.description(for: worker))
                            .font(.system(size: 13))
                            .fixedSize(horizontal: false, vertical: true)
                        Text("\(worker.selectedModel.label) · \(ByteCountFormatter.string(fromByteCount: worker.modelSizeBytes, countStyle: .file))")
                            .font(.caption).foregroundStyle(.secondary)
                        if !worker.modelLocationLabel.isEmpty {
                            Text(worker.modelLocationLabel)
                                .font(.caption2).foregroundStyle(.secondary)
                                .lineLimit(2).textSelection(.enabled)
                                .help(worker.modelDestination)
                        }
                    }
                }
                if !worker.isReady { NarrationSetupControls() }
            }

            InspectorCard(title: "Audio Cache") {
                InspectorRow(label: "Used") {
                    Text(ByteCountFormatter.string(fromByteCount: library.cachedAudioBytes, countStyle: .file))
                        .font(.system(size: 13).monospacedDigit()).foregroundStyle(.secondary)
                }
                InspectorRow(label: "Limit") {
                    Picker("Cache limit", selection: Binding(get: { library.cacheLimitGB }, set: { library.setCacheLimit($0) })) {
                        ForEach([1.0, 2.0, 5.0], id: \.self) { Text("\(Int($0)) GB").tag($0) }
                    }
                    .labelsHidden().pickerStyle(.segmented).fixedSize()
                }
                Button("Clear Generated Audio", role: .destructive) { library.clearAudioCache() }
                    .disabled(library.cachedAudioBytes == 0)
            }
        }
    }
}

struct WelcomeView: View {
    @EnvironmentObject private var library: LibraryModel
    @Binding var showingImporter: Bool

    var body: some View {
        VStack(spacing: 18) {
            ZStack {
                Circle()
                    .fill(ListeningStyle.accent.opacity(0.11))
                    .frame(width: 96, height: 96)
                Image(systemName: "book.pages")
                    .font(.system(size: 38, weight: .light))
                    .foregroundStyle(ListeningStyle.accent)
                    .overlay(alignment: .bottomTrailing) {
                        Image(systemName: "headphones")
                            .font(.system(size: 19, weight: .medium))
                            .padding(5)
                            .background(ListeningStyle.canvas, in: Circle())
                            .offset(x: 12, y: 8)
                    }
            }
            .accessibilityHidden(true)

            VStack(spacing: 8) {
                Text("A little more time\nfor a good book.")
                    .font(.largeTitle.weight(.semibold))
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                Text("Listen while you read, at your own pace.")
                    .font(.title3)
                    .foregroundStyle(.secondary)
            }

            Button { showingImporter = true } label: {
                Label("Import Book", systemImage: "plus")
            }
            .buttonStyle(.borderedProminent)
            .tint(ListeningStyle.accent)
            .controlSize(.large)
            .disabled(library.isImporting)

            VStack(spacing: 5) {
                Text("EPUB or text-based PDF")
                    .font(.callout.weight(.medium))
                Text("Or drop a book anywhere in this window")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                Label("Your books and narration stay on this Mac.", systemImage: "lock.shield")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.top, 6)
            }
            .multilineTextAlignment(.center)
        }
        .padding(28)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(ListeningStyle.canvas.ignoresSafeArea())
        .navigationTitle("Let’s Hear It")
    }
}

struct PreviewSheet: View {
    @EnvironmentObject private var library: LibraryModel
    @Environment(\.dismiss) private var dismiss
    @State private var showingFullText = false

    private let sampleLimit = 6000

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let preview = library.extractionPreview {
                HStack(spacing: 12) {
                    Image(systemName: "doc.text.magnifyingglass")
                        .font(.title2)
                        .foregroundStyle(ListeningStyle.accent)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Review extracted text")
                            .font(.title2.weight(.semibold))
                        Text("\(BookTitle.truncated(preview.title))\(preview.author.isEmpty ? "" : " · \(preview.author)") · \(preview.format)")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                }

                ScrollView {
                    Text(showingFullText ? preview.text : String(preview.text.prefix(sampleLimit)))
                        .font(.system(size: 15, design: .serif))
                        .lineSpacing(4)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(20)
                }
                .background(ListeningStyle.canvas, in: RoundedRectangle(cornerRadius: 10))
                .overlay {
                    RoundedRectangle(cornerRadius: 10)
                        .strokeBorder(.primary.opacity(0.08), lineWidth: 0.5)
                }

                HStack(spacing: 10) {
                    Text("\(preview.text.split(whereSeparator: \.isWhitespace).count.formatted()) words")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    if preview.text.count > sampleLimit {
                        Button(showingFullText ? "Show Sample" : "Show Full Text") {
                            showingFullText.toggle()
                        }
                        .buttonStyle(.link)
                    }
                    Button("Cancel") {
                        library.cancelImportPreview()
                        dismiss()
                    }
                    .keyboardShortcut(.cancelAction)
                    Button("Add to Library") {
                        library.confirmImport()
                        dismiss()
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(ListeningStyle.accent)
                    .keyboardShortcut(.defaultAction)
                }
            }
        }
        .padding(22)
        .frame(width: 660, height: 520)
        .background(ListeningStyle.canvas)
        .onAppear { showingFullText = (library.extractionPreview?.text.count ?? 0) <= sampleLimit }
    }
}
