import json
import os
import queue
import subprocess
import tempfile
import threading
import time
import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parent.parent
SHORT = [
    "She waited.",
    "The door opened.",
    "Rain tapped softly.",
    "He smiled.",
    "The lamp flickered.",
    "Someone knocked twice.",
    "The train stopped.",
    "They turned around.",
]
ORDINARY = [
    "Mara checked the clock at 7:45, then folded the letter and put it beside the blue cup.",
    "On Tuesday, Daniel bought three tickets for the 8:10 train and called his sister from the station.",
    "The old map showed River Street, but the new sign pointed toward the library on Pine Avenue.",
    """“I counted twelve boxes,” Lena said, “and every one of them has your name on it.”""",
    "By 1998, the small workshop had grown into a company with offices in Boston and Edinburgh.",
    "Mr. Alvarez opened chapter four and read the paragraph again, slowly, before answering the question.",
    "The recipe needs 250 grams of flour, two eggs, and a little more than half a cup of milk.",
    "At noon, Priya sent a message to Robert explaining why the meeting had moved to Thursday.",
]
LONG = [
    "“We should leave before sunrise,” Naomi said, “because the bridge closes at six, and the detour adds nearly forty miles to the drive.”",
    "When Oliver reached the station, he found a note from Dr. Chen explaining that the appointment had moved from March 12 to March 21.",
    "Although the first chapter seemed simple, its final pages introduced three families, a missing letter, and a question nobody could answer.",
    "“I remember the summer of 1987,” Elena whispered, “when our neighbor Mr. Bell brought a telescope outside and showed us Saturn.”",
    "The committee reviewed 146 applications over four weeks, then asked Jordan Lee to return on Friday with a revised budget and timeline.",
    "Before the storm arrived, Captain Morris checked the radio, counted the crew, and told each passenger where to find the emergency lights.",
    "Ravi wondered whether the tiny bookstore on King Street would still be open, since its owner had mentioned retiring at the end of October.",
    "“There are two ways to reach the village,” Amira explained, “but the northern road is safer when the river rises after heavy rain.”",
]


@unittest.skipUnless(os.environ.get("LETSHEARIT_RUN_LIVE_TTS") == "1", "set LETSHEARIT_RUN_LIVE_TTS=1 to run the installed-model benchmark")
class LiveTTSPerformanceBenchmark(unittest.TestCase):
    def test_warm_model_sustains_more_than_two_times_audio_rate_offline(self):
        python = ROOT / ".venv" / "bin" / "python"
        worker = ROOT / "Scripts" / "tts_worker.py"
        model_key = os.environ.get("LETSHEARIT_LIVE_MODEL", "kokoro")
        voice = "chatterbox_default" if model_key == "chatterbox" else "af_heart"
        environment = os.environ.copy()
        environment["HF_HUB_OFFLINE"] = "1"
        environment["TRANSFORMERS_OFFLINE"] = "1"
        responses = queue.Queue()
        requests = []
        for group, sentences in (("short", SHORT), ("ordinary", ORDINARY), ("long", LONG)):
            for index, text in enumerate(sentences):
                requests.append({"command": "generate", "id": f"bench-{group}-{index}",
                                 "text": text, "voice": voice, "model": model_key})

        with tempfile.TemporaryDirectory(prefix="letshearit-tts-benchmark-") as directory, \
                tempfile.TemporaryFile(mode="w+b") as diagnostics:
            output_directory = Path(directory) / "Audio"
            process = subprocess.Popen(
                [str(python), str(worker)], stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                stderr=diagnostics, text=True, bufsize=1, env=environment,
            )

            def read_events():
                for line in process.stdout:
                    responses.put((time.monotonic(), line))

            reader = threading.Thread(target=read_events, daemon=True)
            reader.start()
            start = time.monotonic()
            for request in requests:
                request["outputDirectory"] = str(output_directory)
                process.stdin.write(json.dumps(request) + "\n")
            process.stdin.flush()

            ready_at = None
            audio_times = []
            audio_duration = 0.0
            audio_paths = []
            peak_rss_kib = 0
            try:
                while len(audio_times) < len(requests):
                    try:
                        received_at, line = responses.get(timeout=0.2)
                    except queue.Empty:
                        if process.poll() is not None:
                            self.fail("The offline worker exited during the benchmark.")
                        rss = subprocess.run(
                            ["ps", "-o", "rss=", "-p", str(process.pid)],
                            capture_output=True, text=True, check=False,
                        ).stdout.strip()
                        if rss.isdigit():
                            peak_rss_kib = max(peak_rss_kib, int(rss))
                        continue

                    event = json.loads(line)
                    if event["type"] == "ready":
                        ready_at = received_at
                    elif event["type"] == "audio":
                        audio_times.append(received_at)
                        audio_duration += event["duration"]
                        audio_paths.append(Path(event["path"]))
                    elif event["type"] == "error":
                        self.fail(event.get("message", "Offline synthesis failed."))
                    rss = subprocess.run(
                        ["ps", "-o", "rss=", "-p", str(process.pid)],
                        capture_output=True, text=True, check=False,
                    ).stdout.strip()
                    if rss.isdigit():
                        peak_rss_kib = max(peak_rss_kib, int(rss))

                self.assertIsNotNone(ready_at, "The worker did not report model readiness.")
                self.assertEqual(len(audio_paths), len(requests))
                self.assertTrue(all(path.is_file() and path.stat().st_size > 44 for path in audio_paths))
                first_latency = audio_times[0] - ready_at
                warm_wall = audio_times[-1] - ready_at
                throughput = audio_duration / warm_wall
                inter_result_gaps = [later - earlier for earlier, later in zip(audio_times, audio_times[1:])]
                report = {
                    "model": model_key,
                    "sentence_count": len(requests),
                    "model_load_and_voice_warmup_seconds": round(ready_at - start, 3),
                    "first_warm_sentence_seconds": round(first_latency, 3),
                    "generated_audio_seconds": round(audio_duration, 2),
                    "warm_generation_wall_seconds": round(warm_wall, 3),
                    "audio_real_time_factor": round(throughput, 2),
                    "maximum_inter_result_gap_seconds": round(max(inter_result_gaps), 3),
                    "peak_worker_rss_mib": round(peak_rss_kib / 1024, 1),
                    "playback_target_real_time_factor": 2.0,
                }
                print(json.dumps(report, indent=2))
                self.assertGreaterEqual(throughput, 2.0, report)
            finally:
                if process.poll() is None:
                    process.stdin.write(json.dumps({"command": "quit"}) + "\n")
                    process.stdin.flush()
                    process.wait(timeout=10)
                if process.stdin and not process.stdin.closed:
                    process.stdin.close()
                if process.stdout:
                    process.stdout.close()


if __name__ == "__main__":
    unittest.main()
