import Foundation
import SQLite3

@main
enum LibraryStoreChecks {
    static func main() throws {
        guard CommandLine.arguments.count == 2 else { fatalError("Expected an isolated support directory.") }
        let supportDirectory = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        let store = try LibraryStore(supportDirectory: supportDirectory)
        let source = supportDirectory.appending(path: "original.epub")
        try Data("source book".utf8).write(to: source)
        let id = UUID()
        let chapter = BookChapter(id: 0, title: "Chapter one", text: "A persisted chapter of parsed text.")
        let cover = try store.saveCover(Data("cover image".utf8), for: id)
        let book = Book(id: id, title: "Test book", author: "Test author", format: "EPUB",
                        sourcePath: source.path, importedAt: Date(), chapters: [chapter],
                        voice: "af_heart", progress: 42, coverPath: cover.path)
        try store.insert(book)

        let pdfSource = supportDirectory.appending(path: "original.pdf")
        try Data("source PDF".utf8).write(to: pdfSource)
        let pdfPages = [
            BookChapter(id: 0, title: "Page 1", text: "First saved PDF page."),
            BookChapter(id: 1, title: "Page 3", text: "Second saved PDF page.")
        ]
        let pdfBook = Book(id: UUID(), title: "Test PDF", author: "", format: "PDF",
                           sourcePath: pdfSource.path, importedAt: Date().addingTimeInterval(1),
                           chapters: pdfPages, voice: "af_heart", progress: 1)
        try store.insert(pdfBook)

        let disposableID = UUID()
        let disposableSource = supportDirectory.appending(path: "disposable.epub")
        try Data("temporary source".utf8).write(to: disposableSource)
        let disposableCover = try store.saveCover(Data("temporary cover".utf8), for: disposableID)
        let disposable = Book(id: disposableID, title: "Disposable", author: "", format: "EPUB",
                              sourcePath: disposableSource.path, importedAt: Date(), chapters: [chapter],
                              voice: "af_heart", progress: 0, coverPath: disposableCover.path)
        try store.insert(disposable)
        try store.remove(disposable)
        guard !FileManager.default.fileExists(atPath: disposableSource.path),
              !FileManager.default.fileExists(atPath: disposableCover.path) else {
            fatalError("Deleting a book left its source or cover image behind.")
        }

        let audioDirectory = store.audioDirectory.appending(path: id.uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: audioDirectory, withIntermediateDirectories: true)
        let audio = audioDirectory.appending(path: "sentence.wav")
        let generatedAudio = Data("generated audio".utf8)
        try generatedAudio.write(to: audio)
        try store.recordAudio(audio, duration: 1.25)
        guard try store.cacheEntries().first(where: { $0.0 == audio })?.3 == 1.25 else {
            fatalError("The measured sentence duration was not saved with its audio cache entry.")
        }
        let previewDirectory = store.audioDirectory.appending(path: "Previews", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: previewDirectory, withIntermediateDirectories: true)
        let preview = previewDirectory.appending(path: "preview.wav")
        let previewAudio = Data("preview audio".utf8)
        try previewAudio.write(to: preview)
        guard try store.audioCacheSizeBytes() == Int64(generatedAudio.count + previewAudio.count) else {
            fatalError("Audio cache usage did not match the files on disk.")
        }
        store.clearAudioCache()
        guard try store.audioCacheSizeBytes() == 0 else {
            fatalError("Clearing the audio cache did not remove its files.")
        }

        let lruFiles = ["old.wav", "recent.wav", "protected.wav"].map {
            audioDirectory.appending(path: $0)
        }
        try FileManager.default.createDirectory(at: audioDirectory, withIntermediateDirectories: true)
        for url in lruFiles {
            try Data(repeating: 1, count: 10).write(to: url)
            try store.recordAudio(url)
        }
        store.touchAudio(lruFiles[0], at: Date(timeIntervalSince1970: 1))
        store.touchAudio(lruFiles[1], at: Date(timeIntervalSince1970: 2))
        store.touchAudio(lruFiles[2], at: Date(timeIntervalSince1970: 3))
        try store.evictAudioCache(limitBytes: 20, protecting: [lruFiles[2].path])
        let retainedPaths = Set(try store.cacheEntries().map { $0.0.path })
        guard retainedPaths == Set([lruFiles[1].path, lruFiles[2].path]),
              try store.audioCacheSizeBytes() == 20,
              FileManager.default.fileExists(atPath: source.path) else {
            fatalError("LRU eviction failed to protect queued audio or removed the source book.")
        }
        store.clearAudioCache()

        let reopened = try LibraryStore(supportDirectory: supportDirectory)
        let saved = try reopened.allBooks()
        let savedEPUB = saved.first { $0.id == id }
        let savedPDF = saved.first { $0.id == pdfBook.id }
        guard saved.count == 2, savedEPUB?.progress == 42, savedEPUB?.chapters == [chapter],
              savedEPUB?.coverPath == cover.path, FileManager.default.fileExists(atPath: cover.path),
              savedPDF?.progress == 1, savedPDF?.chapters == pdfPages,
              FileManager.default.fileExists(atPath: source.path), FileManager.default.fileExists(atPath: pdfSource.path),
              try reopened.cacheEntries().isEmpty, try reopened.audioCacheSizeBytes() == 0,
              !FileManager.default.fileExists(atPath: audio.path) else {
            fatalError("Reopening or clearing cached audio changed an imported book or its progress.")
        }
        try verifyLegacyDatabaseMigration(under: supportDirectory)
    }

    private static func verifyLegacyDatabaseMigration(under support: URL) throws {
        let legacySupport = support.appending(path: "legacy-support", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: legacySupport, withIntermediateDirectories: true)
        let databaseURL = legacySupport.appending(path: "library.sqlite")
        var database: OpaquePointer?
        guard sqlite3_open(databaseURL.path, &database) == SQLITE_OK else {
            fatalError("Could not create a legacy library fixture.")
        }
        let sql = """
            CREATE TABLE books (
              id TEXT PRIMARY KEY, title TEXT NOT NULL, author TEXT NOT NULL,
              format TEXT NOT NULL, source_path TEXT NOT NULL UNIQUE,
              imported_at REAL NOT NULL, text TEXT NOT NULL, voice TEXT NOT NULL,
              progress INTEGER NOT NULL DEFAULT 0, chapters TEXT NOT NULL DEFAULT '[]'
            );
            CREATE TABLE audio_cache (
              path TEXT PRIMARY KEY, size INTEGER NOT NULL, last_access REAL NOT NULL
            );
            INSERT INTO audio_cache VALUES('/legacy/audio.wav', 8, 100);
            INSERT INTO books VALUES(
              '00000000-0000-0000-0000-000000000001', 'Legacy title', 'Author', 'EPUB',
              '/legacy/book.epub', 100, 'Saved text', 'af_heart', 7,
              '[{"id":0,"title":"Legacy chapter","text":"Saved text"}]'
            );
            """
        guard sqlite3_exec(database, sql, nil, nil, nil) == SQLITE_OK else {
            sqlite3_close(database)
            fatalError("Could not prepare a legacy library database.")
        }
        sqlite3_close(database)

        let reopened = try LibraryStore(supportDirectory: legacySupport)
        let book = try reopened.allBooks().first
        let legacyAudio = try reopened.cacheEntries().first
        guard book?.title == "Legacy title", book?.progress == 7,
              book?.coverPath == nil, book?.chapters.first?.title == "Legacy chapter",
              legacyAudio?.1 == 8, legacyAudio?.3 == 0 else {
            fatalError("The library schema update did not preserve an existing book and audio entry.")
        }
    }
}
