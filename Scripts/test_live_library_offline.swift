import Foundation

@MainActor
@main
enum LiveOfflineLibraryChecks {
    static func main() async throws {
        let support = URL(fileURLWithPath: ProcessInfo.processInfo.environment["LETSHEARIT_SUPPORT"]!, isDirectory: true)
        let store = try LibraryStore(supportDirectory: support)
        let source = support.appending(path: "offline-test.epub")
        try Data("disposable source".utf8).write(to: source)
        let book = Book(id: UUID(), title: "Offline test book", author: "", format: "EPUB",
                        sourcePath: source.path, importedAt: Date(),
                        chapters: [BookChapter(id: 0, title: "Chapter 1", text: "First offline sentence. Second offline sentence.")],
                        voice: "af_heart", progress: 0)
        try store.insert(book)

        let model = LibraryModel()
        model.togglePlayback()
        model.pause()
        try await waitForCacheEntries(1, store: store)

        model.seek(to: 1)
        model.pause()
        try await waitForCacheEntries(2, store: store)

        try store.evictAudioCache(limitBytes: 0, protecting: [])
        guard try store.cacheEntries().isEmpty, try store.allBooks().first?.progress == 1,
              FileManager.default.fileExists(atPath: source.path) else {
            model.quit()
            fatalError("Cache eviction removed the source book or its saved progress.")
        }
        model.seek(to: 1)
        model.pause()
        try await waitForCacheEntries(1, store: store)

        guard model.currentSentence == 1, !model.player.isPlaying else {
            model.quit()
            fatalError("Offline seeking changed the wrong sentence or started audible playback.")
        }
        model.quit()
        print("LibraryModel generated seek targets, then regenerated evicted audio offline without playing it or losing progress.")
    }

    private static func waitForCacheEntries(_ count: Int, store: LibraryStore) async throws {
        let deadline = Date().addingTimeInterval(60)
        while Date() < deadline {
            if try store.cacheEntries().count >= count { return }
            try await Task.sleep(for: .milliseconds(50))
        }
        throw NSError(domain: "LiveOfflineLibraryChecks", code: 1,
                      userInfo: [NSLocalizedDescriptionKey: "Offline sentence generation did not finish."])
    }
}
