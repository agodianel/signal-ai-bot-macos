import Foundation

/// One running `signal-cli … jsonRpc` process. Requests go in on stdin, answers and incoming
/// messages come back on stdout, one JSON object per line. No network port is opened.
final class SignalConnection {
    var onEvent: ((JSONValue) -> Void)?
    var onLog: ((String) -> Void)?
    /// Called once when signal-cli stops by itself; not after `close()`.
    var onExit: ((String) -> Void)?

    private let process = Process()
    private let input = Pipe()
    private var waiting: [String: CheckedContinuation<JSONValue, Error>] = [:]
    private var nextID = 0
    private var closed = false
    private var lastErrors: [String] = []

    init(program: URL, arguments: [String]) throws {
        let output = Pipe(), errors = Pipe()
        process.executableURL = program
        process.arguments = arguments
        process.environment = SignalCLI.environment
        process.standardInput = input
        process.standardOutput = output
        process.standardError = errors
        try process.run()

        let outLines = Self.lines(output.fileHandleForReading)
        let errLines = Self.lines(errors.fileHandleForReading)
        let errTask = Task { [weak self] in
            for await line in errLines { self?.logged(line) }
        }
        Task { [weak self] in
            for await line in outLines { self?.received(line) }
            await errTask.value
            self?.ended()
        }
    }

    func call(_ method: String, _ params: [String: JSONValue] = [:]) async throws -> JSONValue {
        guard !closed else { throw AppError("Not connected to Signal.") }
        nextID += 1
        let id = String(nextID)
        let request: JSONValue = .object(["jsonrpc": .string("2.0"), "id": .string(id),
                                          "method": .string(method), "params": .object(params)])
        let line = try JSONEncoder().encode(request) + Data("\n".utf8)
        return try await withCheckedThrowingContinuation { continuation in
            waiting[id] = continuation
            do { try input.fileHandleForWriting.write(contentsOf: line) }
            catch { waiting.removeValue(forKey: id)?.resume(throwing: AppError("signal-cli stopped responding.")) }
        }
    }

    func close() {
        guard !closed else { return }
        closed = true
        failWaiting(CancellationError())
        try? input.fileHandleForWriting.close()     // signal-cli exits when its input ends
        if process.isRunning { process.terminate() }
    }

    private func received(_ line: String) {
        guard let message = try? JSONDecoder().decode(JSONValue.self, from: Data(line.utf8)) else {
            if !line.isEmpty { onLog?(line) }
            return
        }
        guard let id = message["id"]?.string, let continuation = waiting.removeValue(forKey: id) else {
            if message["method"] != nil { onEvent?(message) }
            return
        }
        if let error = message["error"] {
            continuation.resume(throwing: AppError(error["message"]?.string ?? "signal-cli reported an error."))
        } else {
            continuation.resume(returning: message["result"] ?? .null)
        }
    }

    private func logged(_ line: String) {
        guard !line.isEmpty else { return }
        lastErrors = (lastErrors + [line]).suffix(4)
        onLog?(line)
    }

    private func ended() {
        guard !closed else { return }
        closed = true
        let reason = lastErrors.isEmpty ? "signal-cli stopped unexpectedly." : lastErrors.joined(separator: "\n")
        failWaiting(AppError(reason))
        onExit?(reason)
    }

    private func failWaiting(_ error: Error) {
        let all = waiting.values
        waiting = [:]
        all.forEach { $0.resume(throwing: error) }
    }

    /// Splits a pipe into lines, in order, off the main thread.
    private nonisolated static func lines(_ handle: FileHandle) -> AsyncStream<String> {
        AsyncStream { stream in
            Thread.detachNewThread {
                var buffer = Data()
                while true {
                    let chunk = handle.availableData
                    if chunk.isEmpty { break }
                    buffer += chunk
                    while let end = buffer.firstIndex(of: 0x0A) {
                        stream.yield(String(decoding: buffer[buffer.startIndex..<end], as: UTF8.self))
                        buffer = Data(buffer[(end + 1)...])
                    }
                }
                if !buffer.isEmpty { stream.yield(String(decoding: buffer, as: UTF8.self)) }
                stream.finish()
            }
        }
    }
}
