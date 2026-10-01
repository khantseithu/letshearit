import subprocess
import tempfile
import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parent.parent


class PlaybackSpeedTests(unittest.TestCase):
    def test_saved_speed_is_restored_and_limited(self):
        with tempfile.TemporaryDirectory(prefix="letshearit-speed-tests-") as temp_dir:
            binary = Path(temp_dir) / "playback-speed-checks"
            subprocess.run(
                ["swiftc", "Sources/LetsHearIt/Domain.swift", "Scripts/test_playback_speed.swift",
                 "-framework", "NaturalLanguage", "-o", str(binary)],
                cwd=ROOT, check=True,
            )
            subprocess.run([str(binary)], cwd=ROOT, check=True, timeout=10)


if __name__ == "__main__":
    unittest.main()
