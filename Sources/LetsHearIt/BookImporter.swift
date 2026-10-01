import Foundation
import PDFKit
import CryptoKit
import Darwin

struct ImportedBook: Identifiable, Sendable {
    var id: String { "\(format):\(title):\(text.count)" }
    let title: String
    let author: String
    let format: String
    let chapters: [BookChapter]
    let coverData: Data?
    var text: String { chapters.map(\.text).joined(separator: "\n\n") }

    init(title: String, author: String, format: String, chapters: [BookChapter], coverData: Data? = nil) {
        self.title = title
        self.author = author
        self.format = format
        self.chapters = chapters
        self.coverData = coverData
    }
}

enum BookImporter {
    static func parse(_ url: URL) throws -> ImportedBook {
        switch url.pathExtension.lowercased() {
        case "pdf": try parsePDF(url)
        case "epub": try parseEPUB(url)
        default: throw ImportError.unsupported
        }
    }

    static func copyIntoLibrary(_ source: URL, booksDirectory: URL) throws -> URL {
        let digest = try fileDigest(source)
        let destination = booksDirectory.appending(path: "\(digest).\(source.pathExtension.lowercased())")
        if FileManager.default.fileExists(atPath: destination.path),
           (try? fileDigest(destination)) == digest {
            return destination
        }

        let temporary = booksDirectory.appending(path: ".import-\(UUID().uuidString).partial")
        do {
            try FileManager.default.copyItem(at: source, to: temporary)
            guard rename(temporary.path, destination.path) == 0 else {
                throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
            }
            return destination
        } catch {
            try? FileManager.default.removeItem(at: temporary)
            throw error
        }
    }

    private static func fileDigest(_ url: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var hasher = SHA256()
        while let data = try handle.read(upToCount: 1_048_576), !data.isEmpty { hasher.update(data: data) }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    private static func parsePDF(_ url: URL) throws -> ImportedBook {
        guard let pdf = PDFDocument(url: url) else { throw ImportError.unreadable }
        if pdf.isLocked { throw ImportError.encrypted }
        var rawPages: [(Int, String)] = []
        for pageIndex in 0..<pdf.pageCount {
            guard let page = pdf.page(at: pageIndex) else { continue }
            rawPages.append((pageIndex, page.string ?? ""))
        }
        let repeated = repeatedPageLines(rawPages.map(\.1))
        var pages: [BookChapter] = []
        for (pageIndex, rawText) in rawPages {
            let lines = rawText.components(separatedBy: .newlines)
            let retained = lines.enumerated().filter { index, line in
                let clean = line.trimmingCharacters(in: .whitespacesAndNewlines)
                let isPageFurniture = index < 3 || index >= lines.count - 3
                return !(isPageFurniture && repeated.contains(clean))
            }.map(\.element).joined(separator: " ")
            let value = cleanPDFText(retained)
            if !value.isEmpty { pages.append(BookChapter(id: pages.count, title: "Page \(pageIndex + 1)", text: value)) }
        }
        guard pages.contains(where: { !$0.text.isEmpty }) else { throw ImportError.scannedPDF }
        let attributes = pdf.documentAttributes ?? [:]
        let title = (attributes[PDFDocumentAttribute.titleAttribute] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let author = (attributes[PDFDocumentAttribute.authorAttribute] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        return ImportedBook(title: title.flatMap { $0.isEmpty ? nil : $0 } ?? url.deletingPathExtension().lastPathComponent,
                            author: author ?? "", format: "PDF", chapters: pages,
                            coverData: pdf.pageCount > 0 ? pdf.page(at: 0)?.thumbnail(of: CGSize(width: 280, height: 360), for: .mediaBox).tiffRepresentation : nil)
    }

    private static func repeatedPageLines(_ pages: [String]) -> Set<String> {
        guard pages.count >= 3 else { return [] }
        var counts: [String: Int] = [:]
        for page in pages {
            let lines = page.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            let candidates = Array(lines.prefix(3)) + Array(lines.suffix(3))
            for line in Set(candidates) where line.count >= 3 && line.count <= 100 { counts[line, default: 0] += 1 }
        }
        let threshold = max(3, Int(ceil(Double(pages.count) * 0.6)))
        return Set(counts.filter { $0.value >= threshold }.map(\.key))
    }

    private static func cleanPDFText(_ input: String) -> String {
        input.replacingOccurrences(of: "[\\t\\u{00a0} ]+", with: " ", options: .regularExpression)
            .replacingOccurrences(of: "(?<=\\p{L})-\\n(?=\\p{Ll})", with: "", options: .regularExpression)
            .replacingOccurrences(of: " *\\n *", with: " ", options: .regularExpression)
            .replacingOccurrences(of: " {2,}", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func parseEPUB(_ url: URL) throws -> ImportedBook {
        let listing = try unzip(["-Z1", url.path])
        let entries = listing.split(whereSeparator: \.isNewline).map(String.init)
        guard entries.count < 20_000,
              entries.allSatisfy({ !$0.hasPrefix("/") && !$0.split(separator: "/").contains("..") }) else {
            throw ImportError.invalidArchive
        }
        let container = try unzip(["-p", url.path, "META-INF/container.xml"])
        let containerParser = EPUBMetadataParser()
        let containerXML = XMLParser(data: Data(container.utf8))
        containerXML.shouldResolveExternalEntities = false
        containerXML.delegate = containerParser
        guard containerXML.parse(), let opfPath = containerParser.rootfile else { throw ImportError.invalidEPUB }
        let opf = try unzip(["-p", url.path, opfPath])
        let packageParser = EPUBMetadataParser()
        let packageXML = XMLParser(data: Data(opf.utf8))
        packageXML.shouldResolveExternalEntities = false
        packageXML.delegate = packageParser
        guard packageXML.parse(), !packageParser.spine.isEmpty else { throw ImportError.invalidEPUB }

        let base = (opfPath as NSString).deletingLastPathComponent
        let tocHref = packageParser.navHref
            ?? packageParser.ncxHref
            ?? packageParser.navigationID.flatMap { packageParser.manifest[$0] }
        let navigation: [String: String]
        if let tocHref, !tocHref.contains(":") {
            let tocPath = archivePath(tocHref, relativeTo: base)
            let toc = try unzip(["-p", url.path, tocPath])
            let isNCX = tocHref.lowercased().hasSuffix(".ncx")
            let navigationParser = EPUBNavigationParser(isNCX: isNCX)
            let navigationXML = XMLParser(data: Data(toc.utf8))
            navigationXML.shouldResolveExternalEntities = false
            navigationXML.delegate = navigationParser
            if navigationXML.parse() {
                navigation = Dictionary(navigationParser.entries.compactMap { entry in
                    guard let href = entry.href, !href.contains(":") else { return nil }
                    return (archivePath(href, relativeTo: base), entry.title)
                }, uniquingKeysWith: { first, _ in first })
            } else {
                navigation = [:]
            }
        } else {
            navigation = [:]
        }

        var sections: [BookChapter] = []
        var sectionNumber = 0
        var totalTextBytes = 0
        for id in packageParser.spine {
            guard let rawHref = packageParser.manifest[id], !rawHref.contains(":") else { continue }
            let path = archivePath(rawHref, relativeTo: base)
            guard entries.contains(path) else { continue }
            let html = try unzip(["-p", url.path, path])
            let (title, text) = htmlText(html)
            if !text.isEmpty {
                sectionNumber += 1
                totalTextBytes += text.utf8.count
                if totalTextBytes > 500 * 1_024 * 1_024 { throw ImportError.invalidArchive }
                sections.append(BookChapter(id: sectionNumber - 1,
                                            title: navigation[path] ?? title ?? "Section \(sectionNumber)",
                                            text: text))
            }
        }
        guard !sections.isEmpty else { throw ImportError.empty }
        let coverData: Data?
        if let coverID = packageParser.coverImageID,
           let href = packageParser.manifest[coverID], !href.contains(":") {
            let path = archivePath(href, relativeTo: base)
            coverData = entries.contains(path) ? try? unzipData(["-p", url.path, path], limit: 12 * 1_024 * 1_024) : nil
        } else {
            coverData = nil
        }
        return ImportedBook(title: packageParser.title ?? url.deletingPathExtension().lastPathComponent,
                            author: packageParser.author ?? "", format: "EPUB", chapters: sections,
                            coverData: coverData)
    }

    private static func normalizeArchivePath(_ path: String) -> String {
        var parts: [Substring] = []
        for part in path.split(separator: "/") {
            if part == "." { continue }
            if part == ".." { if !parts.isEmpty { parts.removeLast() }; continue }
            parts.append(part)
        }
        return parts.joined(separator: "/")
    }

    private static func archivePath(_ href: String, relativeTo base: String) -> String {
        let path = href.components(separatedBy: "#").first?.components(separatedBy: "?").first?
            .removingPercentEncoding ?? href
        return normalizeArchivePath(base.isEmpty ? path : "\(base)/\(path)")
    }

    private static func unzip(_ arguments: [String], limit: Int = 32 * 1_024 * 1_024) throws -> String {
        let data = try unzipData(arguments, limit: limit)
        guard let value = String(data: data, encoding: .utf8) else { throw ImportError.invalidEPUB }
        return value
    }

    private static func unzipData(_ arguments: [String], limit: Int) throws -> Data {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
        process.arguments = arguments
        let output = Pipe()
        let error = Pipe()
        process.standardOutput = output
        process.standardError = error
        try process.run()
        var data = Data()
        while let chunk = try output.fileHandleForReading.read(upToCount: 64 * 1_024), !chunk.isEmpty {
            data.append(chunk)
            if data.count > limit { process.terminate(); process.waitUntilExit(); throw ImportError.invalidArchive }
        }
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw ImportError.invalidEPUB }
        return data
    }

    private static func htmlText(_ html: String) -> (String?, String) {
        let heading = html.range(of: "(?is)<h[1-3]\\b[^>]*>(.*?)</h[1-3]\\s*>", options: .regularExpression)
            .map { String(html[$0]) }
            .map { $0.replacingOccurrences(of: "(?is)<[^>]+>", with: " ", options: .regularExpression) }
            .map(decodeEntities)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .flatMap { $0.isEmpty ? nil : $0 }
        var value = html
        for tag in ["script", "style", "svg", "head"] {
            value = value.replacingOccurrences(of: "(?is)<\(tag)\\b[^>]*>.*?</\(tag)\\s*>", with: " ", options: .regularExpression)
        }
        value = value.replacingOccurrences(of: "(?i)</?(p|div|section|article|h[1-6]|li|br|blockquote|tr)\\b[^>]*>", with: "\n", options: .regularExpression)
        value = value.replacingOccurrences(of: "(?s)<[^>]+>", with: " ", options: .regularExpression)
        value = decodeEntities(value)
        let text = value.replacingOccurrences(of: "[\\t\\r ]+", with: " ", options: .regularExpression)
            .replacingOccurrences(of: " *\\n+ *", with: "\n", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return (heading, text)
    }

    private static func decodeEntities(_ value: String) -> String {
        var result = value
        let known = ["&nbsp;": " ", "&amp;": "&", "&lt;": "<", "&gt;": ">", "&quot;": "\"", "&apos;": "'", "&rsquo;": "’", "&lsquo;": "‘", "&rdquo;": "”", "&ldquo;": "“", "&mdash;": "—", "&ndash;": "–", "&hellip;": "…"]
        for (entity, replacement) in known { result = result.replacingOccurrences(of: entity, with: replacement) }
        guard let regex = try? NSRegularExpression(pattern: "&#(x[0-9a-fA-F]+|[0-9]+);") else { return result }
        let ns = result as NSString
        for match in regex.matches(in: result, range: NSRange(location: 0, length: ns.length)).reversed() {
            let token = ns.substring(with: match.range(at: 1))
            let scalar = token.first == "x" ? UInt32(token.dropFirst(), radix: 16) : UInt32(token)
            if let scalar, let unicode = UnicodeScalar(scalar) {
                result = (result as NSString).replacingCharacters(in: match.range, with: String(unicode))
            }
        }
        return result
    }
}

private final class EPUBMetadataParser: NSObject, XMLParserDelegate {
    var rootfile: String?
    var title: String?
    var author: String?
    var manifest: [String: String] = [:]
    var spine: [String] = []
    var navHref: String?
    var ncxHref: String?
    var navigationID: String?
    var coverImageID: String?
    private var textTarget: String?
    private var text = ""

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes: [String: String] = [:]) {
        let name = (qName ?? elementName).lowercased()
        if name.hasSuffix("rootfile") { rootfile = attributes["full-path"] }
        if name.hasSuffix("item"), let id = attributes["id"], let href = attributes["href"] {
            manifest[id] = href
            if attributes["properties"]?.split(whereSeparator: \.isWhitespace).contains("nav") == true {
                navHref = href
            }
            if attributes["properties"]?.split(whereSeparator: \.isWhitespace).contains("cover-image") == true {
                coverImageID = id
            }
            if attributes["media-type"] == "application/x-dtbncx+xml" { ncxHref = href }
        }
        if name.hasSuffix("meta"), attributes["name"]?.lowercased() == "cover" {
            coverImageID = attributes["content"]
        }
        if name.hasSuffix("spine") { navigationID = attributes["toc"] }
        if name.hasSuffix("itemref"), let id = attributes["idref"] { spine.append(id) }
        if name.hasSuffix("title") { textTarget = "title"; text = "" }
        if name.hasSuffix("creator") { textTarget = "creator"; text = "" }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) { if textTarget != nil { text += string } }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        let name = (qName ?? elementName).lowercased()
        if name.hasSuffix("title"), textTarget == "title" {
            let clean = text.trimmingCharacters(in: .whitespacesAndNewlines); if !clean.isEmpty { title = clean }; textTarget = nil
        }
        if name.hasSuffix("creator"), textTarget == "creator" {
            let clean = text.trimmingCharacters(in: .whitespacesAndNewlines); if !clean.isEmpty { author = clean }; textTarget = nil
        }
    }
}

private final class EPUBNavigationParser: NSObject, XMLParserDelegate {
    struct Entry {
        let href: String?
        let title: String
        let order: Int
    }

    private struct NCXPoint {
        let order: Int
        var href: String?
        var title = ""
    }

    private let isNCX: Bool
    private var anchorHref: String?
    private var anchorTitle = ""
    private var collectingNCXTitle = false
    private var nextOrder = 0
    private var ncxStack: [NCXPoint] = []
    private var ncxEntries: [Entry] = []
    private var navEntries: [Entry] = []

    var entries: [Entry] { isNCX ? ncxEntries.sorted { $0.order < $1.order } : navEntries }

    init(isNCX: Bool) { self.isNCX = isNCX }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                qualifiedName qName: String?, attributes: [String: String] = [:]) {
        let name = (qName ?? elementName).lowercased()
        if isNCX {
            if name.hasSuffix("navpoint") {
                ncxStack.append(NCXPoint(order: nextOrder, href: nil))
                nextOrder += 1
            } else if name.hasSuffix("content"), !ncxStack.isEmpty {
                ncxStack[ncxStack.count - 1].href = attributes["src"]
            } else if name.hasSuffix("text"), !ncxStack.isEmpty {
                collectingNCXTitle = true
            }
        } else if name == "a", let href = attributes["href"] {
            anchorHref = href
            anchorTitle = ""
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        if isNCX, collectingNCXTitle, !ncxStack.isEmpty {
            ncxStack[ncxStack.count - 1].title += string
        } else if !isNCX, anchorHref != nil {
            anchorTitle += string
        }
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        let name = (qName ?? elementName).lowercased()
        if isNCX {
            if name.hasSuffix("text") { collectingNCXTitle = false }
            if name.hasSuffix("navpoint"), let point = ncxStack.popLast() {
                let title = point.title.trimmingCharacters(in: .whitespacesAndNewlines)
                if point.href != nil, !title.isEmpty {
                    ncxEntries.append(Entry(href: point.href, title: title, order: point.order))
                }
            }
        } else if name == "a" {
            let title = anchorTitle.trimmingCharacters(in: .whitespacesAndNewlines)
            if anchorHref != nil, !title.isEmpty {
                navEntries.append(Entry(href: anchorHref, title: title, order: navEntries.count))
            }
            anchorHref = nil
            anchorTitle = ""
        }
    }
}

enum ImportError: LocalizedError {
    case unsupported, unreadable, encrypted, scannedPDF, invalidArchive, invalidEPUB, empty
    var errorDescription: String? {
        switch self {
        case .unsupported: "Choose an EPUB or PDF file."
        case .unreadable: "This file couldn’t be opened as a book."
        case .encrypted: "This PDF is locked. Unlock it before importing."
        case .scannedPDF: "This PDF has no selectable text. Scanned PDFs aren’t supported yet."
        case .invalidArchive: "This EPUB archive has an unsafe or unusual structure."
        case .invalidEPUB: "This EPUB couldn’t be read. It may be damaged or unsupported."
        case .empty: "No readable text was found in this book."
        }
    }
}
