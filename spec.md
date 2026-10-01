# Let’s Hear It — personal book-listening app

Status: implementation complete; acceptance validation pending, October 1, 2026.

## Goal

Build a personal macOS app that turns imported books into natural-sounding speech using open-source models running locally. The primary workflow is importing an EPUB or text-based PDF, choosing a voice, and listening while following sentence-highlighted text.

The target machine is an Apple M4 Mac with 16 GB RAM running macOS 27.0. The first version runs from this repository as a development build.

## Confirmed decisions

- macOS desktop application with a quiet, native Mac interface.
- English narration only in the first version.
- Import EPUB and text-based PDF books.
- Prioritize natural voice quality.
- Prepare the opening audio, begin playback, and generate upcoming sections in the background.
- Display extracted text, highlight the current sentence, and allow clicking a sentence to seek.
- Offer built-in voice choices and previews; no voice cloning.
- Download models during setup, then generate speech and listen offline.
- Include play/pause, chapter navigation, sentence seeking, automatic resume, pitch-preserving speed adjustment from 0.75× to 2×, and a sleep timer.
- Cache generated audio with a size limit.
- Continue playback and generation when the window closes; explicit Quit stops both.
- Perform basic automatic PDF text cleanup and offer an extraction preview.
- A voice change takes effect from the current sentence, with a short preparation delay.
- Default voice: Heart · American (`af_heart`).
- Target playback startup within 10 seconds.
- Select the implementation stack to fit these requirements.

## Provisional decisions

Implementation defaults retained for v1:

- Use Kokoro-82M through MLX Audio first. Change the model only if quality or throughput is inadequate.
- The 10-second startup target applies after the model is loaded; downloads and cold model loading have their own visible progress state.
- Narrate main text and headings. Omit reliably identifiable notes and repeated page furniture; preserve uncertain content rather than silently deleting it.
- Use a 2 GB audio-cache limit initially, with a setting to change the limit and clear cached audio.
- Sleep timer presets: 15, 30, and 60 minutes, plus Off. Stop playback and background generation when the timer expires.
- Resume from the beginning of the last active sentence after relaunch.
- Remember voice per book and playback speed globally.

## First-version boundaries

Exclude scanned-PDF OCR, DRM removal, phone apps, cloud sync, accounts, subscriptions, audio export, named bookmarks, manual text editing, voice cloning, translation, AI summaries, browser extensions, and public distribution/signing.

Books must contain accessible text. Reject encrypted or unsupported files with a useful explanation. A PDF with no extractable text should explain that scanned PDFs are unsupported. Do not promise correct extraction for columns, equations, tables, or complex footnote layouts.

## User experience

### Setup

On first launch, explain the local model download, show its actual size and destination, and offer Download. Show progress and allow retry after interruption. Download all inference resources needed for English, including voices and text-processing assets, so normal use does not trigger hidden network requests. Keep installed models separate from the audio cache.

After installation, load the model with a visible state and provide a short voice preview. No book content leaves the machine. Do not include telemetry in the first version.

### Library and import

Provide an Import action and file drag-and-drop. Copy imported files into application-managed storage so books survive movement or deletion of their original files. Use a content hash to identify duplicate imports and open the existing entry.

Show title, author, cover where available, format, and reading progress. Use the filename when metadata is missing. Deleting a book removes its copied source, parsed text, cover, progress, and audio; ask for confirmation because this deletes library data.

EPUB import preserves spine order, headings, and table-of-contents navigation. Ignore scripts and remote resources. Guard against unsafe archive paths and unreasonable decompressed sizes.

PDF import preserves page provenance and extracts text in a best-effort reading order. Normalize whitespace and line breaks, conservatively repair line-end hyphenation, and remove repeated headers/footers only with sufficient evidence. Present an extracted-text preview before listening. Without usable document outlines, navigate by pages rather than inventing chapters.

### Reader and playback

Use a library sidebar, central reading view, chapter/page navigation, and a compact persistent player. Include keyboard access, readable contrast, and native accessibility labels.

The player shows play/pause, previous/next sentence, current section, voice selection, speed, timer, preparation state, and progress. Clicking a sentence starts playback there after any required generation. Keep the highlighted sentence visible unless the user is manually scrolling; provide a return-to-current-sentence action.

Maintain ordered narration units mapped back to displayed text. Sentence boundaries must handle abbreviations and punctuation conservatively. Very long sentences may be split internally to meet model limits while retaining one visible sentence identity.

Highlighting follows audio actually being played, not generation progress or estimated text length. Persist measured duration for each cached sentence. Because the initial player uses one audio file per sentence, sentence offsets are exact boundaries and a book-level time offset can be derived by summing earlier sentence durations; do not estimate timing from text length. If synthesis batches several sentences, reliable alignment is required.

Pause stops playback and retains position. A seek cancels obsolete queued work and prioritizes the new location. A voice change stops the current sentence and restarts that sentence using the selected voice. Ignore late results from cancelled or superseded requests.

### Buffering and interruptions

Generate one foreground sentence or short opening unit before playback, then maintain a bounded look-ahead buffer. Adjust preparation for playback speed, especially 2×. Only one active book has generation priority; avoid unbounded whole-book generation.

If the buffer runs out, show Preparing audio and continue automatically when ready. Never skip text to hide a generation delay. Pausing may finish in-flight work and fill the bounded buffer, but should not keep generating indefinitely.

Persist progress during playback, on pause, and on orderly shutdown. Before system sleep, pause at the current sentence; remain paused after wake. On an output-device change during playback, stop at the current sentence, show a recoverable message, and wait for Play; resume from the beginning of that sentence so no text is silently skipped. Define these behaviors in playback integration tests.

## Technical direction

Use SwiftUI for the native macOS interface, PDFKit for text-based PDF extraction, and AVFoundation for playback and pitch-preserving rate control. The current EPUB importer reads the container, package document, spine, and HTML directly; it is not a general ebook engine.

Use a Python worker with MLX Audio for local inference. The macOS app owns the worker process and exchanges structured requests and events over stdin/stdout. Keep diagnostic logs on stderr. No HTTP server is needed for this single-user app.

Define requests for model loading, voice preview, speech generation, and cancellation. Events report readiness, generation progress, resulting audio paths/durations, and actionable failures. Requests carry IDs so stale work cannot change the current player state. Stop the worker on application quit. Avoid keeping two model copies resident.

Use SQLite for library metadata, parsed navigation/text references, progress, and audio-cache metadata, including file size, measured duration, and last access. Store source books, cover images, and audio as files under the app’s Application Support directory. Pin runtime dependencies and model revisions after the trial, and provide reproducible repository setup/run instructions.

### Initial TTS candidate

- Model: `mlx-community/Kokoro-82M-bf16`, revision `a71e4d38b236d968966a2002c4c895dbd12b1c3c`.
- Inference: MLX on Apple Silicon.
- Voices: a small verified set of bundled American/British English voices. Heart · American is the user-selected initial default.
- Generate at normal narration speed and adjust listening speed in the audio player, avoiding regeneration for speed changes.
- Preserve third-party notices for the selected model, runtime, and voice assets in `THIRD_PARTY.md`.

Primary references, checked September 30, 2026:

- [Kokoro model repository](https://huggingface.co/hexgrad/Kokoro-82M) — model license and assets.
- [Kokoro voice documentation](https://huggingface.co/hexgrad/Kokoro-82M/blob/main/VOICES.md) — voice inventory.
- [MLX Audio](https://github.com/Blaizzy/mlx-audio) — Apple Silicon runtime and Kokoro usage.

These sources establish candidate availability, not measured quality or performance on the target Mac.

### Cache and recovery

Key audio by normalized narration text, model revision, voice, synthesis settings, and text-processing version. Never reuse audio from a different voice or model configuration. Persist complete audio atomically; incomplete outputs must not be playable cache entries.

Evict least-recently-used audio while protecting audio playing or queued. Eviction must preserve source books, parsed text, and reading progress. Reopening an evicted location regenerates speech. Track actual disk use and handle insufficient disk space with a recoverable message.

Worker failure should retain reading position, stop the player cleanly, and offer retry. Failed downloads should not be marked installed. Imported-book processing must not block the UI.

## Acceptance criteria

1. Import an English EPUB and text-based PDF, restart the app, and reopen both from the library without the original files.
2. EPUB chapters follow spine order; PDFs expose page navigation and an extraction preview. A scanned-only PDF receives an explanatory unsupported-format message.
3. After setup, import, voice preview, synthesis, seeking, and playback work with networking disabled.
4. On the documented 16 GB target Mac, warm-model playback begins within 10 seconds in at least 9 of 10 trials across short, ordinary, and long opening sentences. Report cold-loading time separately.
5. After initial preparation, sustain a 30-minute listening session at 2× without buffer underruns on a representative English chapter. Measure generation throughput, underruns, memory, and buffer depth. If unmet, revise the target or model before full implementation.
6. The user finds at least one voice comfortable for a 10-minute passage. Include dialogue, names, numbers, abbreviations, and long sentences in the listening trial. Naturalness is a user judgment, not a claimed benchmark result.
7. Sentence highlighting tracks audible speech; clicking a sentence and changing voices plays the selected text and never stale queued audio.
8. Playback speed changes preserve pitch and position. Sleep timer stops playback and generation. Closing the window keeps playback running; Quit stops the worker.
9. Relaunch resumes at the last active sentence. Cache eviction does not remove a book or its progress, and evicted speech regenerates correctly.
10. Malformed input, interrupted download, worker crash, and insufficient disk space produce useful errors without corrupting existing library data.

## Implementation milestones

1. **Inference trial — prototype complete; acceptance pending:** record exact Mac/macOS specs, pin candidate dependencies, synthesize representative passages, compare available voices, and measure warm/cold startup, throughput at the 2× requirement, and memory. Across four opt-in offline runs, the worker loaded/warmed the model in 2.559–3.543 seconds, produced the first warm sentence in 0.136–0.148 seconds, and generated 132.03 seconds of speech from 24 varied short, ordinary, and long sentences in 9.120–9.423 seconds (14.01–14.48× audio real-time). Maximum inter-result gaps were 0.647–0.659 seconds and sampled peak worker RSS was 627.2–866.1 MiB. This is worker throughput, not audible playback or a 30-minute endurance run; 9-of-10 end-to-end startup, the 30-minute 2× session, and voice comfort remain outstanding. Verify: acceptance criteria 4–6; the user must judge whether the measured buffer margin is sufficient.
2. **Import and library — implemented; UI validation pending:** local persistence, EPUB/PDF extraction, navigation, cover handling, cleanup, and preview are implemented. Fixtures cover EPUB 3/2 navigation, spine order, duplicate copy reuse, modern and legacy EPUB covers, repeated PDF header removal, PDF page provenance and thumbnails, short text PDFs, image-only PDF rejection, and both formats reopening with copied sources after originals are removed. Verify: criteria 1–2 through the app, including relaunch and drop import.
3. **Listening loop — implemented; extended validation pending:** worker, player, bounded look-ahead, sentence mapping, seeking, voice changes, resume, measured per-sentence duration storage, and cache are connected. Foreground requests are prioritized; canceled output is discarded before caching or playback; AVAudioPlayerNode advances only after its `dataPlayedBack` callback. The user confirmed book sentence endings and the voice preview now finish cleanly. An opt-in live test loaded the installed model and generated/cache-filled two seek targets through `LibraryModel` with network access disabled and playback paused. Verify: criteria 5 and 7–9 in a longer real listening session.
4. **Mac experience — implemented; runtime validation pending:** native reader, responsive controls, title truncation, app icon, speed persistence, timer, background/window behavior, and recovery are in place. Sleep and output changes pause at the current sentence; output changes show a retry message. Verify: criteria 8–10, including real sleep/wake and app relaunch.

## Implementation status and remaining validation

- The current development app builds with `swift build`. The local runtime dependencies are locked in `uv.lock`; the worker explicitly enables both Hugging Face and Transformers offline modes before loading/synthesizing and disables them only for the user-requested model download. A live test starts without either environment variable and confirms the worker sets them itself.
- Model download progress now comes from Hugging Face's aggregated transfer-byte updates, including while the worker redirects library output away from its JSON protocol stream. Download and load failures clear the progress indicator.
- First-run setup explains that the local engine and ~389 MB voice are installed locally and that narration then works offline. It shows the pinned download size and Hugging Face cache destination immediately, then checks the local cache after runtime setup and replaces those with measured model details before enabling download or load; an isolated worker test covers this first-run transition.
- EPUB extraction, source hashing, and library copy run in a background task with the security-scoped source access held until completion. A manual app run with a disposable EPUB confirmed the extraction preview, metadata, two-chapter spine order, six sentence units, and that the copied book remains in the library after restart.
- Imported source books are copied to a temporary file and atomically renamed into their content-addressed path. If a prior interrupted import left a damaged file at that path, a successful retry replaces it; a failed rename leaves existing data intact. Fixtures cover duplicate reuse, conflict failure without leftover partials, and repair on retry.
- EPUB imports now read EPUB 3 navigation documents and EPUB 2 NCX labels, applying publisher chapter names to the spine-ordered reader navigation. Disposable fixtures verify EPUB 3 spine order, TOC labels, script removal, NCX fallback, rejection of unsafe archive paths, a malformed archive, and a chapter exceeding the decompressed output limit.
- Disposable PDF fixtures verify source-page navigation, repeated-header cleanup, and an image-only scanned PDF receiving the unsupported-format result.
- The storage initializer accepts an optional isolated support directory for tests. A temporary-library check reopens both EPUB and PDF entries with their chapter/page navigation and saved progress intact, then verifies clearing generated audio removes cache files and rows without changing either book.
- An import-persistence integration test parses an EPUB and a text PDF, copies both into isolated library storage, deletes their original files, reopens the SQLite library, and verifies extracted text, PDF page navigation, progress, and copied source files remain available.
- The window now accepts dropped file URLs and shows a visible EPUB/PDF drop target while a file is dragged over it. File-picker import remains available.
- On this machine an offline worker check found the pinned model snapshot installed under `~/.cache/huggingface/hub/` at revision `a71e4d38b236d968966a2002c4c895dbd12b1c3c`, with an actual size of 389,410,807 bytes. The app measures resolved snapshot files while deduplicating shared Hugging Face blobs, then displays that size and destination instead of always claiming the model is missing.
- The app loaded that cached model, enabled its voice controls, and generated a 2.7-second voice-preview WAV offline. The app now forwards worker and player state changes so readiness and playback state are reflected in the interface. The user has not yet judged voice comfort or naturalness.
- Sentence advancement now uses AVAudioPlayerNode's `dataPlayedBack` callback, which waits for downstream processing and output-device playback latency instead of advancing when the node merely consumes file data. The user confirmed in the updated build that book sentences now finish cleanly and the short voice preview has no cutoff. The 10-minute voice-comfort trial and broader seek/voice-change alignment checks remain pending.
- Playback pauses before system sleep. An AVAudioEngine configuration change stops the active sentence without invoking completion, persists its sentence index, and asks the user to press Play. Player and LibraryModel integration checks simulate output changes and sleep notifications, confirming no sentence advance, persisted progress, and the recoverable resume message; a zero-minute timer check confirms timer expiry also stops generation at the saved sentence.
- Imported EPUBs use EPUB 3 cover-image or EPUB 2 meta name=cover metadata; PDFs render a small first-page thumbnail. Covers are saved separately from source books and the audio cache, shown in the library, migrated with the SQLite schema, and removed when a book is deleted. Fixtures verify both EPUB metadata styles, PDF rendering, cover persistence, and removal.
- The audio-cache sidebar reports filesystem bytes asynchronously. LRU eviction uses access metadata, protects playing audio plus cached current/next sentence targets, and leaves source books and saved progress intact. Cache rows persist generated WAV durations; an existing-cache migration initializes duration to zero. Tests verify actual bytes, LRU order, protected audio, schema migration, and source preservation.
- Worker disk-full and write-permission errors now have recoverable messages. A simulated disk-full failure after a partial audio write confirms the previous complete audio remains intact and the partial file is removed; import copy failures also map disk-full errors to a free-space action. PDF text detection accepts short selectable-text files rather than requiring a long document.
- An unexpected worker exit, including a clean exit without an orderly Quit, now clears readiness and reports a retryable error. The library clears stale request bookkeeping, stops the current player, preserves the current sentence, and lets Play retry it. An isolated subprocess test covers the worker exit; a library integration test verifies same-sentence retry, seek/voice cancellation, deletion of a late stale audio result, and sleep, output-change, and timer interruption progress and messages.
- Worker model state is committed only after download, model load, and voice-asset warmup succeed. Mocked interrupted-download and failed-warmup tests confirm the model remains uninstalled and that a later retry can complete. New synthesis requests also remove orphaned `.partial.wav` files left by a terminated worker before committing fresh output.
- Opt-in live integration tests verified the installed snapshot loads and synthesizes offline, then verified the actual `LibraryModel` can generate/cache current and sought-to sentences, evict those files without losing the book/progress, and regenerate the sought-to sentence with Hugging Face and Transformers offline modes enabled. A temporary worker also injects one disk-full exception at the loaded Kokoro model boundary, confirms the actionable error and absence of partial files, then retries successfully with real synthesis. These checks use temporary library/audio directories and keep AVAudio playback paused.
- Across four repeatable offline throughput benchmarks, the worker sustained 14.01–14.48× audio real-time for 24 varied sentences, with a 0.647–0.659-second maximum gap between completed requests and 627.2–866.1 MiB sampled peak RSS. This indicates ample synthesis throughput for 2× playback on these runs but does not verify continuous buffer behavior, long-session memory growth, or audible startup.
- Playback speed restores from its saved numeric value and clamps to the supported 0.75×–2× range. A dedicated check verifies fractional speed restoration and both bounds.
- A hardware-backed check plays a 1.2-second silent audio file and confirms the player completion callback does not fire before the file finishes (1.38 seconds measured). This verifies the AVAudioPlayerNode callback boundary, not Kokoro’s sentence endings or the user-reported cutoff.
- Sentence splitting now rejoins quoted dialogue with a following attribution such as “Ready?” she asked, preventing the attribution from becoming a separate playback unit. An executable regression check covers quoted attribution, abbreviations, decimals, and whitespace-only text.
- The reader now opens at the saved sentence, pauses automatic follow-scroll after manual scrolling, and exposes an accessible return-to-current-sentence button. The app UI showed the saved sentence in view, and a manual scroll revealed the button; activating it returned the reader without changing saved progress. Playback-driven behavior while actively listening still needs verification.
- Worker shutdown now runs from the application delegate on Quit, including after the last window has closed; closing the last window continues to keep the app alive. This lifecycle path builds but still needs a runtime check.
- The reader now supports a 760×520 minimum window, reduces reading margins, and switches playback controls to a compact two-row layout when the full control row does not fit. Icon-only import/playback/preview actions and speed/timer controls have explicit accessibility labels, including a pause label while audio is preparing. The development app bundle includes a generated open-book audio logo as its macOS icon.
- Book titles are capped at 48 Unicode grapheme characters with an ellipsis across the library, reader, navigation bar, player, and import preview; narrow layouts apply an additional visual truncation to fit. A focused test checks the exact boundary and a multi-scalar family-emoji title.
- Worker requests now use a foreground-priority queue. Seeking, selecting another book, or changing voices cancels obsolete requests; canceled outputs are deleted and late events are ignored. Two scheduler tests pass, and an offline worker integration trial confirmed a canceled request leaves no WAV and the foreground request completes next.
- Active local synthesis now checks for cancellation between emitted audio chunks and before committing a WAV. A worker test verifies cancellation leaves no output file.
- Audio cache keys now include a text-processing version, pinned model revision, voice, fixed synthesis speed, and whitespace-normalized narration text, so changes to those inputs cannot silently reuse incompatible speech.
- For a direct default-voice comparison, the worker generated the same passage offline in all six bundled voices. Samples are available under `/tmp/letshearit-voice-audition/`; the user has not yet selected a preferred voice.
- The target machine is documented above. Minimum supported macOS is not established beyond the current macOS 27.0 machine; the Swift package presently targets macOS 15.
- The user selected Heart · American as the default voice. Voice comfort still requires a 10-minute listening trial.
- PDF import and broader EPUB/library behavior still need representative file validation, including malformed input, duplicate imports, extraction quality, progress restoration, and an in-app drag-and-drop run. Both import formats have been manually exercised through the file picker; drop-target behavior is implemented but not manually verified.
- The current verification run passes debug and release builds, sentence-splitter checks, and all 29 required Python tests (default discovery skips the two opt-in integration tests). All three live offline integration/benchmark checks pass on the installed model, including an injected disk-full error followed by successful real synthesis. The development app bundle matches the current debug executable and icon without opening it or changing the running library session. Physical output-device changes and sleep/wake, a 30-minute 2× listening session, end-to-end 9-of-10 audible startup trials, the 10-minute voice-comfort trial, and UI-level offline import/playback after setup remain unverified.
