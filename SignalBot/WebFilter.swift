import Foundation
import Network

/// The only way out for sandboxed commands and opened web pages: a small proxy on this Mac that
/// connects to public websites and refuses everything on the home network.
nonisolated final class WebFilter: @unchecked Sendable {
    let port: UInt16
    private let password = UUID().uuidString
    private let lock = NSLock()
    private var stopped = false
    private var open: Set<Int32> = []

    /// For command-line programs.
    var address: String { "http://bot:\(password)@127.0.0.1:\(port)" }

    /// For web pages.
    var proxy: ProxyConfiguration {
        var proxy = ProxyConfiguration(httpCONNECTProxy: .hostPort(host: "127.0.0.1", port: NWEndpoint.Port(rawValue: port)!))
        proxy.applyCredential(username: "bot", password: password)
        proxy.allowFailover = false
        return proxy
    }

    init() throws {
        let listener = socket(AF_INET, SOCK_STREAM, 0)
        var place = Self.place(INADDR_LOOPBACK, port: 0), size = socklen_t(MemoryLayout<sockaddr_in>.size)
        let ready = withUnsafeMutablePointer(to: &place) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(listener, $0, size) == 0 && listen(listener, 32) == 0 && getsockname(listener, $0, &size) == 0
            }
        }
        guard listener >= 0, ready else { close(listener); throw AppError("The web filter couldn't start.") }
        port = UInt16(bigEndian: place.sin_port)
        thread { [self] in
            while !isStopped {
                guard Self.wait(listener, for: POLLIN, milliseconds: 200) else { continue }
                let client = accept(listener, nil, nil)
                guard client >= 0 else { continue }
                guard add(client) else { close(client); continue }
                thread { [self] in serve(client); remove(client) }
            }
            close(listener)
        }
    }

    func stop() {
        lock.withLock {
            stopped = true
            open.forEach { shutdown($0, SHUT_RDWR) }    // each is closed by the thread that uses it
        }
    }

    private var isStopped: Bool { lock.withLock { stopped } }

    private func add(_ socket: Int32) -> Bool {
        var on: Int32 = 1, limit = timeval(tv_sec: 30, tv_usec: 0)
        setsockopt(socket, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
        setsockopt(socket, SOL_SOCKET, SO_SNDTIMEO, &limit, socklen_t(MemoryLayout<timeval>.size))
        return lock.withLock { !stopped && open.count < 80 && open.insert(socket).inserted }
    }

    private func remove(_ socket: Int32) { lock.withLock { _ = open.remove(socket) }; close(socket) }

    private func thread(_ work: @escaping @Sendable () -> Void) {
        let thread = Thread(block: work)
        thread.stackSize = 512 * 1024
        thread.start()
    }

    // MARK: One connection

    private func serve(_ client: Int32) {
        func refuse(_ status: String, _ extra: String = "") {
            Self.write(Data("HTTP/1.1 \(status)\r\n\(extra)Content-Length: 0\r\nConnection: close\r\n\r\n".utf8), to: client)
        }
        var data = Data()
        let end = Data("\r\n\r\n".utf8)
        while data.range(of: end) == nil {
            guard data.count < 32_768, Self.wait(client, for: POLLIN, milliseconds: 15_000), let more = Self.read(client) else { return }
            data += more
        }
        guard let split = data.range(of: end) else { return }
        let lines = String(decoding: data[..<split.lowerBound], as: UTF8.self).components(separatedBy: "\r\n")
        let rest = Data(data[split.upperBound...]), first = lines[0].split(separator: " ")
        let key = "basic " + Data("bot:\(password)".utf8).base64EncodedString()
        guard lines.contains(where: { $0.lowercased().hasPrefix("proxy-authorization:") && $0.dropFirst(20).trimmingCharacters(in: .whitespaces).lowercased() == key.lowercased() }) else {
            return refuse("407 Proxy Authentication Required", "Proxy-Authenticate: Basic realm=\"Signal Bot\"\r\n")
        }
        guard first.count == 3 else { return refuse("400 Bad Request") }

        let tunnel = first[0] == "CONNECT"
        guard let url = URLComponents(string: tunnel ? "https://\(first[1])" : String(first[1])), let host = url.host,
              tunnel || url.scheme?.lowercased() == "http" else { return refuse("400 Bad Request") }
        let port = url.port ?? (tunnel ? 443 : 80)
        guard [80, 443].contains(port) else { return refuse("403 Only websites can be reached") }
        guard let target = Self.publicAddress(of: host) else { return refuse("403 Not a public website") }
        guard let server = Self.connect(to: target, port: UInt16(port)) else { return refuse("502 Bad Gateway") }
        guard add(server) else { close(server); return }
        defer { remove(server) }

        if tunnel {
            guard Self.write(Data("HTTP/1.1 200 Connection established\r\n\r\n".utf8), to: client), Self.write(rest, to: server) else { return }
        } else {
            let path = (url.percentEncodedPath.isEmpty ? "/" : url.percentEncodedPath) + (url.percentEncodedQuery.map { "?\($0)" } ?? "")
            let kept = lines.dropFirst().filter { line in !["proxy-", "connection:"].contains { line.lowercased().hasPrefix($0) } }
            let head = (["\(first[0]) \(path) \(first[2])"] + kept + ["Connection: close"]).joined(separator: "\r\n") + "\r\n\r\n"
            guard Self.write(Data(head.utf8) + rest, to: server) else { return }
        }
        relay(client, server)
    }

    private func relay(_ client: Int32, _ server: Int32) {
        var sides = [pollfd(fd: client, events: Int16(POLLIN), revents: 0), pollfd(fd: server, events: Int16(POLLIN), revents: 0)]
        while !isStopped {
            guard poll(&sides, 2, 60_000) > 0 else { return }
            for index in 0..<2 where sides[index].fd >= 0 && sides[index].revents != 0 {
                let other = index == 0 ? server : client
                if let data = Self.read(sides[index].fd) {
                    guard Self.write(data, to: other) else { return }
                } else {
                    shutdown(other, SHUT_WR)
                    sides[index].fd = -1
                    if index == 1 || sides[1].fd < 0 { return }
                }
            }
        }
    }

    // MARK: Addresses

    /// Looks the name up here and connects to that very address, so a public name that points into the
    /// home network is refused too. Only IPv4: with IPv6, devices at home can have public addresses.
    static func publicAddress(of host: String) -> UInt32? {
        var hints = addrinfo(), list: UnsafeMutablePointer<addrinfo>?
        hints.ai_family = AF_INET
        hints.ai_socktype = SOCK_STREAM
        guard getaddrinfo(host, nil, &hints, &list) == 0 else { return nil }
        defer { freeaddrinfo(list) }
        var found: [UInt32] = [], next = list
        while let entry = next {
            if entry.pointee.ai_family == AF_INET, let address = entry.pointee.ai_addr {
                found.append(address.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { UInt32(bigEndian: $0.pointee.sin_addr.s_addr) })
            }
            next = entry.pointee.ai_next
        }
        return !found.isEmpty && found.allSatisfy(isPublic) ? found[0] : nil
    }

    static func isPublic(_ address: UInt32) -> Bool {
        let special: [(UInt32, UInt32)] = [
            (0, 8), (0x0A00_0000, 8), (0x6440_0000, 10), (0x7F00_0000, 8), (0xA9FE_0000, 16), (0xAC10_0000, 12), (0xC000_0000, 24),
            (0xC000_0200, 24), (0xC058_6300, 24), (0xC0A8_0000, 16), (0xC612_0000, 15), (0xC633_6400, 24), (0xCB00_7100, 24), (0xE000_0000, 3),
        ]
        if special.contains(where: { address >> (32 - $0.1) == $0.0 >> (32 - $0.1) }) { return false }
        // Networks this Mac is on, whatever addresses they use.
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0 else { return false }
        defer { freeifaddrs(list) }
        var next = list
        while let entry = next {
            next = entry.pointee.ifa_next
            guard let own = entry.pointee.ifa_addr, own.pointee.sa_family == UInt8(AF_INET), let mask = entry.pointee.ifa_netmask else { continue }
            func value(_ pointer: UnsafeMutablePointer<sockaddr>) -> UInt32 { pointer.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { UInt32(bigEndian: $0.pointee.sin_addr.s_addr) } }
            if value(mask) != 0, address & value(mask) == value(own) & value(mask) { return false }
        }
        return true
    }

    // MARK: Sockets

    private static func place(_ address: UInt32, port: UInt16) -> sockaddr_in {
        var place = sockaddr_in()
        place.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        place.sin_family = sa_family_t(AF_INET)
        place.sin_addr.s_addr = address.bigEndian
        place.sin_port = port.bigEndian
        return place
    }

    private static func connect(to address: UInt32, port: UInt16) -> Int32? {
        let server = socket(AF_INET, SOCK_STREAM, 0)
        guard server >= 0 else { return nil }
        var place = place(address, port: port)
        let flags = fcntl(server, F_GETFL)
        _ = fcntl(server, F_SETFL, flags | O_NONBLOCK)
        let started = withUnsafePointer(to: &place) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { Darwin.connect(server, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) } }
        var problem: Int32 = 0, size = socklen_t(MemoryLayout<Int32>.size)
        guard started == 0 || (errno == EINPROGRESS && wait(server, for: POLLOUT, milliseconds: 10_000)),
              getsockopt(server, SOL_SOCKET, SO_ERROR, &problem, &size) == 0, problem == 0 else { close(server); return nil }
        _ = fcntl(server, F_SETFL, flags)
        return server
    }

    private static func wait(_ socket: Int32, for event: Int32, milliseconds: Int32) -> Bool {
        var side = pollfd(fd: socket, events: Int16(event), revents: 0)
        return poll(&side, 1, milliseconds) > 0
    }

    private static func read(_ socket: Int32) -> Data? {
        var buffer = [UInt8](repeating: 0, count: 65_536)
        let count = recv(socket, &buffer, buffer.count, 0)
        return count > 0 ? Data(buffer[..<count]) : nil
    }

    @discardableResult
    private static func write(_ data: Data, to socket: Int32) -> Bool {
        data.withUnsafeBytes { bytes in
            var sent = 0
            while sent < bytes.count {
                let count = send(socket, bytes.baseAddress! + sent, bytes.count - sent, 0)
                guard count > 0 else { return false }
                sent += count
            }
            return true
        }
    }
}
