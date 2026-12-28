# Development

A SwiftUI app in Swift 6, for macOS 15 and later. It keeps `signal-cli jsonRpc` running and talks to it over standard input and output.

## Code

| Files | Job |
|---|---|
| `SignalBotApp.swift`, `AppModel.swift` | The app, its state, the connection, schedules and group answers |
| `SignalConnection.swift`, `SignalCLI.swift` | The running signal-cli process; finding, installing and one-off commands |
| `ClaudeAPI.swift`, `OtherAI.swift` | Requests to Claude and to OpenAI-style services |
| `WebSearch.swift` | Tavily and Brave, for the other AI |
| `Assistant.swift`, `MacTools.swift` | Private conversations, approvals, and what can be done on the Mac |
| `CommandSandbox.swift`, `SandboxCheck.c`, `WebFilter.swift` | The sandbox for commands, and the only way out to the web |
| `Records.swift` | Notes, contacts, applications and their reminders |
| `Planner.swift`, `PageSnapshot.swift` | Deadlines, briefing, calendar, watched pages; pictures of web pages |
| `VoiceModel.swift`, `Speech.swift`, `Voice.swift` | Voice models with fixed versions and checksums; speaking and listening |
| `SharedFile.swift` | Files people send and files Claude makes, and cleaning them up |
| `Channel.swift`, `GroupQuestion.swift` | Topic groups and tagged questions |
| `Settings.swift`, `Keychain.swift` | Settings and keys |
| `Views/` | One file per page, more or less |
| `Design/make-icon.swift` | Draws the app icon |

## Rules to keep

- Limits are enforced in the code, never only in what the AI is told. Web pages, files, calendar entries, names and group messages are untrusted.
- In groups the bot reads only the message that tags it. The one message being replied to is added only where the owner turned that on.
- A request that holds private data must not be able to open links the AI wrote. That is why the briefing gets its news from a separate request, and why `web_fetch` ignores links from the app's own tools.
- A page found by searching opens without asking only if its address is exactly the one found.
- Anything the Mac opens goes through `WebFilter`. macOS skips proxies for the Mac's own addresses, so those are blocked separately.
- New settings need a default value, so files from older versions still load.

## Testing without real accounts

Build with `SWIFT_ACTIVE_COMPILATION_CONDITIONS=TESTHOOKS` and another `PRODUCT_BUNDLE_IDENTIFIER`. Normal builds ignore these variables:

| Variable | Use |
|---|---|
| `SIGNALBOT_HOME` | An empty folder for separate settings |
| `SIGNALBOT_CLAUDE` | Address of a stand-in for the Claude API |
| `SIGNALBOT_SEARCH` | Address of a stand-in for the search service |
| `SIGNALBOT_KEYS` | Made-up API keys as JSON, so the Keychain isn't touched |
| `SIGNALBOT_WINDOW` | Set it to open the window, which otherwise stays closed |

In that folder's `settings.json`, point `cliPath` at a stand-in for signal-cli and `dataDirectory` at an empty folder. The repository has no automated tests yet.

## Releases

Versions follow [Semantic Versioning](https://semver.org). Update `MARKETING_VERSION` in the Xcode project and [CHANGELOG.md](../CHANGELOG.md), then tag the commit `vX.Y.Z`.
