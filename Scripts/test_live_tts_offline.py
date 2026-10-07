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


@unittest.skipUnless(os.environ.get("LETSHEARIT_RUN_LIVE_TTS") == "1", "set LETSHEARIT_RUN_LIVE_TTS=1 to run the installed-model check")
class LiveOfflineTTSIntegrationTests(unittest.TestCase):
    def test_installed_model_loads_and_synthesizes_with_network_disabled(self):
        python = ROOT / ".venv" / "bin" / "python"
        worker = ROOT / "Scripts" / "tts_worker.py"
        model_key = os.environ.get("LETSHEARIT_LIVE_MODEL", "kokoro")
        voice = "chatterbox_default" if model_key == "chatterbox" else "af_heart"
        environment = os.environ.copy()
        environment.pop("HF_HUB_OFFLINE", None)
        environment.pop("TRANSFORMERS_OFFLINE", None)
        events = queue.Queue()

        with tempfile.TemporaryDirectory(prefix="letshearit-live-offline-") as directory, \
                tempfile.TemporaryFile(mode="w+b") as diagnostics:
            injection = Path(directory) / "sitecustomize.py"
            injection.write_text(
                "import builtins, errno, os, sys, socket\n"
                "def deny_network(*args, **kwargs): raise RuntimeError('Network access is disabled for this test.')\n"
                "socket.socket.connect = deny_network\n"
                "socket.create_connection = deny_network\n"
                "original_import = builtins.__import__\n"
                "def intercepted_import(name, globals=None, locals=None, fromlist=(), level=0):\n"
                "    module = original_import(name, globals, locals, fromlist, level)\n"
                "    if name == 'mlx_audio.tts.utils' and not getattr(module, '_letshearit_wrapped', False):\n"
                "        original_load_model = module.load_model\n"
                "        def load_model(*args, **kwargs):\n"
                "            if os.environ.get('HF_HUB_OFFLINE') != '1' or os.environ.get('TRANSFORMERS_OFFLINE') != '1':\n"
                "                raise RuntimeError('The worker did not enforce offline mode before model loading.')\n"
                "            model = original_load_model(*args, **kwargs)\n"
                "            class InjectedModel:\n"
                "                def __getattr__(self, name): return getattr(model, name)\n"
                "                def generate(self, *args, **kwargs):\n"
                "                    if os.environ.get('HF_HUB_OFFLINE') != '1' or os.environ.get('TRANSFORMERS_OFFLINE') != '1':\n"
                "                        raise RuntimeError('The worker left offline mode during synthesis.')\n"
                "                    if os.environ.get('LETSHEARIT_INJECT_ENOSPC_ONCE') == '1':\n"
                "                        os.environ['LETSHEARIT_INJECT_ENOSPC_ONCE'] = '0'\n"
                "                        raise OSError(errno.ENOSPC, 'injected disk-full failure')\n"
                "                    return model.generate(*args, **kwargs)\n"
                "            return InjectedModel()\n"
                "        module.load_model = load_model\n"
                "        module._letshearit_wrapped = True\n"
                "    return module\n"
                "builtins.__import__ = intercepted_import\n"
            )
            environment["PYTHONPATH"] = os.pathsep.join([directory, str(ROOT / "Scripts")])
            environment["LETSHEARIT_INJECT_ENOSPC_ONCE"] = "1"
            process = subprocess.Popen(
                [str(python), str(worker)], stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                stderr=diagnostics, text=True, bufsize=1, env=environment,
            )
            reader = threading.Thread(
                target=lambda: [events.put(line) for line in process.stdout], daemon=True
            )
            reader.start()

            def send(command):
                command.setdefault("model", model_key)
                process.stdin.write(json.dumps(command) + "\n")
                process.stdin.flush()

            def next_event(timeout=180):
                deadline = time.monotonic() + timeout
                while time.monotonic() < deadline:
                    try:
                        return json.loads(events.get(timeout=0.25))
                    except queue.Empty:
                        if process.poll() is not None:
                            break
                self.fail("The offline worker did not answer before the timeout.")

            try:
                send({"command": "check"})
                checked = None
                while checked is None:
                    event = next_event()
                    if event["type"] == "model":
                        checked = event
                    elif event["type"] == "error":
                        self.fail(event.get("message", "Local model check failed."))
                self.assertTrue(checked["installed"], "Install the pinned voice model before this check.")
                self.assertGreater(checked["sizeBytes"], 0)

                output_directory = Path(directory) / "Audio"
                send({"command": "generate", "id": "injected-disk-full",
                      "text": "A short sentence synthesized without network access.",
                      "voice": voice, "outputDirectory": str(output_directory)})
                ready = False
                injected_error = None
                while injected_error is None:
                    event = next_event()
                    if event["type"] == "ready":
                        ready = event["sizeBytes"] > 0
                    elif event["type"] == "error":
                        injected_error = event

                self.assertTrue(ready, "The loaded model did not report its measured size before injection.")
                self.assertEqual(injected_error["id"], "injected-disk-full")
                self.assertEqual(injected_error["message"],
                                 "Not enough free disk space to generate speech. Free some space, then try again.")
                self.assertEqual(list(output_directory.iterdir()), [],
                                 "The injected failure left a partial audio file behind.")

                send({"command": "generate", "id": "offline-validation-retry",
                      "text": "A short sentence synthesized without network access.",
                      "voice": voice, "outputDirectory": str(output_directory)})
                audio = None
                while audio is None:
                    event = next_event()
                    if event["type"] == "audio":
                        audio = event
                    elif event["type"] == "error":
                        self.fail(event.get("message", "Offline speech generation retry failed."))
                self.assertGreater(audio["duration"], 0)
                self.assertGreater(Path(audio["path"]).stat().st_size, 44)
            finally:
                if process.poll() is None:
                    try:
                        send({"command": "quit"})
                        process.wait(timeout=10)
                    except (BrokenPipeError, subprocess.TimeoutExpired):
                        process.terminate()
                        process.wait(timeout=5)
                if process.stdin and not process.stdin.closed:
                    process.stdin.close()
                if process.stdout:
                    process.stdout.close()


if __name__ == "__main__":
    unittest.main()
