import Foundation

/// Someone the bot listens to. Signal can hide phone numbers, so the account ID (ACI) is
/// what identifies a person reliably; the number is kept for display and first contact.
nonisolated struct Person: Codable, Hashable, Identifiable, Sendable {
    var name = ""
    var number: String?
    var aci: String?
    /// Lets this person's private messages work on the Mac. Optional, so older settings still load.
    var canUseMac: Bool?

    var id: String { aci ?? number ?? name }
    var address: String? { aci ?? number }
    var title: String { name.isEmpty ? (number ?? aci ?? "Unknown") : name }
    /// For questions about approval: a name can't add lines or hidden characters to them.
    var plainName: String { String(MacTools.oneLine(title).prefix(40)) }
    var subtitle: String { [number, aci].compactMap { $0 }.joined(separator: " · ") }

    func isSame(as other: Person) -> Bool {
        // When both IDs are known they decide: a phone number can change hands.
        if let a = aci, let b = other.aci { return a.lowercased() == b.lowercased() }
        if let a = number, let b = other.number { return a == b }
        return false
    }

    /// Accepts "+15551234567" (spaces, dashes and brackets allowed) or an account ID.
    static func parse(_ text: String) -> Person? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if UUID(uuidString: trimmed) != nil { return Person(aci: trimmed.lowercased()) }
        let number = trimmed.filter { !" -().".contains($0) }
        guard number.range(of: #"^\+[1-9][0-9]{6,14}$"#, options: .regularExpression) != nil else { return nil }
        return Person(number: number)
    }
}

nonisolated enum TrustMode: String, Codable, CaseIterable, Sendable {
    case onFirstUse = "on-first-use", always, never
    var label: String {
        switch self {
        case .onFirstUse: "On first contact (recommended)"
        case .always: "Always"
        case .never: "Never"
        }
    }
    var detail: String {
        switch self {
        case .onFirstUse: "New people are trusted once. If someone's key changes later, you must approve it."
        case .always: "Changed keys are accepted without asking. Convenient, but it hides a possible impersonation."
        case .never: "Every key must be verified by hand before messages can be sent."
        }
    }
}

nonisolated enum Effort: String, Codable, CaseIterable, Sendable {
    case low, medium, high, xhigh, max
    var label: String {
        switch self {
        case .low: "Low: fastest, cheapest"
        case .medium: "Medium (recommended)"
        case .high: "High"
        case .xhigh: "Very high"
        case .max: "Maximum: slowest, most expensive"
        }
    }
}

nonisolated struct Settings: Codable, Equatable, Sendable {
    // Signal account
    var cliPath = ""                    // empty = find it automatically
    var account: String?
    var deviceName = "Signal Bot"

    // Access
    var allowedPeople: [Person] = []

    // signal-cli
    var dataDirectory = ""              // empty = signal-cli's own default
    var trustMode = TrustMode.onFirstUse
    var sendReadReceipts = true
    var readFiles = true                // files that aren't for the bot are deleted on arrival
    var downloadStickers = false
    var downloadAvatars = false
    var receiveStories = false
    var keepSendLog = true
    var tlsProxy = ""
    var verbosity = 0                   // number of -v flags
    var logToFile = false
    var scrubLog = true

    // Claude
    var model = "claude-opus-5-6"
    var effort = Effort.medium
    var maxTokens = 16000
    var instructions = Settings.defaultInstructions

    // Another AI, chosen per job
    var assistantAI = AIService.claude
    var groupsAI = AIService.claude
    var otherAI = OtherAI()
    var searchService = SearchService.none      // only for the other AI

    // General
    var openAtLogin = true
    var connectOnLaunch = true
    var keepAwake = false

    // Topic groups
    var channels: [Channel] = []

    // Private assistant
    var assistantOn = true
    var approver = ""           // the one person whose YES counts, for everybody's requests
    var readsMacFiles = false
    var folders = ["~/Desktop", "~/Documents", "~/Downloads"]
    var reminders: [Reminder] = []
    var notes: [SavedNote] = []
    var contacts: [Contact] = []
    var applications: [CallApplication] = []

    // Startup profile, for scoring calls and drafting applications
    var profile = ""
    var applicationFolder = ""

    // Voice messages
    var voiceLanguages = Voice.preferred
    var hearingModel = VoiceModel.automatic
    var listening: Listening { Listening(languages: voiceLanguages, model: hearingModel) }

    // Spoken answers
    var voiceAnswers = VoiceAnswers.whenSpoken
    var voiceWithText = true
    var speakingModel = VoiceModel.automatic
    var speakingVoice = "serena"

    // Daily briefing and watched pages
    var briefing = Briefing()
    var watches: [Watch] = []

    // Answers in groups
    var answerGroups: [AnswerGroup] = []
    var typedName = "signal-bot"

    static let defaultInstructions = """
    You are my personal assistant. I talk to you through Signal, usually from my phone.

    Keep replies short and direct. Write plain text: Signal does not show Markdown, so avoid headings, tables and asterisks. If a request is unclear and guessing wrong would matter, ask me one question first.
    """
}

extension Settings {
    /// Options that go before the command.
    nonisolated func globalArguments(logFile: URL) -> [String] {
        var args: [String] = []
        let dir = dataDirectory.trimmingCharacters(in: .whitespaces)
        if !dir.isEmpty { args += ["--data-dir", (dir as NSString).expandingTildeInPath] }
        args += Array(repeating: "-v", count: verbosity)
        if logToFile { args += ["--log-file", logFile.path] }
        if scrubLog { args.append("--scrub-log") }
        args += ["--trust-new-identities", trustMode.rawValue]
        if !keepSendLog { args.append("--disable-send-log") }
        let proxy = tlsProxy.trimmingCharacters(in: .whitespaces)
        if !proxy.isEmpty { args += ["--tls-proxy", proxy] }
        return args
    }

    /// Full arguments for the long-running connection the app keeps open.
    nonisolated func connectionArguments(account: String, logFile: URL) -> [String] {
        var args = globalArguments(logFile: logFile) + ["-a", account, "jsonRpc", "--receive-mode=on-start"]
        if !readFiles { args.append("--ignore-attachments") }
        if !receiveStories { args.append("--ignore-stories") }
        if !downloadAvatars { args.append("--ignore-avatars") }
        if !downloadStickers { args.append("--ignore-stickers") }
        if sendReadReceipts { args.append("--send-read-receipts") }
        return args
    }
}

/// Where the app keeps its files. SIGNALBOT_HOME points it at another folder for testing.
nonisolated enum AppFiles {
    /// Exists only in test builds, so nothing around the installed app can point it elsewhere.
    #if TESTHOOKS
    static let testHome = ProcessInfo.processInfo.environment["SIGNALBOT_HOME"]
    #else
    static let testHome: String? = nil
    #endif
    /// Test runs stay in the background unless they are about the window itself.
    static let opensWindow = testHome == nil || ProcessInfo.processInfo.environment["SIGNALBOT_WINDOW"] != nil
    /// Only a test run may talk to anything other than Anthropic.
    static let claudeAddress = testHome.flatMap { _ in ProcessInfo.processInfo.environment["SIGNALBOT_CLAUDE"] }
        ?? "https://api.anthropic.com"
    static let searchAddress = testHome.flatMap { _ in ProcessInfo.processInfo.environment["SIGNALBOT_SEARCH"] }.flatMap(URL.init(string:))
    static let folder: URL = {
        let url = testHome.map { URL(fileURLWithPath: $0) }
            ?? URL.applicationSupportDirectory.appending(path: "Signal Bot")
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true,
                                                 attributes: [.posixPermissions: 0o700])
        // Everything here is private, including files made by older versions.
        try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: url.path)
        for item in (try? FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: [.isRegularFileKey])) ?? []
        where (try? item.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true {
            try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: item.path)
        }
        return url
    }()
    static var settings: URL { folder.appending(path: "settings.json") }
    static var activity: URL { folder.appending(path: "activity.log") }
    static var cloudFiles: URL { folder.appending(path: "cloud-files.json") }
    static var questions: URL { folder.appending(path: "waiting-questions.json") }
    static var log: URL { folder.appending(path: "signal-cli.log") }

    static func loadSettings() -> Settings {
        guard let data = try? Data(contentsOf: settings) else { return Settings() }
        do {
            // Lay the saved values over the defaults, so a file from an older version still loads.
            let defaults = try JSONDecoder().decode(JSONValue.self, from: JSONEncoder().encode(Settings()))
            let saved = try JSONDecoder().decode(JSONValue.self, from: data)
            guard case .object(var merged) = defaults, case .object(let values) = saved else { throw CocoaError(.coderReadCorrupt) }
            merged.merge(values) { $1 }
            return try JSONDecoder().decode(Settings.self, from: JSONEncoder().encode(JSONValue.object(merged)))
        } catch {
            // Keep the unreadable file rather than overwrite it.
            let backup = folder.appending(path: "settings.unreadable-\(Int(Date().timeIntervalSince1970)).json")
            try? FileManager.default.moveItem(at: settings, to: backup)
            return Settings()
        }
    }

    static func save(_ value: Settings) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(value).write(to: settings, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: settings.path)
    }
}
