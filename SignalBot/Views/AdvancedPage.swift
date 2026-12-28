import SwiftUI

struct AdvancedPage: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        Form {
            Section("Receiving") {
                Toggle("Send read receipts", isOn: $model.settings.sendReadReceipts)
                Toggle(isOn: $model.settings.readFiles) {
                    Text("Read files sent to the bot")
                    Text("Files that aren't for the bot are deleted as soon as they arrive, the others after a day.")
                }
                Toggle("Download sticker packs", isOn: $model.settings.downloadStickers)
                Toggle("Download profile pictures", isOn: $model.settings.downloadAvatars)
                Toggle("Receive stories", isOn: $model.settings.receiveStories)
            }
            Section("Security") {
                Picker("Trust new keys", selection: $model.settings.trustMode) {
                    ForEach(TrustMode.allCases, id: \.self) { Text($0.label).tag($0) }
                }
                Note(model.settings.trustMode.detail)
                Toggle(isOn: $model.settings.keepSendLog) {
                    Text("Keep a log of sent messages")
                    Text("Lets Signal resend a message the other person couldn't decrypt.")
                }
            }
            Section("Network") {
                TextField("Signal proxy", text: $model.settings.tlsProxy, prompt: Text("Only where Signal is blocked"))
            }
            Section {
                TextField("signal-cli location", text: $model.settings.cliPath, prompt: Text("Find automatically"))
                TextField("Data folder", text: $model.settings.dataDirectory, prompt: Text("~/.local/share/signal-cli"))
                Button("Apply Locations") { Task { model.disconnect(); await model.refreshCLI() } }
            } header: { Text("Locations") } footer: {
                Note("The data folder holds the keys to the bot's account. Don't share it or keep it in a synced folder.")
            }
            Section {
                Picker("Detail", selection: $model.settings.verbosity) {
                    Text("Normal").tag(0)
                    Text("Detailed").tag(1)
                    Text("Everything").tag(2)
                }
                Toggle("Hide phone numbers and IDs", isOn: $model.settings.scrubLog)
                Toggle("Also save to a file", isOn: $model.settings.logToFile)
                if model.settings.logToFile {
                    Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([AppFiles.log]) }
                }
                DisclosureGroup("Recent activity") {
                    if model.log.isEmpty { Note("Nothing yet.") } else {
                        ScrollView {
                            Text(model.log.joined(separator: "\n")).font(.caption.monospaced())
                                .textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .frame(height: 200).defaultScrollAnchor(.bottom)
                    }
                }
            } header: { Text("Log") }
        }
    }
}

struct GeneralPage: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        Form {
            Section {
                Toggle(isOn: $model.settings.openAtLogin) {
                    Text("Start when you log in")
                    Text("Runs in the menu bar. Closing this window doesn't stop it.")
                }
                if let problem = model.loginProblem { ErrorText(problem) }
                Toggle("Connect when the app starts", isOn: $model.settings.connectOnLaunch)
                Toggle(isOn: $model.settings.keepAwake) {
                    Text("Keep this Mac awake while connected")
                    Text("The bot can't receive anything while the Mac sleeps. Closing a laptop's lid still puts it to sleep.")
                }
            }
            Section {
                Button("Show Settings Folder") { NSWorkspace.shared.activateFileViewerSelecting([AppFiles.settings]) }
            } footer: { Note("Your API key isn't in this folder. It's in your Mac's Keychain.") }
        }
    }
}
