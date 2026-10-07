# Cloud speech options for Let’s Hear It

Research date: October 4, 2026. Planning only; no application changes.

I used Exa to review 42 search results across three research workstreams: provider economics, competing readers, and integration requirements. Prices below were checked against primary provider pages. Search results are not 42 independent validated sources; overlapping results were consolidated. No paid API calls or listening benchmarks were performed.

## Recommendation

Keep local narration free and offer optional paid cloud narration with immediate setup. Start with hosted Kokoro for the affordable default. Test Chatterbox Turbo and Fish Audio for upgraded narration; use separate, clearly priced balances for expensive premium voices. Avoid unlimited premium generation.

The user confirmed the goal is both affordable default cloud voices and more natural premium narration. This research assumes Let’s Hear It manages provider billing, so customers do not need API keys. Prices are proposals, not validated willingness to pay.

## Existing app

The current app imports English EPUBs and text PDFs on macOS, runs Kokoro through MLX Audio, and requires an explicit runtime installation plus a 389 MB model snapshot. It generates one audio file per sentence, caches it locally, and prefetches the next sentence. Playback speed changes locally. The default audio cache has a 2 GB limit and can evict audio.

Relevant code: `Sources/LetsHearIt/LibraryModel.swift`, especially `playCurrentSentence`, `prefetchNextSentence`, `requestAudio`, `cacheKey`, and `evictCache`; local execution lives in `Sources/LetsHearIt/SpeechServices.swift`. Current website copy promises entirely local processing and no accounts, so cloud mode would require mode-specific explanations.

## Provider economics

For comparison, assume English narration at 150 words/minute and six characters per word including spaces: 54,000 characters per audio hour. An 80,000-word book is approximately 480,000 characters and 8.9 hours at 1×. These are planning assumptions, not measured app averages. The same generation costs the same when played faster, and cached replay does not need new synthesis. Costs exclude taxes, payment processing, servers, transfer, alignment, wasted prefetch, and retries.

| Provider/model | Listed synthesis price | Estimated cost/hour | Estimated 80k-word book |
| --- | --- | --- | --- |
| DeepInfra Kokoro | $0.62 / million characters | $0.033 | $0.30 |
| DeepInfra Chatterbox Turbo | $1 / million characters | $0.054 | $0.48 |
| Google WaveNet | $4 / million characters | $0.216 | $1.92 |
| Fish Audio S2.1 Pro | $15 / million UTF-8 bytes | ~$0.81 | ~$7.20 |
| Google Neural2 / Polly Neural | $16 / million characters | $0.864 | $7.68 |
| Google Chirp 3 HD / Polly Generative | $30 / million characters | $1.62 | $14.40 |
| ElevenLabs Flash/Turbo | $50 / million characters | $2.70 | $24 |
| ElevenLabs Multilingual v2/v3 | $100 / million characters | $5.40 | $48 |

Fish estimates assume predominantly ASCII English, where each character occupies one UTF-8 byte. Unicode punctuation and other languages change this relationship. Provider free tiers are deliberately excluded from sustainable cost calculations. Prices must be checked again when implementing, including service-tier selection.

Primary sources:

- [DeepInfra Kokoro pricing and features](https://deepinfra.com/hexgrad/Kokoro-82M) and [API documentation](https://deepinfra.com/hexgrad/Kokoro-82M/api).
- [DeepInfra Chatterbox Turbo](https://deepinfra.com/ResembleAI/chatterbox-turbo) and [voice creation documentation](https://deepinfra.com/ResembleAI/chatterbox-turbo/api).
- [Google Cloud TTS pricing](https://cloud.google.com/text-to-speech/pricing).
- [Fish pricing and concurrency limits](https://docs.fish.audio/developer-guide/models-pricing/pricing-and-rate-limits).
- [Amazon Polly pricing](https://aws.amazon.com/polly/pricing/). Speech Marks are billed separately; requesting both audio and marks adds cost.
- [ElevenLabs API pricing](https://elevenlabs.io/pricing/api). These are API rates, not consumer subscription credit conversions.

Google also lists Gemini 2.5 Flash TTS at $10/million output audio tokens, with 25 tokens per audio second: $0.90/audio hour plus text-input charges. This could be another premium candidate. Audio-token pricing needs its own reconciliation rather than treating it as character billing.

Hosting the same Kokoro model is not automatically economical: [fal's Kokoro endpoint](https://fal.ai/models/fal-ai/kokoro/american-english) lists $0.02/1,000 characters, or $20/million—about 32× the DeepInfra list rate.

## Which models to test

1. Hosted Kokoro: likely the simplest affordable baseline because the app already uses that model family. Do not assume identical voice IDs, pronunciation, model version, or output to the MLX conversion. The DeepInfra page advertises timestamps, streaming, multiple audio formats, and zero retention; validate actual endpoint behavior and contractual retention before making promises.
2. Chatterbox Turbo: inexpensive enough to include if blind listening confirms a quality improvement. Its price is not proof of quality. The inspected API docs describe creating voices from reference recordings. Establish a permitted stock voice/reference library before shipping; an open model license does not establish rights to every reference voice. Timestamp support for this endpoint was not established.
3. Fish S2.1 Pro: candidate for a distinct paid premium catalog. Its documented initial concurrency is five active requests, increasing with prepaid totals. Benchmark queueing and reserve capacity for foreground playback.
4. ElevenLabs: test as a premium benchmark or later optional offering. At the published rates, ordinary books can consume more inference cost than a small monthly subscription collects.

Do not rank voices based on vendor quality claims. Compare the same fiction dialogue, nonfiction, names, abbreviations, numbers, and long sentences. Listen to consecutive passages for voice consistency, omissions, repetitions, and fatigue.

## Pricing brainstorm

| Offer | Suggested initial experiment | Rationale |
| --- | --- | --- |
| Local | Free; unlimited on-device generation | Preserves the existing private/offline value |
| Cloud trial | 20,000 Kokoro characters once | Roughly 22 minutes under the stated assumptions; ~$0.012 synthesis cost |
| Cloud | $5.99/month; 2 million standard characters | Roughly 37 generated hours or four example books; Kokoro inference costs $1.24 if fully consumed |
| Standard top-up | $4.99; 1 million standard characters | Serves occasional readers and gives a clear alternative to subscribing |
| Premium | Separate prepaid, model-specific allowance | Prevents a costly voice from consuming the inexpensive subscription budget |

The cloud proposal has approximately 79% contribution before all non-inference costs on Kokoro at full allowance consumption. If all two million characters instead use Chatterbox at $1/million, inference costs $2, leaving approximately 67% before other expenses. Neither number is net profit. Trial abuse, refunds, support, hosting and payment fees need budgeting.

For a concrete premium pricing experiment, $9.99 for 250,000 Fish bytes costs $3.75 in inference and generates roughly 4.6 hours of ASCII-English speech under our assumptions. The same allowance at ElevenLabs Flash list rates costs $12.50, so it cannot be sold at that price. Premium allowances must match the selected provider/model, or use a published conversion rate.

Start monthly, with explicit caps and manual top-ups. Defer annual promises until usage and retention are understood. Balance wording should distinguish new generation from listening: a replay is free while the audio remains cached; switching voice or regenerating evicted audio can use credits. Decide the policy before launch. Pinning paid audio or retaining it in a bounded account-scoped store could reduce surprise regeneration charges, but introduces storage costs.

Prefer one affordable plan and an optional premium purchase over many named tiers. Display approximate hours to help users understand value, but bill in a stable unit and describe hours as estimates. Character/byte accounting must be reconciled with actual provider usage.

## Competitive positioning

[Speechify Reader](https://speechify.com/pricing/) displays Premium at $29/month. [NaturalReader](https://help.naturalreaders.com/en/articles/8854700-plans-pricing-personal-version) lists Lite at $13.90, Plus at $20.90 and Pro at $25.90 per month, with lower effective annual prices. Both offer broader platforms and features, so these are market anchors, not direct feature-equivalent comparisons.

Let’s Hear It could position itself as a focused native Mac reader: bring your EPUB or PDF, choose free local speech or instant cloud voices, follow the text, and keep progress and cached audio on the Mac. Premium voice choice is the upsell. Avoid implying that cloud speech retains the current entirely offline/private processing promise.

## Smallest implementation shape

`Mac app → authenticated Let’s Hear It backend → speech provider → audio → Mac cache/player`

Use provider keys only on the backend. Authenticate users, validate text lengths and allowed models, enforce quota atomically, and use stable generation request IDs so retries do not double-debit customer balances. Reserve quota before dispatch; settle according to a defined success/failure policy. Provider charges for partial or repeated work must be accounted for even when the customer is not charged twice.

Keep EPUB/PDF extraction on the Mac; send only narration text required for cloud generation. This still sends book excerpts off-device. Specify what the backend logs and stores, the provider receiving text, and what happens when cloud service is unavailable. Only offer local fallback when its runtime/model is already installed, and avoid silently switching voices.

Reuse sentence files and existing playback/highlighting first. Replace fixed one-sentence prefetch with a bounded duration-aware buffer if measurements show network latency causes gaps, particularly at 2× speed. Batching into paragraphs may improve prosody, but requires tested alignment for accurate sentence seeking/highlighting. DeepInfra Kokoro exposes word timestamps; schema presence is not proof of their accuracy.

Cache identity must include provider, model/version, voice, and synthesis settings. Retain playback speed as a local operation. Use prerecorded stock voice previews to prevent every preview from generating a bill. Stop unnecessary cloud generation on pause, seek, sleep timer and quit; already dispatched upstream work may still incur cost.

Choose one provider for the first affordable release. Add another only for a validated voice improvement or reliability need. Self-hosting GPUs can be reconsidered after measured volume justifies idle capacity and operational work.

## Validation before selecting a provider

- Compare identical passages and measure time to first playable sentence, gaps at 2×, synthesis throughput, billing units, and usable stock voice availability.
- Check that sentence-level narration sounds acceptable; evaluate paragraph synthesis only with reliable timing.
- Measure provider charges for retries, failures, cancellation and returned-but-unplayed prefetch. Test quota enforcement under concurrent requests and repeated request IDs.
- Exercise voice switching, cache eviction, reconnects and exhausted balance so paid playback never triggers unexplained spending.
- Validate willingness to pay with a small monthly beta. Track first-play completion, cloud conversion, generated characters per paying account, standard/premium preference, and cancellation reasons.

Unresolved before implementation: provider terms for this paid reader use case, Chatterbox stock voice rights and alignment, exact endpoint limits/concurrency for Kokoro, real voice quality and latency, customer tolerance for regeneration charges, billing processor/account eligibility, and actual variable infrastructure cost. None requires resolving merely to brainstorm; all influence a production offer.
