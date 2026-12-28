# Third-party software and models

## Built into the app

| Project | Licence |
|---|---|
| [argmax-oss-swift](https://github.com/argmaxinc/argmax-oss-swift) 1.2.0 (WhisperKit and TTSKit) | MIT. It contains parts of [swift-transformers](https://github.com/huggingface/swift-transformers), Apache 2.0; see its NOTICES file |
| [swift-argument-parser](https://github.com/apple/swift-argument-parser) 1.8.2, needed by the package above | Apache 2.0 |

Xcode downloads both when you build. Their code isn't in this repository. If you share a built app, include their licence texts.

## Installed separately

| Project | Licence |
|---|---|
| [signal-cli](https://github.com/AsamK/signal-cli), a separate program installed with Homebrew | GPL 3.0 |

## Voice models, downloaded only if you choose them

| Model | Made by | Licence of the original |
|---|---|---|
| Whisper | OpenAI | Apache 2.0 on [Hugging Face](https://huggingface.co/openai/whisper-large-v3) |
| Whisper for Core ML | [Argmax](https://huggingface.co/argmaxinc/whisperkit-coreml) | MIT |
| Qwen3-TTS and the Qwen3 tokenizer | [Alibaba's Qwen team](https://huggingface.co/Qwen) | Apache 2.0 |
| Qwen3-TTS for Core ML | [Argmax](https://huggingface.co/argmaxinc/ttskit-coreml) | None stated on its page in December 2026 |

## Names

Signal, Claude, OpenAI, Whisper, Qwen, LM Studio, Ollama, Tavily, Brave, Apple and other names belong to their owners. They're used here only to say what the app works with.
