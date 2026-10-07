import SwiftUI

struct ReaderView: View {
    @EnvironmentObject private var library: LibraryModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hasManuallyScrolled = false
    @State private var returnToCurrentSentence = false
    @State private var showingVoice = false
    @State private var showingSpeed = false
    let book: Book

    var body: some View {
        let sentences = book.sentences
        let chapterBySentence = book.chapterBySentence
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ZStack(alignment: .bottom) {
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 6) {
                            bookHeading
                            ForEach(Array(sentences.enumerated()), id: \.offset) { index, sentence in
                                let chapterIndex = chapterBySentence[index]
                                let isChapterTitle = chapterIndex.map {
                                    sentence.trimmingCharacters(in: .whitespacesAndNewlines)
                                        .localizedCaseInsensitiveCompare(book.chapters[$0].title) == .orderedSame
                                } ?? false
                                if let chapterIndex, !isChapterTitle {
                                    Text(book.chapters[chapterIndex].title)
                                        .font(.system(size: 22, weight: .semibold))
                                        .padding(.horizontal, 14)
                                        .padding(.top, chapterIndex == 0 ? 28 : 42)
                                        .padding(.bottom, 12)
                                        .accessibilityAddTraits(.isHeader)
                                }
                                SentenceRow(text: sentence, isCurrent: index == library.currentSentence,
                                            isChapterTitle: isChapterTitle) {
                                    library.seek(to: index)
                                }
                                .padding(.top, isChapterTitle ? (chapterIndex == 0 ? 28 : 42) : 0)
                                .id(index)
                                .accessibilityValue(index == library.currentSentence ? "Current sentence" : "")
                            }
                        }
                        .frame(maxWidth: 680, alignment: .leading)
                        .padding(.horizontal, 28).padding(.top, 40).padding(.bottom, 64)
                        .frame(maxWidth: .infinity)
                    }
                    if returnToCurrentSentence, sentences.indices.contains(library.currentSentence) {
                        Button {
                            scrollToCurrent(using: proxy)
                            hasManuallyScrolled = false
                            returnToCurrentSentence = false
                        } label: {
                            Label("Back to listening", systemImage: "arrow.down.to.line")
                                .font(.callout.weight(.medium))
                                .padding(.horizontal, 6).padding(.vertical, 4)
                        }
                        .buttonStyle(.bordered)
                        .background(.regularMaterial, in: Capsule())
                        .clipShape(Capsule())
                        .padding(.bottom, 16)
                        .accessibilityLabel("Return to current sentence")
                        .accessibilityHint("Resumes following the text as it is read aloud.")
                    }
                }
                .onChange(of: library.currentSentence) { _, index in
                    guard sentences.indices.contains(index) else { return }
                    if hasManuallyScrolled {
                        returnToCurrentSentence = true
                        return
                    }
                    returnToCurrentSentence = false
                    scrollToCurrent(using: proxy)
                }
                .onScrollPhaseChange { _, phase in
                    if phase == .tracking || phase == .interacting || phase == .decelerating {
                        hasManuallyScrolled = true
                        returnToCurrentSentence = sentences.indices.contains(library.currentSentence)
                    }
                }
                .onAppear {
                    guard library.currentSentence > 0, sentences.indices.contains(library.currentSentence) else { return }
                    DispatchQueue.main.async { proxy.scrollTo(library.currentSentence, anchor: .center) }
                }
                .onChange(of: book.id) { _, _ in
                    hasManuallyScrolled = false
                    returnToCurrentSentence = false
                    DispatchQueue.main.async {
                        proxy.scrollTo(library.currentSentence > 0 ? library.currentSentence : -1, anchor: .top)
                    }
                }
            }
            playerBar(sentenceCount: sentences.count)
        }
        .background(ListeningStyle.canvas)
        .navigationTitle(BookTitle.truncated(book.title))
    }

    private var bookHeading: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("\(book.format)  ·  \(book.chapters.count) \(book.format == "PDF" ? "pages" : "chapters")")
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
            Text(BookTitle.truncated(book.title))
                .font(.system(size: 32, weight: .bold))
                .tracking(-0.6)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            if !book.author.isEmpty {
                Text(book.author).font(.title3).foregroundStyle(.secondary)
            }
            Rectangle().fill(.quaternary).frame(height: 1).padding(.top, 16)
        }
        .padding(.horizontal, 14)
        .id(-1)
    }

    private func scrollToCurrent(using proxy: ScrollViewProxy) {
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.25)) {
            proxy.scrollTo(library.currentSentence, anchor: .center)
        }
    }

    private func playerBar(sentenceCount: Int) -> some View {
        VStack(spacing: 0) {
            ProgressView(value: Double(min(library.currentSentence, sentenceCount)), total: Double(max(sentenceCount, 1)))
                .progressViewStyle(.linear)
                .tint(ListeningStyle.accent)
                .scaleEffect(y: 0.5)
                .frame(height: 3)
                .accessibilityLabel("Book progress")
            VStack(spacing: 14) {
                HStack(spacing: 16) {
                    chapterMenu
                    Spacer(minLength: 0)
                    Text(library.isPreparing ? "Preparing audio…" : "\(min(library.currentSentence + 1, sentenceCount).formatted()) of \(sentenceCount.formatted())")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .fixedSize()
                        .accessibilityLabel(library.isPreparing ? "Preparing audio" : "Sentence \(min(library.currentSentence + 1, sentenceCount)) of \(sentenceCount)")
                }
                HStack(spacing: 16) {
                    playbackButtons(sentenceCount: sentenceCount)
                    Spacer(minLength: 8)
                    Button { showingVoice.toggle() } label: {
                        Image(systemName: "waveform")
                            .font(.system(size: 17))
                            .frame(width: 32, height: 32)
                    }
                    .buttonStyle(.borderless)
                    .help("Narration voice")
                    .accessibilityLabel("Narration voice")
                    .popover(isPresented: $showingVoice, arrowEdge: .top) { voiceOptions }

                    Button { showingSpeed.toggle() } label: {
                        Text(speedLabel).font(.system(size: 13, weight: .semibold, design: .rounded))
                            .monospacedDigit().frame(width: 44, height: 32)
                    }
                    .buttonStyle(.borderless)
                    .help("Playback speed")
                    .accessibilityLabel("Playback speed, \(speedLabel)")
                    .popover(isPresented: $showingSpeed, arrowEdge: .top) { speedOptions }
                    sleepTimerMenu
                }
            }
            .padding(.horizontal, 24).padding(.top, 13).padding(.bottom, 18)
        }
        .background(.bar)
    }

    private func playbackButtons(sentenceCount: Int) -> some View {
        HStack(spacing: 17) {
            Button { library.seek(to: max(0, library.currentSentence - 1)) } label: {
                Image(systemName: "backward.end.fill").font(.system(size: 16)).frame(width: 28, height: 36)
            }
            .buttonStyle(.borderless)
            .help("Previous sentence (⌘←)").accessibilityLabel("Previous sentence")
            .disabled(library.currentSentence == 0)
            Button { library.togglePlayback() } label: {
                ZStack {
                    Circle().fill(.primary)
                    if library.isPreparing {
                        ProgressView().controlSize(.small).colorInvert()
                    } else {
                        Image(systemName: library.player.isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 19, weight: .semibold))
                            .offset(x: library.player.isPlaying ? 0 : 1)
                            .foregroundStyle(ListeningStyle.canvas)
                    }
                }
                .frame(width: 46, height: 46)
                .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .help(library.isPreparing || library.player.isPlaying ? "Pause (Space)" : "Play (Space)")
            .accessibilityLabel(library.isPreparing || library.player.isPlaying ? "Pause playback" : "Play playback")
            .disabled(sentenceCount == 0)
            Button { library.seek(to: library.currentSentence + 1) } label: {
                Image(systemName: "forward.end.fill").font(.system(size: 16)).frame(width: 28, height: 36)
            }
            .buttonStyle(.borderless)
            .help("Next sentence (⌘→)").accessibilityLabel("Next sentence")
            .disabled(library.currentSentence >= sentenceCount - 1)
        }
        .foregroundStyle(.primary)
    }

    private var chapterMenu: some View {
        let starts = book.chapterStarts
        let selectedChapter = currentChapterIndex
        return Menu {
            ForEach(book.chapters.indices, id: \.self) { chapterIndex in
                let chapter = book.chapters[chapterIndex]
                Button { library.seek(to: starts[chapterIndex]) } label: {
                    if chapterIndex == selectedChapter {
                        Label(chapter.title, systemImage: "checkmark")
                    } else { Text(chapter.title) }
                }
            }
        } label: {
            Label(currentChapterTitle, systemImage: "list.bullet")
                .font(.callout.weight(.medium)).lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .menuStyle(.borderlessButton)
        .help(currentChapterTitle)
        .accessibilityLabel("\(book.format == "PDF" ? "Pages" : "Chapters"), \(currentChapterTitle)")
    }

    private var voiceOptions: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Narration voice").font(.headline)
            Picker("Model", selection: Binding(
                get: { library.worker.selectedModel },
                set: { library.changeSpeechModel($0) }
            )) {
                ForEach(LocalSpeechModel.allCases, id: \.self) { model in
                    Text(model.label).tag(model)
                }
            }
            .disabled(library.worker.isInstallingRuntime || library.worker.transferProgress != nil || library.worker.state.hasPrefix("Loading"))
            Picker("Voice", selection: Binding(get: { book.voice }, set: { library.changeVoice($0) })) {
                ForEach(library.voices, id: \.self) { Text(voiceLabel($0)).tag($0) }
            }
            .labelsHidden().disabled(!library.worker.isReady)
            Button { library.previewVoice(book.voice) } label: {
                Label("Preview voice", systemImage: "speaker.wave.2")
            }
            .disabled(!library.worker.isReady)
            Text(library.worker.isReady ? "Narration is generated on your Mac." : "Load your voice from the library sidebar to start listening.")
                .font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if library.worker.selectedModel == .chatterbox {
                Text("Experimental. Faster playback may pause while audio is prepared.")
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(20).frame(width: 280)
    }

    private var speedOptions: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("Playback speed").font(.headline)
                Spacer()
                Text(speedLabel).monospacedDigit().foregroundStyle(.secondary)
            }
            Slider(value: Binding(get: { Double(library.speed) }, set: { library.changeSpeed(Float($0)) }),
                   in: 0.75...2.0, step: 0.05)
                .accessibilityLabel("Playback speed").accessibilityValue(speedLabel)
            HStack {
                Text("0.75×")
                Spacer()
                Button("Reset to 1×") { library.changeSpeed(1) }.buttonStyle(.link)
                Spacer()
                Text("2×")
            }
            .font(.caption).foregroundStyle(.secondary)
        }
        .padding(20).frame(width: 280)
    }

    private var sleepTimerMenu: some View {
        Menu {
            Button("Off") { library.startSleepTimer(minutes: nil) }
            Divider()
            ForEach([15, 30, 60], id: \.self) { minutes in
                Button("\(minutes) minutes") { library.startSleepTimer(minutes: minutes) }
            }
        } label: {
            Group {
                if let minutes = library.sleepMinutes {
                    Label("\(minutes)m", systemImage: "moon.fill").font(.caption.monospacedDigit())
                } else {
                    Label("Sleep timer", systemImage: "moon").labelStyle(.iconOnly)
                }
            }
            .foregroundStyle(library.sleepMinutes == nil ? Color.primary : ListeningStyle.accent)
            .frame(minWidth: 24, minHeight: 32)
        }
        .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
        .help("Sleep timer")
        .accessibilityLabel(library.sleepMinutes.map { "Sleep timer, \($0) minutes" } ?? "Sleep timer, off")
    }

    private var speedLabel: String {
        "\(Double(library.speed).formatted(.number.precision(.fractionLength(0...2))))×"
    }

    private var currentChapterIndex: Int? {
        book.chapterStarts.lastIndex(where: { $0 <= library.currentSentence })
    }

    private var currentChapterTitle: String {
        guard let index = currentChapterIndex, book.chapters.indices.contains(index) else { return "Contents" }
        return book.chapters[index].title
    }

    private func voiceLabel(_ voice: String) -> String {
        switch voice {
        case "af_heart": "Heart · American"
        case "af_bella": "Bella · American"
        case "af_nicole": "Nicole · American"
        case "am_adam": "Adam · American"
        case "bf_emma": "Emma · British"
        case "chatterbox_default": "Chatterbox · Default"
        default: "George · British"
        }
    }
}

private struct SentenceRow: View {
    let text: String
    let isCurrent: Bool
    let isChapterTitle: Bool
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Text(text)
                .font(isChapterTitle ? .system(size: 22, weight: .semibold) : .system(size: 20, design: .serif))
                .lineSpacing(7)
                .foregroundStyle(Color.primary.opacity(isCurrent ? 1 : 0.82))
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 14).padding(.vertical, 9)
                .background(isCurrent ? ListeningStyle.accent.opacity(0.12) : Color.primary.opacity(isHovered ? 0.035 : 0),
                            in: RoundedRectangle(cornerRadius: 9))
                .contentShape(RoundedRectangle(cornerRadius: 9))
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .accessibilityAddTraits(isChapterTitle ? .isHeader : [])
        .accessibilityHint("Listen from this sentence.")
    }
}
