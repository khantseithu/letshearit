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

struct Book: Identifiable, Codable, Hashable {
    var id: UUID
    var title: String
    var author: String
    var format: String
    var sourcePath: String
    var importedAt: Date
    var chapters: [BookChapter]
    var voice: String
    var progress: Int
    var coverPath: String? = nil

    var sentences: [String] { chapters.flatMap { SentenceSplitter.split($0.text) } }
    var chapterStarts: [Int] {
        var result: [Int] = []
        var index = 0
        for chapter in chapters {
            result.append(index)
            index += SentenceSplitter.split(chapter.text).count
        }
        return result
    }
    var displayName: String { author.isEmpty ? title : "\(title) · \(author)" }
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
