import Foundation

@main
enum BookReadingIndexChecks {
    static func main() throws {
        let chapters = [
            BookChapter(id: 0, title: "Empty", text: " \n "),
            BookChapter(id: 1, title: "Opening", text: "“Ready?” she asked. Yes!"),
            BookChapter(id: 2, title: "Another empty chapter", text: ""),
            BookChapter(id: 3, title: "Ending", text: "Dr. Rivera arrived. The end.")
        ]
        let book = Book(id: UUID(), title: "Index check", author: "", format: "EPUB",
                        sourcePath: "/test/book.epub", importedAt: Date(), chapters: chapters,
                        voice: "af_heart", progress: 1)
        guard book.sentences == ["“Ready?” she asked.", "Yes!", "Dr. Rivera arrived.", "The end."],
              book.chapterStarts == [0, 0, 2, 2], book.chapterBySentence == [0: 0, 2: 2] else {
            fatalError("Chapter offsets or dialogue sentence boundaries changed.")
        }

        let cached = book.sentences
        var updated = book
        updated.progress = 3
        updated.voice = "bf_emma"
        updated.coverPath = "/test/cover.png"
        guard cached.withUnsafeBufferPointer({ original in
            updated.sentences.withUnsafeBufferPointer { original.baseAddress == $0.baseAddress }
        }) else {
            fatalError("Updating playback metadata rebuilt the sentence list.")
        }
        updated.chapters = [BookChapter(id: 0, title: "Replacement", text: "A different sentence.")]
        guard updated.sentences == ["A different sentence."], updated.chapterStarts == [0],
              updated.chapterBySentence == [0: 0], book.sentences == cached else {
            fatalError("Editing book content left a stale index or changed another book copy.")
        }

        let encoded = try JSONEncoder().encode(book)
        let json = try JSONSerialization.jsonObject(with: encoded) as! [String: Any]
        guard json["readingIndex"] == nil, json["sentences"] == nil,
              try JSONDecoder().decode(Book.self, from: encoded) == book else {
            fatalError("Book serialization changed or failed to rebuild its index.")
        }

        let books = (0..<8).map { number in
            Book(id: UUID(), title: "Book \(number)", author: "", format: "EPUB",
                 sourcePath: "/test/\(number).epub", importedAt: Date(),
                 chapters: (0..<40).map { chapter in
                     BookChapter(id: chapter, title: "Chapter \(chapter)",
                                 text: (0..<20).map { "Sentence \($0) in book \(number), chapter \(chapter)." }.joined(separator: " "))
                 }, voice: "af_heart", progress: 400)
        }
        for book in books {
            let original = book.sentences
            for chapter in book.chapters.indices {
                let start = book.chapterStarts[chapter]
                guard start == chapter * 20, book.chapterBySentence[start] == chapter,
                      book.sentences[start].contains("book \(book.title.dropFirst(5)), chapter \(chapter)"),
                      original.withUnsafeBufferPointer({ cached in
                          book.sentences.withUnsafeBufferPointer { cached.baseAddress == $0.baseAddress }
                      }) else {
                    fatalError("Multiple books have stale contents, wrong seek targets, or repeated sentence allocations.")
                }
            }
        }
        print("Reading indexes reuse sentence storage across UI reads and metadata updates; navigation and decoding stay correct.")
    }
}
