import os
import subprocess
import tempfile
import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parent.parent


class WorkerInstallTests(unittest.TestCase):
    def test_runtime_install_checks_model_location_and_size(self):
        with tempfile.TemporaryDirectory(prefix="letshearit-worker-install-") as temp_dir:
            root = Path(temp_dir)
            scripts = root / "Scripts"
            scripts.mkdir()
            (scripts / "tts_worker.py").write_text("# fake worker entry point\n")
            (scripts / "setup-local-tts.sh").write_text(
                "#!/bin/sh\n"
                "mkdir -p \"$LETSHEARIT_ROOT/.venv/bin\"\n"
                "cp \"$LETSHEARIT_ROOT/fake-python\" \"$LETSHEARIT_ROOT/.venv/bin/python\"\n"
            )
            fake_python = root / "fake-python"
            fake_python.write_text(
                "#!/bin/sh\n"
                "printf '{\"type\":\"status\",\"state\":\"waiting\"}\\n'\n"
                "while IFS= read -r request; do\n"
                "  case \"$request\" in\n"
                "    *check*) printf '{\"type\":\"model\",\"installed\":false,\"sizeBytes\":123,\"destination\":\"/tmp/local-model-cache\"}\\n' ;;\n"
                "    *quit*) exit 0 ;;\n"
                "  esac\n"
                "done\n"
            )
            fake_python.chmod(0o755)

            binary = root / "worker-install-checks"
            subprocess.run(
                [
                    "swiftc",
                    "Sources/LetsHearIt/SpeechServices.swift",
                    "Scripts/test_worker_install.swift",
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
            environment["HF_HUB_CACHE"] = str(root / "custom-cache")
            subprocess.run([str(binary)], cwd=ROOT, env=environment, check=True, timeout=10)


if __name__ == "__main__":
    unittest.main()
