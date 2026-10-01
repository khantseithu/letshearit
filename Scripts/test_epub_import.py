import base64
import subprocess
import tempfile
import unittest
import zipfile
from pathlib import Path


ROOT = Path(__file__).resolve().parent.parent


def write_epub(path: Path, *, ncx: bool = False, unsafe: bool = False,
               oversized: bool = False, title: str = "Test") -> None:
    if unsafe:
        with zipfile.ZipFile(path, "w") as archive:
            archive.writestr("../escape.txt", "unsafe")
        return

    container = """<?xml version="1.0"?>
    <container xmlns="urn:oasis:names:tc:opendocument:xmlns:container"><rootfiles>
      <rootfile full-path="OPS/package.opf" media-type="application/oebps-package+xml"/>
    </rootfiles></container>"""
    cover = base64.b64decode("iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+a2ioAAAAASUVORK5CYII=")
    if ncx:
        package = """<?xml version="1.0"?>
        <package xmlns="http://www.idpf.org/2007/opf" version="2.0"><metadata>
          <dc:title xmlns:dc="http://purl.org/dc/elements/1.1/">Test</dc:title>
          <meta name="cover" content="cover-image"/>
        </metadata><manifest>
          <item id="chapter" href="Text/chapter.xhtml" media-type="application/xhtml+xml"/>
          <item id="ncx" href="toc.ncx" media-type="application/x-dtbncx+xml"/>
          <item id="cover-image" href="Images/cover.png" media-type="image/png"/>
        </manifest><spine toc="ncx"><itemref idref="chapter"/></spine></package>"""
        toc = """<?xml version="1.0"?>
        <ncx xmlns="http://www.daisy.org/z3986/2005/ncx/"><navMap><navPoint id="p1">
          <navLabel><text>NCX chapter label</text></navLabel><content src="Text/chapter.xhtml"/>
        </navPoint></navMap></ncx>"""
        members = {
            "mimetype": "application/epub+zip",
            "META-INF/container.xml": container,
            "OPS/package.opf": package,
            "OPS/toc.ncx": toc,
            "OPS/Images/cover.png": cover,
            "OPS/Text/chapter.xhtml": "<html><body><h1>Fallback heading</h1><p>NCX chapter text.</p></body></html>",
        }
    else:
        package = """<?xml version="1.0"?>
        <package xmlns="http://www.idpf.org/2007/opf" version="3.0"><metadata>
          <dc:title xmlns:dc="http://purl.org/dc/elements/1.1/">Test</dc:title>
        </metadata><manifest>
          <item id="nav" href="nav.xhtml" media-type="application/xhtml+xml" properties="nav"/>
          <item id="cover" href="Images/cover.png" media-type="image/png" properties="cover-image"/>
          <item id="first" href="Text/first.xhtml" media-type="application/xhtml+xml"/>
          <item id="second" href="Text/second.xhtml" media-type="application/xhtml+xml"/>
        </manifest><spine><itemref idref="second"/><itemref idref="first"/></spine></package>"""
        toc = """<?xml version="1.0"?>
        <html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops">
          <body><nav epub:type="toc"><ol>
            <li><a href="Text/first.xhtml">First from TOC</a></li>
            <li><a href="Text/second.xhtml">Second from TOC</a></li>
          </ol></nav></body>
        </html>"""
        members = {
            "mimetype": "application/epub+zip",
            "META-INF/container.xml": container,
            "OPS/package.opf": package,
            "OPS/nav.xhtml": toc,
            "OPS/Images/cover.png": cover,
            "OPS/Text/first.xhtml": "<html><body><h1>First heading</h1><p>First chapter text.</p></body></html>",
            "OPS/Text/second.xhtml": "<html><body><h1>Second heading</h1><p>Second chapter text.</p><script>hidden script</script></body></html>",
        }

    for name, content in members.items():
        if name.endswith("package.opf"):
            members[name] = content.replace(">Test</dc:title>", f">{title}</dc:title>")
    if oversized:
        chapter_path = next(name for name in members if name.endswith("second.xhtml"))
        members[chapter_path] = "<html><body>" + "oversized " * 3_500_000 + "</body></html>"

    with zipfile.ZipFile(path, "w") as archive:
        for name, content in members.items():
            compression = zipfile.ZIP_STORED if name == "mimetype" else zipfile.ZIP_DEFLATED
            archive.writestr(name, content, compress_type=compression)


class EPUBImportTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.temp_dir = tempfile.TemporaryDirectory(prefix="letshearit-epub-tests-")
        cls.temp_path = Path(cls.temp_dir.name)
        cls.binary = cls.temp_path / "epub-import-checks"
        subprocess.run(
            ["swiftc", "Sources/LetsHearIt/Domain.swift", "Sources/LetsHearIt/BookImporter.swift",
             "Scripts/test_epub_import.swift", "-framework", "NaturalLanguage", "-framework", "PDFKit",
             "-framework", "AppKit", "-framework", "CryptoKit", "-o", str(cls.binary)],
            cwd=ROOT, check=True,
        )
        for name, options in (("epub3", {}), ("ncx", {"ncx": True}), ("unsafe", {"unsafe": True}),
                              ("oversized", {"oversized": True})):
            fixture = cls.temp_path / f"{name}.epub"
            write_epub(fixture, **options)
            setattr(cls, name, fixture)
        cls.malformed = cls.temp_path / "malformed.epub"
        cls.malformed.write_bytes(b"not a valid EPUB archive")

    @classmethod
    def tearDownClass(cls):
        cls.temp_dir.cleanup()

    def run_check(self, fixture: Path, case: str) -> None:
        subprocess.run([str(self.binary), str(fixture), case], cwd=ROOT, check=True)

    def test_epub3_uses_toc_labels_and_spine_order(self):
        self.run_check(self.epub3, "epub3")

    def test_epub2_ncx_navigation(self):
        self.run_check(self.ncx, "ncx")

    def test_unsafe_archive_path_is_rejected(self):
        self.run_check(self.unsafe, "unsafe")

    def test_unreasonably_large_decompressed_chapter_is_rejected(self):
        self.run_check(self.oversized, "oversized")

    def test_malformed_archive_returns_a_useful_import_error(self):
        self.run_check(self.malformed, "malformed")

    def test_duplicate_import_reuses_the_existing_library_copy(self):
        self.run_check(self.epub3, "duplicate")

    def test_failed_copy_does_not_leave_partial_library_data(self):
        fixture = self.temp_path / "failed-copy" / "book.epub"
        fixture.parent.mkdir()
        write_epub(fixture)
        self.run_check(fixture, "failed-copy")

    def test_epub3_cover_image_is_extracted(self):
        self.run_check(self.epub3, "cover")

    def test_epub2_legacy_cover_metadata_is_extracted(self):
        self.run_check(self.ncx, "cover")


if __name__ == "__main__":
    unittest.main()
