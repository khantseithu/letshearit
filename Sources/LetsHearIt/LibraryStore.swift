import Foundation
import SQLite3

final class LibraryStore {
    private var db: OpaquePointer?
    let root: URL
    let booksDirectory: URL
    let coversDirectory: URL
    let audioDirectory: URL

    init(supportDirectory: URL? = nil) throws {
        let support: URL
        if let supportDirectory {
            support = supportDirectory
        } else {
            support = try FileManager.default.url(
                for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true
            ).appending(path: "LetsHearIt", directoryHint: .isDirectory)
        }
        root = support
        booksDirectory = support.appending(path: "Books", directoryHint: .isDirectory)
        coversDirectory = support.appending(path: "Covers", directoryHint: .isDirectory)
        audioDirectory = support.appending(path: "Audio", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: booksDirectory, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: coversDirectory, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: audioDirectory, withIntermediateDirectories: true)
        let dbURL = support.appending(path: "library.sqlite")
        guard sqlite3_open(dbURL.path, &db) == SQLITE_OK else { throw StoreError.openDatabase }
        try execute("""
            CREATE TABLE IF NOT EXISTS books (
              id TEXT PRIMARY KEY, title TEXT NOT NULL, author TEXT NOT NULL,
              format TEXT NOT NULL, source_path TEXT NOT NULL UNIQUE,
              imported_at REAL NOT NULL, text TEXT NOT NULL, voice TEXT NOT NULL,
              progress INTEGER NOT NULL DEFAULT 0, chapters TEXT NOT NULL DEFAULT '[]',
              cover_path TEXT
            );
            """)
        try execute("""
            CREATE TABLE IF NOT EXISTS audio_cache (
              path TEXT PRIMARY KEY, size INTEGER NOT NULL, last_access REAL NOT NULL,
              duration REAL NOT NULL DEFAULT 0
            );
            """)
        if try !hasColumn("chapters") { try execute("ALTER TABLE books ADD COLUMN chapters TEXT NOT NULL DEFAULT '[]'") }
        if try !hasColumn("cover_path") { try execute("ALTER TABLE books ADD COLUMN cover_path TEXT") }
        if try !hasAudioColumn("duration") { try execute("ALTER TABLE audio_cache ADD COLUMN duration REAL NOT NULL DEFAULT 0") }
    }

    deinit { sqlite3_close(db) }

    func allBooks() throws -> [Book] {
        let sql = "SELECT id,title,author,format,source_path,imported_at,text,voice,progress,chapters,cover_path FROM books ORDER BY imported_at DESC"
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else { throw StoreError.query }
        defer { sqlite3_finalize(statement) }
        var result: [Book] = []
        while sqlite3_step(statement) == SQLITE_ROW {
            guard let idText = column(statement, 0), let id = UUID(uuidString: idText),
                  let title = column(statement, 1), let author = column(statement, 2),
                  let format = column(statement, 3), let source = column(statement, 4),
                  let text = column(statement, 6), let voice = column(statement, 7) else { continue }
            let chaptersData = column(statement, 9).flatMap { $0.data(using: .utf8) }
            let chapters = chaptersData.flatMap { try? JSONDecoder().decode([BookChapter].self, from: $0) }
                .flatMap { $0.isEmpty ? nil : $0 } ?? [BookChapter(id: 0, title: "Book", text: text)]
            result.append(Book(id: id, title: title, author: author, format: format,
                               sourcePath: source, importedAt: Date(timeIntervalSince1970: sqlite3_column_double(statement, 5)),
                               chapters: chapters, voice: voice, progress: Int(sqlite3_column_int64(statement, 8)),
                               coverPath: column(statement, 10)))
        }
        return result
    }

    func insert(_ book: Book) throws {
        let sql = "INSERT INTO books(id,title,author,format,source_path,imported_at,text,voice,progress,chapters,cover_path) VALUES(?,?,?,?,?,?,?,?,?,?,?)"
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else { throw StoreError.query }
        defer { sqlite3_finalize(statement) }
        bind(book.id.uuidString, to: 1, in: statement)
        bind(book.title, to: 2, in: statement)
        bind(book.author, to: 3, in: statement)
        bind(book.format, to: 4, in: statement)
        bind(book.sourcePath, to: 5, in: statement)
        sqlite3_bind_double(statement, 6, book.importedAt.timeIntervalSince1970)
        bind(book.chapters.map(\.text).joined(separator: "\n\n"), to: 7, in: statement)
        bind(book.voice, to: 8, in: statement)
        sqlite3_bind_int64(statement, 9, sqlite3_int64(book.progress))
        bind(encodeChapters(book.chapters), to: 10, in: statement)
        if let coverPath = book.coverPath { bind(coverPath, to: 11, in: statement) }
        else { sqlite3_bind_null(statement, 11) }
        guard sqlite3_step(statement) == SQLITE_DONE else { throw StoreError.insert }
    }

    func update(_ book: Book) throws {
        let sql = "UPDATE books SET voice=?,progress=? WHERE id=?"
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else { throw StoreError.query }
        defer { sqlite3_finalize(statement) }
        bind(book.voice, to: 1, in: statement)
        sqlite3_bind_int64(statement, 2, sqlite3_int64(book.progress))
        bind(book.id.uuidString, to: 3, in: statement)
        guard sqlite3_step(statement) == SQLITE_DONE else { throw StoreError.insert }
    }

    func remove(_ book: Book) throws {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, "DELETE FROM books WHERE id=?", -1, &statement, nil) == SQLITE_OK else { throw StoreError.query }
        defer { sqlite3_finalize(statement) }
        bind(book.id.uuidString, to: 1, in: statement)
        guard sqlite3_step(statement) == SQLITE_DONE else { throw StoreError.insert }
        let audioPrefix = audioDirectory.appending(path: book.id.uuidString, directoryHint: .isDirectory).path + "/%"
        var cacheStatement: OpaquePointer?
        guard sqlite3_prepare_v2(db, "DELETE FROM audio_cache WHERE path LIKE ?", -1, &cacheStatement, nil) == SQLITE_OK else { throw StoreError.query }
        bind(audioPrefix, to: 1, in: cacheStatement)
        defer { sqlite3_finalize(cacheStatement) }
        guard sqlite3_step(cacheStatement) == SQLITE_DONE else { throw StoreError.insert }
        try? FileManager.default.removeItem(atPath: book.sourcePath)
        if let coverPath = book.coverPath { try? FileManager.default.removeItem(atPath: coverPath) }
        try? FileManager.default.removeItem(at: audioDirectory.appending(path: book.id.uuidString, directoryHint: .isDirectory))
    }

    func saveCover(_ data: Data, for bookID: UUID) throws -> URL {
        let url = coversDirectory.appending(path: "\(bookID.uuidString).image")
        try data.write(to: url, options: .atomic)
        return url
    }

    func updateCoverPath(_ path: String, for bookID: UUID) throws {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, "UPDATE books SET cover_path=? WHERE id=?", -1, &statement, nil) == SQLITE_OK else {
            throw StoreError.query
        }
        defer { sqlite3_finalize(statement) }
        bind(path, to: 1, in: statement)
        bind(bookID.uuidString, to: 2, in: statement)
        guard sqlite3_step(statement) == SQLITE_DONE else { throw StoreError.insert }
    }

    func recordAudio(_ url: URL, duration: TimeInterval? = nil) throws {
        let size = Int64((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
        var statement: OpaquePointer?
        let sql = "INSERT INTO audio_cache(path,size,last_access,duration) VALUES(?,?,?,?) ON CONFLICT(path) DO UPDATE SET size=excluded.size,last_access=excluded.last_access,duration=excluded.duration"
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else { throw StoreError.query }
        defer { sqlite3_finalize(statement) }
        bind(url.path, to: 1, in: statement)
        sqlite3_bind_int64(statement, 2, size)
        sqlite3_bind_double(statement, 3, Date().timeIntervalSince1970)
        sqlite3_bind_double(statement, 4, duration ?? 0)
        guard sqlite3_step(statement) == SQLITE_DONE else { throw StoreError.insert }
    }

    func touchAudio(_ url: URL, at date: Date = Date()) {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, "UPDATE audio_cache SET last_access=? WHERE path=?", -1, &statement, nil) == SQLITE_OK else { return }
        defer { sqlite3_finalize(statement) }
        sqlite3_bind_double(statement, 1, date.timeIntervalSince1970)
        bind(url.path, to: 2, in: statement)
        sqlite3_step(statement)
    }

    func cacheEntries() throws -> [(URL, Int64, Date, TimeInterval)] {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, "SELECT path,size,last_access,duration FROM audio_cache ORDER BY last_access", -1, &statement, nil) == SQLITE_OK else { throw StoreError.query }
        defer { sqlite3_finalize(statement) }
        var entries: [(URL, Int64, Date, TimeInterval)] = []
        while sqlite3_step(statement) == SQLITE_ROW {
            guard let path = column(statement, 0) else { continue }
            entries.append((URL(fileURLWithPath: path), sqlite3_column_int64(statement, 1),
                           Date(timeIntervalSince1970: sqlite3_column_double(statement, 2)),
                           sqlite3_column_double(statement, 3)))
        }
        return entries
    }

    func evictAudioCache(limitBytes: Int64, protecting protectedPaths: Set<String>) throws {
        let entries = try cacheEntries()
        var total = entries.reduce(Int64(0)) { $0 + $1.1 }
        for (url, size, _, _) in entries where total > limitBytes {
            if protectedPaths.contains(url.path) || url.deletingLastPathComponent().lastPathComponent == "Previews" {
                continue
            }
            removeAudio(url)
            total -= size
        }
    }

    func audioCacheSizeBytes() throws -> Int64 {
        try Self.directorySizeBytes(at: audioDirectory)
    }

    static func directorySizeBytes(at directory: URL) throws -> Int64 {
        guard let files = FileManager.default.enumerator(
            at: directory,
            includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey],
            options: [.skipsHiddenFiles]
        ) else { return 0 }
        var total: Int64 = 0
        for case let url as URL in files {
            let values = try url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
            if values.isRegularFile == true { total += Int64(values.fileSize ?? 0) }
        }
        return total
    }

    func removeAudio(_ url: URL) {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, "DELETE FROM audio_cache WHERE path=?", -1, &statement, nil) == SQLITE_OK else { return }
        defer { sqlite3_finalize(statement) }
        bind(url.path, to: 1, in: statement)
        sqlite3_step(statement)
        try? FileManager.default.removeItem(at: url)
    }

    func clearAudioCache() {
        try? execute("DELETE FROM audio_cache")
        try? FileManager.default.removeItem(at: audioDirectory)
        try? FileManager.default.createDirectory(at: audioDirectory, withIntermediateDirectories: true)
    }

    private func execute(_ sql: String) throws {
        guard sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK else { throw StoreError.query }
    }

    private func hasColumn(_ name: String) throws -> Bool {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, "PRAGMA table_info(books)", -1, &statement, nil) == SQLITE_OK else { throw StoreError.query }
        defer { sqlite3_finalize(statement) }
        while sqlite3_step(statement) == SQLITE_ROW {
            if column(statement, 1) == name { return true }
        }
        return false
    }

    private func hasAudioColumn(_ name: String) throws -> Bool {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, "PRAGMA table_info(audio_cache)", -1, &statement, nil) == SQLITE_OK else { throw StoreError.query }
        defer { sqlite3_finalize(statement) }
        while sqlite3_step(statement) == SQLITE_ROW {
            if column(statement, 1) == name { return true }
        }
        return false
    }

    private func encodeChapters(_ chapters: [BookChapter]) -> String {
        guard let data = try? JSONEncoder().encode(chapters), let result = String(data: data, encoding: .utf8) else { return "[]" }
        return result
    }

    private func bind(_ value: String, to index: Int32, in statement: OpaquePointer?) {
        sqlite3_bind_text(statement, index, value, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
    }

    private func column(_ statement: OpaquePointer?, _ index: Int32) -> String? {
        guard let value = sqlite3_column_text(statement, index) else { return nil }
        return String(cString: value)
    }
}

enum StoreError: LocalizedError {
    case openDatabase, query, insert
    var errorDescription: String? {
        switch self {
        case .openDatabase: "Couldn’t open the local library database."
        case .query: "Couldn’t read the local library."
        case .insert: "Couldn’t save changes to the local library."
        }
    }
}
