import AppKit
import UniformTypeIdentifiers

/// What the assistant can do on this Mac. Reading stays inside the chosen folders and happens
/// straight away; everything that changes something goes through an approval first (see Assistant).
nonisolated enum MacTools {
    // MARK: Folder limits

    /// Returns the real location, or explains why it's off limits. Links are followed first, so a
    /// link inside an allowed folder can't lead out of it.
    static func resolve(_ path: String, folders: [String], blocked: [String] = []) throws -> URL {
        let url = URL(fileURLWithPath: (path as NSString).expandingTildeInPath).standardizedFileURL
        // The file may not exist yet, so resolve the deepest folder that does.
        var existing = url, rest: [String] = []
        while !FileManager.default.fileExists(atPath: existing.path), existing.path != "/" {
            rest.insert(existing.lastPathComponent, at: 0)
            existing.deleteLastPathComponent()
        }
        let real = rest.reduce(existing.resolvingSymlinksInPath()) { $0.appending(path: $1) }

        let roots = folders.map { URL(fileURLWithPath: ($0 as NSString).expandingTildeInPath).resolvingSymlinksInPath().path }
        guard let root = roots.first(where: { real.path == $0 || real.path.hasPrefix($0 + "/") }) else {
            throw AppError("That's outside the folders the assistant may use: \(folders.joined(separator: ", ")).")
        }
        let inside = real.path.dropFirst(root.count).split(separator: "/")
        guard !inside.contains(where: { $0.hasPrefix(".") }) else { throw AppError("Hidden files are off limits.") }
        // The bot's settings, the app, the folder it was built from, and Signal's own data.
        let source = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let own = [AppFiles.folder, Bundle.main.bundleURL, source] + blocked.filter { !$0.isEmpty }.map { URL(fileURLWithPath: ($0 as NSString).expandingTildeInPath) }
        guard !own.map({ $0.resolvingSymlinksInPath().path }).contains(where: { real.path == $0 || real.path.hasPrefix($0 + "/") }) else { throw AppError("The bot's own files are off limits.") }
        return real
    }

    // MARK: Reading

    static func list(_ url: URL) async throws -> String {
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .fileSizeKey, .contentModificationDateKey]
        let items = try FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: Array(keys), options: .skipsHiddenFiles)
            .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
        let lines = items.prefix(300).map { item -> String in
            let info = try? item.resourceValues(forKeys: keys)
            if info?.isDirectory == true { return item.lastPathComponent + "/" }
            let size = Int64(info?.fileSize ?? 0).formatted(.byteCount(style: .file))
            let date = info?.contentModificationDate?.formatted(.iso8601.year().month().day()) ?? ""
            return "\(item.lastPathComponent)  (\(size), \(date))"
        }
        if lines.isEmpty { return "The folder is empty." }
        return lines.joined(separator: "\n") + (items.count > 300 ? "\n… and \(items.count - 300) more" : "")
    }

    static func find(_ name: String, folders: [String], blocked: [String] = []) async throws -> String {
        var found: [String] = []
        for folder in folders {
            let root = URL(fileURLWithPath: (folder as NSString).expandingTildeInPath)
            let files = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles, .skipsPackageDescendants])
            let deadline = Date().addingTimeInterval(15)
            while let file = files?.nextObject() as? URL, found.count < 100, Date() < deadline {
                if file.lastPathComponent.localizedStandardContains(name), (try? resolve(file.path, folders: folders, blocked: blocked)) != nil { found.append(file.path) }
            }
        }
        return found.isEmpty ? "Nothing found." : found.joined(separator: "\n")
    }

    static func type(of url: URL) -> String {
        UTType(filenameExtension: url.pathExtension)?.preferredMIMEType ?? "application/octet-stream"
    }

    private static let documents: [String: NSAttributedString.DocumentType] = ["doc": .docFormat, "rtf": .rtf, "odt": .openDocument, "docx": .officeOpenXML]

    static func isText(_ url: URL) -> Bool {
        if ["doc", "rtf", "odt"].contains(url.pathExtension.lowercased()) { return true }
        guard let handle = try? FileHandle(forReadingFrom: url), let start = try? handle.read(upToCount: 4096) else { return true }
        let kind = UTType(filenameExtension: url.pathExtension)
        if kind?.conforms(to: .pdf) == true || kind?.conforms(to: .image) == true { return false }
        return !start.contains(0) && !start.starts(with: [0x50, 0x4B])     // a zero byte or a zip, as Office files are
    }

    static func read(_ url: URL) async throws -> String {
        let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        guard size <= 50_000_000 else { throw AppError("That file is too large to read.") }
        let text: String
        switch url.pathExtension.lowercased() {
        case let kind where documents[kind] != nil:
            // The kind is fixed: left to guess, macOS would treat a disguised web page as one and load what it links to.
            text = try NSAttributedString(url: url, options: [.documentType: documents[kind]!], documentAttributes: nil).string
        default:
            guard let plain = String(data: try Data(contentsOf: url), encoding: .utf8) else { throw AppError("That isn't a text file.") }
            text = plain
        }
        let limit = 60_000
        return text.count > limit ? text.prefix(limit) + "\n\n[Only the first \(limit.formatted()) of \(text.count.formatted()) characters]" : text
    }

    // MARK: Changing (only after approval)

    /// Runs a command in its own process group, so a timeout or "stop" also ends anything it started.
    static func run(_ command: [String], environment: [String: String], folder: String, log: URL, timeout: TimeInterval) async throws -> String {
        defer { try? FileManager.default.removeItem(at: log) }

        var actions: posix_spawn_file_actions_t?
        var attributes: posix_spawnattr_t?
        posix_spawn_file_actions_init(&actions)
        posix_spawnattr_init(&attributes)
        defer { posix_spawn_file_actions_destroy(&actions); posix_spawnattr_destroy(&attributes) }
        posix_spawn_file_actions_addopen(&actions, 0, "/dev/null", O_RDONLY, 0)
        posix_spawn_file_actions_addopen(&actions, 1, log.path, O_WRONLY | O_CREAT | O_TRUNC, 0o600)
        posix_spawn_file_actions_adddup2(&actions, 1, 2)
        posix_spawn_file_actions_addchdir_np(&actions, folder)
        posix_spawnattr_setflags(&attributes, Int16(POSIX_SPAWN_SETPGROUP | POSIX_SPAWN_CLOEXEC_DEFAULT))
        posix_spawnattr_setpgroup(&attributes, 0)

        var arguments = command.map { strdup($0) } + [nil]
        var variables = environment.map { strdup("\($0.key)=\($0.value)") } + [nil]
        defer { (arguments + variables).forEach { free($0) } }
        var pid: pid_t = 0
        let problem = posix_spawn(&pid, command[0], &actions, &attributes, &arguments, &variables)
        guard problem == 0 else { throw AppError("The command couldn't be started: \(String(cString: strerror(problem)))") }

        var status: Int32 = 0
        let deadline = Date().addingTimeInterval(timeout)
        var ended: String?
        while waitpid(pid, &status, WNOHANG) == 0 {
            if Task.isCancelled { ended = "Stopped." } else if Date() > deadline { ended = "Stopped after \(Int(timeout)) seconds." }
            if ended != nil {
                kill(-pid, SIGKILL)
                waitpid(pid, &status, 0)
                break
            }
            try? await Task.sleep(for: .milliseconds(100))
        }
        let output = String(decoding: (try? Data(contentsOf: log)) ?? Data(), as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        let limit = 20_000
        let shown = output.count > limit ? output.prefix(limit / 2) + "\n[…]\n" + output.suffix(limit / 2) : output
        let code = (status & 0x7f) == 0 ? (status >> 8) & 0xff : -1
        return "\(ended ?? "Finished with code \(code).")\n\(shown.isEmpty ? "(no output)" : String(shown))"
    }

    /// Invisible characters could make a command look different from what it does.
    static func hasHiddenCharacters(_ text: String) -> Bool {
        text.unicodeScalars.contains(where: isHidden)
    }

    /// Without line breaks and hidden characters, for text inside a question about approval.
    static func oneLine(_ text: String) -> String {
        String(String.UnicodeScalarView(text.unicodeScalars.map { isHidden($0) || $0 == "\n" || $0 == "\t" ? " " : $0 })).trimmingCharacters(in: .whitespaces)
    }

    static func isHidden(_ character: Unicode.Scalar) -> Bool {
        switch character.properties.generalCategory {
        case .control: character != "\n" && character != "\t"
        case .format, .lineSeparator, .paragraphSeparator, .privateUse, .unassigned: true
        default: false
        }
    }
}

nonisolated enum Repeat: String, Codable, CaseIterable, Sendable { case never, daily, weekdays, weekly }

nonisolated struct Reminder: Codable, Hashable, Identifiable, Sendable {
    var id = String(UUID().uuidString.prefix(6)).lowercased()
    var text: String
    var date: Date
    var repeats = Repeat.never
    var person: Person

    /// The next time after now, or nil when it's finished.
    func following(_ now: Date, calendar: Calendar = .current) -> Date? {
        guard repeats != .never else { return nil }
        var next = date
        repeat {
            guard let step = calendar.date(byAdding: .day, value: repeats == .weekly ? 7 : 1, to: next) else { return nil }
            next = step
        } while next <= now || (repeats == .weekdays && calendar.isDateInWeekend(next))
        return next
    }

    var summary: String {
        "[\(id)] \(date.formatted(date: .abbreviated, time: .shortened))\(repeats == .never ? "" : ", \(repeats.rawValue)"): \(text)"
    }
}
