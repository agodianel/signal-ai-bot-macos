import SwiftUI

struct OverviewPage: View {
    @Environment(AppModel.self) private var model
    @Binding var page: Page?

    var body: some View {
        Form {
            Section("Setup") {
                Step(done: model.cliVersion != nil, title: "Install signal-cli",
                     detail: model.cliVersion.map { "Version \($0)" } ?? "The program that talks to Signal.") { page = .account }
                Step(done: model.settings.account != nil, title: "Link the bot's Signal account",
                     detail: model.settings.account ?? "Scan a QR code from the phone that has the bot's account.") { page = .account }
                Step(done: !model.settings.allowedPeople.isEmpty, title: "Choose who can use it",
                     detail: model.settings.allowedPeople.isEmpty ? "Add your main Signal account. Everyone else is ignored."
                        : model.settings.allowedPeople.map(\.title).formatted()) { page = .access }
                let usesClaude = model.settings.assistantAI == .claude, ready = model.isReady(model.settings.assistantAI)
                Step(done: ready, title: usesClaude ? "Add your Claude API key" : "Connect your AI",
                     detail: ready ? "Using \(usesClaude ? model.model.name : model.settings.otherAI.model)" : "Keys are stored in your Mac's Keychain.") { page = .ai }
            }
            Section {
                LabeledContent {
                    switch model.state {
                    case .on: Button("Disconnect") { model.disconnect() }
                    case .connecting: Button("Cancel") { model.disconnect() }
                    case .off, .failed:
                        Button("Connect") { Task { await model.connect() } }
                            .buttonStyle(.borderedProminent).disabled(!model.canConnect)
                    }
                } label: { StatusLabel() }
                if case .failed(let reason) = model.state { ErrorText(reason) }
                if model.state == .on {
                    LabeledContent("Messages accepted", value: model.acceptedCount.formatted())
                    LabeledContent("Messages ignored", value: model.ignoredCount.formatted())
                }
            } header: { Text("Connection") }
        }
    }
}

private struct Step: View {
    let done: Bool
    let title: String
    let detail: String
    let open: () -> Void
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: done ? "checkmark.circle.fill" : "circle")
                .font(.title2).foregroundStyle(done ? .green : .secondary)
                .accessibilityLabel(done ? "Done" : "To do")
            VStack(alignment: .leading, spacing: 2) { Text(title); Note(detail) }
            Spacer()
            Button(done ? "Change" : "Set Up", action: open)
        }
        .padding(.vertical, 3)
    }
}
