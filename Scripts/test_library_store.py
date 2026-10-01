import subprocess
import tempfile
import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parent.parent


class LibraryStoreTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.temp_dir = tempfile.TemporaryDirectory(prefix="letshearit-store-tests-")
        cls.temp_path = Path(cls.temp_dir.name)
        cls.binary = cls.temp_path / "library-store-checks"
        subprocess.run(
            ["swiftc", "Sources/LetsHearIt/Domain.swift", "Sources/LetsHearIt/LibraryStore.swift",
             "Scripts/test_library_store.swift", "-lsqlite3", "-o", str(cls.binary)],
            cwd=ROOT, check=True,
        )

    @classmethod
    def tearDownClass(cls):
        cls.temp_dir.cleanup()

    def test_clearing_audio_preserves_book_source_text_and_progress(self):
        support = Path(self.temp_dir.name) / "isolated-support"
        subprocess.run([str(self.binary), str(support)], cwd=ROOT, check=True)


if __name__ == "__main__":
    unittest.main()
