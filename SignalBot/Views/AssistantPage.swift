import SwiftUI

struct AssistantPage: View {
    @Environment(AppModel.self) private var model
    @State private var access: [String: Bool] = [:]

    var body: some View {
        @Bindable var model = model
        Form {
            Section {
                Toggle("Answer private messages", isOn: $model.settings.assistantOn)
                if !model.settings.allowedPeople.contains(where: { $0.canUseMac == true }) {
                    Note("Nobody can use this Mac yet. Turn it on for yourself under Who Can Use It.")
                }
            } footer: {
                Note("Message the bot from an allowed account. Send \"stop\" to end a task or \"new chat\" to start over.")
            }

            Section {
                Toggle("Let it read files on this Mac", isOn: $model.settings.readsMacFiles)
                if model.settings.readsMacFiles {
                ForEach(model.settings.folders, id: \.self) { folder in
                    HStack {
                        Text(folder)
                        Spacer()
                        if let ok = access[folder] {
                            Text(ok ? "Ready" : "No access").foregroundStyle(ok ? .green : .red)
                        }
                        Button("Remove") { model.settings.folders.removeAll { $0 == folder } }
                    }
                }
                HStack {
                    Button("Add Folder…", action: addFolder)
                    Button("Check Access", action: checkAccess).disabled(model.settings.folders.isEmpty)
                }
                }
            } header: { Text("Files on this Mac") } footer: {
                Note("You can then read these folders and get files from them in Signal. When someone else with Can use this Mac asks for a file, you're asked first, each time. Everything it opens is in the activity log. macOS asks once for each folder. Use Check Access now, so it doesn't ask while you're away. Hidden files and the bot's own files are always off limits.")
            }

            Section("What it does right away") {
                Note("Searches the web, sets reminders and, if you turned it on above, reads files in your folders. It also reads files you send it and makes new ones: charts, PDF, Word, Excel and PowerPoint. What it reads is sent to the AI you chose, unless that runs on this Mac.")
            }
            Section("What it asks first") {
                Note("Adding a calendar event, someone else looking at your files or calendar, opening a web page you didn't write yourself, and every command. The person chosen under Who Can Use It sees exactly what will happen and replies YES or NO, also for requests from others. With no answer in \(Assistant.approvalMinutes) minutes, it isn't done.")
                Note("Commands run in a sandbox: public websites and Python, one minute at most. They can't reach your files, apps or home network, change settings or shut down the Mac. One gap remains: macOS lets a command see the start-up details of your other running programs, which can include passwords. Say NO to commands you don't understand.")
            }

            Section("What nobody can make it do") {
                Note("Create, change or delete files on this Mac, open or control apps, change settings, or restart or shut down. The app has no function for it, and macOS blocks it in the sandbox, whatever someone writes to the bot.")
            }

            if !model.settings.reminders.isEmpty {
                Section("Reminders") {
                    ForEach(model.settings.reminders.sorted { $0.date < $1.date }) { reminder in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(reminder.text)
                                Note(reminder.date.formatted(date: .abbreviated, time: .shortened) + (reminder.repeats == .never ? "" : " · \(reminder.repeats.rawValue)"))
                            }
                            Spacer()
                            Button("Remove") { model.settings.reminders.removeAll { $0.id == reminder.id } }
                        }
                    }
                }
            }

            Section("Activity") {
                if model.activity.isEmpty { Note("Nothing since the app started.") }
                ForEach(Array(model.activity.suffix(10).reversed().enumerated()), id: \.offset) { Text($0.element).font(.callout).textSelection(.enabled) }
                if FileManager.default.fileExists(atPath: AppFiles.activity.path) {
                    Button("Show Full Log") { NSWorkspace.shared.activateFileViewerSelecting([AppFiles.activity]) }
                }
            }
        }
    }

    private func addFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = true
        guard panel.runModal() == .OK else { return }
        for url in panel.urls {
            let path = (url.path as NSString).abbreviatingWithTildeInPath
            if !model.settings.folders.contains(path) { model.settings.folders.append(path) }
        }
    }

    private func checkAccess() {
        for folder in model.settings.folders {
            let path = (folder as NSString).expandingTildeInPath
            Task {
                access[folder] = await Task.detached { (try? FileManager.default.contentsOfDirectory(atPath: path)) != nil }.value
            }
        }
    }
}
