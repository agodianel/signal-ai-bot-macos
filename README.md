<p align="center"><img src="SignalBot/Assets.xcassets/AppIcon.appiconset/icon-128@2x.png" width="128" alt="Signal Bot icon"></p>

<h1 align="center">Signal Bot for macOS</h1>

<p align="center">
A menu bar app that turns a Signal account into a personal AI assistant.<br>
Works with Claude, local models (LM Studio, Ollama) and services with an OpenAI-style address.
</p>

![Overview page](docs/images/overview.png)

> [!NOTE]
> **Made with the help of AI tools.** The code, documentation and artwork in this project were created with substantial help from AI tools, directed by the author. It has not had an independent security review. Read the code and judge for yourself before trusting it with your messages, files or API keys.

> [!IMPORTANT]
> **Unofficial.** This project is not affiliated with, endorsed by or supported by Signal, Anthropic, OpenAI or any other company named here. It uses [signal-cli](https://github.com/AsamK/signal-cli), an unofficial Signal client. Use a separate Signal account for the bot, never your main one.

## What it does

| | |
|---|---|
| **Private assistant** | Message the bot from your phone. It searches the web, sets reminders, reads files you send or folders you allow, and makes PDF, Word, Excel and PowerPoint files. |
| **Answers in groups** | Someone tags the bot in a group you chose, and it replies to that message with sources. |
| **Topic groups** | Searches the web for a topic on a schedule and posts the links to a Signal group, for example open calls for startups. |
| **Voice** | Understands voice messages and answers with a spoken one, using models that run on your Mac (Whisper and Qwen3-TTS). |
| **Notes and tracker** | Notes, contacts with follow-ups, and funding applications with deadline reminders. |
| **Daily briefing** | Calendar, reminders, closing deadlines and news in one message. Watches web pages for changes. |
| **Applications** | Scores open calls against your startup's profile and drafts applications as Word documents. It never submits anything. |

Details and example messages: [docs/FEATURES.md](docs/FEATURES.md)

## Screenshots

All names, numbers and groups in these pictures are invented.

| | |
|---|---|
| ![Who can use it](docs/images/who-can-use-it.png) **Who can use it** | ![Private assistant](docs/images/private-assistant.png) **Private assistant** |
| ![AI page](docs/images/ai.png) **Claude and other AI** | ![Voice page](docs/images/voice.png) **Voice models** |
| ![Notes and tracker](docs/images/notes-and-tracker.png) **Notes and tracker** | ![Topic group](docs/images/topic-group.png) **A topic group** |
| ![Answers in groups](docs/images/answers-in-groups.png) **Answers in groups** | |

## Requirements

- A Mac with Apple silicon and macOS 15 or later. Developed and tested on macOS 27.
- [Xcode](https://developer.apple.com/xcode/) to build it. Built with Xcode 27.3.
- [Homebrew](https://brew.sh), which the app uses to install signal-cli.
- A **separate Signal account** for the bot, on a phone you can scan a QR code with.
- An AI: a [Claude API key](https://platform.claude.com), a model running in LM Studio or Ollama, or a key for a service with an OpenAI-style address. Paid services bill you for use.

## Quick start

```bash
git clone https://github.com/agodianel/signal-ai-bot-macos.git
```

```bash
cd signal-ai-bot-macos && ./build.sh
```

Move `Signal Bot.app` to Applications and open it. The Overview page lists the four steps: install signal-cli, link the bot's account, choose who can use it, connect your AI.

Full guide, including local AI, voice models and problems: [docs/SETUP.md](docs/SETUP.md)

## Safety in short

- Only people you allow can message the assistant. Everyone else is ignored.
- Every command needs a written **YES** from one person you choose. A voice message never counts.
- Commands run in a sandbox with Python and public websites. They can't reach your files, apps, settings or home network.
- The bot can't create, change or delete files on your Mac, or shut it down. There is no function for it.
- In groups, the bot reads only the message that tags it, never the history.
- API keys are kept in the macOS Keychain.

There is one known gap and there are things that leave your Mac, depending on the AI you choose. Please read [SECURITY.md](SECURITY.md) before you use it.

## Documentation

- [Setup](docs/SETUP.md)
- [Features and example messages](docs/FEATURES.md)
- [Security and privacy](SECURITY.md)
- [Development](docs/DEVELOPMENT.md)
- [Third-party software and models](THIRD_PARTY.md)
- [Changelog](CHANGELOG.md)

## Not included

- **Group calls.** signal-cli doesn't support joining them in a release yet.
- **A ready-made app.** You build it yourself, because the project isn't signed or notarized with an Apple developer account.

## Licence

[MIT](LICENSE). signal-cli and the voice models have their own licences, listed in [THIRD_PARTY.md](THIRD_PARTY.md).

The software is provided as is, without warranty. You are responsible for how you use it, including Signal's terms, the terms of the AI service you choose, and the privacy of people in your groups. Answers from an AI can be wrong.
