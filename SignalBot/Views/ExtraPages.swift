import SwiftUI

struct StartupPage: View {
    @Environment(AppModel.self) private var model

    private var folderIsReadable: Bool {
        let folder = (model.settings.applicationFolder as NSString).expandingTildeInPath
        return (try? MacTools.resolve(folder, folders: model.settings.folders)) != nil
    }

    var body: some View {
        @Bindable var model = model
        Form {
            Section {
                TextField("About your startup", text: $model.settings.profile, prompt: Text("""
                What you do and for whom. Country and legal form. Year founded and team size. Stage and what you've already achieved. Funding you want and what for. What you're not eligible for or not interested in.
                """), axis: .vertical).lineLimit(8...20).labelsHidden().multilineTextAlignment(.leading)
            } header: { Text("About your startup") } footer: {
                Note("Used to score calls and draft applications. It's sent to Claude, so leave out patient data and secrets. The more exact it is, the better the scores.")
            }

            Section {
                LabeledContent("Documents for applications") {
                    HStack {
                        Text(model.settings.applicationFolder.isEmpty ? "None" : model.settings.applicationFolder)
                        Button("Choose…", action: choose)
                        if !model.settings.applicationFolder.isEmpty { Button("Clear") { model.settings.applicationFolder = "" } }
                    }
                }
                if !model.settings.applicationFolder.isEmpty, !model.settings.readsMacFiles {
                    ErrorText("Reading files is off. Turn it on under Private Assistant, or send the documents in the chat.")
                } else if !model.settings.applicationFolder.isEmpty, !folderIsReadable {
                    ErrorText("The assistant may not read this folder. Add it on the Private Assistant page.")
                }
            } footer: { Note("For example your pitch deck, past applications and team CVs.") }

            Section("How to use it") {
                Note("In a topic group's settings, turn on the fit score and the deadline reminders.")
                Note("In your private chat, write \"draft an application for\" and the link, or \"draft the best call from this week\". You get a Word document with gaps clearly marked. It never submits anything.")
            }
        }
    }

    private func choose() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        model.settings.applicationFolder = (url.path as NSString).abbreviatingWithTildeInPath
    }
}

struct BriefingPage: View {
    @Environment(AppModel.self) private var model
    @State private var calendarAllowed = CalendarReader.isAllowed

    var body: some View {
        @Bindable var model = model
        let people = model.settings.allowedPeople.filter { $0.canUseMac == true }
        let time = Binding<Date>(get: {
            Calendar.current.date(bySettingHour: model.settings.briefing.schedule.hour, minute: model.settings.briefing.schedule.minute, second: 0, of: Date()) ?? Date()
        }, set: {
            let parts = Calendar.current.dateComponents([.hour, .minute], from: $0)
            model.settings.briefing.schedule.hour = parts.hour ?? 7
            model.settings.briefing.schedule.minute = parts.minute ?? 30
            model.settings.briefing.since = Date()
        })
        Form {
            Section {
                Toggle("Send a daily briefing", isOn: Binding(get: { model.settings.briefing.on }, set: { model.settings.briefing.on = $0; model.settings.briefing.since = Date() }))
                    .disabled(people.isEmpty)
                if people.isEmpty { Note("First turn on Can use this Mac for yourself under Who Can Use It.") }
                DatePicker("Time", selection: time, displayedComponents: .hourAndMinute)
                Picker("Days", selection: $model.settings.briefing.schedule.frequency) {
                    Text(Frequency.daily.label).tag(Frequency.daily)
                    Text(Frequency.weekdays.label).tag(Frequency.weekdays)
                }
                if people.count > 1 {
                    Picker("Send to", selection: Binding(get: { model.briefingPerson?.id ?? "" }, set: { model.settings.briefing.person = $0 })) {
                        ForEach(people) { Text($0.title).tag($0.id) }
                    }
                }
                TextField("News about", text: $model.settings.briefing.topics, prompt: Text("Optional, e.g. digital health in Europe, medical device rules"), axis: .vertical)
                Toggle("Also as a voice message", isOn: Binding(get: { model.settings.briefing.speaks == true }, set: { model.settings.briefing.speaks = $0 }))
                Button("Send One Now") { model.sendBriefing() }.disabled(people.isEmpty || model.state != .on || !model.isReady(model.settings.assistantAI))
            } header: { Text("Briefing") } footer: {
                Note("Your events, reminders, new calls, closing dates and news in one message. If the bot is offline at that time, it comes as soon as it's back.")
            }

            Section {
                if calendarAllowed {
                    Toggle("Include my calendar", isOn: $model.settings.briefing.calendar)
                } else {
                    Button("Allow Calendar Access") {
                        Task {
                            if await CalendarReader.ask() { calendarAllowed = true }
                            else if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars") { NSWorkspace.shared.open(url) }
                        }
                    }
                }
            } header: { Text("Calendar") } footer: {
                Note("The titles, times and places of your events are sent to Claude. With access, you can also ask about your day or add events, which needs your YES.")
            }

            Section {
                if model.settings.watches.isEmpty { Note("None yet. Write to the bot: \"tell me when applications open on\" and the link.") }
                ForEach(model.settings.watches) { watch in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) { Text(watch.note); Note(watch.url) }
                        Spacer()
                        if watch.failures > 0 { Text("Can't open it").foregroundStyle(.red) }
                        Button("Remove") { model.removeWatch(watch) }
                    }
                }
            } header: { Text("Watched pages") } footer: {
                Note("Checked every \(Int(Watch.hours)) hours while the Mac is awake. Pages that need a sign-in can't be watched.")
            }
        }
    }
}

struct VoiceSection: View {
    @Environment(AppModel.self) private var model
    @State private var available: [String] = []
    @State private var states: [String: Voice.Status] = [:]
    @State private var installing: String?
    @State private var problem: String?

    var body: some View {
        @Bindable var model = model
        Section {
            if Voice.isAvailable {
                ForEach(model.settings.voiceLanguages, id: \.self) { language in
                    HStack {
                        Text(Voice.name(language))
                        Spacer()
                        switch states[language] {
                        case .ready: Text("Ready").foregroundStyle(.green)
                        case .unsupported: Text("Not supported").foregroundStyle(.red)
                        case .missing where installing == language: ProgressView().controlSize(.small)
                        case .missing: Button("Download") { install(language) }.disabled(installing != nil)
                        case nil: EmptyView()
                        }
                        Button("Remove") { model.settings.voiceLanguages.removeAll { $0 == language } }
                    }
                }
                if model.settings.voiceLanguages.count < 3 {
                    Menu("Add Language") {
                        ForEach(available.filter { !model.settings.voiceLanguages.contains($0) }, id: \.self) { language in
                            Button(Voice.name(language)) { model.settings.voiceLanguages.append(language) }
                        }
                    }
                }
                if let problem { ErrorText(problem) }
            } else { Note("Voice messages need macOS 26 or later.") }
        } header: { Text("Languages for Apple's speech recognition") } footer: {
            Note("Choose the languages people speak in their messages. Downloads come from Apple.")
        }
        .task(id: model.settings.voiceLanguages) {
            available = await Voice.languages()
            for language in model.settings.voiceLanguages { states[language] = await Voice.status(language) }
        }
    }

    private func install(_ language: String) {
        installing = language
        problem = nil
        Task {
            do { try await Voice.install(language) } catch { problem = "The download didn't work: \(error.localizedDescription)" }
            states[language] = await Voice.status(language)
            installing = nil
        }
    }
}
