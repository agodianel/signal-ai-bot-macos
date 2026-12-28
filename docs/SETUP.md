# Setup

## 1. Build the app

```bash
./build.sh
```

This builds `Signal Bot.app` in the project folder. Move it to Applications and open it. It appears in the menu bar.

On the first build Xcode downloads one package, [argmax-oss-swift](https://github.com/argmaxinc/argmax-oss-swift), at a fixed version.

After a rebuild macOS can ask again whether the app may use its key in the Keychain, because the app has changed. Choose **Always Allow**.

## 2. Install signal-cli

Open **Signal Account** and choose **Install**. The app runs `brew install signal-cli`. If you already have it, the app finds it.

## 3. Link the bot's Signal account

> [!WARNING]
> Use a separate Signal account. signal-cli can read every message the linked account receives.

You need a second phone number registered in Signal. On a computer or phone that already has your main Signal, the second account needs its own Signal installation, such as another phone.

1. On the **Signal Account** page, choose **Link Account…**. A QR code appears.
2. On the phone with the bot's account, open Signal, then **Settings → Linked devices → Link a new device**.
3. Scan the code and confirm.

## 4. Choose who can use it

1. Send the bot any message from your main account.
2. Open **Who Can Use It**. You appear under *Add by messaging the bot*. Check that it's really you, then choose **Allow**.
3. Turn on **Can use this Mac** only for yourself.
4. Under **Approvals**, choose yourself. Only this person's YES counts, also for requests from others.

## 5. Connect an AI

Open the **AI** page. You can use one AI for private chats and another for groups.

**Claude**

Create a key in the [Claude Console](https://platform.claude.com) and paste it into the app. Use is billed to that account, separately from a Claude subscription. Topic groups and file making need Claude.

**An AI on your Mac**

1. In LM Studio, load a model that supports tools and start the local server. In Ollama, pull such a model.
2. In the app, choose LM Studio or Ollama under **Other AI**, then the model.
3. Set *Private assistant* or *Answers in groups* to that model.

**Another service**

Choose OpenAI, OpenRouter, Mistral or Groq, or enter any address that works the same way. Services on the internet must use `https`.

**Web search for the other AI**

Claude searches by itself. For another AI, add a key from [Tavily](https://tavily.com) or [Brave Search](https://brave.com/search/api/) on the same page. The search words go to that service.

## 6. Voice (optional)

Open the **Voice** page and download the models you want:

| Model | Job | Size |
|---|---|---|
| Qwen3-TTS 0.6B | Speaking | 1.1 GB |
| Qwen3-TTS 1.7B | Speaking | 2.18 GB |
| Whisper Small | Understanding | 220 MB |
| Whisper Large v3 Turbo | Understanding | 629 MB |

Without them the app uses Apple's speech recognition and the voices that come with macOS.

The first voice message after a download can take about a minute while macOS prepares the model. Later ones take seconds.

## If something doesn't work

| Problem | What to try |
|---|---|
| Linking fails with "403" | The bot's account may have been removed from linked devices. Start linking again with a new code. |
| The bot doesn't answer you | Check that **Overview** says Connected and that you're listed under **Who Can Use It**. |
| It doesn't answer in a group | The group must be turned on under **Answers in Groups**, and the message must tag the bot. |
| It stops when the Mac sleeps | Turn on **Keep this Mac awake while connected** under **General**. Closing a laptop's lid still puts it to sleep. |
| It says a key can't be read | Quit and reopen the app, then choose **Always Allow** if macOS asks. |
| Anything else | The log is under **signal-cli Options**. Keep *Hide phone numbers and IDs* on before you share it. |

## Removing it

1. Quit the app and delete it.
2. On the bot's phone, remove the linked device in Signal.
3. Delete `~/Library/Application Support/Signal Bot` (settings and voice models).
4. In Keychain Access, delete the items named "Signal Bot".
5. Run `brew uninstall signal-cli`. Its data is in `~/.local/share/signal-cli`; other programs that use signal-cli share that folder.
