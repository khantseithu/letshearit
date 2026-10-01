import AppKit
import CryptoKit
import Foundation

@main
enum EPUBImportChecks {
    static func main() throws {
        guard CommandLine.arguments.count == 3 else { fatalError("Expected a fixture path and test case.") }
        let url = URL(fileURLWithPath: CommandLine.arguments[1])
        switch CommandLine.arguments[2] {
        case "epub3":
            let book = try BookImporter.parse(url)
            guard book.chapters.map(\.title) == ["Second from TOC", "First from TOC"] else {
                fatalError("EPUB 3 chapters did not keep spine order and TOC labels: \(book.chapters.map(\.title))")
            }
            guard book.chapters[0].text.contains("Second chapter text") && !book.text.contains("hidden script") else {
                fatalError("EPUB 3 content filtering failed.")
            }
        case "ncx":
            let book = try BookImporter.parse(url)
            guard book.chapters.map(\.title) == ["NCX chapter label"] else {
                fatalError("EPUB 2 NCX label was not applied: \(book.chapters.map(\.title))")
            }
        case "unsafe":
            do {
                _ = try BookImporter.parse(url)
                fatalError("Unsafe archive path was accepted.")
            } catch ImportError.invalidArchive {
                break
            }
        case "oversized":
            do {
                _ = try BookImporter.parse(url)
                fatalError("An EPUB chapter exceeding the decompressed output limit was accepted.")
            } catch ImportError.invalidArchive {
                break
            }
        case "malformed":
            do {
                _ = try BookImporter.parse(url)
                fatalError("A malformed EPUB archive was accepted.")
            } catch ImportError.invalidEPUB {
                break
            }
        case "cover":
            let book = try BookImporter.parse(url)
            let expected = Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+a2ioAAAAASUVORK5CYII=")
            guard book.coverData == expected, book.coverData.flatMap(NSImage.init(data:)) != nil else {
                fatalError("The EPUB cover image was not extracted from its metadata.")
            }
        case "duplicate":
            let directory = url.deletingLastPathComponent().appending(path: "library-books", directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let first = try BookImporter.copyIntoLibrary(url, booksDirectory: directory)
            let second = try BookImporter.copyIntoLibrary(url, booksDirectory: directory)
            let files = try FileManager.default.contentsOfDirectory(atPath: directory.path)
            guard first == second, files.count == 1 else {
                fatalError("Duplicate imports did not reuse the existing content-addressed copy.")
            }
        case "failed-copy":
            let directory = url.deletingLastPathComponent().appending(path: "library-books", directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let digest = SHA256.hash(data: try Data(contentsOf: url)).map { String(format: "%02x", $0) }.joined()
            let destination = directory.appending(path: "\(digest).\(url.pathExtension.lowercased())")
            try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
            do {
                _ = try BookImporter.copyIntoLibrary(url, booksDirectory: directory)
                fatalError("Copy over a conflicting directory unexpectedly succeeded.")
            } catch {
                let files = try FileManager.default.contentsOfDirectory(atPath: directory.path)
                guard files == [destination.lastPathComponent],
                      (try destination.resourceValues(forKeys: [.isDirectoryKey])).isDirectory == true else {
                    fatalError("A failed import left a partial file or changed existing library data.")
                }
            }
            try FileManager.default.removeItem(at: destination)
            try Data("interrupted previous import".utf8).write(to: destination)
            let recovered = try BookImporter.copyIntoLibrary(url, booksDirectory: directory)
            guard recovered == destination, try Data(contentsOf: recovered) == Data(contentsOf: url),
                  try FileManager.default.contentsOfDirectory(atPath: directory.path) == [destination.lastPathComponent] else {
                fatalError("A retry did not atomically replace an incomplete content-addressed copy.")
            }
        default:
            fatalError("Unknown EPUB fixture case.")
        }
    }
}
