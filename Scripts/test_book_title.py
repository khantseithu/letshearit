import subprocess
import tempfile
import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parent.parent


class BookTitleTests(unittest.TestCase):
    def test_titles_are_capped_with_an_ellipsis_at_grapheme_boundaries(self):
        with tempfile.TemporaryDirectory(prefix="letshearit-book-title-") as directory:
            binary = Path(directory) / "book-title-checks"
            subprocess.run(
                ["swiftc", "Sources/LetsHearIt/Domain.swift", "Scripts/test_book_title.swift",
                 "-framework", "NaturalLanguage", "-o", str(binary)],
                cwd=ROOT,
                check=True,
            )
            subprocess.run([str(binary)], cwd=ROOT, check=True)


if __name__ == "__main__":
    unittest.main()
