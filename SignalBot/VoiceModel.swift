import CryptoKit
import Foundation

/// A voice model that runs on this Mac. The exact files are fixed here: anything else the server sends is refused.
nonisolated struct VoiceModel: Identifiable, Hashable, Sendable {
    enum Job: Sendable { case speaking, hearing }
    struct Part: Hashable, Sendable {
        let repo: String, revision: String
        let paths: [String]         // files, or folders ending in /
        var folder = ""             // where they go inside the model's own folder
        let digest: String          // SHA-256 of the list of files with their sizes and checksums
    }

    let id: String
    let name: String
    let detail: String
    let job: Job
    let bytes: Int64
    let parts: [Part]

    static let automatic = "auto", system = "macos"

    static let all: [VoiceModel] = [qwen("small", "Qwen3-TTS 0.6B", "Natural voice in 10 languages. Quick on most Macs.", 1_102_450_874, version: "0.6b",
                                         digest: "4f5662ca2b059f14894a7fc33617b4a603a6d1d22850956247f466ace75053fe"),
                                    qwen("large", "Qwen3-TTS 1.7B", "More expressive, but slower and needs more memory.", 2_179_559_521, version: "1.7b",
                                         digest: "5fcad44f3a5d04b0ac9b761d9ba442237ee8298b7a8514f2c2643d768a988ba7"),
                                    whisper("small", "Whisper Small", "Light and quick. Fine for clear recordings.", 220_115_879, folder: "openai_whisper-small_216MB",
                                            digest: "690b6da1e9e31780dbf78be7b31aca53a6833ce15f0ae039853a1f9cbe05395b",
                                            tokens: "openai/whisper-small", "973afd24965f72e36ca33b3055d56a652f456b4d", "47229eb328fd14c73d065aa2edba9afa08295f1de38066a7b1bf5360579161aa"),
                                    whisper("large", "Whisper Large v3 Turbo", "The most accurate. Recognises the language by itself.", 629_482_970, folder: "openai_whisper-large-v3-v20240930_626MB",
                                            digest: "3adf573f254336fa24a4b49222a4967f6a7063c2b763bd43a09fcf539501611c",
                                            tokens: "openai/whisper-large-v3", "06f233fe06e710322aca913c1bc4249a0d71fce1", "34c1613baa95044cb95b9acc096e39915f5768c44d84b69e577bee0abdc93dab")]

    private static let tokenFiles = ["config.json", "tokenizer.json", "tokenizer_config.json"]

    private static func qwen(_ size: String, _ name: String, _ detail: String, _ bytes: Int64, version: String, digest: String) -> VoiceModel {
        let pieces = ["code_decoder": "W8A16-stateful", "code_embedder": "W16A16", "multi_code_decoder": "W8A16-multifunction",
                      "multi_code_embedder": "W16A16", "speech_decoder": "W8A16-multifunction", "text_projector": "W8A16"]
        return VoiceModel(id: "qwen-\(size)", name: name, detail: detail, job: .speaking, bytes: bytes, parts: [
            Part(repo: "argmaxinc/ttskit-coreml", revision: "065712357592bc0d194cf7cd91852c5cde3eb1b8",
                 paths: pieces.map { "qwen3_tts/\($0)/12hz-\(version)-customvoice/\($1)/" }, digest: digest),
            Part(repo: "Qwen/Qwen3-0.6B", revision: "c1899de289a04d12100db370d81485cdf75e47ca", paths: tokenFiles, folder: "tokenizer",
                 digest: "c9386c6e2112010d1d77951ec1e9722c5668ecb77d072b653ccb2fff79781d79"),
        ])
    }

    private static func whisper(_ size: String, _ name: String, _ detail: String, _ bytes: Int64, folder: String, digest: String,
                                tokens: String, _ revision: String, _ tokenDigest: String) -> VoiceModel {
        VoiceModel(id: "whisper-\(size)", name: name, detail: detail, job: .hearing, bytes: bytes, parts: [
            Part(repo: "argmaxinc/whisperkit-coreml", revision: "0f63a7800b00dd0226abd051b906c246e1907482", paths: [folder + "/"], digest: digest),
            Part(repo: tokens, revision: revision, paths: tokenFiles, folder: "tokenizer", digest: tokenDigest),
        ])
    }

    // MARK: On this Mac

    private static var home: URL { AppFiles.folder.appending(path: "Voice Models") }
    var folder: URL { Self.home.appending(path: id) }
    private var unfinished: URL { Self.home.appending(path: id + ".download") }
    /// The folder gets its final name only when every file has been checked.
    var isInstalled: Bool { FileManager.default.fileExists(atPath: folder.path) }
    var size: String { bytes.formatted(.byteCount(style: .file)) }

    func remove() {
        try? FileManager.default.removeItem(at: folder)
        try? FileManager.default.removeItem(at: unfinished)
    }

    /// The model to use: the chosen one, or with "automatic" the best one that has been downloaded. Nil means macOS does it.
    static func chosen(_ choice: String, for job: Job) -> VoiceModel? {
        let ready = all.filter { $0.job == job && $0.isInstalled }
        guard choice == automatic else { return ready.first { $0.id == choice } }
        return job == .hearing ? ready.last : ready.first      // Qwen's small one answers sooner; Whisper's large one hears better
    }

    // MARK: Download

    private struct Remote { let path: String, size: Int64, sum: String, large: Bool }

    func download(progress: @escaping @Sendable (Double) -> Void) async throws {
        let files = FileManager.default
        try files.createDirectory(at: unfinished, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        if let free = try unfinished.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]).volumeAvailableCapacityForImportantUsage, free < bytes + 3_000_000_000 {
            throw AppError("There isn't enough free space on this Mac. It needs \(size), with some room to spare.")
        }
        let setup = URLSessionConfiguration.ephemeral
        setup.timeoutIntervalForResource = 6 * 3600
        let session = URLSession(configuration: setup)
        defer { session.invalidateAndCancel() }

        var done: Int64 = 0
        for part in parts {
            for file in try await list(part, session) {
                try Task.checkCancellation()
                let target = unfinished.appending(path: part.folder).appending(path: file.path)
                if (try? Self.matches(target, file)) != true {
                    guard let url = URL(string: "https://huggingface.co/\(part.repo)/resolve/\(part.revision)/\(file.path)") else { throw AppError("The download address is wrong.") }
                    let watcher = Watcher(), before = done
                    let ticking = Task { [bytes] in
                        while !Task.isCancelled {
                            progress(Double(before + watcher.received) / Double(bytes))
                            try? await Task.sleep(for: .milliseconds(400))
                        }
                    }
                    defer { ticking.cancel() }
                    let (arrived, response) = try await session.download(for: URLRequest(url: url, timeoutInterval: 60), delegate: watcher)
                    defer { try? files.removeItem(at: arrived) }
                    guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw AppError("Hugging Face didn't send the file. Try again later.") }
                    guard try Self.matches(arrived, file) else { throw AppError("A downloaded file isn't the expected one, so it was thrown away.") }
                    try files.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
                    try? files.removeItem(at: target)
                    try files.moveItem(at: arrived, to: target)
                }
                done += file.size
                progress(Double(done) / Double(bytes))
            }
        }
        try? files.removeItem(at: folder)
        try files.moveItem(at: unfinished, to: folder)
    }

    private func list(_ part: Part, _ session: URLSession) async throws -> [Remote] {
        guard let url = URL(string: "https://huggingface.co/api/models/\(part.repo)/tree/\(part.revision)?recursive=true&limit=1000") else { return [] }
        let (data, _) = try await session.data(for: URLRequest(url: url, timeoutInterval: 60))
        let found = ((try? JSONDecoder().decode(JSONValue.self, from: data))?.array ?? []).compactMap { entry -> Remote? in
            guard entry["type"]?.string == "file", let path = entry["path"]?.string, !path.split(separator: "/").contains(".."), let size = entry["size"]?.int,
                  part.paths.contains(where: { $0 == path || ($0.hasSuffix("/") && path.hasPrefix($0)) }) else { return nil }
            let large = entry["lfs"]?["oid"]?.string
            guard let sum = large ?? entry["oid"]?.string else { return nil }
            return Remote(path: path, size: Int64(size), sum: sum, large: large != nil)
        }.sorted { $0.path.utf8.lexicographicallyPrecedes($1.path.utf8) }
        let text = found.map { "\($0.path) \($0.size) \($0.sum)" }.joined(separator: "\n")
        guard Self.hex(SHA256.hash(data: Data(text.utf8))) == part.digest else { throw AppError("Hugging Face's list of files isn't the expected one, so nothing was downloaded. Try again later.") }
        return found
    }

    /// Large files are listed with their SHA-256, small ones with git's own checksum.
    private static func matches(_ url: URL, _ file: Remote) throws -> Bool {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var sha256 = SHA256(), sha1 = Insecure.SHA1(), count: Int64 = 0
        sha1.update(data: Data("blob \(file.size)\0".utf8))
        while let piece = try handle.read(upToCount: 4 << 20), !piece.isEmpty {
            count += Int64(piece.count)
            if file.large { sha256.update(data: piece) } else { sha1.update(data: piece) }
        }
        return count == file.size && (file.large ? hex(sha256.finalize()) : hex(sha1.finalize())) == file.sum
    }

    private static func hex(_ bytes: some Sequence<UInt8>) -> String { bytes.map { String(format: "%02x", $0) }.joined() }

    private final class Watcher: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
        private let lock = NSLock()
        private var task: URLSessionTask?
        var received: Int64 { lock.withLock { task?.countOfBytesReceived ?? 0 } }
        func urlSession(_ session: URLSession, didCreateTask task: URLSessionTask) { lock.withLock { self.task = task } }
    }
}

/// Downloads started from the settings window; they go on when it's closed.
@Observable
final class VoiceDownloads {
    static let shared = VoiceDownloads()
    private(set) var progress: [VoiceModel.ID: Double] = [:]
    private(set) var problems: [VoiceModel.ID: String] = [:]
    private(set) var installed = Set(VoiceModel.all.filter(\.isInstalled).map(\.id))
    private var tasks: [VoiceModel.ID: Task<Void, Never>] = [:]

    func start(_ model: VoiceModel) {
        guard tasks[model.id] == nil else { return }
        problems[model.id] = nil
        progress[model.id] = 0
        tasks[model.id] = Task {
            do {
                try await model.download { value in Task { @MainActor in if self.tasks[model.id] != nil { self.progress[model.id] = value } } }
                installed.insert(model.id)
            } catch {
                if Task.isCancelled { model.remove() } else { problems[model.id] = error.localizedDescription }
            }
            tasks[model.id] = nil
            progress[model.id] = nil
        }
    }

    func cancel(_ model: VoiceModel) { tasks[model.id]?.cancel() }

    func remove(_ model: VoiceModel) {
        installed.remove(model.id)
        Task {
            await LocalSpeech.shared.forget(model.id)
            model.remove()
        }
    }
}
