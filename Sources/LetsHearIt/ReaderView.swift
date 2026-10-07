import SwiftUI

struct ReaderView: View {
    @EnvironmentObject private var library: LibraryModel
    @Environment(WindowUI.self) private var ui
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("readerFont") private var readerFont: ReaderFont = .serif
    @AppStorage("readerTextSize") private var textSize = ReaderDefaults.textSize
    @AppStorage("readerLineHeight") private var lineHeight = ReaderDefaults.lineHeight
    @AppStorage("readerTheme") private var theme: ReaderTheme = .auto
    @State private var hasManuallyScrolled = false
    @State private var returnToCurrentSentence = false
    let book: Book

    var body: some View {
        let sentences = book.sentences
        let chapterBySentence = book.chapterBySentence
        let marks = Set(library.bookmarks[book.id] ?? [])
        VStack(spacing: 0) {
            ReaderHeader(book: book)
            ScrollViewReader { proxy in
                ZStack(alignment: .bottom) {
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: textSize * 0.35) {
                            bookHeading
                            ForEach(Array(sentences.enumerated()), id: \.offset) { index, sentence in
                                let chapterIndex = chapterBySentence[index]
                                let isChapterTitle = chapterIndex.map {
                                    sentence.trimmingCharacters(in: .whitespacesAndNewlines)
                                        .localizedCaseInsensitiveCompare(book.chapters[$0].title) == .orderedSame
                                } ?? false
                                if let chapterIndex, !isChapterTitle {
                                    Text(book.chapters[chapterIndex].title)
                                        .font(.system(size: textSize + 4, weight: .semibold))
                                        .foregroundStyle(theme.text)
                                        .padding(.horizontal, 16)
                                        .padding(.top, chapterIndex == 0 ? 24 : 40)
                                        .padding(.bottom, 10)
                                        .accessibilityAddTraits(.isHeader)
                                }
                                SentenceRow(text: sentence, isCurrent: index == library.currentSentence,
                                            isChapterTitle: isChapterTitle, isBookmarked: marks.contains(index),
                                            font: readerFont, size: textSize, lineHeight: lineHeight,
                                            textColor: theme.text) {
                                    library.seek(to: index)
                                }
                                .padding(.top, isChapterTitle ? (chapterIndex == 0 ? 24 : 40) : 0)
                                .id(index)
                                .accessibilityValue(index == library.currentSentence ? "Current sentence" : "")
                            }
                        }
                        .frame(maxWidth: 640 + textSize * 4, alignment: .leading)
                        .padding(.horizontal, 32).padding(.top, 12).padding(.bottom, 170)
                        .frame(maxWidth: .infinity)
                    }
                    .scrollIndicators(.automatic)

                    VStack(spacing: 10) {
                        if returnToCurrentSentence, sentences.indices.contains(library.currentSentence) {
                            Button {
                                scrollToCurrent(using: proxy)
                                hasManuallyScrolled = false
                                returnToCurrentSentence = false
                            } label: {
                                Label("Back to listening", systemImage: "arrow.down.to.line")
                                    .font(.callout.weight(.medium))
                                    .padding(.horizontal, 14).padding(.vertical, 7)
                                    .background(.regularMaterial, in: Capsule())
                                    .overlay { Capsule().strokeBorder(.primary.opacity(0.08), lineWidth: 0.5) }
                                    .shadow(color: .black.opacity(0.08), radius: 6, y: 2)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Return to current sentence")
                            .accessibilityHint("Resumes following the text as it is read aloud.")
                        }
                        PlayerCard(book: book)
                    }
                    .padding(.horizontal, 16).padding(.bottom, 14)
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
        }
        .background(theme.canvas.ignoresSafeArea())
        .environment(\.colorScheme, theme.colorScheme ?? colorScheme)
        .navigationTitle(BookTitle.truncated(book.title))
    }

    @Environment(\.colorScheme) private var colorScheme

    private var bookHeading: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("\(book.format)  ·  \(book.chapters.count) \(book.format == "PDF" ? "pages" : "chapters")")
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
            Text(BookTitle.truncated(book.title))
                .font(.system(size: 30, weight: .bold, design: readerFont.design))
                .tracking(-0.5)
                .foregroundStyle(theme.text)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            if !book.author.isEmpty {
                Text(book.author).font(.title3).foregroundStyle(.secondary)
            }
            Rectangle().fill(.quaternary).frame(height: 1).padding(.top, 14)
        }
        .padding(.horizontal, 16).padding(.top, 20)
        .id(-1)
    }

    private func scrollToCurrent(using proxy: ScrollViewProxy) {
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.25)) {
            proxy.scrollTo(library.currentSentence, anchor: .center)
        }
    }
}

private struct ReaderHeader: View {
    @EnvironmentObject private var library: LibraryModel
    @Environment(WindowUI.self) private var ui
    let book: Book

    var body: some View {
        let count = book.sentences.count
        let position = min(library.currentSentence + 1, count)
        let fraction = count > 1 ? Double(min(library.currentSentence, count - 1)) / Double(count - 1) : 0
        HStack(spacing: 14) {
            if !ui.showsSidebar {
                SidebarToggle().padding(.trailing, 8)
            }
            BookCover(path: book.coverPath, cornerRadius: 4)
                .frame(width: 34, height: 46)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(BookTitle.truncated(book.title))
                    .font(.system(size: 14.5, weight: .semibold))
                    .lineLimit(1)
                if !book.author.isEmpty {
                    Text(book.author).font(.system(size: 12.5)).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            .help(book.displayName)
            .layoutPriority(1)
            Spacer(minLength: 16)
            VStack(spacing: 7) {
                HStack {
                    Text(library.isPreparing ? "Preparing audio…" : "\(position.formatted()) of \(count.formatted())")
                    Spacer()
                    Text("\(Int(fraction * 100))%")
                }
                .font(.system(size: 12).monospacedDigit())
                .foregroundStyle(.secondary)
                ProgressBar(value: fraction).frame(height: 3)
            }
            .frame(minWidth: 120, maxWidth: 210)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Sentence \(position) of \(count), \(Int(fraction * 100)) percent")
            if !ui.showsInspector {
                IconButton(symbol: "sidebar.right", label: "Show Inspector") { ui.showsInspector = true }
            }
        }
        .padding(.leading, ui.showsSidebar ? 28 : 12).padding(.trailing, 28)
        .padding(.top, ui.showsSidebar ? 14 : 22).padding(.bottom, 12)
        .frame(minHeight: 72)
    }
}

private struct ProgressBar: View {
    let value: Double

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(.primary.opacity(0.1))
                Capsule().fill(ListeningStyle.accent)
                    .frame(width: max(proxy.size.width * value, value > 0 ? 4 : 0))
            }
        }
    }
}

/// The floating now-playing card at the bottom of the reader.
private struct PlayerCard: View {
    @EnvironmentObject private var library: LibraryModel
    let book: Book

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 18) {
                nowPlaying.frame(minWidth: 230, maxWidth: 400)
                Spacer(minLength: 0)
                transport
                Spacer(minLength: 0)
                accessories
            }
            VStack(spacing: 12) {
                nowPlaying
                HStack {
                    transport
                    Spacer(minLength: 8)
                    accessories
                }
            }
        }
        .padding(.horizontal, 18).padding(.vertical, 14)
        .frame(maxWidth: 1000)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18))
        .overlay { RoundedRectangle(cornerRadius: 18).strokeBorder(.primary.opacity(0.07), lineWidth: 0.5) }
        .shadow(color: .black.opacity(0.1), radius: 18, y: 6)
    }

    private var nowPlaying: some View {
        HStack(spacing: 14) {
            BookCover(path: book.coverPath, cornerRadius: 4)
                .frame(width: 44, height: 58)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Menu {
                    ContentsMenuItems(book: book)
                } label: {
                    HStack(spacing: 5) {
                        Text(currentChapterTitle).font(.system(size: 13.5, weight: .semibold)).lineLimit(1)
                        Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold)).foregroundStyle(.secondary)
                    }
                }
                .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize(horizontal: false, vertical: true)
                .help(currentChapterTitle)
                .accessibilityLabel("\(book.contentsLabel), \(currentChapterTitle)")
                Text(book.author.isEmpty ? BookTitle.truncated(book.title) : "\(BookTitle.truncated(book.title)) · \(book.author)")
                    .font(.system(size: 11.5)).foregroundStyle(.secondary).lineLimit(1)
                ChapterScrubber(book: book).padding(.top, 4)
            }
        }
    }

    private var transport: some View { TransportControls(book: book) }

    private var accessories: some View {
        HStack(spacing: 8) {
            SpeedMenu()
            SleepTimerMenu()
            Menu { ContentsMenuItems(book: book) } label: {
                Image(systemName: "list.bullet").font(.system(size: 15)).frame(width: 32, height: 32)
            }
            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
            .help(book.contentsLabel).accessibilityLabel(book.contentsLabel)
            IconButton(symbol: library.isCurrentSentenceBookmarked ? "bookmark.fill" : "bookmark",
                       label: library.isCurrentSentenceBookmarked ? "Remove Bookmark" : "Add Bookmark",
                       isActive: library.isCurrentSentenceBookmarked) { library.toggleBookmark() }
        }
        .foregroundStyle(.primary.opacity(0.8))
    }

    private var currentChapterTitle: String {
        guard let index = book.chapterIndex(for: library.currentSentence), book.chapters.indices.contains(index) else {
            return book.contentsLabel
        }
        return book.chapters[index].title
    }
}

/// Previous, play/pause, and next sentence buttons.
struct TransportControls: View {
    @EnvironmentObject private var library: LibraryModel
    let book: Book
    var playSize: CGFloat = 54

    var body: some View {
        let count = book.sentences.count
        let active = library.isPreparing || library.player.isPlaying
        HStack(spacing: playSize * 0.4) {
            Button { library.seek(to: max(0, library.currentSentence - 1)) } label: {
                Image(systemName: "backward.end.fill").font(.system(size: 18)).frame(width: 30, height: 36)
            }
            .buttonStyle(.plain)
            .help("Previous sentence (⌘←)").accessibilityLabel("Previous sentence")
            .disabled(library.currentSentence == 0)
            Button { library.togglePlayback() } label: {
                ZStack {
                    Circle().fill(.primary.opacity(0.88))
                    if library.isPreparing {
                        ProgressView().controlSize(.small).colorInvert()
                    } else {
                        Image(systemName: library.player.isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: playSize * 0.39, weight: .semibold))
                            .offset(x: library.player.isPlaying ? 0 : 2)
                            .foregroundStyle(ListeningStyle.canvas)
                    }
                }
                .frame(width: playSize, height: playSize)
                .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .help(active ? "Pause (Space)" : "Play (Space)")
            .accessibilityLabel(active ? "Pause playback" : "Play playback")
            .disabled(count == 0)
            Button { library.seek(to: library.currentSentence + 1) } label: {
                Image(systemName: "forward.end.fill").font(.system(size: 18)).frame(width: 30, height: 36)
            }
            .buttonStyle(.plain)
            .help("Next sentence (⌘→)").accessibilityLabel("Next sentence")
            .disabled(library.currentSentence >= count - 1)
        }
        .foregroundStyle(.primary.opacity(0.85))
    }
}

/// Chapter-level progress with estimated listening times; drag to move within the chapter.
struct ChapterScrubber: View {
    @EnvironmentObject private var library: LibraryModel
    @State private var dragFraction: Double?
    let book: Book
    var inlineTimes = false

    var body: some View {
        let timing = chapterTiming
        let fraction = dragFraction ?? timing.fraction
        Group {
            if inlineTimes {
                HStack(spacing: 12) {
                    Text(ListeningTime.label(timing.total * fraction)).frame(minWidth: 34, alignment: .leading)
                    track(timing: timing, fraction: fraction)
                    Text("-" + ListeningTime.label(timing.total * (1 - fraction))).frame(minWidth: 40, alignment: .trailing)
                }
                .font(.system(size: 11).monospacedDigit())
                .foregroundStyle(.secondary)
            } else {
                VStack(spacing: 5) {
                    track(timing: timing, fraction: fraction)
                    HStack {
                        Text(ListeningTime.label(timing.total * fraction))
                        Spacer()
                        Text("-" + ListeningTime.label(timing.total * (1 - fraction)))
                    }
                    .font(.system(size: 11).monospacedDigit())
                    .foregroundStyle(.secondary)
                }
            }
        }
        .help("Times are estimated from the chapter’s word count.")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Chapter position")
        .accessibilityValue("\(Int(fraction * 100)) percent, about \(ListeningTime.label(timing.total * (1 - fraction))) left in chapter")
        .accessibilityAdjustableAction { direction in
            let step = 0.05
            seek(to: min(max(timing.fraction + (direction == .increment ? step : -step), 0), 1), in: timing.range)
        }
    }

    private func track(timing: (range: Range<Int>, fraction: Double, total: TimeInterval), fraction: Double) -> some View {
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule().fill(.primary.opacity(0.12)).frame(height: 4)
                    Capsule().fill(ListeningStyle.accent).frame(width: proxy.size.width * fraction, height: 4)
                    Circle().fill(ListeningStyle.accent)
                        .frame(width: 11, height: 11)
                        .shadow(color: .black.opacity(0.15), radius: 1.5, y: 0.5)
                        .offset(x: proxy.size.width * fraction - 5.5)
                }
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { dragFraction = min(max($0.location.x / max(proxy.size.width, 1), 0), 1) }
                        .onEnded { value in
                            let target = min(max(value.location.x / max(proxy.size.width, 1), 0), 1)
                            dragFraction = nil
                            seek(to: target, in: timing.range)
                        }
                )
            }
            .frame(height: 12)
    }

    private var chapterTiming: (range: Range<Int>, fraction: Double, total: TimeInterval) {
        let sentences = book.sentences
        guard !sentences.isEmpty, let chapter = book.chapterIndex(for: library.currentSentence) else {
            return (0..<0, 0, 0)
        }
        let range = book.chapterRange(chapter)
        var before = 0, total = 0
        for index in range {
            let words = sentences[index].split(whereSeparator: \.isWhitespace).count
            total += words
            if index < library.currentSentence { before += words }
        }
        let fraction = total > 0 ? Double(before) / Double(total) : 0
        return (range, fraction, ListeningTime.seconds(words: total, speed: library.speed))
    }

    private func seek(to fraction: Double, in range: Range<Int>) {
        guard !range.isEmpty else { return }
        let target = range.lowerBound + Int((Double(range.count - 1) * fraction).rounded())
        library.seek(to: target, play: library.player.isPlaying || library.isPreparing)
    }
}

struct SpeedMenu: View {
    @EnvironmentObject private var library: LibraryModel

    var body: some View {
        Menu {
            ForEach([0.75, 1.0, 1.25, 1.5, 1.75, 2.0], id: \.self) { value in
                Button { library.changeSpeed(Float(value)) } label: {
                    if abs(Double(library.speed) - value) < 0.01 {
                        Label(SpeedMenu.label(Float(value)), systemImage: "checkmark")
                    } else { Text(SpeedMenu.label(Float(value))) }
                }
            }
        } label: {
            Text(SpeedMenu.label(library.speed))
                .font(.system(size: 13, weight: .semibold, design: .rounded).monospacedDigit())
                .frame(minWidth: 36, minHeight: 32)
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
        .help("Playback speed")
        .accessibilityLabel("Playback speed, \(SpeedMenu.label(library.speed))")
    }

    static func label(_ speed: Float) -> String {
        "\(Double(speed).formatted(.number.precision(.fractionLength(0...2))))×"
    }
}

struct SleepTimerMenu: View {
    @EnvironmentObject private var library: LibraryModel

    var body: some View {
        Menu {
            Button("Off") { library.startSleepTimer(minutes: nil) }
            Divider()
            ForEach([15, 30, 60], id: \.self) { minutes in
                Button("\(minutes) minutes") { library.startSleepTimer(minutes: minutes) }
            }
        } label: {
            Group {
                if let minutes = library.sleepMinutes {
                    Label("\(minutes)m", systemImage: "timer").font(.system(size: 12).monospacedDigit())
                } else {
                    Image(systemName: "timer").font(.system(size: 16))
                }
            }
            .foregroundStyle(library.sleepMinutes == nil ? Color.primary.opacity(0.8) : ListeningStyle.accent)
            .frame(minWidth: 32, minHeight: 32)
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
        .help("Sleep timer")
        .accessibilityLabel(library.sleepMinutes.map { "Sleep timer, \($0) minutes" } ?? "Sleep timer, off")
    }
}

/// Chapter and bookmark items shared by every contents menu.
struct ContentsMenuItems: View {
    @EnvironmentObject private var library: LibraryModel
    let book: Book

    var body: some View {
        let starts = book.chapterStarts
        let selected = book.chapterIndex(for: library.currentSentence)
        let marks = library.bookmarks[book.id] ?? []
        Section(book.contentsLabel) {
            ForEach(book.chapters.indices, id: \.self) { index in
                Button { library.seek(to: starts[index]) } label: {
                    if index == selected { Label(book.chapters[index].title, systemImage: "checkmark") }
                    else { Text(book.chapters[index].title) }
                }
            }
        }
        if !marks.isEmpty {
            Section("Bookmarks") {
                ForEach(marks.filter { book.sentences.indices.contains($0) }, id: \.self) { index in
                    Button { library.seek(to: index) } label: {
                        Label(excerpt(book.sentences[index]), systemImage: "bookmark")
                    }
                }
            }
        }
    }

    private func excerpt(_ sentence: String) -> String {
        sentence.count > 60 ? String(sentence.prefix(59)) + "…" : sentence
    }
}

private struct SentenceRow: View {
    let text: String
    let isCurrent: Bool
    let isChapterTitle: Bool
    let isBookmarked: Bool
    let font: ReaderFont
    let size: Double
    let lineHeight: Double
    let textColor: Color
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Text(text)
                .font(isChapterTitle ? .system(size: size + 4, weight: .semibold) : .system(size: size, design: font.design))
                .lineSpacing(max(size * (lineHeight - 1.2), 0))
                .foregroundStyle(textColor.opacity(isCurrent ? 1 : 0.84))
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 16).padding(.vertical, size * 0.45)
                .background(isCurrent ? ListeningStyle.accent.opacity(0.13) : Color.primary.opacity(isHovered ? 0.035 : 0),
                            in: RoundedRectangle(cornerRadius: 10))
                .overlay(alignment: .topLeading) {
                    if isBookmarked {
                        Image(systemName: "bookmark.fill")
                            .font(.system(size: 10))
                            .foregroundStyle(ListeningStyle.accent)
                            .offset(x: -6, y: size * 0.55)
                            .accessibilityHidden(true)
                    }
                }
                .contentShape(RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .accessibilityAddTraits(isChapterTitle ? .isHeader : [])
        .accessibilityLabel(isBookmarked ? "Bookmarked. \(text)" : text)
        .accessibilityHint("Listen from this sentence.")
    }
}
