import AppKit
import CoreText
import Foundation

@main
@MainActor
enum ImportPersistenceChecks {
    static func main() async throws {
        guard CommandLine.arguments.count == 4 else {
            fatalError("Expected an EPUB fixture, a PDF path, and an isolated support directory.")
        }
        let epubURL = URL(fileURLWithPath: CommandLine.arguments[1])
        let pdfURL = URL(fileURLWithPath: CommandLine.arguments[2])
        let support = URL(fileURLWithPath: CommandLine.arguments[3], isDirectory: true)
        createTextPDF(at: pdfURL)

        let store = try LibraryStore(supportDirectory: support)
        let imported = try [epubURL, pdfURL].map { source -> Book in
            let parsed = try BookImporter.parse(source)
            let copied = try BookImporter.copyIntoLibrary(source, booksDirectory: store.booksDirectory)
            let book = Book(id: UUID(), title: parsed.title, author: parsed.author, format: parsed.format,
                            sourcePath: copied.path, importedAt: Date(), chapters: parsed.chapters,
                            voice: "af_heart", progress: 1,
                            coverPath: parsed.format == "EPUB" ? support.appending(path: "missing.image").path : nil)
            try store.insert(book)
            return book
        }

        try FileManager.default.removeItem(at: epubURL)
        try FileManager.default.removeItem(at: pdfURL)
        let reopened = try LibraryStore(supportDirectory: support)
        let saved = try reopened.allBooks()

        guard saved.count == 2,
              imported.allSatisfy({ expected in
                  guard let actual = saved.first(where: { $0.format == expected.format }) else { return false }
                  return actual.title == expected.title && actual.chapters == expected.chapters &&
                      actual.progress == expected.progress &&
                      FileManager.default.fileExists(atPath: actual.sourcePath)
              }),
              saved.first(where: { $0.format == "PDF" })?.chapters.first?.title == "Page 1",
              saved.first(where: { $0.format == "EPUB" })?.sentences.first == "Persistent EPUB sentence." else {
            fatalError("The copied EPUB/PDF entries did not survive reopening after their originals were removed.")
        }
        print("Copied EPUB and PDF books reopen with saved text, page navigation, progress, and no original files.")

        let unavailable = Book(id: UUID(), title: "Unavailable source", author: "", format: "EPUB",
                               sourcePath: support.appending(path: "missing.epub").path, importedAt: .distantPast,
                               chapters: [BookChapter(id: 0, title: "Saved chapter", text: "Still readable.")],
                               voice: "af_heart", progress: 0)
        try reopened.insert(unavailable)
        let model = LibraryModel()
        model.changeVoice("bf_emma")
        model.seek(to: 0, play: false)
        let selectedID = model.selectedBookID
        let deadline = Date().addingTimeInterval(10)
        while Date() < deadline && imported.contains(where: { expected in
            model.books.first(where: { $0.id == expected.id })?.coverPath
                .flatMap(NSImage.init(contentsOfFile:)) == nil
        }) {
            try await Task.sleep(for: .milliseconds(20))
        }
        let recovered = try reopened.allBooks()
        guard imported.allSatisfy({ expected in
            guard let actual = recovered.first(where: { $0.id == expected.id }),
                  let path = actual.coverPath, NSImage(contentsOfFile: path) != nil else { return false }
            return actual.chapters == expected.chapters && actual.sourcePath == expected.sourcePath &&
                actual.progress == (actual.id == selectedID ? 0 : 1) &&
                actual.voice == (actual.id == selectedID ? "bf_emma" : "af_heart")
        }), model.selectedBookID == selectedID, model.currentSentence == 0,
              model.books.first(where: { $0.id == unavailable.id })?.coverPath == nil,
              model.errorMessage == nil else {
            fatalError("Cover recovery failed or changed reading progress, voice, selection, or saved text.")
        }
        model.quit()
        let restarted = LibraryModel()
        guard imported.allSatisfy({ expected in
            restarted.books.first(where: { $0.id == expected.id })?.coverPath
                .flatMap(NSImage.init(contentsOfFile:)) != nil
        }) else { fatalError("Recovered covers did not survive restarting the library.") }
        restarted.quit()
        print("Missing EPUB/PDF covers recover from library copies and persist without changing playback state.")
    }

    private static func createTextPDF(at url: URL) {
        var mediaBox = CGRect(x: 0, y: 0, width: 612, height: 792)
        guard let context = CGContext(url as CFURL, mediaBox: &mediaBox, nil) else {
            fatalError("Could not create the persistent PDF fixture.")
        }
        context.beginPDFPage(nil)
        context.saveGState()
        context.translateBy(x: 0, y: mediaBox.height)
        context.scaleBy(x: 1, y: -1)
        let font = CTFontCreateWithName("Georgia" as CFString, 16, nil)
        let text = NSAttributedString(string: "Persistent PDF sentence.",
                                      attributes: [NSAttributedString.Key(kCTFontAttributeName as String): font])
        let framesetter = CTFramesetterCreateWithAttributedString(text)
        let path = CGPath(rect: CGRect(x: 72, y: 72, width: 468, height: 648), transform: nil)
        CTFrameDraw(CTFramesetterCreateFrame(framesetter, CFRange(location: 0, length: 0), path, nil), context)
        context.restoreGState()
        context.endPDFPage()
        context.closePDF()
    }
}
