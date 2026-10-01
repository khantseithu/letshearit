import subprocess
import tempfile
import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parent.parent


class PDFImportTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.temp_dir = tempfile.TemporaryDirectory(prefix="letshearit-pdf-tests-")
        cls.temp_path = Path(cls.temp_dir.name)
        cls.binary = cls.temp_path / "pdf-import-checks"
        subprocess.run(
            ["swiftc", "Sources/LetsHearIt/Domain.swift", "Sources/LetsHearIt/BookImporter.swift",
             "Scripts/test_pdf_import.swift", "-framework", "NaturalLanguage", "-framework", "PDFKit",
             "-framework", "AppKit", "-framework", "CoreText", "-framework", "CryptoKit",
             "-o", str(cls.binary)],
            cwd=ROOT, check=True,
        )
        cls.text_pdf = cls.temp_path / "readable.pdf"
        cls.scan_pdf = cls.temp_path / "scanned.pdf"
        cls.short_pdf = cls.temp_path / "short-readable.pdf"
        subprocess.run([str(cls.binary), str(cls.text_pdf), "create-text"], cwd=ROOT, check=True)
        subprocess.run([str(cls.binary), str(cls.scan_pdf), "create-scan"], cwd=ROOT, check=True)
        subprocess.run([str(cls.binary), str(cls.short_pdf), "create-short"], cwd=ROOT, check=True)

    @classmethod
    def tearDownClass(cls):
        cls.temp_dir.cleanup()

    def test_text_pdf_keeps_page_navigation_and_removes_repeated_headers(self):
        subprocess.run([str(self.binary), str(self.text_pdf), "text"], cwd=ROOT, check=True)

    def test_image_only_pdf_is_rejected_as_scanned(self):
        subprocess.run([str(self.binary), str(self.scan_pdf), "scan"], cwd=ROOT, check=True)

    def test_short_text_pdf_is_not_mistaken_for_a_scan(self):
        subprocess.run([str(self.binary), str(self.short_pdf), "short"], cwd=ROOT, check=True)


if __name__ == "__main__":
    unittest.main()
