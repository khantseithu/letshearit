import os
import subprocess
import tempfile
import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parent.parent


class WorkerProcessTests(unittest.TestCase):
    def test_clean_unexpected_exit_is_reported(self):
        with tempfile.TemporaryDirectory(prefix="letshearit-worker-process-") as temp_dir:
            root = Path(temp_dir)
            python = root / ".venv" / "bin" / "python"
            worker_script = root / "Scripts" / "tts_worker.py"
            binary = root / "worker-process-checks"
            python.parent.mkdir(parents=True)
            worker_script.parent.mkdir(parents=True)
            worker_script.write_text("# fake worker entry point\n")
            python.write_text(
                "#!/bin/sh\n"
                "printf '{\"type\":\"status\",\"state\":\"waiting\"}\\n'\n"
                "IFS= read -r request || exit 23\n"
                "exit 0\n"
            )
            python.chmod(0o755)

            subprocess.run(
                [
                    "swiftc",
                    "Sources/LetsHearIt/SpeechServices.swift",
                    "Scripts/test_worker_process.swift",
                    "-framework",
                    "AVFoundation",
                    "-framework",
                    "CoreAudio",
                    "-framework",
                    "Combine",
                    "-o",
                    str(binary),
                ],
                cwd=ROOT,
                check=True,
            )
            environment = os.environ.copy()
            environment["LETSHEARIT_ROOT"] = str(root)
            subprocess.run([str(binary)], cwd=ROOT, env=environment, check=True, timeout=10)


if __name__ == "__main__":
    unittest.main()
