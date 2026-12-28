import EventKit
import Foundation

/// A closing date the bot found on a call's page and reminds the group about.
nonisolated struct Deadline: Codable, Hashable, Sendable {
    var title: String
    var url: String
    var day: String             // 2027-03-14
    var reminded: [Int] = []    // days before that were already announced
    static let notice = [7, 1]

    static func date(_ day: String) -> Date? { try? Date(day, strategy: .iso8601.year().month().day().dateSeparator(.dash)).dayInThisTimeZone }

    func daysLeft(_ now: Date = Date()) -> Int? {
        guard let date = Self.date(day) else { return nil }
        return Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: now), to: date).day
    }

    /// The reminder to send now, or nil. Skipped ones are not made up for one by one.
    func due(_ now: Date = Date()) -> Int? {
        guard let left = daysLeft(now), left >= 0 else { return nil }
        return Self.notice.filter { left <= $0 && !reminded.contains($0) }.min()
    }

    func entry(_ now: Date = Date()) -> String {
        let left = daysLeft(now) ?? 0
        let when = left == 0 ? "today" : left == 1 ? "tomorrow" : "in \(left) days"
        let date = Self.date(day)?.formatted(.dateTime.weekday(.wide).day().month(.wide)) ?? day
        return "\(title)\nCloses \(when), \(date)\n\(url)"
    }
}

private extension Date {
    /// The ISO style reads a day as midnight UTC; this gives the start of that same day here.
    nonisolated var dayInThisTimeZone: Date {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = .gmt
        return Calendar.current.date(from: utc.dateComponents([.year, .month, .day], from: self)) ?? self
    }
}

nonisolated struct Briefing: Codable, Equatable, Sendable {
    var on = false
    var schedule = Schedule(frequency: .daily, hour: 7, minute: 30)
    var person = ""             // empty: the first person who can use this Mac
    var topics = ""
    var calendar = true
    var speaks: Bool?           // also as a voice message
    var since = Date()          // nothing before this is sent

    /// One that was missed, for example because the Mac was off, is due until it has been sent. Several missed ones count as one.
    func isDue(_ now: Date = Date()) -> Bool {
        guard on, let time = schedule.latest(before: now) else { return false }
        return time > since
    }
}

/// A web page someone asked the bot to keep an eye on. The last seen text is kept in its own file.
nonisolated struct Watch: Codable, Hashable, Identifiable, Sendable {
    var id = String(UUID().uuidString.prefix(6)).lowercased()
    var url: String
    var note: String
    var person: Person
    var checked = Date()
    var failures = 0
    static let hours = 3.0

    var file: URL { AppFiles.folder.appending(path: "Watches").appending(path: id + ".txt") }
    var summary: String { "[\(id)] \(url): \(note)" }

    func save(_ text: String) throws {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: file, options: .atomic)
    }

    /// Lines that are new or gone. Lines without letters (counters, dates in figures) don't count.
    static func changes(from old: String, to new: String) -> (added: [String], removed: [String]) {
        func lines(_ text: String) -> [String] {
            text.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { $0.contains(where: \.isLetter) }
        }
        let before = lines(old), after = lines(new)
        let was = Set(before), now = Set(after)
        return (after.filter { !was.contains($0) }, before.filter { !now.contains($0) })
    }
}

/// The Mac's calendars, once the user has allowed it.
enum CalendarReader {
    private static let store = EKEventStore()

    static var isAllowed: Bool { EKEventStore.authorizationStatus(for: .event) == .fullAccess }
    static var isRefused: Bool { [.denied, .restricted, .writeOnly].contains(EKEventStore.authorizationStatus(for: .event)) }

    static func ask() async -> Bool { (try? await store.requestFullAccessToEvents()) ?? false }

    static func events(from start: Date, days: Int) throws -> String {
        guard isAllowed else { throw AppError("Calendar access is off. It can be turned on in the app under Daily Briefing.") }
        guard let end = Calendar.current.date(byAdding: .day, value: days, to: start) else { return "" }
        let events = store.events(matching: store.predicateForEvents(withStart: start, end: end, calendars: nil))
            .sorted { $0.startDate < $1.startDate }.prefix(100)
        if events.isEmpty { return "No events." }
        return events.map { event in
            let day = event.startDate.formatted(.dateTime.weekday().day().month())
            let time = event.isAllDay ? "all day" : "\(event.startDate.formatted(date: .omitted, time: .shortened))–\(event.endDate.formatted(date: .omitted, time: .shortened))"
            return "\(day), \(time): \(event.title ?? "Untitled")" + (event.location.flatMap { $0.isEmpty ? nil : " (\($0))" } ?? "")
        }.joined(separator: "\n")
    }

    static func add(_ title: String, start: Date, end: Date, place: String) throws {
        guard isAllowed else { throw AppError("Calendar access is off. It can be turned on in the app under Daily Briefing.") }
        guard let calendar = store.defaultCalendarForNewEvents else { throw AppError("There's no calendar to add it to.") }
        let event = EKEvent(eventStore: store)
        event.title = title
        event.startDate = start
        event.endDate = end
        if !place.isEmpty { event.location = place }
        event.calendar = calendar
        try store.save(event, span: .thisEvent)
    }
}
