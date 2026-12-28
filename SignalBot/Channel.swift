import Foundation

nonisolated enum Frequency: String, Codable, CaseIterable, Sendable {
    case everySixHours, daily, weekdays, weekly
    var label: String {
        switch self {
        case .everySixHours: "Every 6 hours"
        case .daily: "Every day"
        case .weekdays: "Monday to Friday"
        case .weekly: "Once a week"
        }
    }
}

nonisolated struct Schedule: Codable, Hashable, Sendable {
    var frequency = Frequency.daily
    var hour = 9
    var minute = 0
    var weekday = 2     // Calendar's numbering: 1 is Sunday

    private var hours: [Int] { frequency == .everySixHours ? (0..<4).map { hour % 6 + $0 * 6 } : [hour] }

    private func runs(on day: Date, _ calendar: Calendar) -> [Date] {
        let today = calendar.component(.weekday, from: day)
        switch frequency {
        case .weekdays where today == 1 || today == 7: return []
        case .weekly where today != weekday: return []
        default: return hours.compactMap { calendar.date(bySettingHour: $0, minute: minute, second: 0, of: day) }
        }
    }

    func next(after date: Date, calendar: Calendar = .current) -> Date? {
        for offset in 0...8 {
            guard let day = calendar.date(byAdding: .day, value: offset, to: date) else { continue }
            if let run = runs(on: day, calendar).first(where: { $0 > date }) { return run }
        }
        return nil
    }

    func latest(before date: Date, calendar: Calendar = .current) -> Date? {
        for offset in 0...8 {
            guard let day = calendar.date(byAdding: .day, value: -offset, to: date) else { continue }
            if let run = runs(on: day, calendar).last(where: { $0 <= date }) { return run }
        }
        return nil
    }
}

/// One thing found on the web and worth posting.
nonisolated struct Finding: Codable, Hashable, Identifiable, Sendable {
    var title: String
    var url: String
    var summary: String
    var deadline: String
    var deadlineDay: String?    // 2027-03-14, when the page states a full date
    var fit: Int?               // 0 to 100, against the startup profile
    var fitReason: String?
    var found: Date?
    var id: String { url }

    var fitLine: String? { fit.map { "Fit: \($0)/100" + (fitReason.flatMap { $0.isEmpty ? nil : ". \($0)" } ?? "") } }

    /// The same page often appears with a different scheme, "www." or tracking parameters.
    static func key(_ url: String) -> String {
        guard var parts = URLComponents(string: url), let host = parts.host?.lowercased() else { return url.lowercased() }
        parts.queryItems = parts.queryItems?.filter { !$0.name.hasPrefix("utm_") && !["fbclid", "gclid"].contains($0.name) }
        var path = parts.path
        while path.hasSuffix("/") { path.removeLast() }
        let query = parts.queryItems.flatMap { $0.isEmpty ? nil : parts.query }.map { "?" + $0 } ?? ""
        return (host.hasPrefix("www.") ? String(host.dropFirst(4)) : host) + path + query
    }
}

/// A Signal group with a topic. The bot searches the web for the topic and posts what it finds.
nonisolated struct Channel: Codable, Hashable, Identifiable, Sendable {
    var id = UUID()
    var name = ""
    var groupID: String?
    var topic = ""
    var websites = ""           // optional, one per line or comma separated
    var schedule = Schedule()
    var active = true
    var maxItems = 5
    var maxSearches = 8
    // Optional, so older settings still load.
    var scoresFit: Bool?
    var remindsDeadlines: Bool?
    var deadlines: [Deadline]?
    var recent: [Finding]?      // what was posted, for the assistant and the briefing

    // What has happened so far
    var scheduledFrom = Date()
    var lastRun: Date?
    var lastResult: String?
    var lastFailed = false
    var waiting: [Finding] = [] // found, but Signal wasn't reachable yet
    var posted: [String] = []   // keys of posted links, newest last

    var domains: [String] {
        websites.split(whereSeparator: { ",; \n".contains($0) }).compactMap { entry in
            let text = entry.contains("://") ? String(entry) : "https://" + entry
            guard let host = URL(string: text)?.host()?.lowercased(), host.contains(".") else { return nil }
            return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
        }
    }

    var isReady: Bool { groupID != nil && !topic.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    /// True when a scheduled time has passed since the last run, including while the Mac slept.
    func isDue(at now: Date) -> Bool {
        guard active, isReady, let run = schedule.latest(before: now) else { return false }
        return max(lastRun ?? .distantPast, scheduledFrom) < run
    }

    func message(for items: [Finding]) -> String {
        let heading = "\(name) · \(Date().formatted(.dateTime.day().month().year()))"
        let entries = items.map { item in
            [item.title, item.deadline.isEmpty ? nil : "Deadline: \(item.deadline)", item.fitLine, item.summary, item.url]
                .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: "\n")
        }
        return ([heading] + entries).joined(separator: "\n\n")
    }
}

nonisolated enum LinkCheck {
    /// macOS doesn't use a proxy for this Mac's own addresses, so redirects to them are stopped here.
    private final class PublicOnly: NSObject, URLSessionTaskDelegate, Sendable {
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest) async -> URLRequest? {
            request.url.flatMap { LinkCheck.isPublic($0.absoluteString) } == nil ? nil : request
        }
    }

    /// Keeps findings whose page really exists, so an invented or dead link is never posted.
    static func working(_ items: [Finding]) async -> [Finding] {
        await withTaskGroup(of: (Int, Bool).self) { group in
            for (index, item) in items.enumerated() { group.addTask { (index, await exists(item.url)) } }
            var good = Set<Int>()
            for await (index, ok) in group where ok { good.insert(index) }
            return items.enumerated().filter { good.contains($0.offset) }.map(\.element)
        }
    }

    static func isPublic(_ text: String) -> URL? {
        guard let url = URL(string: text), url.scheme == "https" || url.scheme == "http",
              let host = url.host()?.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: ".")), url.user() == nil, url.port == nil,
              host.contains("."), !host.contains(":"), !host.hasSuffix(".local"), !host.hasSuffix(".localhost"),
              host.contains(where: \.isLetter) else { return nil }
        return url
    }

    private static func exists(_ text: String) async -> Bool {
        guard let url = isPublic(text) else { return false }
        var request = URLRequest(url: url, timeoutInterval: 20)
        request.setValue("Mozilla/5.0 (Macintosh) SignalBot", forHTTPHeaderField: "User-Agent")
        // Through the filter: a public name could otherwise lead, directly or by redirect, into the home network.
        guard let filter = try? WebFilter() else { return false }
        let setup = URLSessionConfiguration.ephemeral
        setup.proxyConfigurations = [filter.proxy]
        let session = URLSession(configuration: setup, delegate: PublicOnly(), delegateQueue: nil)
        defer { session.invalidateAndCancel(); filter.stop() }
        guard let (_, response) = try? await session.bytes(for: request),
              let status = (response as? HTTPURLResponse)?.statusCode else { return false }
        // Many sites refuse automated visits with 401, 403 or 429; the page is still there.
        return status < 400 || [401, 403, 405, 429].contains(status)
    }
}
