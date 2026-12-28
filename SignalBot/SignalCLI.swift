import Foundation

nonisolated struct SignalAccount: Identifiable, Hashable, Sendable {
    var number: String?
    var aci: String?
    var id: String { number ?? aci ?? "" }

    func isSame(as other: SignalAccount) -> Bool {
        if let aci, let theirs = other.aci { return aci.lowercased() == theirs.lowercased() }
        return number != nil && number == other.number
    }
}

nonisolated struct AppError: LocalizedError, Sendable {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

/// Finding, installing and running signal-cli for one-off commands.
nonisolated enum SignalCLI {
    static let brewPaths = ["/opt/homebrew/bin/brew", "/usr/local/bin/brew"]

    /// Apps opened from Finder get a bare PATH, so Homebrew's folders are added.
    static var environment: [String: String] {
        var env = ProcessInfo.processInfo.environment
        env["PATH"] = "/opt/homebrew/bin:/usr/local/bin:" + (env["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin")
        return env
    }

    static func locate(custom: String) -> URL? {
        let custom = (custom.trimmingCharacters(in: .whitespaces) as NSString).expandingTildeInPath
        let candidates = custom.isEmpty ? ["/opt/homebrew/bin/signal-cli", "/usr/local/bin/signal-cli"] : [custom]
        return candidates.first { isProgram($0) }.map { URL(fileURLWithPath: $0) }
    }

    static var brew: URL? { brewPaths.first { isProgram($0) }.map { URL(fileURLWithPath: $0) } }

    private static func isProgram(_ path: String) -> Bool {
        var isFolder: ObjCBool = false
        return FileManager.default.fileExists(atPath: path, isDirectory: &isFolder)
            && !isFolder.boolValue && FileManager.default.isExecutableFile(atPath: path)
    }

    static func version(_ cli: URL) async throws -> String {
        let out = try await run(cli, ["--version"])
        return out.replacingOccurrences(of: "signal-cli", with: "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    struct AccountCheck: Sendable {
        var working: [SignalAccount] = []
        /// Linked on this Mac, but Signal says the link was removed.
        var removed: [SignalAccount] = []
        /// Linked on this Mac, but it couldn't be checked, for example without internet.
        var unchecked: [SignalAccount] = []
    }

    /// signal-cli leaves out every account it can't check, even when only the internet is missing,
    /// so its list is compared with the accounts saved on this Mac.
    static func accounts(_ cli: URL, settings: Settings) async throws -> AccountCheck {
        let args = settings.globalArguments(logFile: AppFiles.log) + ["-o", "json", "listAccounts"]
        let lines = try await run(cli, args, onOutput: { _ in }).split(separator: "\n")
        let list = lines.reversed().lazy.filter { $0.hasPrefix("[") }.compactMap { try? JSONDecoder().decode(JSONValue.self, from: Data($0.utf8)).array }.first ?? []
        var check = AccountCheck()
        check.working = list.map { SignalAccount(number: $0["number"]?.string, aci: $0["aci"]?.string) }.filter { !$0.id.isEmpty }
        let missing = savedAccounts(settings).map(\.account).filter { saved in !check.working.contains { $0.isSame(as: saved) } }
        // The names in these lines are hidden, so they only count when they explain every missing account.
        let failures = lines.filter { $0.contains("Failed to load") }
        if !missing.isEmpty, failures.count == missing.count, failures.allSatisfy({ $0.contains("StatusCode: 403") }) { check.removed = missing }
        else { check.unchecked = missing }
        return check
    }

    private static func accountFolder(_ settings: Settings) -> URL {
        let custom = (settings.dataDirectory.trimmingCharacters(in: .whitespaces) as NSString).expandingTildeInPath
        return custom.isEmpty ? FileManager.default.homeDirectoryForCurrentUser.appending(path: ".local/share/signal-cli") : URL(fileURLWithPath: custom)
    }

    private static func savedList(_ settings: Settings) -> [String: Any] {
        let file = accountFolder(settings).appending(path: "data/accounts.json")
        return (try? JSONSerialization.jsonObject(with: Data(contentsOf: file))) as? [String: Any] ?? [:]
    }

    private static func savedAccounts(_ settings: Settings) -> [(account: SignalAccount, path: String)] {
        (savedList(settings)["accounts"] as? [[String: Any]] ?? []).compactMap { entry in
            guard let path = entry["path"] as? String, !path.isEmpty, !path.contains("/") else { return nil }
            let account = SignalAccount(number: entry["number"] as? String, aci: entry["uuid"] as? String)
            return account.id.isEmpty ? nil : (account, path)
        }
    }

    /// signal-cli refuses to link an account again while the data of its removed link is there.
    /// The data is moved to a folder next to it, never deleted.
    static func setAside(_ removed: [SignalAccount], settings: Settings) throws {
        let files = FileManager.default, folder = accountFolder(settings), data = folder.appending(path: "data")
        let entries = savedAccounts(settings).filter { saved in removed.contains { $0.isSame(as: saved.account) } }.filter { entry in
            // Only linked devices: a main device's data can't be recovered by scanning a code.
            let file = (try? JSONDecoder().decode(JSONValue.self, from: Data(contentsOf: data.appending(path: entry.path))))
            return (file?["deviceId"]?.int ?? 1) > 1
        }
        guard !entries.isEmpty else { return }
        let old = folder.appending(path: "removed-link-\(Int(Date().timeIntervalSince1970))")
        try files.createDirectory(at: old, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        try files.copyItem(at: data.appending(path: "accounts.json"), to: old.appending(path: "accounts.json"))
        for name in entries.flatMap({ [$0.path, $0.path + ".d"] }) where files.fileExists(atPath: data.appending(path: name).path) {
            try files.moveItem(at: data.appending(path: name), to: old.appending(path: name))
        }
        var list = savedList(settings)
        let gone = Set(entries.map(\.path))
        list["accounts"] = (list["accounts"] as? [[String: Any]] ?? []).filter { !gone.contains($0["path"] as? String ?? "") }
        let file = data.appending(path: "accounts.json")
        try JSONSerialization.data(withJSONObject: list).write(to: file, options: .atomic)
        try files.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
    }

    static func install(onOutput: @escaping @Sendable (String) -> Void) async throws {
        guard let brew else { throw AppError("Homebrew isn't installed. Get it from brew.sh, then try again.") }
        try await run(brew, ["install", "signal-cli"], onOutput: onOutput)
    }

    /// Runs a program to the end and returns what it printed. With `onOutput`, output is
    /// passed on as it arrives instead.
    @discardableResult
    static func run(_ program: URL, _ args: [String], onOutput: (@Sendable (String) -> Void)? = nil) async throws -> String {
        try await withCheckedThrowingContinuation { done in
            DispatchQueue.global(qos: .userInitiated).async {
                let process = Process(), out = Pipe(), err = Pipe()
                process.executableURL = program
                process.arguments = args
                process.environment = environment
                process.standardInput = FileHandle.nullDevice
                process.standardOutput = out
                process.standardError = onOutput == nil ? err : out
                do { try process.run() } catch { return done.resume(throwing: error) }

                // Both pipes must be drained at the same time, or a full one blocks the program.
                let errors = Collected(), group = DispatchGroup()
                if onOutput == nil {
                    group.enter()
                    DispatchQueue.global().async {
                        errors.data = err.fileHandleForReading.readDataToEndOfFile()
                        group.leave()
                    }
                }
                var output = Data()
                while true {
                    let chunk = out.fileHandleForReading.availableData
                    if chunk.isEmpty { break }
                    output += chunk
                    onOutput?(String(decoding: chunk, as: UTF8.self))
                }
                group.wait()
                process.waitUntilExit()

                let text = String(decoding: output, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
                if process.terminationStatus == 0 { return done.resume(returning: text) }
                let detail = String(decoding: errors.data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
                let reason = (detail.isEmpty ? text : detail).split(separator: "\n").suffix(4).joined(separator: "\n")
                done.resume(throwing: AppError(reason.isEmpty
                    ? "\(program.lastPathComponent) stopped with code \(process.terminationStatus)." : reason))
            }
        }
    }

    private final class Collected: @unchecked Sendable { var data = Data() }
}
