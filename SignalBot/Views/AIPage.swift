import SwiftUI

/// Everything about the AIs in one place: who does what, Claude, the other AI, and trying them out.
struct AIPage: View {
    @Environment(AppModel.self) private var model
    @State private var claudeKey = ""
    @State private var otherKey = ""
    @State private var searchKey = ""
    @State private var tried = AIService.claude
    @State private var question = "Say hello and tell me one thing you can help with."
    @State private var answer: Result<String, AppError>?
    @State private var asking = false

    private var otherName: String { model.settings.otherAI.model.isEmpty ? "Other AI" : model.settings.otherAI.model }
    private var otherIsUsed: Bool { [model.settings.assistantAI, model.settings.groupsAI].contains(.other) }

    var body: some View {
        @Bindable var model = model
        Form {
            Section {
                Picker("Private assistant", selection: $model.settings.assistantAI) { choices }
                Picker("Answers in groups", selection: $model.settings.groupsAI) { choices }
                LabeledContent("Topic groups", value: "Claude")
                if otherIsUsed, !model.isReady(.other) { ErrorText("Finish the setup under Other AI. Until then these jobs don't work.") }
                if [model.settings.assistantAI, model.settings.groupsAI].contains(.claude), !model.hasKey { ErrorText("Add your Claude API key below. Until then these jobs don't work.") }
            } header: { Text("Who does what") } footer: {
                Note("Both work with the same approvals and limits. Only Claude can make files such as PDF, Word and Excel. The other AI can search the web if you add a search service below.")
            }

            claude
            other
            search

            Section {
                TextEditor(text: $model.settings.instructions)
                    .font(.body).frame(minHeight: 110).accessibilityLabel("Instructions")
                Button("Restore Default") { model.settings.instructions = Settings.defaultInstructions }
                    .disabled(model.settings.instructions == Settings.defaultInstructions)
            } header: { Text("Instructions for the private assistant") } footer: {
                Note("Tell it who you are, what it should know, and how to talk to you. Used with either AI, only in your own chat.")
            }

            Section {
                Picker("Ask", selection: $tried) { choices }
                TextField("Message", text: $question, axis: .vertical).lineLimit(1...4)
                HStack {
                    Button("Send", action: ask).disabled(!model.isReady(tried) || asking || question.isEmpty)
                    if asking { ProgressView().controlSize(.small) }
                }
                switch answer {
                case .success(let text): Text(text).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                case .failure(let error): ErrorText(error.message)
                case nil: EmptyView()
                }
            } header: { Text("Try it") } footer: { Note("Nothing is sent to Signal. A paid service bills this like any other question.") }
        }
        .onChange(of: model.settings.otherAI.address) { otherKey = "" }     // a key typed for one service is never sent to another
        .onChange(of: model.settings.searchService) { searchKey = "" }
        .onAppear { tried = model.settings.assistantAI }
    }

    @ViewBuilder private var choices: some View {
        Text("Claude").tag(AIService.claude)
        Text(otherName).tag(AIService.other)
    }

    // MARK: Claude

    @ViewBuilder private var claude: some View {
        @Bindable var model = model
        Section {
            if model.hasKey {
                LabeledContent("API key") {
                    HStack {
                        Text("Saved in Keychain")
                        Button("Check") { Task { await model.checkSavedKey() } }.disabled(model.checkingKey)
                        Button("Remove", role: .destructive) { model.deleteKey() }
                    }
                }
            } else {
                SecureField("API key", text: $claudeKey, prompt: Text("sk-ant-…")).onSubmit(saveKey)
                HStack {
                    Button("Check and Save", action: saveKey)
                        .buttonStyle(.borderedProminent).disabled(claudeKey.isEmpty || model.checkingKey)
                    Link("Get a key", destination: URL(string: "https://platform.claude.com/settings/keys")!)
                }
            }
            if model.checkingKey { ProgressView("Checking…").controlSize(.small) }
            ResultText(result: model.keyStatus)
            Picker("Model", selection: $model.settings.model) {
                if !model.models.contains(where: { $0.id == model.settings.model }) { Text(model.settings.model).tag(model.settings.model) }
                ForEach(model.models) { Text($0.name).tag($0.id) }
            }
            if model.settings.model == "claude-opus-5-6" { Note("Anthropic keeps Opus 5.6 requests for 30 days.") }
            Picker("Effort", selection: $model.settings.effort) { ForEach(Effort.allCases, id: \.self) { Text($0.label).tag($0) } }
            if !model.model.efforts.contains(model.settings.effort) { Note("This model doesn't support that effort level, so it uses its own default.") }
            Picker("Reply limit", selection: $model.settings.maxTokens) {
                ForEach([4000, 8000, 16000, 32000], id: \.self) { Text("\($0.formatted()) tokens").tag($0) }
            }
        } header: { Text("Claude") } footer: {
            Note("Billed to your Anthropic Console account, separately from a Claude subscription. The reply limit includes thinking; private and group answers can use up to 32,000 tokens, because making files takes more.")
        }
    }

    private func saveKey() { Task { if await model.saveKey(claudeKey) { claudeKey = "" } } }

    // MARK: Other AI

    @ViewBuilder private var other: some View {
        @Bindable var model = model
        let other = model.settings.otherAI
        Section {
            LabeledContent("Service") {
                Menu(OtherAI.known.first { $0.address == other.address }?.name ?? "Another service") {
                    ForEach(OtherAI.known, id: \.address) { item in Button(item.name) { choose(item.address) } }
                }.fixedSize()
            }
            TextField("Address", text: $model.settings.otherAI.address, prompt: Text("http://localhost:1234/v1")).autocorrectionDisabled()
            if let problem { ErrorText(problem) }
            if model.otherHasKey {
                LabeledContent("API key") { HStack { Text("Saved in Keychain"); Button("Remove", role: .destructive) { model.deleteOtherKey() } } }
            } else {
                SecureField("API key", text: $otherKey, prompt: Text(other.place == .internet ? "Required" : "Not needed for most local AI"))
            }
            HStack {
                Button("Connect") { Task { if await model.checkOther(key: otherKey) { otherKey = "" } } }
                    .disabled(problem != nil || model.checkingOther)
                if model.checkingOther { ProgressView().controlSize(.small) }
            }
            ResultText(result: model.otherStatus)
            TextField("Model", text: $model.settings.otherAI.model, prompt: Text("Connect, then choose one")).autocorrectionDisabled()
            if !model.otherModels.isEmpty {
                LabeledContent("Available") {
                    Menu("Choose") { ForEach(model.otherModels, id: \.self) { name in Button(name) { model.settings.otherAI.model = name } } }.fixedSize()
                }
            }
            Toggle("This model can see pictures", isOn: $model.settings.otherAI.seesPictures)
        } header: { Text("Other AI") } footer: {
            Note(privacy + (other.place == .internet ? "" : " Set the model's context length to at least 16,000 tokens in LM Studio or Ollama, and choose a model that supports tools, or it can only chat."))
        }
    }

    private var problem: String? {
        do { _ = try OtherAI.check(model.settings.otherAI.address); return nil } catch { return error.localizedDescription }
    }

    private var privacy: String {
        switch model.settings.otherAI.place {
        case .thisMac: "This AI runs on this Mac, so what it's asked stays here."
        case .homeNetwork: "Messages and files go to another device on your network. With an address that starts with http they aren't encrypted on the way."
        case .internet: "Messages and files for its jobs are sent to this service, under its own terms. Use is billed by them."
        case nil: ""
        }
    }

    private func choose(_ address: String) {
        guard model.settings.otherAI.address != address else { return }
        model.settings.otherAI = OtherAI(address: address)
    }

    // MARK: Search

    @ViewBuilder private var search: some View {
        @Bindable var model = model
        let service = model.settings.searchService
        Section {
            Picker("Service", selection: $model.settings.searchService) { ForEach(SearchService.allCases, id: \.self) { Text($0.label).tag($0) } }
            if service != .none {
                if model.searchHasKey {
                    LabeledContent("API key") {
                        HStack {
                            Text("Saved in Keychain")
                            Button("Check") { Task { _ = await model.saveSearchKey("") } }.disabled(model.checkingSearch)
                            Button("Remove", role: .destructive) { model.deleteSearchKey() }
                        }
                    }
                } else {
                    SecureField("API key", text: $searchKey, prompt: Text("From your \(service.label) account")).onSubmit(saveSearch)
                    HStack {
                        Button("Check and Save", action: saveSearch).disabled(searchKey.isEmpty || model.checkingSearch)
                        if let website = service.website { Link("Get a key", destination: website) }
                    }
                }
                if model.checkingSearch { ProgressView("Checking…").controlSize(.small) }
                ResultText(result: model.searchStatus)
            }
        } header: { Text("Web search for the other AI") } footer: {
            Note("Claude doesn't need this. Tavily includes 1,000 searches a month without a payment card; Brave needs a card and includes $5 of use a month. The search words go to the service you choose, even when the AI runs on this Mac.")
        }
    }

    private func saveSearch() { Task { if await model.saveSearchKey(searchKey) { searchKey = "" } } }

    private func ask() {
        asking = true
        answer = nil
        Task {
            defer { asking = false }
            do { answer = .success(try await model.ask(question, with: tried)) }
            catch { answer = .failure(AppError(error.localizedDescription)) }
        }
    }
}
