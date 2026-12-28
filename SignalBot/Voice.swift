import AVFoundation
import Speech

/// Turns voice messages into text on this Mac; the recording itself is never sent anywhere.
nonisolated enum Voice {
    enum Status: Sendable { case ready, missing, unsupported }
    static let longest = 20.0 * 60

    static var isAvailable: Bool {
        if #available(macOS 26, *) { return SpeechTranscriber.isAvailable }
        return false
    }

    static let preferred = Array(Locale.preferredLanguages.prefix(2))

    static func name(_ language: String) -> String { Locale.current.localizedString(forIdentifier: language) ?? language }

    static func languages() async -> [String] {
        guard #available(macOS 26, *) else { return [] }
        return await SpeechTranscriber.supportedLocales.map { $0.identifier(.bcp47) }.sorted { name($0) < name($1) }
    }

    @available(macOS 26, *)
    private static func transcriber(_ locale: Locale) -> SpeechTranscriber {
        SpeechTranscriber(locale: locale, transcriptionOptions: [], reportingOptions: [], attributeOptions: [.transcriptionConfidence])
    }

    static func status(_ language: String) async -> Status {
        guard #available(macOS 26, *), let locale = await SpeechTranscriber.supportedLocale(equivalentTo: Locale(identifier: language)) else { return .unsupported }
        return await SpeechTranscriber.installedLocales.contains { $0.identifier(.bcp47) == locale.identifier(.bcp47) } ? .ready : .missing
    }

    /// Apple's language file, downloaded by macOS itself.
    static func install(_ language: String) async throws {
        guard #available(macOS 26, *), let locale = await SpeechTranscriber.supportedLocale(equivalentTo: Locale(identifier: language)) else {
            throw AppError("This Mac can't turn that language into text.")
        }
        if let request = try await AssetInventory.assetInstallationRequest(supporting: [transcriber(locale)]) { try await request.downloadAndInstall() }
    }

    /// Whisper, if it was downloaded and chosen. Otherwise Apple's own: tries each language and keeps the version it is most sure about.
    static func transcript(of url: URL, with listening: Listening) async -> String? {
        if let model = VoiceModel.chosen(listening.model, for: .hearing), let file = try? AVAudioFile(forReading: url),
           Double(file.length) / file.processingFormat.sampleRate <= longest,
           let text = try? await LocalSpeech.shared.hear(url, with: model), !text.isEmpty { return text }
        guard #available(macOS 26, *) else { return nil }
        var best: (text: String, confidence: Double)?
        for language in listening.languages where await status(language) == .ready {
            guard let locale = await SpeechTranscriber.supportedLocale(equivalentTo: Locale(identifier: language)),
                  let result = try? await transcribe(url, locale: locale), !result.text.isEmpty else { continue }
            if result.confidence > best?.confidence ?? -1 { best = result }
        }
        return best?.text
    }

    @available(macOS 26, *)
    private static func transcribe(_ url: URL, locale: Locale) async throws -> (text: String, confidence: Double) {
        let file = try AVAudioFile(forReading: url)
        guard Double(file.length) / file.processingFormat.sampleRate <= longest else { throw AppError("Too long.") }
        let module = transcriber(locale), analyzer = SpeechAnalyzer(modules: [module])
        let reading = Task {
            var text = "", sum = 0.0, count = 0.0
            for try await result in module.results {
                text += String(result.text.characters)
                for run in result.text.runs {
                    guard let confidence = run.transcriptionConfidence else { continue }
                    let length = Double(result.text[run.range].characters.count)
                    sum += confidence * length
                    count += length
                }
            }
            return (text.trimmingCharacters(in: .whitespacesAndNewlines), count > 0 ? sum / count : 0)
        }
        do {
            if let end = try await analyzer.analyzeSequence(from: file) { try await analyzer.finalizeAndFinish(through: end) }
            else { await analyzer.cancelAndFinishNow() }
        } catch {
            reading.cancel()
            throw error
        }
        return try await reading.value
    }
}
