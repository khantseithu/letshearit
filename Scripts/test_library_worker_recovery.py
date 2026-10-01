import os
import json
import subprocess
import tempfile
import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parent.parent


class LibraryWorkerRecoveryTests(unittest.TestCase):
    def test_worker_failure_retries_current_sentence(self):
        with tempfile.TemporaryDirectory(prefix="letshearit-library-worker-") as temp_dir:
            root = Path(temp_dir) / "project"
            support = Path(temp_dir) / "support"
            python = root / ".venv" / "bin" / "python"
            worker_script = root / "Scripts" / "tts_worker.py"
            binary = Path(temp_dir) / "library-worker-recovery-checks"
            python.parent.mkdir(parents=True)
            worker_script.parent.mkdir(parents=True)
            worker_script.write_text("# fake worker entry point\n")
            python.write_text(
                "#!/bin/sh\n"
                "while IFS= read -r request; do\n"
                "  printf '%s\\n' \"$request\" >> \"$LETSHEARIT_ROOT/commands.log\"\n"
                "done\n"
            )
            python.chmod(0o755)

            subprocess.run(
                [
                    "swiftc",
                    "Sources/LetsHearIt/Domain.swift",
                    "Sources/LetsHearIt/BookImporter.swift",
                    "Sources/LetsHearIt/LibraryStore.swift",
                    "Sources/LetsHearIt/SpeechServices.swift",
                    "Sources/LetsHearIt/LibraryModel.swift",
                    "Scripts/test_library_worker_recovery.swift",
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
            environment["LETSHEARIT_ROOT"] = str(root)
            environment["LETSHEARIT_SUPPORT"] = str(support)
            subprocess.run([str(binary)], cwd=ROOT, env=environment, check=True, timeout=15)

            commands = [json.loads(line) for line in (root / "commands.log").read_text().splitlines()]
            generate_requests = [request for request in commands if request["command"] == "generate"]
            cancel_ids = {request["id"] for request in commands if request["command"] == "cancel"}
            self.assertEqual(len(generate_requests), 4, commands)
            self.assertEqual(generate_requests[0]["id"], generate_requests[1]["id"])
            self.assertNotEqual(generate_requests[2]["id"], generate_requests[3]["id"])
            self.assertIn(generate_requests[0]["id"], cancel_ids)
            self.assertIn(generate_requests[2]["id"], cancel_ids)


if __name__ == "__main__":
    unittest.main()
