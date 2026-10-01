import subprocess
import tempfile
import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parent.parent


class SpeechPlayerTests(unittest.TestCase):
    def test_sentence_completion_waits_for_audio_playback(self):
        with tempfile.TemporaryDirectory(prefix="letshearit-player-tests-") as temp_dir:
            binary = Path(temp_dir) / "speech-player-checks"
            subprocess.run(
                ["swiftc", "Sources/LetsHearIt/SpeechServices.swift", "Scripts/test_speech_player.swift",
                 "-framework", "AVFoundation", "-framework", "CoreAudio", "-framework", "Combine", "-o", str(binary)],
                cwd=ROOT, check=True,
            )
            subprocess.run([str(binary)], cwd=ROOT, check=True, timeout=10)


if __name__ == "__main__":
    unittest.main()
