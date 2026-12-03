# Let’s Hear It

https://github.com/user-attachments/assets/253b7797-7f4c-4556-8d21-0220847100e3

An open-source macOS app for listening to English EPUBs and text-based PDFs. Book files, extracted text, speech generation, playback, and progress stay on the Mac. Speech uses Kokoro or Chatterbox Turbo through MLX Audio on Apple Silicon.

## Download and install

Download the DMG from [GitHub Releases](https://github.com/khantseithu/letshearit/releases/latest). Requires an Apple Silicon Mac running macOS 15 or later.

1. Open the DMG and drag **Let’s Hear It.app** into **Applications**.
2. Open the app from Applications.
3. Choose **Set up speech**, then **Download voice**. Initial setup needs an internet connection; listening runs locally afterward.

This release is ad-hoc signed and has not been notarized by Apple. If macOS blocks the first launch and you trust this release, follow [Apple’s instructions](https://support.apple.com/en-ie/102445): after trying to open the app, go to **System Settings → Privacy & Security → Open Anyway**, then confirm **Open**.

## App updates

Starting with 0.1.1, the app checks GitHub Releases daily and downloads updates automatically. Sparkle verifies the signed update feed and archive before offering to install and relaunch. Books, reading progress, speech dependencies, and downloaded voices stay in Application Support and the model cache.

Use **Let’s Hear It → Check for Updates…** to check immediately. In **Settings → Software Updates**, you can turn automatic checks and downloads on or off. The 0.1.0 release needs one manual upgrade to 0.1.1 to get the updater.

## Screenshots

The 0.1.3 release redesigns the Library and reader with saved playlists, reading filters, sentence highlighting, and adjustable reading and playback controls.

| Library | Playlist |
| --- | --- |
| ![Library with Continue Listening, book covers, and playback controls](Website/screenshots/library.jpg) | ![A playlist view with its book and the mini player](Website/screenshots/playlist.jpg) |

| Reading list | Reader and settings |
| --- | --- |
| ![Reading filter showing books in progress](Website/screenshots/reading.jpg) | ![Reader with sentence highlighting and text and playback settings](Website/screenshots/reader.jpg) |

## Run

Requirements: Apple Silicon Mac, macOS 15 or later, Swift 6, `uv`, and Python 3.12 (the setup command can install Python 3.12 through uv).

```sh
./Scripts/run-app.sh
```

This builds a local `.app` bundle in `.build/` and opens it.

In the app, choose **Set up speech** once to install the local inference runtime. Then choose **Download voice** to download Kokoro and its English voice assets. The pinned model snapshot is 389 MB (371 MiB); Python packages and text-processing assets need additional disk space. The app shows the model cache location and keeps it separate from generated audio under Application Support.

The model download is an explicit action. After it completes, speech generation runs offline. Imported books are copied into `~/Library/Application Support/LetsHearIt/Books`; generated audio is cached separately with a 2 GB default limit. The limit can be changed in the reader’s **Audio** settings.

To try **Chatterbox Turbo**, choose it in the **Model** picker in the reader’s **Content** or **Audio** settings. Then use **Download voice** on the sidebar’s Voice card (or **Load voice** if already installed). Its pinned model and speech tokenizer total 3.48 GB (3.24 GiB). This version offers its built-in default voice; it does not expose voice cloning. Model selection is saved per book. Switching models pauses playback; load the selected model and press Play to continue. Kokoro remains the default for new books, and each model has its own audio cache keys.

Chatterbox is experimental. A 24-sentence benchmark on the development Mac generated 113.66 seconds of audio in 78.22 seconds (1.45× real time), below the app’s 2× playback target. Faster playback can pause for generation; short sentences can also expose preparation gaps. To repeat the benchmark, run `LETSHEARIT_RUN_LIVE_TTS=1 LETSHEARIT_LIVE_MODEL=chatterbox PYTHONPATH=Scripts .venv/bin/python -m unittest Scripts.benchmark_live_tts`. Its 2× throughput assertion currently fails for Chatterbox on this machine.

## Package a DMG

Run `./Scripts/build-dmg.sh` to create a versioned Apple Silicon DMG from the release build. The image includes the app, an Applications shortcut, and installation instructions. It bundles Sparkle, the speech worker, and the uv setup tool; the installed app creates its Python environment in `~/Library/Application Support/LetsHearIt/SpeechRuntime` when you choose **Set up speech**.

The DMG targets Apple Silicon Macs with macOS 15 or later. It is ad-hoc signed and can be shared through GitHub Releases. Developer ID signing and notarization would remove the need for the manual first-launch approval described above.

## Publish an update

Increase both `CFBundleShortVersionString` and `CFBundleVersion` in `Resources/Info.plist`, write release notes in a Markdown file, and commit the changes. `CFBundleVersion` must increase for Sparkle to recognize the update.

```sh
./Scripts/publish-release.sh --prepare-only /path/to/release-notes.md
./Scripts/publish-release.sh /path/to/release-notes.md
```

The first command builds the DMG, signs `appcast.xml`, and generates checksums under `dist/v<version>/` for review. The second rebuilds the assets, pushes the current commit and version tag, and publishes the release to this repository, marked as latest. The repository must stay public so the app can download the feed and updates without credentials. Development bundles created by `run-app.sh` disable automatic checking and downloading by default.

The Ed25519 signing key is stored in the login Keychain under the Sparkle account `letshearit`; only the public key is in `Info.plist`. Back up the private key securely using Sparkle’s `generate_keys --account letshearit -x /secure/path/private-key` tool from `.build/artifacts/sparkle/Sparkle/bin/`. Keep the backup outside this repository. Future releases must use the same key; losing it requires users of this ad-hoc build to install a replacement manually.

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

On Apple Silicon after downloading the pinned model, run `LETSHEARIT_RUN_LIVE_TTS=1 PYTHONPATH=Scripts .venv/bin/python -m unittest Scripts.test_live_tts_offline Scripts.test_live_library_offline Scripts.benchmark_live_tts` to verify actual model loading, worker-enforced offline synthesis, an injected disk-full failure followed by successful synthesis retry, cache regeneration after eviction, and throughput/memory. It writes only to temporary test directories and keeps playback paused. To run the speech integration check with Chatterbox, use `LETSHEARIT_RUN_LIVE_TTS=1 LETSHEARIT_LIVE_MODEL=chatterbox PYTHONPATH=Scripts .venv/bin/python -m unittest Scripts.test_live_tts_offline`.

## Moving from letshearit-updates

Releases 0.1.1–0.1.4 were published in [`khantseithu/letshearit-updates`](https://github.com/khantseithu/letshearit-updates), and those builds read their update feed from it. Starting with the next release, the feed and downloads live in this repository. To move existing installs over, publish that release here as usual, then create a release with the same tag in `letshearit-updates` that contains only its `appcast.xml`, marked as latest. The feed's download links point here, so older builds install the new release and follow this repository from then on. After that, `letshearit-updates` can be archived; archived repositories keep serving their release files.

## License

[MIT](LICENSE). Bundled and downloaded third-party components keep their own licenses; see [THIRD_PARTY.md](THIRD_PARTY.md).
