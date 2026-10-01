import Foundation

@main
enum SentenceSplitterTests {
    static func main() {
        assertSentences(
            "Dr. Rivera packed 3.14 meters of cable. Next, she checked the label, e.g. the serial number.",
            ["Dr. Rivera packed 3.14 meters of cable.", "Next, she checked the label, e.g. the serial number."],
            "abbreviations and decimal numbers"
        )
        assertSentences("“Ready?” she asked. Yes!", ["“Ready?” she asked.", "Yes!"], "quoted dialogue")
        assertSentences("“Go,” Alice said. “Wait.” Then they left.",
                        ["“Go,” Alice said.", "“Wait.”", "Then they left."],
                        "named attribution and following sentence")
        assertSentences(" \n\t ", [], "whitespace-only text")
        print("Sentence splitter checks passed.")
    }

    private static func assertSentences(_ text: String, _ expected: [String], _ name: String) {
        let actual = SentenceSplitter.split(text)
        guard actual == expected else {
            fputs("\(name): expected \(expected), got \(actual)\n", stderr)
            exit(1)
        }
    }
}
