import Foundation

@main
enum BookTitleChecks {
    static func main() {
        let exactLimit = String(repeating: "A", count: 48)
        guard BookTitle.truncated(exactLimit) == exactLimit else {
            fatalError("A title at the display limit was changed.")
        }

        let longTitle = String(repeating: "B", count: 70)
        let shortened = BookTitle.truncated(longTitle)
        guard shortened == String(longTitle.prefix(47)) + "…", shortened.count == 48 else {
            fatalError("A long title was not truncated to 48 characters with an ellipsis.")
        }

        let familyEmoji = "👨‍👩‍👧‍👦"
        let unicodeTitle = String(repeating: familyEmoji, count: 50)
        let shortenedUnicode = BookTitle.truncated(unicodeTitle)
        guard shortenedUnicode == String(unicodeTitle.prefix(47)) + "…", shortenedUnicode.count == 48 else {
            fatalError("A Unicode title was not truncated at a grapheme boundary.")
        }
    }
}
