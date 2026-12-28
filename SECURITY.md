# Security and privacy

This is a personal project made with the help of AI tools. It hasn't had an independent security review. This page says what it does to protect you, and what it doesn't.

## What leaves your Mac

| What | Where it goes |
|---|---|
| Messages to the bot, and files it reads to answer | The AI you chose. With LM Studio or Ollama on this Mac, nowhere |
| Tagged group messages | The AI chosen for groups |
| Notes, contacts and applications, when you ask about them | The AI chosen for private chats |
| Startup profile, topics for topic groups | Anthropic |
| Search words | Anthropic with Claude, otherwise Tavily or Brave if you added a key |
| Web pages it opens or watches | The website, which sees your internet address |
| Signal messages | Signal, end-to-end encrypted, through signal-cli |
| Voice messages and spoken answers | Turned into text and speech on your Mac |

Files uploaded to Anthropic are deleted when a conversation ends, and expire after a day anyway. The app has no analytics.

## What is kept on your Mac

| What | Where |
|---|---|
| Settings, notes, contacts, applications | `~/Library/Application Support/Signal Bot/settings.json`, readable only by your user, **not encrypted by the app** |
| Allowed and declined actions | `activity.log` in the same folder |
| API keys | macOS Keychain |
| Signal keys and messages in transit | signal-cli's folder, `~/.local/share/signal-cli` |

signal-cli downloads the files of every chat the bot's account is in. The app deletes those that aren't for the bot on arrival, and the others after a day.

Turn on FileVault, since these folders are only as safe as your Mac.

## How it limits the AI

An AI can be tricked by text in a message, a web page or a file. So the limits are in the code, not only in what the AI is told.

- **Approvals.** Every command and calendar change needs a written YES from one person. Requests from others carry a number that must be repeated. A voice message never approves anything.
- **Sandbox.** Commands run with `sandbox-exec` in an empty folder that is erased afterwards, for one minute at most. Everything is forbidden unless listed: no personal files, apps, settings or home network.
- **Web filter.** Commands and opened pages can reach public websites only, not this Mac or the home network.
- **Links.** A page the AI wants to open must be one you wrote, or exactly one it found by searching. Anything else is asked first, because an address can carry private data out.
- **No function for it.** The bot has no way to create, change or delete your files, control apps or shut down the Mac.
- **Groups.** Only the message that tags the bot is read. Mac functions, notes and your personal instructions aren't available there.
- **Voice models.** Only the exact files listed in the code are accepted, checked with SHA-256.

## Known limits

- **A sandboxed command can see start-up details of your other running programs.** macOS lets any program read them, and sandbox rules can't prevent it. They can include passwords given to a program when it was started. Only a virtual machine would close this. Say NO to commands you don't understand.
- `sandbox-exec` still works, but Apple marks it as deprecated.
- Anyone in a group you turned on can ask questions, up to the daily limit, at your cost.
- Whoever can use your Mac account can read the settings and use the bot.
- The app isn't signed with an Apple developer account or notarized.

## Reporting a problem

Please don't describe a security problem in a public issue. Use **Security → Report a vulnerability** in this repository if it's available. Otherwise open an issue that only says you'd like to report something privately.

Never include API keys, phone numbers, `settings.json` or unedited logs.
