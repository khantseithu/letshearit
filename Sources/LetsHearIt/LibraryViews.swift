import AppKit
import SwiftUI

struct LibraryRow: View {
    let book: Book

    private var progress: Double {
        min(max(Double(book.progress) / Double(max(book.sentences.count, 1)), 0), 1)
    }

    var body: some View {
        HStack(spacing: 11) {
            BookCover(path: book.coverPath)
                .frame(width: 42, height: 58)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 4) {
                Text(BookTitle.truncated(book.title))
                    .font(.body.weight(.medium))
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                Text(book.author.isEmpty ? book.format : "\(book.author) · \(book.format)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                HStack(spacing: 7) {
                    ProgressView(value: progress)
                        .tint(ListeningStyle.accent)
                        .scaleEffect(y: 0.5)
                        .frame(height: 3)
                    Text("\(Int(progress * 100))%")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .fixedSize()
                }
            }
        }
        .padding(.vertical, 5)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(book.displayName), \(book.format), \(Int(progress * 100)) percent read")
        .help(book.displayName)
    }
}

private struct BookCover: View {
    let path: String?

    var body: some View {
        Group {
            if let path, let image = NSImage(contentsOfFile: path) {
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
            } else {
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 6)
                        .fill(ListeningStyle.accent.opacity(0.12))
                    Rectangle()
                        .fill(ListeningStyle.accent.opacity(0.42))
                        .frame(width: 4)
                    Image(systemName: "book.closed.fill")
                        .font(.system(size: 17, weight: .regular))
                        .foregroundStyle(ListeningStyle.accent)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .overlay {
            RoundedRectangle(cornerRadius: 6)
                .strokeBorder(.primary.opacity(0.08), lineWidth: 0.5)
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
        .background(ListeningStyle.canvas)
        .clipped()
        .navigationTitle("Let’s Hear It")
    }
}

struct SpeechStatusView: View {
    @EnvironmentObject private var library: LibraryModel
    @State private var showingSettings = false

    private var worker: LocalSpeechWorker { library.worker }
    private var isBusy: Bool {
        worker.isInstallingRuntime || worker.state == "Checking local voice model…" ||
        worker.state.hasPrefix("Downloading voice model") || worker.state.hasPrefix("Loading local voice")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 9) {
                Image(systemName: worker.isReady ? "waveform" : "waveform.badge.mic")
                    .foregroundStyle(worker.isReady ? ListeningStyle.accent : Color.secondary)
                    .frame(width: 17)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text("On-device narration")
                        .font(.caption.weight(.medium))
                    Text(statusDescription)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                Button { showingSettings.toggle() } label: {
                    Image(systemName: "ellipsis")
                        .frame(width: 22, height: 22)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .help("Narration and storage settings")
                .accessibilityLabel("Narration and storage settings")
                .popover(isPresented: $showingSettings, arrowEdge: .bottom) {
                    settingsPopover
                }
            }

            if let progress = worker.transferProgress, !worker.isReady {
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

            if !worker.isReady {
                HStack(spacing: 7) {
                    if !worker.isRuntimeInstalled {
                        Button("Set up speech") { worker.installRuntime() }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                    }
                    Button(worker.isModelInstalled ? "Load voice" : "Download voice") {
                        if worker.isModelInstalled { worker.loadModel() }
                        else { worker.downloadModel() }
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(ListeningStyle.accent)
                    .controlSize(.small)
                    .disabled(!worker.isRuntimeInstalled && !worker.isModelInstalled)
                }
                .disabled(isBusy)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var statusDescription: String {
        if worker.isReady { return "Ready · works offline" }
        switch worker.state {
        case "Runtime not installed": return "Set up the local engine to get started."
        case "Runtime installed · voice model not downloaded": return "Download a voice to listen offline."
        case "Voice model installed · ready to load": return "Your voice is installed and ready to load."
        case "Installing local speech runtime…": return "Setting up the local speech engine…"
        case "Downloading voice model…": return "Downloading the voice for offline use…"
        case "Checking local voice model…", "Runtime installed · checking local voice model…":
            return "Checking for an installed voice…"
        case "Loading local voice…", "Starting local voice…": return "Loading your local voice…"
        default: return worker.state
        }
    }

    private var settingsPopover: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Narration & Storage")
                .font(.headline)
            VStack(alignment: .leading, spacing: 5) {
                Picker("Voice model", selection: Binding(
                    get: { worker.selectedModel },
                    set: { library.changeSpeechModel($0) }
                )) {
                    ForEach(LocalSpeechModel.allCases, id: \.self) { model in
                        Text(model.label).tag(model)
                    }
                }
                .disabled(isBusy)
                Text("\(worker.selectedModel.label) · \(ByteCountFormatter.string(fromByteCount: worker.modelSizeBytes, countStyle: .file))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if worker.selectedModel == .chatterbox {
                    Text("Experimental. Faster playback may pause while audio is prepared.")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Text(worker.modelLocationLabel)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .textSelection(.enabled)
                    .help(worker.modelDestination)
            }
            Divider()
            VStack(alignment: .leading, spacing: 7) {
                Text("Audio cache · \(ByteCountFormatter.string(fromByteCount: library.cachedAudioBytes, countStyle: .file)) used")
                    .font(.caption.weight(.medium))
                Picker("Cache limit", selection: Binding(
                    get: { library.cacheLimitGB },
                    set: { library.setCacheLimit($0) }
                )) {
                    ForEach([1.0, 2.0, 5.0], id: \.self) { limit in
                        Text("\(Int(limit)) GB").tag(limit)
                    }
                }
                .pickerStyle(.segmented)
                Button("Clear Generated Audio", role: .destructive) {
                    library.clearAudioCache()
                }
                .disabled(library.cachedAudioBytes == 0)
            }
        }
        .padding(16)
        .frame(width: 280)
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
