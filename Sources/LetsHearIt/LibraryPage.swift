import AppKit
import SwiftUI

/// The library home: continue listening, every book as a grid or list, and the mini player.
struct LibraryPage: View {
    @EnvironmentObject private var library: LibraryModel
    @Environment(WindowUI.self) private var ui
    @AppStorage("libraryLayout") private var layout = "grid"
    @FocusState private var searchFocused: Bool
    @Binding var showingImporter: Bool

    private var playlist: Playlist? { library.playlists.first { $0.id == ui.playlistID } }

    private var scopedBooks: [Book] {
        guard let playlist else { return library.books }
        return library.books.filter { playlist.bookIDs.contains($0.id) }
    }

    private var visibleBooks: [Book] {
        let query = ui.search.trimmingCharacters(in: .whitespacesAndNewlines)
        let books = scopedBooks.filter { book in
            let matchesFilter = switch ui.filter {
            case .all: true
            case .reading: book.isInProgress
            case .finished: book.isFinished
            case .favorites: library.isFavorite(book)
            }
            return matchesFilter && (query.isEmpty || book.title.localizedCaseInsensitiveContains(query)
                                     || book.author.localizedCaseInsensitiveContains(query))
        }
        return ui.sort.sorted(books)
    }

    private var continueListening: [Book] {
        let reading = scopedBooks.filter(\.isInProgress)
        let current = reading.filter { $0.id == library.selectedBookID }
        return Array((current + reading.filter { $0.id != library.selectedBookID }
            .sorted { $0.importedAt > $1.importedAt }).prefix(3))
    }

    var body: some View {
        if library.books.isEmpty && !library.isImporting {
            WelcomeView(showingImporter: $showingImporter)
                .overlay(alignment: .topLeading) { sidebarButton }
        } else {
            page
        }
    }

    @ViewBuilder private var sidebarButton: some View {
        if !ui.showsSidebar {
            SidebarToggle().padding(.leading, 12).padding(.top, 10)
        }
    }

    private var page: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 26) {
                    header
                    toolbar
                    if ui.filter == .all && ui.search.isEmpty && !continueListening.isEmpty {
                        continueSection
                    }
                    booksSection
                }
                .padding(.horizontal, 30)
                .padding(.top, ui.showsSidebar ? 34 : 58)
                .padding(.bottom, library.selectedBook == nil ? 30 : 110)
                .frame(maxWidth: 1240, alignment: .leading)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollIndicators(.automatic)
        }
        .overlay(alignment: .bottom) {
            if let book = library.selectedBook {
                MiniPlayer(book: book)
                    .padding(.horizontal, 16).padding(.bottom, 14)
            }
        }
        .overlay(alignment: .topLeading) { sidebarButton }
        .background(ListeningStyle.panel.ignoresSafeArea())
        .onAppear {
            if ui.wantsSearchFocus { ui.wantsSearchFocus = false; DispatchQueue.main.async { searchFocused = true } }
        }
        .background {
            Button("Search Books") { searchFocused = true }
                .keyboardShortcut("k", modifiers: .command)
                .opacity(0).frame(width: 0, height: 0).accessibilityHidden(true)
        }
    }

    // MARK: Header

    private var header: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 10) {
                    if let playlist {
                        Image(systemName: playlist.symbol)
                            .font(.system(size: 26, weight: .medium))
                            .foregroundStyle(.secondary)
                    }
                    Text(playlist?.name ?? "Library")
                        .font(.system(size: 38, weight: .bold))
                        .tracking(-0.8)
                        .lineLimit(1)
                        .accessibilityAddTraits(.isHeader)
                }
                Text(summary)
                    .font(.system(size: 16))
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 12)
            Button { showingImporter = true } label: {
                Label("Import", systemImage: "plus")
                    .font(.system(size: 14, weight: .medium))
                    .padding(.horizontal, 16).frame(height: 38)
                    .background(ListeningStyle.control, in: RoundedRectangle(cornerRadius: 10))
                    .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(.primary.opacity(0.08), lineWidth: 0.5) }
                    .shadow(color: .black.opacity(0.04), radius: 2, y: 1)
                    .contentShape(RoundedRectangle(cornerRadius: 10))
            }
            .buttonStyle(.plain)
            .disabled(library.isImporting)
            .help("Import an EPUB or PDF (⌘O)")
            layoutToggle
        }
    }

    private var summary: String {
        let books = scopedBooks
        var parts = ["\(books.count) \(books.count == 1 ? "book" : "books")"]
        let reading = books.filter(\.isInProgress).count
        let finished = books.filter(\.isFinished).count
        if reading > 0 { parts.append("\(reading) reading") }
        if finished > 0 { parts.append("\(finished) finished") }
        if library.isImporting { parts.append("importing…") }
        return parts.joined(separator: " · ")
    }

    private var layoutToggle: some View {
        HStack(spacing: 2) {
            ForEach([("grid", "square.grid.2x2", "Grid"), ("list", "list.bullet", "List")], id: \.0) { value, symbol, name in
                Button { layout = value } label: {
                    Image(systemName: symbol)
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(layout == value ? .primary : .secondary)
                        .frame(width: 40, height: 32)
                        .background {
                            if layout == value {
                                RoundedRectangle(cornerRadius: 8).fill(ListeningStyle.control)
                                    .shadow(color: .black.opacity(0.08), radius: 1.5, y: 0.5)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("\(name) view")
                .accessibilityLabel("\(name) view")
                .accessibilityAddTraits(layout == value ? [.isButton, .isSelected] : .isButton)
            }
        }
        .padding(3)
        .background(.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 11))
    }

    // MARK: Toolbar

    private var toolbar: some View {
        @Bindable var ui = ui
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 14) {
                searchField.frame(minWidth: 220, maxWidth: 540)
                Spacer(minLength: 0)
                filterChips
                sortMenu
            }
            VStack(alignment: .leading, spacing: 12) {
                searchField
                HStack {
                    filterChips
                    Spacer(minLength: 8)
                    sortMenu
                }
            }
        }
    }

    private var searchField: some View {
        @Bindable var ui = ui
        return HStack(spacing: 9) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary).accessibilityHidden(true)
            TextField("Search books…", text: $ui.search)
                .textFieldStyle(.plain)
                .focused($searchFocused)
                .onExitCommand { ui.search = ""; searchFocused = false }
            if ui.search.isEmpty {
                Text("⌘K").font(.system(size: 12)).foregroundStyle(.tertiary).accessibilityHidden(true)
            } else {
                Button { ui.search = "" } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear search")
            }
        }
        .font(.system(size: 14))
        .padding(.horizontal, 14)
        .frame(height: 40)
        .background(.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 11))
    }

    private var filterChips: some View {
        HStack(spacing: 6) {
            ForEach(LibraryFilter.allCases) { filter in
                let isSelected = ui.filter == filter
                Button { ui.filter = filter } label: {
                    Text(filter == .all ? "All" : filter.rawValue)
                        .font(.system(size: 13.5, weight: isSelected ? .medium : .regular))
                        .foregroundStyle(isSelected ? ListeningStyle.selection : .primary.opacity(0.7))
                        .padding(.horizontal, 15).frame(height: 36)
                        .background(isSelected ? AnyShapeStyle(ListeningStyle.selection.opacity(0.12)) : AnyShapeStyle(.primary.opacity(0.05)),
                                    in: RoundedRectangle(cornerRadius: 10))
                        .contentShape(RoundedRectangle(cornerRadius: 10))
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
            }
        }
        .fixedSize()
    }

    private var sortMenu: some View {
        @Bindable var ui = ui
        return Menu {
            Picker("Sort by", selection: $ui.sort) {
                ForEach(LibrarySort.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.inline)
        } label: {
            HStack(spacing: 8) {
                Text(ui.sort.rawValue)
                Image(systemName: "chevron.up.chevron.down").font(.system(size: 10, weight: .semibold))
            }
            .font(.system(size: 13.5))
            .padding(.horizontal, 14).frame(height: 36)
            .background(ListeningStyle.control, in: RoundedRectangle(cornerRadius: 10))
            .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(.primary.opacity(0.08), lineWidth: 0.5) }
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
        .accessibilityLabel("Sort by \(ui.sort.rawValue)")
    }

    // MARK: Sections

    private var continueSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            Button { ui.filter = .reading } label: {
                HStack(spacing: 6) {
                    Text("Continue Listening").font(.system(size: 21, weight: .bold))
                    Image(systemName: "chevron.right").font(.system(size: 13, weight: .bold)).foregroundStyle(.secondary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Continue Listening, show all books in progress")
            .accessibilityAddTraits(.isHeader)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 300), spacing: 16)], spacing: 16) {
                ForEach(continueListening) { book in
                    ContinueCard(book: book)
                }
            }
        }
    }

    @ViewBuilder private var booksSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(sectionTitle)
                .font(.system(size: 21, weight: .bold))
                .accessibilityAddTraits(.isHeader)
            if visibleBooks.isEmpty {
                emptyState
            } else if layout == "list" {
                VStack(spacing: 0) {
                    ForEach(Array(visibleBooks.enumerated()), id: \.element.id) { index, book in
                        if index > 0 { Divider().padding(.leading, 74) }
                        BookListRow(book: book)
                    }
                }
                .padding(.vertical, 4)
                .background(ListeningStyle.control, in: RoundedRectangle(cornerRadius: 14))
                .overlay { RoundedRectangle(cornerRadius: 14).strokeBorder(.primary.opacity(0.06), lineWidth: 0.5) }
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 178, maximum: 230), spacing: 16)], spacing: 16) {
                    ForEach(visibleBooks) { book in BookGridCard(book: book) }
                }
            }
        }
    }

    private var sectionTitle: String {
        if !ui.search.isEmpty { return "Results" }
        return ui.filter == .all ? "All Books" : ui.filter.rawValue
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            Image(systemName: library.books.isEmpty ? "books.vertical" : "magnifyingglass")
                .font(.system(size: 30, weight: .light))
                .foregroundStyle(.secondary)
            Text(emptyTitle).font(.headline)
            Text(emptyMessage)
                .font(.callout).foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            if library.books.isEmpty {
                Button { showingImporter = true } label: { Label("Import Book", systemImage: "plus") }
                    .buttonStyle(.borderedProminent).tint(ListeningStyle.accent).controlSize(.large)
                    .padding(.top, 4)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 50)
        .background(ListeningStyle.control.opacity(0.6), in: RoundedRectangle(cornerRadius: 14))
    }

    private var emptyTitle: String {
        if library.books.isEmpty { return "Your next good read starts here." }
        if !ui.search.isEmpty { return "No matches" }
        if playlist != nil && scopedBooks.isEmpty { return "This playlist is empty" }
        return "Nothing here yet"
    }

    private var emptyMessage: String {
        if library.books.isEmpty { return "Import an EPUB or text-based PDF, or drop one anywhere in this window." }
        if !ui.search.isEmpty { return "Try a different title or author." }
        if playlist != nil && scopedBooks.isEmpty { return "Use a book’s ••• menu to add it to this playlist." }
        switch ui.filter {
        case .favorites: return "Use a book’s ••• menu to add it to Favorites."
        case .finished: return "Books you finish will appear here."
        default: return "Books you start listening to will appear here."
        }
    }
}

// MARK: - Cards

/// Opens a book in the reader, selecting it first if needed.
@MainActor private func open(_ book: Book, library: LibraryModel, ui: WindowUI) {
    if book.id != library.selectedBookID { library.select(book) }
    ui.route = .nowPlaying
}

/// Selects a book and starts (or toggles) narration without leaving the library.
@MainActor private func play(_ book: Book, library: LibraryModel) {
    if book.id != library.selectedBookID { library.select(book) }
    library.togglePlayback()
}

private struct ContinueCard: View {
    @EnvironmentObject private var library: LibraryModel
    @Environment(WindowUI.self) private var ui
    @State private var isHovered = false
    let book: Book

    var body: some View {
        let isCurrent = book.id == library.selectedBookID
        let position = isCurrent ? library.currentSentence : book.progress
        let isPlaying = isCurrent && (library.player.isPlaying || library.isPreparing)
        HStack(alignment: .top, spacing: 18) {
            BookCover(path: book.coverPath, cornerRadius: 6)
                .frame(width: 108, height: 150)
                .overlay(alignment: .bottomLeading) {
                    CoverPlayButton(isPlaying: isPlaying) { play(book, library: library) }
                        .padding(10)
                }
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .top) {
                    Text(BookTitle.truncated(book.title))
                        .font(.system(size: 15, weight: .semibold))
                        .lineLimit(2)
                    Spacer(minLength: 6)
                    BookMenu(book: book)
                }
                Text(book.author.isEmpty ? book.format : book.author)
                    .font(.system(size: 13)).foregroundStyle(.secondary).lineLimit(1)
                Spacer(minLength: 12)
                HStack(spacing: 10) {
                    BookProgressBar(value: book.completion(at: position))
                    Text("\(Int(book.completion(at: position) * 100))%")
                        .font(.system(size: 12).monospacedDigit()).foregroundStyle(.secondary)
                }
                if let chapter = book.chapterLabel(at: position) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(chapter.number)
                        if chapter.title.caseInsensitiveCompare(chapter.number) != .orderedSame {
                            Text(chapter.title).lineLimit(1)
                        }
                    }
                    .font(.system(size: 12.5))
                    .foregroundStyle(.secondary)
                    .padding(.top, 10)
                }
            }
            .frame(maxHeight: .infinity)
        }
        .padding(14)
        .frame(height: 178)
        .cardStyle(isHovered: isHovered)
        .contentShape(RoundedRectangle(cornerRadius: 14))
        .onTapGesture { open(book, library: library, ui: ui) }
        .onHover { isHovered = $0 }
        .contextMenu { BookMenuItems(book: book) }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(book.displayName), \(Int(book.completion(at: position) * 100)) percent")
        .accessibilityAction(named: "Open") { open(book, library: library, ui: ui) }
    }
}

private struct BookGridCard: View {
    @EnvironmentObject private var library: LibraryModel
    @Environment(WindowUI.self) private var ui
    @State private var isHovered = false
    let book: Book

    var body: some View {
        let isCurrent = book.id == library.selectedBookID
        let position = isCurrent ? library.currentSentence : book.progress
        let completion = book.completion(at: position)
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top) {
                BookCover(path: book.coverPath, cornerRadius: 5)
                    .frame(width: 108, height: 144)
                    .overlay(alignment: .bottomLeading) {
                        if isHovered || (isCurrent && library.player.isPlaying) {
                            CoverPlayButton(isPlaying: isCurrent && (library.player.isPlaying || library.isPreparing)) {
                                play(book, library: library)
                            }
                            .padding(8)
                            .transition(.opacity)
                        }
                    }
                Spacer(minLength: 4)
                BookMenu(book: book)
            }
            Text(BookTitle.truncated(book.title))
                .font(.system(size: 14.5, weight: .semibold))
                .lineLimit(2, reservesSpace: true)
                .padding(.top, 14)
            Text(book.author.isEmpty ? book.format : book.author)
                .font(.system(size: 12.5)).foregroundStyle(.secondary).lineLimit(1)
                .padding(.top, 3)
            HStack(spacing: 10) {
                BookProgressBar(value: completion)
                Text("\(Int(completion * 100))%")
                    .font(.system(size: 12).monospacedDigit()).foregroundStyle(.secondary)
            }
            .padding(.top, 14)
            StatusPill(book: book, isPlaying: isCurrent && library.player.isPlaying)
                .padding(.top, 10)
        }
        .padding(16)
        .cardStyle(isHovered: isHovered)
        .contentShape(RoundedRectangle(cornerRadius: 14))
        .onTapGesture { open(book, library: library, ui: ui) }
        .onHover { hovering in withAnimation(.easeOut(duration: 0.12)) { isHovered = hovering } }
        .contextMenu { BookMenuItems(book: book) }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(book.displayName), \(Int(completion * 100)) percent")
        .accessibilityAction(named: "Open") { open(book, library: library, ui: ui) }
        .help(book.displayName)
    }
}

private struct BookListRow: View {
    @EnvironmentObject private var library: LibraryModel
    @Environment(WindowUI.self) private var ui
    @State private var isHovered = false
    let book: Book

    var body: some View {
        let isCurrent = book.id == library.selectedBookID
        let position = isCurrent ? library.currentSentence : book.progress
        let completion = book.completion(at: position)
        HStack(spacing: 14) {
            BookCover(path: book.coverPath, cornerRadius: 4)
                .frame(width: 44, height: 58)
                .overlay {
                    if isHovered {
                        CoverPlayButton(isPlaying: isCurrent && (library.player.isPlaying || library.isPreparing), size: 26) {
                            play(book, library: library)
                        }
                    }
                }
            VStack(alignment: .leading, spacing: 3) {
                Text(BookTitle.truncated(book.title)).font(.system(size: 14, weight: .semibold)).lineLimit(1)
                Text(book.author.isEmpty ? book.format : book.author)
                    .font(.system(size: 12.5)).foregroundStyle(.secondary).lineLimit(1)
            }
            .frame(minWidth: 140, maxWidth: .infinity, alignment: .leading)
            StatusPill(book: book, isPlaying: isCurrent && library.player.isPlaying)
                .frame(width: 110, alignment: .leading)
            HStack(spacing: 10) {
                BookProgressBar(value: completion)
                Text("\(Int(completion * 100))%")
                    .font(.system(size: 12).monospacedDigit()).foregroundStyle(.secondary)
                    .frame(width: 36, alignment: .trailing)
            }
            .frame(width: 170)
            BookMenu(book: book)
        }
        .padding(.horizontal, 14).padding(.vertical, 9)
        .background(.primary.opacity(isHovered ? 0.035 : 0))
        .contentShape(Rectangle())
        .onTapGesture { open(book, library: library, ui: ui) }
        .onHover { isHovered = $0 }
        .contextMenu { BookMenuItems(book: book) }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(book.displayName), \(Int(completion * 100)) percent")
        .accessibilityAction(named: "Open") { open(book, library: library, ui: ui) }
    }
}

private struct CoverPlayButton: View {
    let isPlaying: Bool
    var size: CGFloat = 32
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                .font(.system(size: size * 0.42, weight: .bold))
                .foregroundStyle(ListeningStyle.selection)
                .offset(x: isPlaying ? 0 : 1)
                .frame(width: size, height: size)
                .background(.white, in: Circle())
                .shadow(color: .black.opacity(0.22), radius: 4, y: 1)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(isPlaying ? "Pause" : "Play")
        .accessibilityLabel(isPlaying ? "Pause" : "Play")
    }
}

private struct BookProgressBar: View {
    let value: Double

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(.primary.opacity(0.1))
                Capsule().fill(ListeningStyle.accent)
                    .frame(width: max(proxy.size.width * value, value > 0 ? 5 : 0))
            }
        }
        .frame(height: 4)
        .accessibilityHidden(true)
    }
}

private struct StatusPill: View {
    let book: Book
    let isPlaying: Bool

    var body: some View {
        let (title, symbol, color): (String, String, Color) = switch (isPlaying, book.status) {
        case (true, _): ("Playing", "waveform", ListeningStyle.accent)
        case (_, .reading): ("Reading", "waveform", ListeningStyle.selection)
        case (_, .finished): ("Finished", "checkmark.circle", .green)
        case (_, .unread): ("Unread", "book.closed", .secondary)
        }
        Label(title, systemImage: symbol)
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(color)
            .padding(.horizontal, 10).frame(height: 26)
            .background(color.opacity(0.12), in: Capsule())
            .fixedSize()
    }
}

private struct BookMenu: View {
    let book: Book

    var body: some View {
        Menu { BookMenuItems(book: book) } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.secondary)
                .frame(width: 26, height: 22)
                .contentShape(Rectangle())
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
        .help("More")
        .accessibilityLabel("More options for \(book.title)")
    }
}

/// Actions shared by every book card and row menu.
struct BookMenuItems: View {
    @EnvironmentObject private var library: LibraryModel
    @Environment(WindowUI.self) private var ui
    let book: Book

    var body: some View {
        let isCurrent = book.id == library.selectedBookID
        Button("Open") { open(book, library: library, ui: ui) }
        Button(isCurrent && (library.player.isPlaying || library.isPreparing) ? "Pause" : "Play") {
            play(book, library: library)
        }
        Divider()
        Button(library.isFavorite(book) ? "Remove from Favorites" : "Add to Favorites") {
            library.toggleFavorite(book)
        }
        Menu("Add to Playlist") {
            ForEach(library.playlists) { playlist in
                Button { library.toggle(book, in: playlist.id) } label: {
                    if playlist.bookIDs.contains(book.id) { Label(playlist.name, systemImage: "checkmark") }
                    else { Text(playlist.name) }
                }
            }
            if !library.playlists.isEmpty { Divider() }
            Button("New Playlist…") {
                ui.editingPlaylist = Playlist(name: "", bookIDs: [book.id])
            }
        }
        Button("Show in Finder") {
            NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: book.sourcePath)])
        }
        Divider()
        Button("Delete Book…", role: .destructive) { ui.pendingDelete = book }
    }
}

private extension View {
    func cardStyle(isHovered: Bool) -> some View {
        background(ListeningStyle.control, in: RoundedRectangle(cornerRadius: 14))
            .overlay { RoundedRectangle(cornerRadius: 14).strokeBorder(.primary.opacity(isHovered ? 0.1 : 0.06), lineWidth: 0.5) }
            .shadow(color: .black.opacity(isHovered ? 0.08 : 0.035), radius: isHovered ? 10 : 4, y: isHovered ? 4 : 1)
    }
}

// MARK: - Mini player

/// The persistent now-playing bar shown at the bottom of the library.
private struct MiniPlayer: View {
    @EnvironmentObject private var library: LibraryModel
    @Environment(WindowUI.self) private var ui
    let book: Book

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 20) {
                info.frame(minWidth: 300, maxWidth: 460)
                Spacer(minLength: 0)
                TransportControls(book: book, playSize: 50)
                Spacer(minLength: 0)
                accessories(showsVolume: true)
            }
            HStack(spacing: 18) {
                info.frame(minWidth: 240, maxWidth: 420)
                Spacer(minLength: 0)
                TransportControls(book: book, playSize: 46)
                accessories(showsVolume: false)
            }
            HStack(spacing: 14) {
                info.frame(minWidth: 180)
                TransportControls(book: book, playSize: 42)
            }
        }
        .padding(.horizontal, 18).padding(.vertical, 12)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
        .overlay { RoundedRectangle(cornerRadius: 16).strokeBorder(.primary.opacity(0.07), lineWidth: 0.5) }
        .shadow(color: .black.opacity(0.1), radius: 16, y: 5)
    }

    private var info: some View {
        HStack(spacing: 14) {
            Button { ui.route = .nowPlaying } label: {
                BookCover(path: book.coverPath, cornerRadius: 4).frame(width: 40, height: 54)
            }
            .buttonStyle(.plain)
            .help("Open in reader")
            .accessibilityLabel("Open \(book.title) in reader")
            VStack(alignment: .leading, spacing: 3) {
                Button { ui.route = .nowPlaying } label: {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(BookTitle.truncated(book.title))
                            .font(.system(size: 13.5, weight: .semibold)).lineLimit(1)
                        Text(subtitle)
                            .font(.system(size: 11.5)).foregroundStyle(.secondary).lineLimit(1)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Open in reader")
                .accessibilityLabel("Now playing: \(book.displayName). Open in reader")
                ChapterScrubber(book: book, inlineTimes: true).padding(.top, 4)
            }
        }
    }

    private var subtitle: String {
        var parts: [String] = []
        if !book.author.isEmpty { parts.append(book.author) }
        if let chapter = book.chapterLabel(at: library.currentSentence) {
            parts.append(chapter.title.localizedCaseInsensitiveContains(chapter.number) ? chapter.title : "\(chapter.number): \(chapter.title)")
        }
        return parts.joined(separator: " · ")
    }

    private func accessories(showsVolume: Bool) -> some View {
        HStack(spacing: 8) {
            SpeedMenu()
            SleepTimerMenu()
            Menu { ContentsMenuItems(book: book) } label: {
                Image(systemName: "list.bullet").font(.system(size: 15)).frame(width: 32, height: 32)
            }
            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
            .help(book.contentsLabel).accessibilityLabel(book.contentsLabel)
            if showsVolume {
                HStack(spacing: 8) {
                    Image(systemName: volumeSymbol)
                        .font(.system(size: 15))
                        .frame(width: 24)
                        .accessibilityHidden(true)
                    Slider(value: Binding(get: { Double(library.player.volume) },
                                          set: { library.changeVolume(Float($0)) }), in: 0...1)
                        .controlSize(.small)
                        .frame(width: 110)
                        .accessibilityLabel("Volume")
                        .accessibilityValue("\(Int(library.player.volume * 100)) percent")
                }
                .padding(.leading, 6)
            }
        }
        .foregroundStyle(.primary.opacity(0.8))
    }

    private var volumeSymbol: String {
        switch library.player.volume {
        case 0: "speaker.slash"
        case ..<0.34: "speaker.wave.1"
        case ..<0.67: "speaker.wave.2"
        default: "speaker.wave.3"
        }
    }
}
