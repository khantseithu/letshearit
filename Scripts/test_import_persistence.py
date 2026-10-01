import subprocess
import tempfile
import unittest
import zipfile
from pathlib import Path


ROOT = Path(__file__).resolve().parent.parent


def write_epub(path: Path) -> None:
    container = """<?xml version="1.0"?>
    <container xmlns="urn:oasis:names:tc:opendocument:xmlns:container"><rootfiles>
      <rootfile full-path="OPS/package.opf" media-type="application/oebps-package+xml"/>
    </rootfiles></container>"""
    package = """<?xml version="1.0"?>
    <package xmlns="http://www.idpf.org/2007/opf" version="3.0"><metadata>
      <dc:title xmlns:dc="http://purl.org/dc/elements/1.1/">Persistent EPUB</dc:title>
    </metadata><manifest>
      <item id="chapter" href="chapter.xhtml" media-type="application/xhtml+xml"/>
    </manifest><spine><itemref idref="chapter"/></spine></package>"""
    with zipfile.ZipFile(path, "w") as archive:
        archive.writestr("mimetype", "application/epub+zip", compress_type=zipfile.ZIP_STORED)
        archive.writestr("META-INF/container.xml", container)
        archive.writestr("OPS/package.opf", package)
        archive.writestr("OPS/chapter.xhtml", "<html><body><p>Persistent EPUB sentence.</p></body></html>")


class ImportPersistenceTests(unittest.TestCase):
    def test_epub_and_pdf_reopen_after_originals_are_removed(self):
        with tempfile.TemporaryDirectory(prefix="letshearit-import-persistence-") as directory:
            root = Path(directory)
            epub = root / "original.epub"
            pdf = root / "original.pdf"
            support = root / "support"
            binary = root / "import-persistence-checks"
            write_epub(epub)

            subprocess.run(
                [
                    "swiftc",
                    "Sources/LetsHearIt/Domain.swift",
                    "Sources/LetsHearIt/BookImporter.swift",
                    "Sources/LetsHearIt/LibraryStore.swift",
                    "Scripts/test_import_persistence.swift",
                    "-framework",
                    "AppKit",
                    "-framework",
                    "CoreText",
                    "-framework",
                    "NaturalLanguage",
                    "-framework",
                    "PDFKit",
                    "-framework",
                    "CryptoKit",
                    "-lsqlite3",
                    "-o",
                    str(binary),
                ],
                cwd=ROOT,
                check=True,
            )
            subprocess.run([str(binary), str(epub), str(pdf), str(support)], cwd=ROOT, check=True)


if __name__ == "__main__":
    unittest.main()
