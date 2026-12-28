import SwiftUI

struct AccessPage: View {
    @Environment(AppModel.self) private var model
    @State private var entry = ""
    @State private var entryError: String?
    @State private var testing: String?
    @State private var testResults: [String: Result<String, AppError>] = [:]

    var body: some View {
        Form {
            Section {
                if model.settings.allowedPeople.isEmpty { Note("Nobody yet. Add your main Signal account.") }
                ForEach(model.settings.allowedPeople) { person in
                    VStack(alignment: .leading, spacing: 6) {
                        PersonRow(person: person) {
                            Button("Send Test") { test(person) }.disabled(model.state != .on || testing != nil)
                            Button("Remove", role: .destructive) { model.remove(person) }
                        }
                        Toggle("Can use this Mac", isOn: Binding(get: { person.canUseMac == true }, set: { model.setMacAccess($0, for: person) }))
                        ResultText(result: testResults[person.id])
                    }
                }
            } header: { Text("Allowed people") } footer: {
                Note("Anyone here can message your assistant. Turn on Can use this Mac only for yourself: that person can run sandboxed commands, use your calendar and get your briefing. Private messages from anyone else are ignored. Groups have their own settings under Answers in Groups.")
            }

            if !model.settings.allowedPeople.isEmpty {
                Section {
                    Picker("Approves every request", selection: Binding(get: { model.approver?.id ?? "" }, set: { model.settings.approver = $0 })) {
                        if model.approver == nil { Text("Choose…").tag("") }
                        ForEach(model.settings.allowedPeople) { Text($0.title).tag($0.id) }
                    }
                    if model.approver == nil { ErrorText("Nobody is chosen, so commands and calendar changes are refused.") }
                } header: { Text("Approvals") } footer: {
                    Note("Choose your own main account. When someone else asks for a command, the question comes to you with a number: reply YES and the number, or NO and the number.")
                }
            }

            Section {
                if model.state == .on {
                    if model.strangers.isEmpty { Note("Send any message to the bot from your main Signal account. You'll appear here.") }
                    ForEach(model.strangers) { person in
                        PersonRow(person: person) { Button("Allow") { model.allow(person) } }
                    }
                } else { Note("Connect to Signal, then send the bot a message from your main account. You'll appear here.") }
            } header: { Text("Add by messaging the bot") } footer: {
                Note("The most reliable way, since Signal can hide phone numbers. People choose their own names, so check the number or ID before you allow anyone.")
            }

            Section("Add by number") {
                HStack {
                    TextField("Phone number or account ID", text: $entry, prompt: Text("+15551234567")).onSubmit(add)
                    Button("Add", action: add).disabled(entry.isEmpty)
                }
                if let entryError { ErrorText(entryError) }
            }
        }
    }

    private func add() {
        guard let person = Person.parse(entry) else {
            entryError = "Enter the full number with its country code, starting with +."
            return
        }
        entryError = nil
        entry = ""
        model.allow(person)
    }

    private func test(_ person: Person) {
        testing = person.id
        Task {
            defer { testing = nil }
            do {
                try await model.sendTest(to: person)
                testResults[person.id] = .success("Sent. Check Signal on your phone.")
            } catch { testResults[person.id] = .failure(AppError(error.localizedDescription)) }
        }
    }
}

private struct PersonRow<Buttons: View>: View {
    let person: Person
    @ViewBuilder var buttons: Buttons
    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(person.title)
                Text(person.subtitle).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
            }
            Spacer()
            buttons
        }
    }
}
