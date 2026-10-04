# Let’s Hear It

A personal macOS app for listening to English EPUBs and text-based PDFs. Book files, extracted text, speech generation, playback, and progress stay on the Mac. Speech uses Kokoro through MLX Audio on Apple Silicon.

## Download and install

Download the DMG from [GitHub Releases](https://github.com/khantseithu/letshearit/releases/latest). Requires an Apple Silicon Mac running macOS 15 or later.

1. Open the DMG and drag **Let’s Hear It.app** into **Applications**.
2. Open the app from Applications.
3. Choose **Set up speech**, then **Download voice**. Initial setup needs an internet connection; listening runs locally afterward.

This release is ad-hoc signed and has not been notarized by Apple. If macOS blocks the first launch and you trust this release, follow [Apple’s instructions](https://support.apple.com/en-ie/102445): after trying to open the app, go to **System Settings → Privacy & Security → Open Anyway**, then confirm **Open**.

## Run

Requirements: Apple Silicon Mac, macOS 15 or later, Swift 6, `uv`, and Python 3.12 (the setup command can install Python 3.12 through uv).

```sh
./Scripts/run-app.sh
```

This builds a local `.app` bundle in `.build/` and opens it.

In the app, choose **Set up speech** once to install the local inference runtime. Then choose **Download voice** to download Kokoro and its English voice assets. The pinned model snapshot is 389 MB (371 MiB); Python packages and text-processing assets need additional disk space. The app shows the model cache location and keeps it separate from generated audio under Application Support.

The model download is an explicit action. After it completes, speech generation runs offline. Imported books are copied into `~/Library/Application Support/LetsHearIt/Books`; generated audio is cached separately with a 2 GB default limit. The limit can be changed from the library sidebar.

## Package a DMG

Run `./Scripts/build-dmg.sh` to create `dist/Let’s Hear It-0.1.0-arm64.dmg` from the release build. The image includes the app, an Applications shortcut, and installation instructions. It bundles the speech worker and uv setup tool; the installed app creates its Python environment in `~/Library/Application Support/LetsHearIt/SpeechRuntime` when you choose **Set up speech**.

The DMG targets Apple Silicon Macs with macOS 15 or later. It is ad-hoc signed and can be shared through GitHub Releases. Developer ID signing and notarization would remove the need for the manual first-launch approval described above.

## Current scope

- Import EPUB and text-based PDF files, preview extracted text, and keep chapters or PDF pages in reading order. EPUB covers and PDF first-page thumbnails appear in the library when available.
- Listen with sentence highlighting, voice selection and preview, 0.75×–2× pitch-preserving playback, chapter navigation, resume, and a sleep timer.
- Close the window while audio continues. Quit the app to stop playback and its local worker.

Scanned PDFs, OCR, voice cloning, audio export, and phone sync are not included.

## Local speech runtime

The dependency versions are resolved in `uv.lock`. The worker speaks a line-oriented JSON protocol between the native app and `Scripts/tts_worker.py`; diagnostics go to stderr. Kokoro model weights use the Apache-2.0 MLX-community conversion and are pinned to a fixed Hugging Face revision in the worker.

See [THIRD_PARTY.md](THIRD_PARTY.md) for model and runtime references.

## Checks

Run `swift build`, `swift build -c release`, `./Scripts/test-sentence-splitter.sh`, and `PYTHONPATH=Scripts .venv/bin/python -m unittest discover -s Scripts -p 'test_*.py'` to check the app builds, sentence segmentation, Unicode-aware book-title truncation, EPUB/PDF import and cover fixtures, malformed and oversized archives, copied-source reopen after original deletion, atomic library copies, migration and LRU storage, runtime-install model discovery, worker scheduling, download and disk errors, installed model-size reporting, worker-exit retry, stale-result rejection, orphaned partial-audio cleanup, and audio completion/output-change behavior.

On Apple Silicon after downloading the pinned model, run `LETSHEARIT_RUN_LIVE_TTS=1 PYTHONPATH=Scripts .venv/bin/python -m unittest Scripts.test_live_tts_offline Scripts.test_live_library_offline Scripts.benchmark_live_tts` to verify actual model loading, worker-enforced offline synthesis, an injected disk-full failure followed by successful synthesis retry, cache regeneration after eviction, and throughput/memory. It writes only to temporary test directories and keeps playback paused.
