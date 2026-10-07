# Third-party models and runtime

Speech dependencies are installed on demand. The packaged app also includes these tools:

- **Sparkle 2.10.0** — macOS updater, MIT. The pinned Swift package verifies the framework download checksum; its license is bundled under `Contents/Resources/Licenses/Sparkle.txt`. [Source and license](https://github.com/sparkle-project/Sparkle).
- **uv** — Python setup tool, MIT or Apache-2.0. Its version and license notices are bundled under `Contents/Resources/SpeechRuntime/Licenses/`. [Source and licenses](https://github.com/astral-sh/uv).

- **Kokoro-82M MLX conversion** — `mlx-community/Kokoro-82M-bf16`, Apache-2.0. Model revision: `a71e4d38b236d968966a2002c4c895dbd12b1c3c`. [Model card](https://huggingface.co/mlx-community/Kokoro-82M-bf16), [upstream model](https://huggingface.co/hexgrad/Kokoro-82M), [voice inventory](https://huggingface.co/hexgrad/Kokoro-82M/blob/main/VOICES.md).
- **Chatterbox Turbo MLX conversion** — optional `mlx-community/chatterbox-turbo-fp16`, MIT. Model revision: `b2d0a13aa7cfff0a06d9acb247ae91c8f19a6d75`. Its default voice is provided by the model’s conditioning assets. [Model card](https://huggingface.co/mlx-community/chatterbox-turbo-fp16), [upstream model and license](https://huggingface.co/ResembleAI/chatterbox-turbo).
- **S3TokenizerV2 MLX conversion** — Chatterbox speech tokenizer, pinned to `e0c9886f0e1c35ae85b1f27277416fb19fc72bec`. [Model card](https://huggingface.co/mlx-community/S3TokenizerV2). Downloaded alongside Chatterbox; synthesis resolves this exact local snapshot.
- **MLX Audio** — Apple Silicon inference runtime. Dependency resolution is recorded in `uv.lock`. [Source and license](https://github.com/Blaizzy/mlx-audio).
- **Misaki and English text-processing assets** — Kokoro English text normalization and phonemization. [Source](https://github.com/hexgrad/misaki).
- **spaCy English model** — `en_core_web_sm` 3.8.0. [Model card and license](https://spacy.io/models/en#en_core_web_sm).

The model download uses the pinned MLX conversion. Check the linked model and dependency license notices when changing model or runtime revisions.
