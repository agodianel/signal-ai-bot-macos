import AVFoundation
import SwiftUI

struct VoicePage: View {
    @Environment(AppModel.self) private var model
    @State private var player: AVAudioPlayer?
    @State private var trying = false
    @State private var problem: String?
    private var downloads: VoiceDownloads { .shared }

    var body: some View {
        @Bindable var model = model
        Form {
            Section {
                Picker("Answer private messages by voice", selection: $model.settings.voiceAnswers) {
                    ForEach(VoiceAnswers.allCases, id: \.self) { Text($0.label).tag($0) }
                }
                Toggle("Send the written answer too", isOn: $model.settings.voiceWithText)
                if let problem = model.voiceProblem { ErrorText("Last spoken answer: \(problem)") }
            } header: { Text("Spoken answers") } footer: {
                Note("You can always ask for one: \"answer by voice\". In groups the bot answers in writing, and by voice only when the person who tags it asks for that. Links, and anything beyond about two minutes, are sent in writing. The voice is made on this Mac.")
            }

            Section {
                Picker("Voice", selection: $model.settings.speakingModel) { options(.speaking, system: "The Mac's own voice") }
                if VoiceModel.chosen(model.settings.speakingModel, for: .speaking) != nil {
                    Picker("Speaker", selection: $model.settings.speakingVoice) {
                        ForEach(LocalSpeech.voices, id: \.id) { Text($0.name).tag($0.id) }
                    }
                    if let voice = LocalSpeech.voices.first(where: { $0.id == model.settings.speakingVoice }) { Note(voice.detail) }
                }
                HStack {
                    Button("Listen", action: listen).disabled(trying)
                    if trying { ProgressView().controlSize(.small) }
                }
                if let problem { ErrorText(problem) }
                rows(.speaking)
            } header: { Text("Voice") } footer: {
                Note("The first use after a download takes longer while macOS prepares it. For languages Qwen doesn't speak, the Mac's own voice is used. More of those are in System Settings under Accessibility, Read & Speak.")
            }

            Section {
                Picker("Understand with", selection: $model.settings.hearingModel) { options(.hearing, system: "Apple's speech recognition") }
                rows(.hearing)
            } header: { Text("Understanding voice messages") } footer: {
                Note("Whisper recognises the language by itself. All of this happens on this Mac. A spoken yes never approves anything: type YES.")
            }

            if VoiceModel.chosen(model.settings.hearingModel, for: .hearing) == nil { VoiceSection() }

            Section { } footer: { Note("Models come from Hugging Face. Only the exact files checked for this version of the app are accepted. Qwen3-TTS is made by Alibaba, Whisper by OpenAI; nothing is sent to either.") }
        }
        .onDisappear { player?.stop() }
    }

    @ViewBuilder private func options(_ job: VoiceModel.Job, system: String) -> some View {
        Text("Best available").tag(VoiceModel.automatic)
        Text(system).tag(VoiceModel.system)
        ForEach(VoiceModel.all.filter { $0.job == job && downloads.installed.contains($0.id) }) { Text($0.name).tag($0.id) }
    }

    @ViewBuilder private func rows(_ job: VoiceModel.Job) -> some View {
        ForEach(VoiceModel.all.filter { $0.job == job }) { item in
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) { Text(item.name); Note("\(item.detail) \(item.size)") }
                    Spacer()
                    if let progress = downloads.progress[item.id] {
                        ProgressView(value: min(progress, 1)).frame(width: 90)
                        Text(progress.formatted(.percent.precision(.fractionLength(0)))).monospacedDigit()
                        Button("Cancel") { downloads.cancel(item) }
                    } else if downloads.installed.contains(item.id) {
                        Text("Ready").foregroundStyle(.green)
                        Button("Remove", role: .destructive) { remove(item) }
                    } else { Button("Download") { downloads.start(item) } }
                }
                if let problem = downloads.problems[item.id] { ErrorText(problem) }
            }
        }
    }

    private func remove(_ item: VoiceModel) {
        if model.settings.speakingModel == item.id { model.settings.speakingModel = VoiceModel.automatic }
        if model.settings.hearingModel == item.id { model.settings.hearingModel = VoiceModel.automatic }
        downloads.remove(item)
    }

    private func listen() {
        let italian = Locale.preferredLanguages.first?.hasPrefix("it") == true
        guard let sample = SpokenText(italian ? "Ciao! Questa è la voce con cui ti rispondo su Signal." : "Hi! This is the voice I use to answer you on Signal.") else { return }
        trying = true
        problem = nil
        Task {
            defer { trying = false }
            do {
                let file = try await LocalSpeech.shared.say(sample, with: model.settings.speakingModel, voice: model.settings.speakingVoice)
                let data = try Data(contentsOf: file.url)
                FileStore.discard(file)
                player = try AVAudioPlayer(data: data)
                player?.play()
            } catch { problem = error.localizedDescription }
        }
    }
}
