import errno
import os
import sys
import tempfile
import unittest
from pathlib import Path
from types import ModuleType, SimpleNamespace
from unittest.mock import patch

import numpy as np

import tts_worker
from tts_worker import RequestScheduler


class RequestSchedulerTests(unittest.TestCase):
    def test_foreground_work_precedes_queued_prefetch(self):
        scheduler = RequestScheduler()
        scheduler.submit({"command": "generate", "id": "next", "priority": "prefetch"})
        scheduler.submit({"command": "generate", "id": "seek", "priority": "foreground"})

        self.assertEqual(scheduler.next()["id"], "seek")
        self.assertEqual(scheduler.next()["id"], "next")

    def test_cancel_marks_request_until_it_finishes(self):
        scheduler = RequestScheduler()
        scheduler.submit({"command": "generate", "id": "stale", "priority": "prefetch"})
        scheduler.cancel("stale")

        request = scheduler.next()
        self.assertTrue(scheduler.is_cancelled(request["id"]))
        scheduler.finish(request["id"])
        self.assertFalse(scheduler.is_cancelled(request["id"]))


class WorkerErrorTests(unittest.TestCase):
    def test_model_size_counts_installed_files_and_deduplicates_hub_symlinks(self):
        with tempfile.TemporaryDirectory(prefix="letshearit-model-size-") as directory:
            root = Path(directory)
            blobs = root / "blobs"
            snapshot = root / "snapshot"
            blobs.mkdir()
            snapshot.mkdir()
            weights = blobs / "weights"
            weights.write_bytes(b"model weights")
            (snapshot / "weights.npz").symlink_to(weights)
            (snapshot / "weights-copy.npz").symlink_to(weights)
            (snapshot / "config.json").write_bytes(b"{}")

            self.assertEqual(tts_worker.directory_size_bytes(snapshot), len(b"model weights") + 2)

    def test_insufficient_disk_space_has_recoverable_message(self):
        error = OSError(errno.ENOSPC, "No space left on device")
        self.assertEqual(
            tts_worker.error_message(error),
            "Not enough free disk space to generate speech. Free some space, then try again.",
        )

    def test_unwritable_cache_has_actionable_message(self):
        error = PermissionError(errno.EACCES, "Permission denied")
        self.assertEqual(
            tts_worker.error_message(error),
            "The app cannot write generated audio here. Check the library folder permissions, then try again.",
        )

    def test_disk_full_during_audio_write_keeps_previous_audio_and_removes_partial(self):
        class AudioChunk:
            audio = np.array([0.1, 0.2])
            sample_rate = 22_050

        class ReadyModel:
            def generate(self, *args, **kwargs):
                yield AudioChunk()

        mlx = ModuleType("mlx")
        mlx_core = ModuleType("mlx.core")
        mlx_core.eval = lambda _audio: None
        soundfile = ModuleType("soundfile")

        def fail_after_partial_write(path, *_args, **_kwargs):
            Path(path).write_bytes(b"incomplete audio")
            raise OSError(errno.ENOSPC, "No space left on device")

        soundfile.write = fail_after_partial_write
        with tempfile.TemporaryDirectory(prefix="letshearit-disk-full-") as directory:
            final = Path(directory) / "disk-full.wav"
            partial = Path(directory) / "disk-full.partial.wav"
            final.write_bytes(b"previous complete audio")
            with patch.dict(sys.modules, {"mlx": mlx, "mlx.core": mlx_core, "soundfile": soundfile}), \
                    patch.object(tts_worker, "model", ReadyModel()):
                with self.assertRaises(OSError) as raised:
                    tts_worker.generate(
                        {"id": "disk-full", "text": "A complete sentence.", "voice": "af_heart",
                         "outputDirectory": directory}
                    )

            self.assertEqual(tts_worker.error_message(raised.exception),
                             "Not enough free disk space to generate speech. Free some space, then try again.")
            self.assertEqual(final.read_bytes(), b"previous complete audio")
            self.assertFalse(partial.exists())

    def test_failed_model_download_stays_uninstalled_and_can_retry_after_warmup_failure(self):
        class Pipeline:
            def __init__(self, should_fail):
                self.should_fail = should_fail

            def load_voice(self, _voice):
                if self.should_fail:
                    raise RuntimeError("voice asset warmup failed")

        class FakeModel:
            def __init__(self, should_fail):
                self.pipeline = Pipeline(should_fail)

            def _get_pipeline(self, _language):
                return self.pipeline

        huggingface_hub = ModuleType("huggingface_hub")
        huggingface_hub.snapshot_download = lambda **_kwargs: (_ for _ in ()).throw(RuntimeError("download interrupted"))
        constants = ModuleType("huggingface_hub.constants")
        constants.HF_HUB_CACHE = "/tmp/letshearit-model-test-cache"
        huggingface_hub.constants = constants
        mlx_audio = ModuleType("mlx_audio")
        mlx_audio.__path__ = []
        mlx_tts = ModuleType("mlx_audio.tts")
        mlx_tts.__path__ = []
        mlx_utils = ModuleType("mlx_audio.tts.utils")
        models = []

        def load_model(_path):
            loaded = FakeModel(should_fail=not models)
            models.append(loaded)
            return loaded

        mlx_utils.load_model = load_model
        mlx_audio.tts = mlx_tts
        mlx_tts.utils = mlx_utils
        modules = {
            "huggingface_hub": huggingface_hub,
            "huggingface_hub.constants": constants,
            "mlx_audio": mlx_audio,
            "mlx_audio.tts": mlx_tts,
            "mlx_audio.tts.utils": mlx_utils,
        }
        events = []
        download_modes = []

        def fail_download(**kwargs):
            download_modes.append((os.environ.get("HF_HUB_OFFLINE"),
                                   os.environ.get("TRANSFORMERS_OFFLINE"),
                                   kwargs["local_files_only"]))
            raise RuntimeError("download interrupted")

        huggingface_hub.snapshot_download = fail_download
        with patch.dict(sys.modules, modules), patch.object(tts_worker, "model", None), \
                patch.dict(os.environ, {"HF_HUB_OFFLINE": "0", "TRANSFORMERS_OFFLINE": "0"}), \
                patch.object(tts_worker, "emit", events.append):
            with self.assertRaisesRegex(RuntimeError, "Download the local voice model"):
                tts_worker.ensure_model()
            self.assertEqual(download_modes[-1], ("1", "1", True))

            with self.assertRaisesRegex(RuntimeError, "download interrupted"):
                tts_worker.ensure_model(download=True)
            self.assertEqual(download_modes[-1], ("0", "0", False))
            self.assertIsNone(tts_worker.model)

            tts_worker.check_model()
            self.assertFalse(events[-1]["installed"])

            huggingface_hub.snapshot_download = lambda **_kwargs: Path("/local/model")
            with self.assertRaisesRegex(RuntimeError, "warmup failed"):
                tts_worker.ensure_model(download=True)
            self.assertIsNone(tts_worker.model)

            tts_worker.ensure_model(download=True)
            self.assertIs(tts_worker.model, models[-1])
            self.assertEqual(len(models), 2)

    def test_active_generation_stops_between_audio_chunks_when_cancelled(self):
        class ChunkedModel:
            def generate(self, *args, **kwargs):
                yield SimpleNamespace(audio=np.array([0.1, 0.2]), sample_rate=22_050)
                yield SimpleNamespace(audio=np.array([0.3, 0.4]), sample_rate=22_050)

        mlx = ModuleType("mlx")
        mlx_core = ModuleType("mlx.core")
        mlx_core.eval = lambda _audio: None
        cancellation_checks = 0

        def is_cancelled(_request_id):
            nonlocal cancellation_checks
            cancellation_checks += 1
            return cancellation_checks >= 2

        with tempfile.TemporaryDirectory(prefix="letshearit-cancel-test-") as directory:
            with patch.dict(sys.modules, {"mlx": mlx, "mlx.core": mlx_core}), patch.object(tts_worker, "model", ChunkedModel()):
                event = tts_worker.generate(
                    {"id": "active", "text": "A synthetic sentence.", "voice": "af_heart",
                     "outputDirectory": directory},
                    is_cancelled=is_cancelled,
                )

            self.assertEqual(event, {"type": "cancelled", "id": "active"})
            self.assertEqual(list(Path(directory).iterdir()), [])

    def test_retry_removes_orphaned_partial_audio_before_writing_complete_output(self):
        class AudioChunk:
            audio = np.array([0.1, 0.2])
            sample_rate = 22_050

        class ReadyModel:
            def generate(self, *args, **kwargs):
                yield AudioChunk()

        mlx = ModuleType("mlx")
        mlx_core = ModuleType("mlx.core")
        mlx_core.eval = lambda _audio: None
        soundfile = ModuleType("soundfile")
        soundfile.write = lambda path, _audio, _rate, **_kwargs: Path(path).write_bytes(b"complete wav")

        with tempfile.TemporaryDirectory(prefix="letshearit-partial-audio-") as directory:
            orphan = Path(directory) / "previous.partial.wav"
            orphan.write_bytes(b"interrupted wav")
            with patch.dict(sys.modules, {"mlx": mlx, "mlx.core": mlx_core, "soundfile": soundfile}), \
                    patch.object(tts_worker, "model", ReadyModel()):
                event = tts_worker.generate(
                    {"id": "retry", "text": "A complete sentence.", "voice": "af_heart",
                     "outputDirectory": directory}
                )

            self.assertEqual(event["type"], "audio")
            self.assertFalse(orphan.exists())
            self.assertEqual(Path(event["path"]).read_bytes(), b"complete wav")


class ChatterboxTests(unittest.TestCase):
    def test_cross_model_voice_is_rejected_before_loading(self):
        with patch.object(tts_worker, "ensure_model") as load:
            with self.assertRaisesRegex(ValueError, "not available for this model"):
                tts_worker.generate({"model": "chatterbox", "voice": "af_heart"})
            load.assert_not_called()

    def test_incomplete_auxiliary_snapshot_is_not_installed(self):
        hub = ModuleType("huggingface_hub")
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            primary = root / "primary"
            auxiliary = root / "auxiliary"
            primary.mkdir()
            auxiliary.mkdir()
            for name in tts_worker.CHATTERBOX_FILES:
                (primary / name).write_bytes(b"asset")
            calls = []

            def snapshot(**kwargs):
                calls.append(kwargs)
                return primary if kwargs["repo_id"] == tts_worker.CHATTERBOX_ID else auxiliary

            hub.snapshot_download = snapshot
            with patch.dict(sys.modules, {"huggingface_hub": hub}):
                with self.assertRaisesRegex(RuntimeError, "incomplete"):
                    tts_worker.model_snapshots("chatterbox", False)
                (auxiliary / "model.safetensors").write_bytes(b"weights")
                self.assertEqual(tts_worker.model_snapshots("chatterbox", False), [primary, auxiliary])
            self.assertTrue(all(call["local_files_only"] for call in calls))
            self.assertEqual(calls[-2]["revision"], tts_worker.CHATTERBOX_REVISION)
            self.assertEqual(calls[-1]["revision"], tts_worker.S3_REVISION)

    def test_download_loads_offline_and_reports_both_asset_sizes(self):
        events = []
        with tempfile.TemporaryDirectory() as directory:
            primary = Path(directory) / "primary"
            auxiliary = Path(directory) / "auxiliary"
            primary.mkdir()
            auxiliary.mkdir()
            (primary / "weights").write_bytes(b"12345")
            (auxiliary / "weights").write_bytes(b"123")

            def load(_primary, _auxiliary):
                self.assertEqual(os.environ["HF_HUB_OFFLINE"], "1")
                self.assertEqual(os.environ["TRANSFORMERS_OFFLINE"], "1")
                return SimpleNamespace()

            with patch.object(tts_worker, "model", None), patch.object(tts_worker, "loaded_model_key", "kokoro"), \
                    patch.object(tts_worker, "model_snapshots", return_value=[primary, auxiliary]), \
                    patch.object(tts_worker, "load_chatterbox", side_effect=load), \
                    patch.object(tts_worker, "emit", events.append):
                tts_worker.ensure_model(download=True, model_key="chatterbox")
            self.assertEqual(events[-1]["sizeBytes"], 8)
            self.assertEqual(events[-1]["voices"], ["chatterbox_default"])

    def test_default_voice_routes_to_chatterbox_and_preserves_long_sentence(self):
        passages = []

        class ReadyModel:
            def generate(self, text):
                passages.append(text)
                yield SimpleNamespace(audio=np.array([0.1, 0.2]), sample_rate=24_000)

        mlx_core = ModuleType("mlx.core")
        mlx_core.eval = lambda _audio: None
        text = " ".join(["A long sentence needs every word preserved"] * 30) + "."
        with tempfile.TemporaryDirectory() as directory, \
                patch.dict(sys.modules, {"mlx.core": mlx_core}), \
                patch.object(tts_worker, "model", ReadyModel()), \
                patch.object(tts_worker, "loaded_model_key", "chatterbox"):
            event = tts_worker.generate({"voice": "chatterbox_default", "text": text,
                                         "outputDirectory": directory, "id": "long"})
            import soundfile as sf
            audio, rate = sf.read(event["path"])
            self.assertEqual(rate, 24_000)
            self.assertEqual(len(audio), len(passages) * 2)
        self.assertGreater(len(passages), 1)
        self.assertEqual(" ".join(passages), text)
        self.assertTrue(all(len(passage) <= 400 for passage in passages))


if __name__ == "__main__":
    unittest.main()
