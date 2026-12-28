import SwiftUI

struct ChannelsPage: View {
    @Environment(AppModel.self) private var model
    @State private var open: Channel.ID?

    var body: some View {
        if let id = open, model.channel(id) != nil {
            ChannelEditor(id: id) { open = nil }
        } else {
            Form {
                Section {
                    if model.settings.channels.isEmpty {
                        Note("No topic groups yet. For example: open calls in Europe for healthtech startups, every weekday at 9:00.")
                    }
                    ForEach(model.settings.channels) { channel in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(channel.name)
                                Note(status(channel))
                            }
                            Spacer()
                            if model.searching == channel.id { ProgressView().controlSize(.small) }
                            Button("Edit") { open = channel.id }
                        }
                    }
                    Button("New Topic Group") { open = model.addChannel() }
                } footer: {
                    Note("Each group has a topic. The bot searches the web for it on schedule and posts the links it finds. Searches use your Claude API credit.")
                }
            }
        }
    }

    private func status(_ channel: Channel) -> String {
        if channel.groupID == nil { return "Needs a Signal group" }
        if !channel.isReady { return "Needs a topic" }
        if !channel.active { return "Paused" }
        let next = channel.schedule.next(after: Date())?.formatted(date: .abbreviated, time: .shortened) ?? "not scheduled"
        return "Next search: \(next)" + (channel.lastResult.map { " · Last: \($0)" } ?? "")
    }
}

private struct ChannelEditor: View {
    @Environment(AppModel.self) private var model
    let id: Channel.ID
    let close: () -> Void

    @State private var invited: Set<Person.ID> = []
    @State private var onlyBotPosts = true
    @State private var busy = false
    @State private var groupError: String?
    @State private var result: Result<String, AppError>?
    @State private var confirmingRemoval = false

    /// Reads and writes this channel in the settings, even if the list changes underneath.
    private var channel: Binding<Channel> {
        Binding(get: { model.channel(id) ?? Channel() }, set: { new in model.update(id) { $0 = new } })
    }
    private var schedule: Binding<Schedule> {
        Binding(get: { channel.wrappedValue.schedule }, set: { new in
            model.update(id) { $0.schedule = new; $0.scheduledFrom = Date() }
        })
    }
    private var time: Binding<Date> {
        Binding(get: {
            Calendar.current.date(bySettingHour: schedule.wrappedValue.hour, minute: schedule.wrappedValue.minute, second: 0, of: Date()) ?? Date()
        }, set: {
            let parts = Calendar.current.dateComponents([.hour, .minute], from: $0)
            schedule.wrappedValue.hour = parts.hour ?? 9
            schedule.wrappedValue.minute = parts.minute ?? 0
        })
    }

    var body: some View {
        let current = channel.wrappedValue
        Form {
            Section {
                HStack {
                    Button { close() } label: { Label("All Topic Groups", systemImage: "chevron.left") }
                    Spacer()
                    Button("Remove…", role: .destructive) { confirmingRemoval = true }
                }
            }
            Section("Topic") {
                TextField("Name", text: channel.name)
                TextField("What to look for", text: channel.topic,
                          prompt: Text("Open calls, grants and accelerators in Europe for healthtech startups. Skip calls that close within a week."), axis: .vertical)
                    .lineLimit(3...8)
                TextField("Only these websites", text: channel.websites, prompt: Text("Optional, e.g. eic.ec.europa.eu, eithealth.eu"), axis: .vertical)
                if !current.domains.isEmpty { Note("Searches only: \(current.domains.joined(separator: ", "))") }
            }

            Section {
                Picker("Post in", selection: channel.groupID) {
                    Text(current.groupID == nil ? "Choose…" : "None").tag(String?.none)
                    ForEach(model.groups) { Text($0.name).tag(Optional($0.id)) }
                    if let group = current.groupID, !model.groups.contains(where: { $0.id == group }) {
                        Text("Saved group").tag(Optional(group))
                    }
                }
                if current.groupID == nil {
                    if model.settings.allowedPeople.isEmpty {
                        Note("To create a new group, first add yourself under Who Can Use It.")
                    } else {
                        ForEach(model.settings.allowedPeople) { person in
                            Toggle("Invite \(person.title)", isOn: Binding(
                                get: { invited.contains(person.id) },
                                set: { if $0 { invited.insert(person.id) } else { invited.remove(person.id) } }))
                        }
                        Toggle("Only the bot can post", isOn: $onlyBotPosts)
                        Button("Create Group in Signal", action: createGroup)
                            .disabled(busy || model.state != .on || invited.isEmpty)
                    }
                }
                if let groupError { ErrorText(groupError) }
                if model.state != .on { Note("Connect to Signal to create or choose a group.") }
            } header: { Text("Signal group") } footer: {
                Note("You can add more people to the group in Signal. They can't control the bot.")
            }

            Section {
                Toggle("Score how well each call fits my startup", isOn: Binding(get: { current.scoresFit == true }, set: { on in model.update(id) { $0.scoresFit = on } }))
                if current.scoresFit == true, model.settings.profile.isEmpty { ErrorText("Describe your startup on the My Startup page first.") }
                Toggle("Remind the group before calls close", isOn: Binding(get: { current.remindsDeadlines == true }, set: { on in model.update(id) { $0.remindsDeadlines = on } }))
            } header: { Text("Open calls") } footer: {
                Note("Everyone in the group sees the score and its reason. Reminders go out a week and a day before, for calls whose page gives an exact date.")
            }

            Section("Schedule") {
                Toggle("Search and post automatically", isOn: Binding(get: { current.active }, set: { on in
                    model.update(id) { $0.active = on; $0.scheduledFrom = Date() }
                }))
                Picker("How often", selection: schedule.frequency) {
                    ForEach(Frequency.allCases, id: \.self) { Text($0.label).tag($0) }
                }
                if current.schedule.frequency == .weekly {
                    Picker("Day", selection: schedule.weekday) {
                        ForEach([2, 3, 4, 5, 6, 7, 1], id: \.self) { Text(Calendar.current.weekdaySymbols[$0 - 1]).tag($0) }
                    }
                }
                DatePicker(current.schedule.frequency == .everySixHours ? "Starting at" : "Time", selection: time, displayedComponents: .hourAndMinute)
                Note("If your Mac is asleep at that time, the search runs when it wakes up.")
            }

            Section {
                Picker("Links per post", selection: channel.maxItems) {
                    ForEach([3, 5, 10], id: \.self) { Text("Up to \($0)").tag($0) }
                }
                Picker("Web searches each time", selection: channel.maxSearches) {
                    ForEach([3, 8, 15], id: \.self) { Text("Up to \($0)").tag($0) }
                }
            } header: { Text("Limits") } footer: { Note("More searches find more, but cost more and take longer.") }

            Section {
                HStack {
                    Button("Search Now", action: preview)
                        .disabled(busy || !model.hasKey || model.searching != nil || current.topic.isEmpty)
                    if model.searching == id { ProgressView().controlSize(.small); Note("This can take a few minutes.") }
                }
                if !model.hasKey { Note("Add your Claude API key on the AI page first.") }
                if let items = model.previews[id] {
                    if items.isEmpty { Note("Nothing new found.") }
                    ForEach(items) { item in
                        VStack(alignment: .leading, spacing: 3) {
                            Text(item.title).fontWeight(.medium)
                            if !item.deadline.isEmpty { Text("Deadline: \(item.deadline)").font(.callout) }
                            if let fit = item.fitLine { Text(fit).font(.callout) }
                            Note(item.summary)
                            if let url = LinkCheck.isPublic(item.url) { Link(item.url, destination: url).font(.callout) }
                        }
                    }
                    if !items.isEmpty {
                        Button("Post to Group", action: post).buttonStyle(.borderedProminent)
                            .disabled(busy || current.groupID == nil || model.state != .on)
                    }
                }
                ResultText(result: result)
                if let last = current.lastRun {
                    LabeledContent("Last run", value: last.formatted(date: .abbreviated, time: .shortened))
                    if let text = current.lastResult { if current.lastFailed { ErrorText(text) } else { Note(text) } }
                }
            } header: { Text("Try it") } footer: { Note("Shows the results here first. Nothing is posted until you choose Post to Group.") }
        }
        .confirmationDialog("Remove \(current.name)?", isPresented: $confirmingRemoval) {
            Button("Remove", role: .destructive) { close(); model.removeChannel(id) }
        } message: { Text("The bot stops searching and posting. The group itself stays in Signal.") }
        .onAppear { invited = Set(model.settings.allowedPeople.map(\.id)) }
        .task { await model.refreshGroups() }
    }

    private func createGroup() {
        perform(done: { groupError = $0 }) {
            let people = model.settings.allowedPeople.filter { invited.contains($0.id) }
            try await model.createGroup(for: channel.wrappedValue, people: people, onlyBotPosts: onlyBotPosts)
        }
    }

    private func preview() {
        result = nil
        perform(done: { if let error = $0 { result = .failure(AppError(error)) } }) { try await model.preview(id) }
    }

    private func post() {
        perform(done: { result = $0.map { .failure(AppError($0)) } ?? .success("Posted") }) { try await model.postPreview(id) }
    }

    private func perform(done: @escaping (String?) -> Void, _ work: @escaping () async throws -> Void) {
        busy = true
        Task {
            defer { busy = false }
            do { try await work(); done(nil) } catch { done(error.localizedDescription) }
        }
    }
}
