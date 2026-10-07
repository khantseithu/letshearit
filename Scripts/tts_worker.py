#!/usr/bin/env python3
"""Line-oriented local TTS worker. Protocol output is JSON on stdout; logs stay on stderr."""

from __future__ import annotations

import json
import gc
import errno
import os
import queue
import sys
import threading
import textwrap
import traceback
import uuid
from contextlib import redirect_stdout
from itertools import count
from pathlib import Path
from tqdm.auto import tqdm

os.environ.setdefault("HF_HUB_DISABLE_PROGRESS_BARS", "1")
protocol_stdout = sys.stdout

MODEL_ID = "mlx-community/Kokoro-82M-bf16"
MODEL_REVISION = "a71e4d38b236d968966a2002c4c895dbd12b1c3c"
MODEL_SIZE_BYTES = 389_410_807
VOICES = {"af_heart", "af_bella", "af_nicole", "am_adam", "bf_emma", "bm_george"}
CHATTERBOX_ID = "mlx-community/chatterbox-turbo-fp16"
CHATTERBOX_REVISION = "b2d0a13aa7cfff0a06d9acb247ae91c8f19a6d75"
S3_ID = "mlx-community/S3TokenizerV2"
S3_REVISION = "e0c9886f0e1c35ae85b1f27277416fb19fc72bec"
CHATTERBOX_SIZE_BYTES = 3_482_492_803
CHATTERBOX_FILES = {"model.safetensors", "conds.safetensors", "config.json", "vocab.json",
                    "merges.txt", "added_tokens.json", "special_tokens_map.json", "tokenizer_config.json"}
model = None
loaded_model_key = "kokoro"


def model_settings(model_key: str) -> tuple[str, str, int, set[str]]:
    if model_key == "kokoro":
        return MODEL_ID, MODEL_REVISION, MODEL_SIZE_BYTES, VOICES
    if model_key == "chatterbox":
        return CHATTERBOX_ID, CHATTERBOX_REVISION, CHATTERBOX_SIZE_BYTES, {"chatterbox_default"}
    raise ValueError("That speech model is not available.")


def model_snapshots(model_key: str, download: bool, progress=None) -> list[Path]:
    from huggingface_hub import snapshot_download

    repo, revision, _, _ = model_settings(model_key)
    paths = [Path(snapshot_download(repo_id=repo, revision=revision,
                                   tqdm_class=progress, local_files_only=not download))]
    if model_key == "chatterbox":
        paths.append(Path(snapshot_download(repo_id=S3_ID, revision=S3_REVISION,
                                            tqdm_class=progress, local_files_only=not download)))
        if not all((paths[0] / name).is_file() for name in CHATTERBOX_FILES) or not (paths[1] / "model.safetensors").is_file():
            raise RuntimeError("The Chatterbox download is incomplete. Download the voice again.")
    return paths


def load_chatterbox(model_dir: Path, tokenizer_dir: Path):
    import huggingface_hub
    from mlx_audio.tts.utils import load_model

    # MLX Audio's hook requests an unpinned S3 tokenizer. Resolve that request
    # to our downloaded snapshot; all other assets must also remain offline.
    original_download = huggingface_hub.hf_hub_download

    def offline_download(*args, **kwargs):
        if kwargs.get("repo_id") == S3_ID and kwargs.get("filename") == "model.safetensors":
            return str(tokenizer_dir / "model.safetensors")
        return original_download(*args, **{**kwargs, "local_files_only": True})

    huggingface_hub.hf_hub_download = offline_download
    try:
        loaded = load_model(model_dir)
    finally:
        huggingface_hub.hf_hub_download = original_download
    if loaded.tokenizer is None or loaded._conds is None:
        raise RuntimeError("Chatterbox voice assets could not be loaded. Download the voice again.")
    return loaded


class RequestScheduler:
    """Prioritize audible work and let the reader thread cancel queued or active work."""

    def __init__(self) -> None:
        self._requests: queue.PriorityQueue[tuple[int, int, dict]] = queue.PriorityQueue()
        self._sequence = count()
        self._cancelled: set[str] = set()
        self._lock = threading.Lock()

    def submit(self, request: dict) -> None:
        priority = 1 if request.get("command") == "generate" and request.get("priority") == "prefetch" else 0
        self._requests.put((priority, next(self._sequence), request))

    def cancel(self, request_id: str) -> None:
        with self._lock:
            self._cancelled.add(request_id)

    def is_cancelled(self, request_id: str) -> bool:
        with self._lock:
            return request_id in self._cancelled

    def finish(self, request_id: str) -> None:
        with self._lock:
            self._cancelled.discard(request_id)

    def next(self) -> dict:
        return self._requests.get()[2]


def emit(event: dict) -> None:
    protocol_stdout.write(json.dumps(event, ensure_ascii=False) + "\n")
    protocol_stdout.flush()


def error_message(error: Exception) -> str:
    if isinstance(error, OSError) and error.errno == errno.ENOSPC:
        return "Not enough free disk space to generate speech. Free some space, then try again."
    if isinstance(error, PermissionError) or (isinstance(error, OSError) and error.errno == errno.EROFS):
        return "The app cannot write generated audio here. Check the library folder permissions, then try again."
    return str(error) or error.__class__.__name__


def directory_size_bytes(directory: Path) -> int:
    total = 0
    seen_files: set[tuple[int, int]] = set()
    for item in directory.rglob("*"):
        try:
            resolved = item.resolve(strict=True)
            info = resolved.stat()
        except OSError:
            continue
        if not resolved.is_file():
            continue
        identity = (info.st_dev, info.st_ino)
        if identity not in seen_files:
            seen_files.add(identity)
            total += info.st_size
    return total


def ensure_model(download: bool = False, model_key: str = "kokoro") -> None:
    global model, loaded_model_key
    repo, _, _, voices = model_settings(model_key)
    if model is not None and loaded_model_key == model_key:
        return
    if model is not None:
        model = None
        gc.collect()
        from mlx.core import clear_cache
        clear_cache()
    os.environ["HF_HUB_OFFLINE"] = "0" if download else "1"
    os.environ["TRANSFORMERS_OFFLINE"] = "0" if download else "1"
    class TransferProgress(tqdm):
        def __init__(self, *args, **kwargs):
            kwargs["disable"] = True
            super().__init__(*args, **kwargs)

        def update(self, n=1):
            updated = super().update(n)
            if updated and self.total:
                emit({"type": "progress", "value": min(self.n / self.total, 0.99)})
            return updated

    emit({"type": "status", "state": "downloading" if download else "loading", "model": repo})
    try:
        with redirect_stdout(sys.stderr):
            from mlx_audio.tts.utils import load_model
            paths = model_snapshots(model_key, download, TransferProgress)
    except Exception as error:
        os.environ["HF_HUB_OFFLINE"] = "1"
        os.environ["TRANSFORMERS_OFFLINE"] = "1"
        if not download:
            raise RuntimeError("Download the local voice model before listening.") from error
        raise
    if download:
        emit({"type": "status", "state": "loading", "model": repo})
    os.environ["HF_HUB_OFFLINE"] = "1"
    os.environ["TRANSFORMERS_OFFLINE"] = "1"
    model_dir = paths[0]
    with redirect_stdout(sys.stderr):
        loaded_model = load_chatterbox(model_dir, paths[1]) if model_key == "chatterbox" else load_model(model_dir)
        # Prepare G2P and bundled voice assets before reporting readiness so the
        # first book sentence does not trigger a hidden network request.
        for language in (() if model_key == "chatterbox" else ("a", "b")):
            pipeline = loaded_model._get_pipeline(language)
            for voice in VOICES:
                if voice.startswith(language):
                    pipeline.load_voice(voice)
    model = loaded_model
    loaded_model_key = model_key
    os.environ["HF_HUB_OFFLINE"] = "1"
    emit({"type": "ready", "model": repo, "voices": sorted(voices),
          "sizeBytes": sum(directory_size_bytes(path) for path in paths), "destination": str(model_dir)})


def check_model(model_key: str = "kokoro") -> None:
    from huggingface_hub.constants import HF_HUB_CACHE

    repo, revision, size, _ = model_settings(model_key)
    destination = Path(HF_HUB_CACHE) / ("models--" + repo.replace("/", "--")) / "snapshots" / revision
    try:
        paths = model_snapshots(model_key, False)
    except Exception:
        emit({"type": "model", "installed": False, "sizeBytes": size,
              "destination": str(destination)})
    else:
        emit({"type": "model", "installed": True, "sizeBytes": sum(directory_size_bytes(path) for path in paths),
              "destination": str(paths[0])})


def generate(request: dict, is_cancelled=lambda request_id: False) -> dict:
    voice = str(request.get("voice", "af_heart"))
    model_key = str(request.get("model", "chatterbox" if voice == "chatterbox_default" else "kokoro"))
    _, _, _, voices = model_settings(model_key)
    if voice not in voices:
        raise ValueError("That voice is not available for this model.")
    ensure_model(model_key=model_key)
    request_id = str(request.get("id") or uuid.uuid4())
    if is_cancelled(request_id):
        return {"type": "cancelled", "id": request_id}
    from mlx.core import eval as mx_eval
    import numpy as np
    import soundfile as sf

    text = str(request.get("text", "")).strip()
    if not text:
        raise ValueError("There is no text to speak.")
    output_dir = Path(request["outputDirectory"]).expanduser().resolve()
    output_dir.mkdir(parents=True, exist_ok=True)
    for stale_partial in output_dir.glob("*.partial.wav"):
        stale_partial.unlink(missing_ok=True)
    final_path = output_dir / f"{request_id}.wav"
    partial_path = final_path.with_suffix(".partial.wav")

    lang_code = "b" if voice.startswith("b") else "a"
    try:
        with redirect_stdout(sys.stderr):
            if model_key == "chatterbox":
                # Turbo caps speech tokens per chunk. Split long sentences
                # internally while keeping one file for highlighting/seeking.
                passages = textwrap.wrap(text, width=400, break_long_words=False, break_on_hyphens=False)
                results = (result for passage in passages for result in model.generate(passage))
            else:
                results = model.generate(text, voice=voice, speed=1.0, lang_code=lang_code)
            audio_parts = []
            sample_rate = None
            for result in results:
                if is_cancelled(request_id):
                    return {"type": "cancelled", "id": request_id}
                mx_eval(result.audio)
                audio_parts.append(np.asarray(result.audio))
                sample_rate = getattr(result, "sample_rate", None) or sample_rate
        if not audio_parts or not sample_rate:
            raise RuntimeError("The speech model returned no playable audio.")
        if is_cancelled(request_id):
            return {"type": "cancelled", "id": request_id}
        audio = np.concatenate(audio_parts, axis=0).squeeze()
        sf.write(str(partial_path), audio, int(sample_rate), subtype="PCM_16")
        os.replace(partial_path, final_path)
    except Exception:
        partial_path.unlink(missing_ok=True)
        raise
    return {"type": "audio", "id": request_id, "path": str(final_path), "duration": len(audio) / sample_rate}


def handle(request: dict, is_cancelled=lambda request_id: False) -> dict | None:
    command = request.get("command")
    model_key = str(request.get("model", "kokoro"))
    if command == "check":
        check_model(model_key)
    elif command in {"download", "load", "preview", "generate"}:
        if command == "download":
            ensure_model(download=True, model_key=model_key)
        elif command == "load":
            ensure_model(model_key=model_key)
        else:
            return generate(request, is_cancelled)
    elif command == "quit":
        raise SystemExit(0)
    else:
        raise ValueError("Unknown worker command.")


def main() -> None:
    emit({"type": "status", "state": "waiting", "model": MODEL_ID})
    scheduler = RequestScheduler()

    def process_requests() -> None:
        while True:
            request = scheduler.next()
            if request.get("command") == "quit":
                return
            request_id = str(request.get("id", ""))
            try:
                if request.get("command") == "generate" and scheduler.is_cancelled(request_id):
                    emit({"type": "cancelled", "id": request_id})
                    continue
                event = handle(request, scheduler.is_cancelled)
                if event:
                    if event["type"] == "audio" and scheduler.is_cancelled(request_id):
                        Path(event["path"]).unlink(missing_ok=True)
                        emit({"type": "cancelled", "id": request_id})
                    else:
                        emit(event)
            except Exception as error:
                traceback.print_exc(file=sys.stderr)
                if request.get("command") == "generate" and scheduler.is_cancelled(request_id):
                    emit({"type": "cancelled", "id": request_id})
                else:
                    emit({"type": "error", "id": request.get("id"),
                          "message": error_message(error)})
            finally:
                if request.get("command") == "generate":
                    scheduler.finish(request_id)

    processor = threading.Thread(target=process_requests, name="tts-request-processor", daemon=True)
    processor.start()
    for line in sys.stdin:
        try:
            request = json.loads(line)
            if request.get("command") == "cancel":
                scheduler.cancel(str(request.get("id", "")))
            elif request.get("command") == "quit":
                scheduler.submit(request)
                break
            else:
                scheduler.submit(request)
        except Exception as error:
            traceback.print_exc(file=sys.stderr)
            emit({"type": "error", "id": request.get("id") if "request" in locals() else None,
                  "message": error_message(error)})
    else:
        scheduler.submit({"command": "quit"})
    processor.join()


if __name__ == "__main__":
    main()
