import AVFoundation
import NaturalLanguage
@preconcurrency import TTSKit
@preconcurrency import WhisperKit

/// When private answers are also spoken.
nonisolated enum VoiceAnswers: String, Codable, CaseIterable, Sendable {
    case never, whenSpoken, always
    var label: String {
        switch self {
        case .never: "Only when asked for"
        case .whenSpoken: "When I send a voice message"
        case .always: "Always"
        }
    }
}

nonisolated struct Listening: Sendable {
    var languages: [String]
    var model: String
}

/// What is read aloud: the words of an answer, without links, symbols or an endless tail.
nonisolated struct SpokenText: Sendable {
    static let longest = 1500       // roughly two minutes
    let text: String
    let isWhole: Bool               // false when something is only in the written answer

    init?(_ answer: String) {
        var words = answer
        if let sources = words.range(of: "\n\nSources:\n") { words = String(words[..<sources.lowerBound]) }
        let plain = Links.removed(from: words).replacingOccurrences(of: "[link]", with: "")
        var whole = plain == answer
        words = plain.replacingOccurrences(of: "(?m)^\\s*(?:[-*•–]|#{1,6})\\s+", with: "", options: .regularExpression)
            .replacingOccurrences(of: "[*_`|]+", with: "", options: .regularExpression)
        words = String(words.filter { !$0.unicodeScalars.contains { $0.properties.isEmojiPresentation || $0.value == 0xFE0F } })
        // A pause at the end of each line, so lists don't run together.
        words = words.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { $0.contains { $0.isLetter || $0.isNumber } }
            .map { ".!?:;,…".contains($0.last ?? ".") ? $0 : $0 + "." }.joined(separator: "\n")
        if words.count > Self.longest {
            let start = String(words.prefix(Self.longest))
            // The last sentence that fits. (Searching backwards doesn't work with patterns.)
            let end = start.indices.dropLast().last { ".!?…".contains(start[$0]) && start[start.index(after: $0)].isWhitespace }
            words = end.map { String(start[...$0]) } ?? start
            whole = false
        }
        guard words.contains(where: { $0.isLetter || $0.isNumber }) else { return nil }
        text = words
        isWhole = whole
    }

    /// "Answer by voice", "rispondi con un audio". A safety net for small models that overlook it.
    static func isAsked(for text: String) -> Bool {
        text.range(of: #"(?i)\b(answer|reply|respond|tell me|say it|explain|send|rispond\w*|dimmi|dillo|spiega\w*|manda\w*|invia\w*)\b[^.?!\n]{0,25}\b(by|with|in|as|via|using|con|a|come|tramite|un|an?)\s+(an?\s+|un\s+|la\s+|messaggio\s+)?(voice|audio|vocale|voce|speech)\b"#, options: .regularExpression) != nil
    }

    var language: String {
        let recognizer = NLLanguageRecognizer()
        // Short answers are easy to mistake, so the Mac's own languages count a little more.
        recognizer.languageHints = Dictionary(Locale.preferredLanguages.prefix(3).compactMap { Locale(identifier: $0).language.languageCode?.identifier }
            .map { (NLLanguage($0), 0.5) }) { first, _ in first }
        recognizer.processString(text)
        return recognizer.dominantLanguage?.rawValue ?? Locale.current.language.languageCode?.identifier ?? "en"
    }
}

/// Speech in both directions, on this Mac only. Models stay in memory for a few minutes, then make room.
actor LocalSpeech {
    static let shared = LocalSpeech()
    static let voices: [(id: String, name: String, detail: String)] = Qwen3Speaker.allCases.map { ($0.rawValue, $0.displayName, $0.voiceDescription) }
    private static let idle = Duration.seconds(300)

    private struct Box<Kit>: @unchecked Sendable { let id: String, kit: Kit }     // used by one job at a time, see `alone`
    private var speaker: Box<TTSKit>?
    private var hearer: Box<WhisperKit>?
    private var last: Task<Void, Never>?
    private var resting: Task<Void, Never>?

    /// One job at a time: two models running together would make both slow.
    private func alone<Value: Sendable>(_ job: @escaping @Sendable () async throws -> Value) async throws -> Value {
        let before = last
        resting?.cancel()
        let task = Task { await before?.value; try Task.checkCancellation(); return try await job() }
        last = Task { _ = await task.result }
        let result = await withTaskCancellationHandler { await task.result } onCancel: { task.cancel() }
        resting = Task {
            try? await Task.sleep(for: Self.idle)
            if !Task.isCancelled { speaker = nil; hearer = nil }
        }
        return try result.get()
    }

    func forget(_ id: String) {
        if speaker?.id == id { speaker = nil }
        if hearer?.id == id { hearer = nil }
    }

    // MARK: Hearing

    func hear(_ url: URL, with model: VoiceModel) async throws -> String {
        try await alone { try await self.transcribe(url, model) }
    }

    private func transcribe(_ url: URL, _ model: VoiceModel) async throws -> String {
        guard let files = model.parts.first?.paths.first else { return "" }
        if hearer?.id != model.id {
            hearer = nil
            hearer = Box(id: model.id, kit: try await WhisperKit(WhisperKitConfig(
                modelFolder: model.folder.appending(path: files).path, tokenizerFolder: model.folder.appending(path: "tokenizer"),
                verbose: false, logLevel: .none, load: true, download: false)))
        }
        guard let hearer else { return "" }
        let found = try await hearer.kit.transcribe(audioPath: url.path, decodeOptions: DecodingOptions(
            verbose: false, usePrefillPrompt: true, detectLanguage: true, skipSpecialTokens: true, withoutTimestamps: true, chunkingStrategy: .vad))
        return found.map(\.text).joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: Speaking

    /// Makes an .m4a file, the kind Signal's own apps record.
    func say(_ spoken: SpokenText, with choice: String, voice: String) async throws -> SharedFile {
        let language = spoken.language
        if let model = VoiceModel.chosen(choice, for: .speaking), let tongue = Self.languages[String(language.prefix(2))] {
            do { return try await alone { try await self.speak(spoken.text, tongue, model, voice) } }
            catch where !(error is CancellationError) { }       // the Mac's own voice is better than none
            try Task.checkCancellation()
        }
        return try await SystemVoice.say(spoken.text, language: language)
    }

    private static let languages: [String: Qwen3Language] = ["en": .english, "zh": .chinese, "ja": .japanese, "ko": .korean, "de": .german,
                                                            "fr": .french, "ru": .russian, "pt": .portuguese, "es": .spanish, "it": .italian]

    private func speak(_ text: String, _ language: Qwen3Language, _ model: VoiceModel, _ voice: String) async throws -> SharedFile {
        if speaker?.id != model.id {
            speaker = nil
            speaker = Box(id: model.id, kit: try await TTSKit(TTSKitConfig(
                model: model.id == "qwen-large" ? .qwen3TTS_1_7b : .qwen3TTS_0_6b, modelFolder: model.folder,
                tokenizerFolder: model.folder.appending(path: "tokenizer"), verbose: false, logLevel: .none, download: false, load: true)))
        }
        guard let speaker else { throw AppError("The voice couldn't be loaded.") }
        let result = try await speaker.kit.generate(text: text, speaker: Qwen3Speaker(rawValue: voice) ?? .serena, language: language)
        // Now and then such a model stops early or rambles on; the length gives it away.
        let length = Double(text.count)
        guard result.audioDuration > length / 45, result.audioDuration < length / 5 + 10 else { throw AppError("The spoken answer didn't come out right.") }
        guard let format = AVAudioFormat(standardFormatWithSampleRate: Double(result.sampleRate), channels: 1),
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(result.audio.count)), let channel = buffer.floatChannelData else {
            throw AppError("The spoken answer couldn't be saved.")
        }
        buffer.frameLength = buffer.frameCapacity
        result.audio.withUnsafeBufferPointer { samples in if let start = samples.baseAddress { channel[0].update(from: start, count: samples.count) } }
        let recording = try Recording()
        try recording.add(buffer)
        return recording.finish()
    }
}

/// Writes speech as AAC, whatever format it arrives in.
nonisolated final class Recording: @unchecked Sendable {
    private let url: URL
    private var file: AVAudioFile?
    init() throws { url = try FileStore.place("voice-message.m4a") }

    func add(_ buffer: AVAudioPCMBuffer) throws {
        if file == nil {
            let rate = buffer.format.sampleRate
            file = try AVAudioFile(forWriting: url, settings: [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: rate, AVNumberOfChannelsKey: 1,
                                                              AVEncoderBitRateKey: rate < 32_000 ? 32_000 : 64_000],
                                   commonFormat: buffer.format.commonFormat, interleaved: buffer.format.isInterleaved)
        }
        try file?.write(from: buffer)
    }

    func finish() -> SharedFile {
        file?.close()
        file = nil
        return SharedFile(url: url, type: "audio/mp4")
    }
}

/// The voices that come with macOS.
nonisolated enum SystemVoice {
    /// Sound arrives in pieces and the news that it's finished separately, sometimes before the last piece.
    private final class Job: NSObject, AVSpeechSynthesizerDelegate, @unchecked Sendable {
        let synthesizer = AVSpeechSynthesizer()
        private let recording: Recording, lock = NSLock()
        private var latest = Date(), pieces = 0, finished = false, problem: Error?

        init(_ recording: Recording) {
            self.recording = recording
            super.init()
            synthesizer.delegate = self
        }
        func add(_ buffer: AVAudioBuffer) {
            lock.withLock {
                guard problem == nil, let buffer = buffer as? AVAudioPCMBuffer, buffer.frameLength > 0 else { return }
                do { try recording.add(buffer); pieces += 1; latest = Date() } catch { problem = error }
            }
        }
        func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) { lock.withLock { finished = true } }

        func isDone() throws -> Bool {
            try lock.withLock {
                if let problem { throw problem }
                let quiet = Date().timeIntervalSince(latest)
                return finished ? quiet > 1 : pieces > 0 ? quiet > 8 : false
            }
        }
        func finish() -> SharedFile { lock.withLock { recording.finish() } }
    }

    static func voice(for language: String) -> AVSpeechSynthesisVoice? {
        let region = Locale.preferredLanguages.first { $0.hasPrefix(language.prefix(2)) }
        return AVSpeechSynthesisVoice.speechVoices().filter { $0.language.hasPrefix(language.prefix(2)) && !$0.voiceTraits.contains(.isNoveltyVoice) }
            .max { one, other in
                (one.quality.rawValue, one.language == region ? 1 : 0) < (other.quality.rawValue, other.language == region ? 1 : 0)
            }
    }

    static func say(_ text: String, language: String) async throws -> SharedFile {
        guard let voice = voice(for: language) else { throw AppError("This Mac has no voice for that language.") }
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = voice
        let job = Job(try Recording())
        job.synthesizer.write(utterance) { job.add($0) }
        let start = Date()
        while try !job.isDone() {
            guard Date().timeIntervalSince(start) < 120 else { throw AppError("Speaking took too long.") }
            try await Task.sleep(for: .milliseconds(150))
        }
        let file = job.finish()
        guard file.size > 1000 else { throw AppError("The Mac's voice stayed silent.") }
        return file
    }
}
