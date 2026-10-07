import Foundation
import NaturalLanguage

enum BookTitle {
    static func truncated(_ title: String) -> String {
        guard title.count > 48 else { return title }
        return String(title.prefix(47)) + "…"
    }
}

enum PlaybackSpeed {
    static func clamp(_ value: Float) -> Float { min(max(value, 0.75), 2) }

    static func restore(from defaults: UserDefaults = .standard) -> Float {
        guard defaults.object(forKey: "playbackSpeed") != nil else { return 1 }
        return clamp(Float(defaults.double(forKey: "playbackSpeed")))
    }
}

struct Playlist: Identifiable, Codable, Hashable {
    var id = UUID()
    var name: String
    var symbol = "music.note.list"
    var bookIDs: [UUID] = []

    static let defaults = [
        Playlist(name: "Tech", symbol: "laptopcomputer"),
        Playlist(name: "Business", symbol: "briefcase"),
        Playlist(name: "Language Learning", symbol: "character.bubble"),
        Playlist(name: "Personal", symbol: "person.crop.square"),
    ]
}

struct Book: Identifiable, Codable, Hashable {
    var id: UUID
    var title: String
    var author: String
    var format: String
    var sourcePath: String
    var importedAt: Date
    var chapters: [BookChapter] {
        didSet { readingIndex = BookReadingIndex(chapters: chapters) }
    }
    var voice: String
    var progress: Int
    var coverPath: String? = nil

    private var readingIndex: BookReadingIndex

    init(id: UUID, title: String, author: String, format: String, sourcePath: String,
         importedAt: Date, chapters: [BookChapter], voice: String, progress: Int, coverPath: String? = nil) {
        self.id = id
        self.title = title
        self.author = author
        self.format = format
        self.sourcePath = sourcePath
        self.importedAt = importedAt
        self.chapters = chapters
        self.voice = voice
        self.progress = progress
        self.coverPath = coverPath
        readingIndex = BookReadingIndex(chapters: chapters)
    }

    private enum CodingKeys: String, CodingKey {
        case id, title, author, format, sourcePath, importedAt, chapters, voice, progress, coverPath
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        self.init(id: try values.decode(UUID.self, forKey: .id),
                  title: try values.decode(String.self, forKey: .title),
                  author: try values.decode(String.self, forKey: .author),
                  format: try values.decode(String.self, forKey: .format),
                  sourcePath: try values.decode(String.self, forKey: .sourcePath),
                  importedAt: try values.decode(Date.self, forKey: .importedAt),
                  chapters: try values.decode([BookChapter].self, forKey: .chapters),
                  voice: try values.decode(String.self, forKey: .voice),
                  progress: try values.decode(Int.self, forKey: .progress),
                  coverPath: try values.decodeIfPresent(String.self, forKey: .coverPath))
    }

    var sentences: [String] { readingIndex.sentences }
    var chapterStarts: [Int] { readingIndex.chapterStarts }
    var chapterBySentence: [Int: Int] { readingIndex.chapterBySentence }
    var displayName: String { author.isEmpty ? title : "\(title) · \(author)" }
}

private struct BookReadingIndex: Hashable {
    var sentences: [String] = []
    var chapterStarts: [Int] = []
    var chapterBySentence: [Int: Int] = [:]

    init(chapters: [BookChapter]) {
        for (index, chapter) in chapters.enumerated() {
            let start = sentences.count
            chapterStarts.append(start)
            if chapterBySentence[start] == nil { chapterBySentence[start] = index }
            sentences.append(contentsOf: SentenceSplitter.split(chapter.text))
        }
    }
}

struct BookChapter: Codable, Hashable, Identifiable, Sendable {
    var id: Int
    var title: String
    var text: String
}

enum SentenceSplitter {
    static func split(_ text: String) -> [String] {
        let tokenizer = NLTokenizer(unit: .sentence)
        tokenizer.string = text
        var result: [String] = []
        tokenizer.enumerateTokens(in: text.startIndex..<text.endIndex) { range, _ in
            let sentence = String(text[range]).trimmingCharacters(in: .whitespacesAndNewlines)
            if !sentence.isEmpty {
                if let previous = result.last,
                   ["”", "\"", "»", "’"].contains(String(previous.suffix(1))),
                   isDialogueAttribution(sentence) {
                    result[result.count - 1] += " " + sentence
                } else {
                    result.append(sentence)
                }
            }
            return true
        }
        return result.isEmpty && !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? [text.trimmingCharacters(in: .whitespacesAndNewlines)] : result
    }

    private static func isDialogueAttribution(_ sentence: String) -> Bool {
        let words = sentence.split { !$0.isLetter && $0 != "'" }.map(String.init)
        guard let subject = words.first, words.count > 1 else { return false }
        let pronouns: Set<String> = ["he", "she", "they", "i", "we", "you"]
        let verbs: Set<String> = ["added", "answered", "asked", "cried", "exclaimed", "muttered",
                                  "replied", "said", "shouted", "whispered"]
        let isPronoun = pronouns.contains(subject.lowercased())
        let isName = subject.first?.isUppercase == true && subject.dropFirst().allSatisfy(\.isLetter)
        guard isPronoun || isName else { return false }
        return words.dropFirst().prefix(3).contains { verbs.contains($0.lowercased()) }
    }
}
