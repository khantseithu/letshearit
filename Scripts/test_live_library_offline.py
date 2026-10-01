import os
import subprocess
import tempfile
import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parent.parent


@unittest.skipUnless(os.environ.get("LETSHEARIT_RUN_LIVE_TTS") == "1", "set LETSHEARIT_RUN_LIVE_TTS=1 to run the installed-model check")
class LiveOfflineLibraryTests(unittest.TestCase):
    def test_library_model_generates_seek_targets_offline_without_playing_audio(self):
        with tempfile.TemporaryDirectory(prefix="letshearit-live-library-") as directory:
            root = Path(directory)
            support = root / "support"
            binary = root / "live-offline-library-checks"
            subprocess.run(
                [
                    "swiftc",
                    "Sources/LetsHearIt/Domain.swift",
                    "Sources/LetsHearIt/BookImporter.swift",
                    "Sources/LetsHearIt/LibraryStore.swift",
                    "Sources/LetsHearIt/SpeechServices.swift",
                    "Sources/LetsHearIt/LibraryModel.swift",
                    "Scripts/test_live_library_offline.swift",
                    "-framework",
                    "AppKit",
                    "-framework",
                    "SwiftUI",
                    "-framework",
                    "PDFKit",
                    "-framework",
                    "NaturalLanguage",
                    "-framework",
                    "AVFoundation",
                    "-framework",
                    "CoreAudio",
                    "-framework",
                    "Combine",
                    "-lsqlite3",
                    "-o",
                    str(binary),
                ],
                cwd=ROOT,
                check=True,
            )
            environment = os.environ.copy()
            environment["LETSHEARIT_ROOT"] = str(ROOT)
            environment["LETSHEARIT_SUPPORT"] = str(support)
            environment["HF_HUB_OFFLINE"] = "1"
            environment["TRANSFORMERS_OFFLINE"] = "1"
            subprocess.run([str(binary)], cwd=ROOT, env=environment, check=True, timeout=90)


if __name__ == "__main__":
    unittest.main()
