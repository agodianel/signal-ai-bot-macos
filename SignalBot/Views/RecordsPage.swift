import SwiftUI

struct RecordsPage: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        Form {
            Section {
                if model.settings.applications.isEmpty { Note("None yet. Write to the bot: \"track the EIC Accelerator, closes 3 March, we still need the budget\".") }
                ForEach($model.settings.applications) { $item in
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.call)
                            if !item.details.isEmpty { Note(item.details) }
                            Note("Updated \(RecordID.day(item.updated))" + owner(item.person))
                        }
                        Spacer()
                        Picker("Status", selection: Binding(get: { item.status }, set: { item.status = $0; item.updated = Date() })) {
                            ForEach(CallApplication.Status.allCases, id: \.self) { Text($0.label).tag($0) }
                        }.labelsHidden().fixedSize()
                        Button("Remove") { let id = item.id; model.settings.applications.removeAll { $0.id == id } }
                    }
                }
            } header: { Text("Applications") } footer: {
                Note("While one is an idea or in preparation, you get a message 14, 7, 3 and 1 days before it closes, on the day, and when nothing has changed for a week.")
            }

            Section {
                if model.settings.contacts.isEmpty { Note("None yet. Write to the bot: \"I spoke to Marco from the fund, follow up in two weeks\".") }
                ForEach(model.settings.contacts.sorted { ($0.next ?? .distantFuture) < ($1.next ?? .distantFuture) }) { contact in
                    row(contact.name, [contact.next.map { "Follow up \($0.formatted(date: .abbreviated, time: .shortened))" }, contact.latest].compactMap { $0 }.joined(separator: "\n") + owner(contact.person)) {
                        model.settings.contacts.removeAll { $0.id == contact.id }
                    }
                }
            } header: { Text("Contacts and follow-ups") } footer: { Note("When it's time, the bot writes to you with what was said last.") }

            Section {
                if model.settings.notes.isEmpty { Note("None yet. Write to the bot: \"remember that…\".") }
                ForEach(model.settings.notes.sorted { $0.date > $1.date }) { note in
                    row(note.text, RecordID.day(note.date) + owner(note.person)) { model.settings.notes.removeAll { $0.id == note.id } }
                }
            } header: { Text("Notes") } footer: {
                Note("All of this is kept on this Mac. When you ask about it, the AI you chose gets to see it. Each person sees only their own in the chat; you see everyone's here.")
            }
        }
    }

    private func owner(_ person: Person) -> String {
        person.isSame(as: model.approver ?? person) ? "" : " · \(person.title)"
    }

    private func row(_ title: String, _ detail: String, remove: @escaping () -> Void) -> some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 2) { Text(title).textSelection(.enabled); if !detail.isEmpty { Note(detail) } }
            Spacer()
            Button("Remove", action: remove)
        }
    }
}
