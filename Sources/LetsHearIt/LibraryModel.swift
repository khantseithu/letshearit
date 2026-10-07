import AppKit
import CryptoKit
import Combine
import Darwin
import Foundation
import SwiftUI

@MainActor
final class LibraryModel: ObservableObject {
    @Published private(set) var books: [Book] = []
    @Published var selectedBookID: UUID?
    @Published private(set) var currentSentence = 0
    @Published private(set) var isPreparing = false
    @Published private(set) var isImporting = false
    @Published private(set) var cachedAudioBytes: Int64 = 0
    @Published var speed: Float = PlaybackSpeed.restore()
    @Published var errorMessage: String?
    @Published var extractionPreview: ImportedBook?
    @Published var sleepMinutes: Int?
    @Published var cacheLimitGB: Double = UserDefaults.standard.object(forKey: "audioCacheLimitGB") as? Double ?? 2
    @Published private(set) var favoriteIDs: Set<UUID> = Set(
        (UserDefaults.standard.stringArray(forKey: "favoriteBookIDs") ?? []).compactMap(UUID.init(uuidString:))
    )
    @Published private(set) var playlists: [Playlist] = {
        // Seed starter playlists only on first launch so deleted ones stay deleted.
        guard let data = UserDefaults.standard.data(forKey: "playlists") else { return Playlist.defaults }
        return (try? JSONDecoder().decode([Playlist].self, from: data)) ?? []
    }()
    @Published private(set) var bookmarks: [UUID: [Int]] = {
        guard let data = UserDefaults.standard.data(forKey: "bookmarks"),
              let saved = try? JSONDecoder().decode([String: [Int]].self, from: data) else { return [:] }
        return Dictionary(uniqueKeysWithValues: saved.compactMap { key, value in UUID(uuidString: key).map { ($0, value) } })
    }()

    let worker = LocalSpeechWorker()
    let player = SpeechPlayer()
    var voices: [String] { worker.selectedModel.voices }
    private let store: LibraryStore?
    private var observations = Set<AnyCancellable>()
    private var wantsPlayback = false
    private var sleepTask: Task<Void, Never>?
    private var resumeAfterPreview = false
    private var activePreviewID: String?
    private var requestedID: String?
    private var outstanding = Set<String>()
    private var requestLocations: [String: (UUID, Int)] = [:]
    private var importTask: Task<Void, Never>?
    private var cacheRefreshID = UUID()
    private var cacheRefreshTask: Task<Void, Never>?
    private var coverRefreshTask: Task<Void, Never>?

    var selectedBook: Book? { books.first { $0.id == selectedBookID } }
    var sentenceCount: Int { selectedBook?.sentences.count ?? 0 }

    init() {
        let initialization: (LibraryStore?, [Book], String?) = {
            do {
                let supportDirectory = ProcessInfo.processInfo.environment["LETSHEARIT_SUPPORT"]
                    .map { URL(fileURLWithPath: $0, isDirectory: true) }
                let value = try LibraryStore(supportDirectory: supportDirectory)
                return (value, try value.allBooks(), nil)
            } catch { return (nil, [], error.localizedDescription) }
        }()
        store = initialization.0
        books = initialization.1
        errorMessage = initialization.2
        refreshCacheUsage()
        let savedID = UserDefaults.standard.string(forKey: "selectedBookID").flatMap(UUID.init(uuidString:))
        if let selected = initialization.1.first(where: { $0.id == savedID }) ?? initialization.1.first {
            selectedBookID = selected.id
            currentSentence = selected.progress
        }
        worker.onEvent = { [weak self] event in self?.receive(event) }
        worker.objectWillChange
            .sink { [weak self] in self?.objectWillChange.send() }
            .store(in: &observations)
        player.objectWillChange
            .sink { [weak self] in self?.objectWillChange.send() }
            .store(in: &observations)
        if UserDefaults.standard.object(forKey: "playbackVolume") != nil {
            player.setVolume(UserDefaults.standard.float(forKey: "playbackVolume"))
        }
        if UserDefaults.standard.object(forKey: "playlists") == nil { persistPlaylists() }
        player.onOutputConfigurationChange = { [weak self] in self?.pauseAfterOutputChange() }
        NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.willSleepNotification)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.pauseForSleep() }
            .store(in: &observations)
        if let book = selectedBook { worker.selectModel(.forVoice(book.voice)) }
        worker.checkModel()
        restoreMissingCovers()
    }

    private func restoreMissingCovers() {
        guard let store else { return }
        let missing = books.filter { book in
            book.coverPath.map { !FileManager.default.fileExists(atPath: $0) } ?? true
        }
        coverRefreshTask = Task { [weak self] in
            for book in missing {
                guard !Task.isCancelled else { return }
                let source = URL(fileURLWithPath: book.sourcePath)
                let data = await Task.detached(priority: .utility) {
                    try? BookImporter.parse(source).coverData
                }.value
                guard !Task.isCancelled, let self, let data, NSImage(data: data) != nil,
                      var current = self.books.first(where: { $0.id == book.id }) else { continue }
                do {
                    let cover = try store.saveCover(data, for: book.id)
                    try store.updateCoverPath(cover.path, for: book.id)
                    current.coverPath = cover.path
                    self.replace(current)
                } catch {
                    // A missing thumbnail must not prevent reading the saved book.
                }
            }
        }
    }

    func importBook(_ url: URL) {
        guard !isImporting else { return }
        guard let store else { errorMessage = StoreError.openDatabase.localizedDescription; return }
        let access = url.startAccessingSecurityScopedResource()
        let booksDirectory = store.booksDirectory
        isImporting = true
        importTask = Task { [weak self] in
            do {
                let imported = try await Task.detached(priority: .userInitiated) {
                    defer { if access { url.stopAccessingSecurityScopedResource() } }
                    let parsed = try BookImporter.parse(url)
                    let copied = try BookImporter.copyIntoLibrary(url, booksDirectory: booksDirectory)
                    return (parsed, copied)
                }.value
                self?.extractionPreview = imported.0
                self?.pendingImportURL = imported.1
            } catch {
                self?.errorMessage = self?.localizedMessage(for: error)
            }
            self?.isImporting = false
            self?.importTask = nil
        }
    }

    private var pendingImportURL: URL?

    func cancelImportPreview() {
        if let pendingImportURL, !books.contains(where: { $0.sourcePath == pendingImportURL.path }) {
            try? FileManager.default.removeItem(at: pendingImportURL)
        }
        pendingImportURL = nil
        extractionPreview = nil
    }

    func confirmImport() {
        guard let parsed = extractionPreview, let sourceURL = pendingImportURL else { return }
        do {
            let copied = sourceURL
            if let existing = books.first(where: { $0.sourcePath == copied.path }) {
                selectedBookID = existing.id
                UserDefaults.standard.set(existing.id.uuidString, forKey: "selectedBookID")
            } else {
                guard let store else { throw StoreError.openDatabase }
                let id = UUID()
                var coverURL: URL?
                if let data = parsed.coverData, NSImage(data: data) != nil {
                    coverURL = try store.saveCover(data, for: id)
                }
                let book = Book(id: id, title: parsed.title, author: parsed.author, format: parsed.format,
                                sourcePath: copied.path, importedAt: Date(), chapters: parsed.chapters,
                                voice: "af_heart", progress: 0, coverPath: coverURL?.path)
                do { try store.insert(book) }
                catch {
                    if let coverURL { try? FileManager.default.removeItem(at: coverURL) }
                    throw error
                }
                books.insert(book, at: 0)
                selectedBookID = book.id
                UserDefaults.standard.set(book.id.uuidString, forKey: "selectedBookID")
            }
            currentSentence = selectedBook?.progress ?? 0
            if let book = selectedBook { stopWorkerIfChangingModel(for: book.voice) }
            extractionPreview = nil
            pendingImportURL = nil
        } catch { errorMessage = localizedMessage(for: error) }
    }

    func select(_ book: Book) {
        pause()
        cancelObsoleteRequests(keeping: [])
        selectedBookID = book.id
        currentSentence = book.progress
        stopWorkerIfChangingModel(for: book.voice)
        UserDefaults.standard.set(book.id.uuidString, forKey: "selectedBookID")
    }

    func togglePlayback() {
        invalidatePreview()
        if player.isPlaying || wantsPlayback { pause() }
        else {
            if currentSentence >= sentenceCount { currentSentence = 0 }
            wantsPlayback = true
            playCurrentSentence()
        }
    }

    func pause() {
        invalidatePreview()
        wantsPlayback = false
        stopPlayerAndDiscardPreview()
        isPreparing = false
        persistProgress()
    }

    func seek(to index: Int, play: Bool = true) {
        invalidatePreview()
        guard let book = selectedBook else { return }
        currentSentence = min(max(index, 0), max(0, book.sentences.count - 1))
        let keeping = book.sentences.indices.contains(currentSentence)
            ? [cacheKey(book.sentences[currentSentence], voice: book.voice)] : []
        cancelObsoleteRequests(keeping: Set(keeping))
        wantsPlayback = play
        requestedID = nil
        stopPlayerAndDiscardPreview()
        persistProgress()
        if play { playCurrentSentence() }
    }

    func changeVoice(_ voice: String) {
        guard var book = selectedBook, LocalSpeechModel.allCases.contains(where: { $0.voices.contains(voice) }) else { return }
        stopPlayerAndDiscardPreview()
        invalidatePreview()
        cancelObsoleteRequests(keeping: [])
        stopWorkerIfChangingModel(for: voice)
        book.voice = voice
        replace(book)
        try? store?.update(book)
        if wantsPlayback { player.stop(); playCurrentSentence() }
    }

    func changeSpeechModel(_ model: LocalSpeechModel) {
        guard worker.selectedModel != model else { return }
        if selectedBook != nil {
            changeVoice(model.voices[0])
        } else {
            pause()
            stopWorker()
            worker.selectModel(model)
        }
    }

    private func stopWorkerIfChangingModel(for voice: String) {
        let model = LocalSpeechModel.forVoice(voice)
        guard worker.selectedModel != model else { return }
        pause()
        stopWorker()
        worker.selectModel(model)
    }

    func changeSpeed(_ value: Float) {
        let bounded = PlaybackSpeed.clamp(value)
        speed = bounded
        UserDefaults.standard.set(Double(bounded), forKey: "playbackSpeed")
        player.setRate(bounded)
    }

    func previewVoice(_ voice: String) {
        guard voices.contains(voice), let store else { return }
        let shouldResume = wantsPlayback || player.isPlaying
        pause()
        resumeAfterPreview = shouldResume
        let directory = store.audioDirectory.appending(path: "Previews", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let id = "preview-\(UUID().uuidString)"
        activePreviewID = id
        worker.generate(id: id, text: "A quiet place to begin a good story.",
                        voice: voice, outputDirectory: directory)
    }

    func setCacheLimit(_ gb: Double) {
        cacheLimitGB = gb
        UserDefaults.standard.set(gb, forKey: "audioCacheLimitGB")
        evictCache(protecting: [])
    }

    func clearAudioCache() {
        guard let store else { return }
        pause()
        stopWorker()
        store.clearAudioCache()
        refreshCacheUsage()
    }

    func startSleepTimer(minutes: Int?) {
        sleepTask?.cancel()
        sleepMinutes = minutes
        guard let minutes else { return }
        sleepTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(minutes * 60))
            guard !Task.isCancelled else { return }
            self?.pause()
            self?.stopWorker()
            self?.sleepMinutes = nil
        }
    }

    func changeVolume(_ value: Float) {
        player.setVolume(value)
        UserDefaults.standard.set(player.volume, forKey: "playbackVolume")
    }

    /// Inserts a new playlist or replaces the stored one with the same id.
    func savePlaylist(_ playlist: Playlist) {
        var playlist = playlist
        playlist.name = playlist.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !playlist.name.isEmpty else { return }
        if let index = playlists.firstIndex(where: { $0.id == playlist.id }) { playlists[index] = playlist }
        else { playlists.append(playlist) }
        persistPlaylists()
    }

    func deletePlaylist(_ id: UUID) {
        playlists.removeAll { $0.id == id }
        persistPlaylists()
    }

    func toggle(_ book: Book, in playlistID: UUID) {
        guard let index = playlists.firstIndex(where: { $0.id == playlistID }) else { return }
        if let position = playlists[index].bookIDs.firstIndex(of: book.id) {
            playlists[index].bookIDs.remove(at: position)
        } else {
            playlists[index].bookIDs.append(book.id)
        }
        persistPlaylists()
    }

    private func persistPlaylists() {
        UserDefaults.standard.set(try? JSONEncoder().encode(playlists), forKey: "playlists")
    }

    func isFavorite(_ book: Book) -> Bool { favoriteIDs.contains(book.id) }

    func toggleFavorite(_ book: Book) {
        if favoriteIDs.remove(book.id) == nil { favoriteIDs.insert(book.id) }
        UserDefaults.standard.set(favoriteIDs.map(\.uuidString), forKey: "favoriteBookIDs")
    }

    var isCurrentSentenceBookmarked: Bool {
        guard let id = selectedBookID else { return false }
        return bookmarks[id]?.contains(currentSentence) == true
    }

    func toggleBookmark() {
        guard let book = selectedBook, book.sentences.indices.contains(currentSentence) else { return }
        var marks = bookmarks[book.id] ?? []
        if let index = marks.firstIndex(of: currentSentence) { marks.remove(at: index) }
        else { marks.append(currentSentence); marks.sort() }
        bookmarks[book.id] = marks.isEmpty ? nil : marks
        persistBookmarks()
    }

    private func persistBookmarks() {
        let saved = Dictionary(uniqueKeysWithValues: bookmarks.map { ($0.key.uuidString, $0.value) })
        UserDefaults.standard.set(try? JSONEncoder().encode(saved), forKey: "bookmarks")
    }

    func delete(_ book: Book) {
        do {
            if book.id == selectedBookID { pause(); selectedBookID = nil }
            cancelObsoleteRequests(keeping: [])
            try store?.remove(book)
            books.removeAll { $0.id == book.id }
            if favoriteIDs.contains(book.id) { toggleFavorite(book) }
            if bookmarks.removeValue(forKey: book.id) != nil { persistBookmarks() }
            if playlists.contains(where: { $0.bookIDs.contains(book.id) }) {
                for index in playlists.indices { playlists[index].bookIDs.removeAll { $0 == book.id } }
                persistPlaylists()
            }
            if selectedBookID == nil, let first = books.first { select(first) }
        } catch { errorMessage = error.localizedDescription }
    }

    func quit() {
        coverRefreshTask?.cancel()
        pause()
        stopWorker()
    }

    private func stopWorker() {
        worker.stop()
        outstanding.removeAll()
        requestLocations.removeAll()
        requestedID = nil
        isPreparing = false
    }

    private func cancelObsoleteRequests(keeping ids: Set<String>) {
        for id in Array(outstanding) where !ids.contains(id) {
            worker.cancel(id: id)
            outstanding.remove(id)
            requestLocations.removeValue(forKey: id)
        }
        if let requestedID, !ids.contains(requestedID) { self.requestedID = nil }
    }

    private func playCurrentSentence() {
        guard let book = selectedBook, book.sentences.indices.contains(currentSentence) else {
            wantsPlayback = false
            isPreparing = false
            return
        }
        let sentence = book.sentences[currentSentence]
        let key = cacheKey(sentence, voice: book.voice)
        guard let store else { errorMessage = StoreError.openDatabase.localizedDescription; return }
        let directory = store.audioDirectory.appending(path: book.id.uuidString, directoryHint: .isDirectory)
        let audio = directory.appending(path: "\(key).wav")
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        if FileManager.default.fileExists(atPath: audio.path) { playFile(audio); return }
        if !player.isPlaying { isPreparing = true }
        requestAudio(id: key, text: sentence, voice: book.voice, directory: directory,
                     bookID: book.id, sentenceIndex: currentSentence, foreground: true)
    }

    private func playFile(_ url: URL) {
        do {
            isPreparing = false
            store?.touchAudio(url)
            prefetchNextSentence()
            try player.play(url, rate: speed) { [weak self] in
                guard let self else { return }
                self.currentSentence += 1
                self.persistProgress()
                if self.wantsPlayback { self.playCurrentSentence() }
            }
        } catch {
            isPreparing = false
            wantsPlayback = false
            errorMessage = "Couldn’t play this audio: \(error.localizedDescription)"
        }
    }

    func receive(_ event: LocalSpeechWorker.Event) {
        if event.type == "audio", event.id?.hasPrefix("preview-") == true, let path = event.path {
            guard event.id == activePreviewID else { try? FileManager.default.removeItem(atPath: path); return }
            activePreviewID = nil
            let previewURL = URL(fileURLWithPath: path)
            refreshCacheUsage()
            do {
                try player.play(previewURL, rate: speed) { [weak self] in
                    try? FileManager.default.removeItem(at: previewURL)
                    guard let self else { return }
                    self.refreshCacheUsage()
                    guard self.resumeAfterPreview else { return }
                    self.resumeAfterPreview = false
                    self.wantsPlayback = true
                    self.playCurrentSentence()
                }
            } catch {
                try? FileManager.default.removeItem(at: previewURL)
                errorMessage = "Couldn’t play the voice preview: \(error.localizedDescription)"
                if resumeAfterPreview { resumeAfterPreview = false; wantsPlayback = true; playCurrentSentence() }
            }
            return
        }
        if event.type == "error" {
            if let previewID = activePreviewID, event.id == previewID {
                activePreviewID = nil
                let shouldResume = resumeAfterPreview
                resumeAfterPreview = false
                errorMessage = event.message ?? "Voice preview failed."
                if shouldResume { wantsPlayback = true; playCurrentSentence() }
                return
            }
            if let id = event.id {
                outstanding.remove(id)
                requestLocations.removeValue(forKey: id)
                guard id == requestedID else { return }
                requestedID = nil
            } else {
                outstanding.removeAll()
                requestLocations.removeAll()
                requestedID = nil
                activePreviewID = nil
                resumeAfterPreview = false
                player.stop()
                persistProgress()
            }
            isPreparing = false
            wantsPlayback = false
            errorMessage = event.message ?? "Local speech generation failed."
        }
        if event.type == "cancelled", let id = event.id {
            outstanding.remove(id)
            requestLocations.removeValue(forKey: id)
            if requestedID == id { requestedID = nil }
            return
        }
        guard event.type == "audio", let id = event.id, let path = event.path else { return }
        let location = requestLocations.removeValue(forKey: id)
        guard let location,
              let sourceBook = books.first(where: { $0.id == location.0 }),
              sourceBook.sentences.indices.contains(location.1),
              id == cacheKey(sourceBook.sentences[location.1], voice: sourceBook.voice) else {
            try? FileManager.default.removeItem(atPath: path)
            return
        }
        outstanding.remove(id)
        try? store?.recordAudio(URL(fileURLWithPath: path), duration: event.duration)
        evictCache(protecting: [path])
        guard location.0 == selectedBookID, location.1 == currentSentence else { return }
        if id == requestedID { requestedID = nil }
        guard wantsPlayback else { isPreparing = false; return }
        playFile(URL(fileURLWithPath: path))
    }

    private func prefetchNextSentence() {
        guard let book = selectedBook, let store else { return }
        let next = currentSentence + 1
        guard book.sentences.indices.contains(next) else { return }
        let text = book.sentences[next]
        let id = cacheKey(text, voice: book.voice)
        let directory = store.audioDirectory.appending(path: book.id.uuidString, directoryHint: .isDirectory)
        let target = directory.appending(path: "\(id).wav")
        if !FileManager.default.fileExists(atPath: target.path) {
            requestAudio(id: id, text: text, voice: book.voice, directory: directory,
                         bookID: book.id, sentenceIndex: next, foreground: false)
        }
    }

    private func requestAudio(id: String, text: String, voice: String, directory: URL,
                              bookID: UUID, sentenceIndex: Int, foreground: Bool) {
        requestLocations[id] = (bookID, sentenceIndex)
        if foreground { requestedID = id; isPreparing = !player.isPlaying }
        guard !outstanding.contains(id) else { return }
        outstanding.insert(id)
        worker.generate(id: id, text: text, voice: voice, outputDirectory: directory,
                        priority: foreground ? "foreground" : "prefetch")
    }

    private func cacheKey(_ text: String, voice: String) -> String {
        let normalizedText = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        let model = LocalSpeechModel.forVoice(voice)
        let settings = model == .kokoro ? "speed=1.0" : "default-voice|temperature=0.8|s3=e0c9886f0e1c35ae85b1f27277416fb19fc72bec"
        let input = "text-processing-v1|\(model.repository)@\(model.revision)|\(voice)|\(settings)|\(normalizedText)"
        return SHA256.hash(data: Data(input.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    private func evictCache(protecting extra: Set<String>) {
        guard let store else { refreshCacheUsage(); return }
        let limit = Int64(cacheLimitGB * 1_000_000_000)
        var protected = extra
        if let playing = player.playingURL { protected.insert(playing.path) }
        if let book = selectedBook {
            let sentences = book.sentences
            for index in [currentSentence, currentSentence + 1] where sentences.indices.contains(index) {
                let key = cacheKey(sentences[index], voice: book.voice)
                let queued = store.audioDirectory
                    .appending(path: book.id.uuidString, directoryHint: .isDirectory)
                    .appending(path: "\(key).wav")
                if FileManager.default.fileExists(atPath: queued.path) { protected.insert(queued.path) }
            }
        }
        try? store.evictAudioCache(limitBytes: limit, protecting: protected)
        refreshCacheUsage()
    }

    private func persistProgress() {
        guard var book = selectedBook else { return }
        book.progress = min(currentSentence, book.sentences.count)
        replace(book)
        try? store?.update(book)
    }

    private func invalidatePreview() {
        activePreviewID = nil
        resumeAfterPreview = false
    }

    private func stopPlayerAndDiscardPreview() {
        let preview = player.playingURL.flatMap { url in
            url.deletingLastPathComponent().lastPathComponent == "Previews" ? url : nil
        }
        player.stop()
        if let preview { try? FileManager.default.removeItem(at: preview); refreshCacheUsage() }
    }

    private func refreshCacheUsage() {
        guard let directory = store?.audioDirectory else { cachedAudioBytes = 0; return }
        let refreshID = UUID()
        cacheRefreshID = refreshID
        cacheRefreshTask?.cancel()
        cacheRefreshTask = Task.detached(priority: .utility) { [weak self] in
            let bytes = (try? LibraryStore.directorySizeBytes(at: directory)) ?? 0
            guard !Task.isCancelled else { return }
            await self?.applyCacheUsage(bytes, refreshID: refreshID)
        }
    }

    private func applyCacheUsage(_ bytes: Int64, refreshID: UUID) {
        guard cacheRefreshID == refreshID else { return }
        cachedAudioBytes = bytes
        cacheRefreshTask = nil
    }

    private func localizedMessage(for error: Error) -> String {
        let failure = error as NSError
        if (failure.domain == NSPOSIXErrorDomain && failure.code == Int(ENOSPC)) ||
            (failure.domain == NSCocoaErrorDomain && failure.code == NSFileWriteOutOfSpaceError) {
            return "Not enough free disk space to import this book. Free some space, then try again."
        }
        return error.localizedDescription
    }

    private func pauseAfterOutputChange() {
        wantsPlayback = false
        isPreparing = false
        persistProgress()
        errorMessage = "The audio output changed. Playback is paused at this sentence. Press Play to resume."
    }

    private func pauseForSleep() {
        if wantsPlayback || player.isPlaying || isPreparing { pause() }
    }

    private func replace(_ book: Book) {
        guard let index = books.firstIndex(where: { $0.id == book.id }) else { return }
        books[index] = book
    }
}
