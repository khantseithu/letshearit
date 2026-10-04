import subprocess
import tempfile
import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parent.parent


class BookReadingIndexTests(unittest.TestCase):
    def test_multiple_books_reuse_indexes_and_keep_correct_chapter_targets(self):
        with tempfile.TemporaryDirectory(prefix="letshearit-reading-index-") as directory:
            binary = Path(directory) / "reading-index-checks"
            subprocess.run(
                ["swiftc", "Sources/LetsHearIt/Domain.swift", "Scripts/test_book_reading_index.swift",
                 "-framework", "NaturalLanguage", "-o", str(binary)], cwd=ROOT, check=True,
            )
            subprocess.run([str(binary)], cwd=ROOT, check=True, timeout=15)


if __name__ == "__main__":
    unittest.main()
