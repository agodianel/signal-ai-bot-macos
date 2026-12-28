import Foundation

/// Runs small commands and Python scripts cut off from this Mac: an empty folder that is erased
/// afterwards, public websites through WebFilter, and nothing else. No personal files, apps, settings or shutdown.
nonisolated enum CommandSandbox {
    static let seconds = 60.0

    static func run(_ command: String) async throws -> String {
        let id = UUID().uuidString
        let made = FileManager.default.temporaryDirectory.appending(path: "signalbot-\(id)")
        try FileManager.default.createDirectory(at: made, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? FileManager.default.removeItem(at: made) }
        guard let real = realpath(made.path, nil) else { throw AppError("The sandbox couldn't be made.") }
        defer { free(real) }
        let folder = String(cString: real), mark = "local.signalbot.\(id)"
        let filter = try WebFilter()
        defer { clear(mark); filter.stop() }
        // Outside the command's folder: there it could be swapped for a link to a private file, which the app would then read.
        let log = URL(fileURLWithPath: folder + ".log")

        // The limits are hard, so the command can't raise them: processor time, file size, number of processes.
        let limits = "ulimit -HS -t \(Int(seconds)); ulimit -HS -f 204800; ulimit -HS -u \(ownProcesses().count + 80); exec /bin/zsh -f -c \"$1\""
        return try await MacTools.run(
            ["/usr/bin/sandbox-exec", "-p", profile(folder: folder, log: log.path, port: filter.port, mark: mark), "/bin/zsh", "-f", "-c", limits, "sandbox", command],
            // Nothing is taken over from the app's own environment.
            environment: ["http_proxy": filter.address, "https_proxy": filter.address, "all_proxy": filter.address,
                          "HTTP_PROXY": filter.address, "HTTPS_PROXY": filter.address, "ALL_PROXY": filter.address,
                          "HOME": folder, "TMPDIR": folder, "LANG": "en_US.UTF-8", "PYTHONDONTWRITEBYTECODE": "1",
                          // zsh keeps multi-line scripts there; pip would otherwise need a macOS service for certificates.
                          "TMPPREFIX": folder + "/.zsh", "PIP_USE_DEPRECATED": "legacy-certs", "PIP_DISABLE_PIP_VERSION_CHECK": "1",
                          "PATH": "/opt/homebrew/bin:/usr/local/bin:/Applications/Xcode.app/Contents/Developer/usr/bin:/usr/bin:/bin"],
            folder: folder, log: log, timeout: seconds)
    }

    /// Everything is forbidden unless it's listed here.
    static func profile(folder: String, log: String, port: UInt16, mark: String) -> String {
        var parents: [String] = [], path = (folder as NSString).deletingLastPathComponent
        while path != "/" { parents.append(path); path = (path as NSString).deletingLastPathComponent }
        let ancestors = parents.map { "(literal \"\($0)\")" }.joined(separator: " ")
        return """
        (version 1)
        (deny default)
        (allow process-fork)
        (allow process-exec (subpath "/bin") (subpath "/usr/bin") (subpath "/opt/homebrew") (subpath "/usr/local")
            (subpath "/Applications/Xcode.app/Contents/Developer") (subpath "\(folder)"))
        (allow signal (target same-sandbox))
        (allow process-info* (target self))
        (allow sysctl-read)
        (deny sysctl-read (sysctl-name-prefix "kern.proc") (sysctl-name-prefix "net."))
        (allow file-read* (literal "/") (subpath "/bin") (subpath "/usr/bin") (subpath "/usr/lib") (subpath "/usr/libexec") (subpath "/usr/share")
            (subpath "/System/Library") (subpath "/System/Volumes/Preboot/Cryptexes") (subpath "/private/var/db/dyld") (subpath "/private/var/db/timezone")
            (subpath "/opt/homebrew/bin") (subpath "/opt/homebrew/lib") (subpath "/opt/homebrew/opt") (subpath "/opt/homebrew/Cellar")
            (subpath "/opt/homebrew/share") (subpath "/opt/homebrew/Frameworks") (regex #"^/opt/homebrew/etc/(openssl|ca-certificates)")
            (subpath "/usr/local/bin") (subpath "/usr/local/lib") (subpath "/usr/local/opt") (subpath "/usr/local/Cellar")
            (subpath "/Applications/Xcode.app/Contents/Developer/usr") (subpath "/Applications/Xcode.app/Contents/Developer/Library/Frameworks")
            (subpath "/private/etc/ssl") (literal "/private/etc/hosts") (literal "/private/etc/protocols") (literal "/private/etc/services")
            (literal "/private/etc/localtime") (literal "/dev/random") (literal "/dev/urandom"))
        (allow file-read-metadata (literal "/etc") (literal "/tmp") (literal "/var") (literal "/private") (literal "/private/etc") (literal "/opt") (literal "/opt/homebrew") (literal "/usr") (literal "/usr/local")
            (literal "/private/etc/resolv.conf") (literal "/private/var/run/resolv.conf") (literal "/dev") \(ancestors))
        (allow file-read* file-write-data (literal "/dev/null") (literal "/dev/zero"))
        (allow file-read-metadata file-write-data (literal "\(log)"))
        (allow file-read* file-write* (subpath "\(folder)"))
        (allow network-outbound (remote ip "localhost:\(port)"))
        (allow system-socket (socket-domain AF_INET))
        (allow mach-lookup (global-name "\(mark)"))
        """
    }

    /// Processes that left the command's group would outlive it, so they're found by their sandbox.
    /// They're frozen first: a program that keeps starting copies of itself would outrun being ended one by one.
    private static func clear(_ mark: String) {
        let end = Date().addingTimeInterval(20)
        while Date() < end {
            var frozen: Set<pid_t> = []
            while Date() < end {
                let new = ownProcesses().filter { !frozen.contains($0) && sandbox_has_mark($0, mark) }
                if new.isEmpty { break }
                new.forEach { kill($0, SIGSTOP); frozen.insert($0) }
            }
            if frozen.isEmpty { return }
            frozen.filter { sandbox_has_mark($0, mark) }.forEach { kill($0, SIGKILL) }
            usleep(20_000)
        }
    }

    private static func ownProcesses() -> [pid_t] {
        var list = [pid_t](repeating: 0, count: 8192)
        let bytes = proc_listpids(UInt32(PROC_UID_ONLY), getuid(), &list, Int32(list.count * MemoryLayout<pid_t>.size))
        return list.prefix(max(0, Int(bytes)) / MemoryLayout<pid_t>.size).filter { $0 > 0 }
    }
}
