import CoreImage.CIFilterBuiltins
import SwiftUI

struct AccountPage: View {
    @Environment(AppModel.self) private var model
    @State private var profileName = ""
    @State private var about = ""
    @State private var emoji = ""
    @State private var profileResult: Result<String, AppError>?
    @State private var savingProfile = false

    var body: some View {
        @Bindable var model = model
        Form {
            Section("signal-cli") {
                if let version = model.cliVersion {
                    LabeledContent("Installed", value: "Version \(version)")
                } else if SignalCLI.brew == nil {
                    Note("signal-cli is installed with Homebrew, which isn't on this Mac.")
                    Link("Get Homebrew", destination: URL(string: "https://brew.sh")!)
                } else {
                    LabeledContent {
                        Button("Install") { Task { await model.install() } }
                            .buttonStyle(.borderedProminent).disabled(model.installing)
                    } label: {
                        Text("Not installed")
                        Text("Downloads signal-cli with Homebrew.")
                    }
                }
                if model.installing { ProgressView("Installing…").controlSize(.small) }
                if !model.installLog.isEmpty, model.cliVersion == nil {
                    ScrollView {
                        Text(model.installLog).font(.caption.monospaced()).textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(height: 140).defaultScrollAnchor(.bottom)
                }
                if let error = model.cliError { ErrorText(error) }
                Button("Check Again") { Task { await model.refreshCLI() } }.disabled(model.installing)
            }

            if model.cliVersion != nil {
                Section {
                    if !model.accounts.isEmpty {
                        Picker("Bot's account", selection: $model.settings.account) {
                            if model.settings.account == nil { Text("Choose…").tag(String?.none) }
                            ForEach(model.accounts) { Text($0.id).tag(Optional($0.id)) }
                        }
                    }
                    if let error = model.accountsError { ErrorText(error) }
                    linking
                } header: { Text("Account") } footer: {
                    Note("Use a separate Signal account for the bot, never your main one. signal-cli can read every message the linked account receives.")
                }
            }

            if model.state == .on {
                Section {
                    TextField("Name", text: $profileName, prompt: Text("Assistant"))
                    TextField("About", text: $about, prompt: Text("Optional"))
                    TextField("Emoji", text: $emoji, prompt: Text("Optional"))
                    HStack {
                        Button("Update Profile") { saveProfile() }
                            .disabled(profileName.trimmingCharacters(in: .whitespaces).isEmpty || savingProfile)
                        ResultText(result: profileResult)
                    }
                } header: { Text("Bot profile") } footer: {
                    Note("This replaces the name people see for this account, on all its devices.")
                }
            }
        }
    }

    @ViewBuilder private var linking: some View {
        @Bindable var model = model
        switch model.link {
        case .idle, .failed:
            if case .failed(let reason) = model.link { ErrorText("Linking didn't finish. \(reason)") }
            TextField("Device name", text: $model.settings.deviceName)
            Button(model.accounts.isEmpty ? "Link Account…" : "Link Another Account…") { Task { await model.startLinking() } }
        case .preparing:
            HStack { ProgressView("Getting a code…").controlSize(.small); Spacer(); Button("Cancel") { model.cancelLinking() } }
        case .showing(let uri):
            HStack(alignment: .top, spacing: 20) {
                QRCode(text: uri).frame(width: 220, height: 220)
                VStack(alignment: .leading, spacing: 10) {
                    Text("On the phone with the bot's Signal account").font(.headline)
                    Text("Don't scan with your main account.").foregroundStyle(.orange)
                    Text("1. Open Signal, then Settings → Linked devices.")
                    Text("2. Tap Link a new device.")
                    Text("3. Scan this code and confirm.")
                    Note("The code works for a short time. If it expires, cancel and try again.")
                    ProgressView("Waiting for your phone…").controlSize(.small)
                    Button("Cancel") { model.cancelLinking() }
                }
            }
            .padding(.vertical, 6)
        }
    }

    private func saveProfile() {
        savingProfile = true
        Task {
            defer { savingProfile = false }
            do {
                try await model.updateProfile(name: profileName, about: about, emoji: emoji)
                profileResult = .success("Updated")
            } catch { profileResult = .failure(AppError(error.localizedDescription)) }
        }
    }
}

private struct QRCode: View {
    let text: String
    var body: some View {
        if let image {
            Image(nsImage: image).interpolation(.none).resizable().scaledToFit()
                .padding(12).background(.white, in: .rect(cornerRadius: 10))
                .accessibilityLabel("QR code for linking Signal")
        } else { ErrorText("The code couldn't be drawn.") }
    }
    private var image: NSImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        guard let output = filter.outputImage,
              let cg = CIContext().createCGImage(output, from: output.extent) else { return nil }
        return NSImage(cgImage: cg, size: output.extent.size)
    }
}

struct ResultText: View {
    let result: Result<String, AppError>?
    var body: some View {
        switch result {
        case .success(let text): Label(text, systemImage: "checkmark.circle.fill").foregroundStyle(.green)
        case .failure(let error): ErrorText(error.message)
        case nil: EmptyView()
        }
    }
}
