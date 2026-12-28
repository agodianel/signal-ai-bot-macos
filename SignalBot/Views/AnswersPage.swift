import SwiftUI

struct AnswersPage: View {
    @Environment(AppModel.self) private var model

    /// Signal's list, plus chosen groups that aren't in it right now (for example while disconnected).
    private var groups: [SignalGroup] {
        model.groups + model.settings.answerGroups.filter { chosen in !model.groups.contains { $0.id == chosen.id } }
            .map { SignalGroup(id: $0.id, name: $0.name) }
    }

    var body: some View {
        @Bindable var model = model
        Form {
            Section {
                if groups.isEmpty {
                    Note(model.state == .on ? "The bot isn't in any groups yet. Add its account to a group in Signal, then refresh."
                         : "Connect to Signal to see the bot's groups.")
                }
                ForEach(groups) { group in
                    let chosen = model.settings.answerGroups.first { $0.id == group.id }
                    Toggle(isOn: Binding(get: { chosen != nil }, set: { model.setAnswers($0, in: group) })) {
                        Text(group.name)
                        if let chosen { Text("\(min(model.answersToday(chosen), chosen.dailyLimit)) of \(chosen.dailyLimit) answers used today") }
                    }
                    if let chosen {
                        Picker("Daily limit", selection: Binding(get: { chosen.dailyLimit }, set: { model.setDailyLimit($0, for: group.id) })) {
                            ForEach([10, 30, 100], id: \.self) { Text("\($0) answers").tag($0) }
                        }
                        Toggle(isOn: Binding(get: { chosen.readsReplies == true }, set: { model.setReadsReplies($0, for: group.id) })) {
                            Text("Also read the message being replied to")
                            Text("So someone can reply to a post or file and tag the bot. This group's files stay on this Mac for a day, and only the one replied to is sent to the AI.")
                        }
                    }
                }
                Button("Refresh Groups") { Task { await model.refreshGroups() } }.disabled(model.state != .on)
                if let problem = model.answerProblem { ErrorText("Last question: \(problem)") }
            } header: { Text("Answer when tagged in") } footer: {
                Note("When someone tags the bot, it checks the web and replies with its sources. It stays silent in every other group and whenever it isn't tagged.")
            }

            Section {
                TextField("Also answer to @", text: $model.settings.typedName, prompt: Text("signal-bot"))
            } footer: {
                Note("For people who type the name instead of picking the bot from Signal's list.")
            }

            Section("Good to know") {
                Note("Anyone in these groups can ask, and each answer uses your credit if the AI is a paid one.")
                Note("For privacy, the bot reads only the message that tags it and the files in it, never the group's history. The one message being replied to is included only where you turn that on.")
                Note("It answers in writing. If the person asks for it, for example \"answer by voice\", it sends a voice message instead.")
                Note("It can answer with charts, pictures of data, PDF, Word, Excel and PowerPoint files, if Claude does this job.")
                Note("Your personal instructions are not used in groups.")
                Note("In a group where only admins can post, other members can't ask questions.")
                if !model.isReady(model.settings.groupsAI) { ErrorText("Finish the setup on the AI page first.") }
            }
        }
        .task { await model.refreshGroups() }
    }
}
