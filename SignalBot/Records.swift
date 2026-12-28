import Foundation

/// Something a person asked the bot to remember.
nonisolated struct SavedNote: Codable, Hashable, Identifiable, Sendable {
    var id = RecordID.new("n")
    var text: String
    var date = Date()
    var person: Person
    var summary: String { "[\(id)] \(RecordID.day(date)): \(text)" }
}

nonisolated enum RecordID {
    static func new(_ kind: String) -> String { kind + "-" + UUID().uuidString.prefix(5).lowercased() }
    static func day(_ date: Date) -> String { date.formatted(.dateTime.day().month(.abbreviated).year()) }
}

/// An application for a call: where it stands and what is still missing.
nonisolated struct CallApplication: Codable, Hashable, Identifiable, Sendable {
    enum Status: String, Codable, CaseIterable, Sendable {
        case idea, preparing, submitted, won, rejected, dropped
        var isOpen: Bool { self == .idea || self == .preparing }
        var label: String { rawValue.capitalized }
    }
    static let notice = [14, 7, 3, 1, 0]
    static let quietDays = 7

    var id = RecordID.new("a")
    var call: String
    var url = ""
    var deadline = "" { didSet { if deadline != oldValue { skipPassed() } } }      // 2027-03-14
    var status = Status.idea
    var missing = ""
    var next = ""
    var updated = Date()
    var nudged: Date?
    var reminded: [Int] = []
    var person: Person

    var daysLeft: Int? { Deadline(title: "", url: "", day: deadline).daysLeft() }

    /// Notices that were already due when the date became known aren't sent.
    private mutating func skipPassed() { reminded = daysLeft.map { left in Self.notice.filter { left <= $0 } + (left < 0 ? [-1] : []) } ?? [] }

    /// Why to write about it now, or nil.
    func reason(_ now: Date = Date()) -> String? {
        guard status.isOpen else { return nil }
        if let left = daysLeft {
            if left < 0 { return reminded.contains(-1) ? nil : "The deadline has passed. Did you submit it?" }
            if Self.notice.contains(where: { left <= $0 && !reminded.contains($0) }) {
                return left == 0 ? "Closes today." : left == 1 ? "Closes tomorrow." : "Closes in \(left) days."
            }
        }
        let quiet = Double(Self.quietDays) * 86_400
        guard now.timeIntervalSince(updated) > quiet, now.timeIntervalSince(nudged ?? .distantPast) > quiet else { return nil }
        return "Nothing has changed since \(RecordID.day(updated))."
    }

    mutating func wasNudged(_ now: Date = Date()) {
        nudged = now
        guard let left = daysLeft else { return }
        reminded = Array(Set(reminded + Self.notice.filter { left <= $0 } + (left < 0 ? [-1] : [])))
    }

    var details: String {
        [deadline.isEmpty ? nil : "Deadline: \(deadline)" + (daysLeft.map { $0 >= 0 ? " (\($0) days left)" : " (passed)" } ?? ""),
         missing.isEmpty ? nil : "Missing: \(missing)", next.isEmpty ? nil : "Next: \(next)"].compactMap { $0 }.joined(separator: "\n")
    }
    var summary: String { "[\(id)] \(call), \(status.rawValue)\n" + [details, url, "Updated \(RecordID.day(updated))"].filter { !$0.isEmpty }.joined(separator: "\n") }
}

/// Someone the user keeps in touch with, what was said, and when to write again.
nonisolated struct Contact: Codable, Hashable, Identifiable, Sendable {
    struct Entry: Codable, Hashable, Sendable { var date = Date(); var text: String }
    var id = RecordID.new("c")
    var name: String
    var entries: [Entry] = []
    var next: Date?
    var person: Person

    var latest: String? { entries.last.map { "\(RecordID.day($0.date)): \($0.text)" } }
    var summary: String {
        (["[\(id)] \(name)" + (next.map { ", follow up \($0.formatted(date: .abbreviated, time: .shortened))" } ?? "")]
            + entries.suffix(5).map { "\(RecordID.day($0.date)): \($0.text)" }).joined(separator: "\n")
    }
}

// MARK: The assistant's functions

/// Each person has their own records and never sees anyone else's.
extension AppModel {
    private func text(_ value: JSONValue?, _ limit: Int) -> String {
        String((value?.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines).prefix(limit))
    }

    /// Nil when it isn't one of these functions.
    func records(_ name: String, _ input: JSONValue, for person: Person) throws -> String? {
        switch name {
        case "save_note":
            let words = text(input["text"], 1500)
            guard !words.isEmpty else { throw AppError("text is missing.") }
            guard settings.notes.filter({ $0.person.isSame(as: person) }).count < 200 else { throw AppError("There are already 200 notes. Delete some first.") }
            let note = SavedNote(text: words, person: person)
            settings.notes.append(note)
            return "Saved. \(note.summary)"
        case "find_notes":
            let mine = settings.notes.filter { $0.person.isSame(as: person) }
            let words = text(input["words"], 200).lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init).filter { $0.count > 2 }
            let ranked = mine.map { note in (note, words.filter { note.text.localizedCaseInsensitiveContains($0) }.count) }.sorted { ($0.1, $0.0.date) > ($1.1, $1.0.date) }
            let found = words.isEmpty ? ranked : ranked.filter { $0.1 > 0 }
            if found.isEmpty { return mine.isEmpty ? "No notes yet." : "No note has those words. There are \(mine.count) notes; leave words empty to see the newest." }
            return limited(found.map(\.0.summary))
        case "save_contact":
            let id = text(input["id"], 20), who = MacTools.oneLine(text(input["name"], 100)), about = text(input["about"], 1000), when = text(input["follow_up"], 40).lowercased()
            let index = settings.contacts.firstIndex { $0.person.isSame(as: person) && (id.isEmpty ? $0.name.caseInsensitiveCompare(who) == .orderedSame : $0.id == id) }
            guard id.isEmpty || index != nil else { throw AppError("No contact has that ID.") }
            guard index != nil || !who.isEmpty else { throw AppError("name is missing.") }
            guard index != nil || settings.contacts.filter({ $0.person.isSame(as: person) }).count < 200 else { throw AppError("There are already 200 contacts. Delete some first.") }
            var contact = index.map { settings.contacts[$0] } ?? Contact(name: who, person: person)
            if !who.isEmpty, who.caseInsensitiveCompare(contact.name) != .orderedSame { contact.name = who }
            if !about.isEmpty { contact.entries = (contact.entries + [Contact.Entry(text: about)]).suffix(30) }
            if when == "none" { contact.next = nil } else if !when.isEmpty {
                guard let date = Assistant.date(when.count == 10 ? when + "T09:00" : when.uppercased()) else { throw AppError("Give follow_up as 2027-01-31T09:00, none, or empty.") }
                guard date > Date() else { throw AppError("That time has passed. It is now \(Date().formatted(date: .abbreviated, time: .shortened)).") }
                contact.next = date
            }
            if let index { settings.contacts[index] = contact } else { settings.contacts.append(contact) }
            return "Saved. \(contact.summary)"
        case "list_contacts":
            let mine = settings.contacts.filter { $0.person.isSame(as: person) }.sorted { ($0.next ?? .distantFuture) < ($1.next ?? .distantFuture) }
            return mine.isEmpty ? "No contacts yet." : limited(mine.map(\.summary))
        case "save_application":
            let id = text(input["id"], 20), call = MacTools.oneLine(text(input["call"], 200)), url = text(input["url"], 1000), day = text(input["deadline"], 10)
            guard day.isEmpty || Deadline.date(day) != nil else { throw AppError("Give deadline as 2027-03-14, or empty.") }
            guard url.isEmpty || LinkCheck.isPublic(url) != nil else { throw AppError("url must be a public web address, or empty.") }
            let index = settings.applications.firstIndex { item in
                item.person.isSame(as: person) && (id.isEmpty ? item.call.caseInsensitiveCompare(call) == .orderedSame || (!url.isEmpty && Finding.key(item.url) == Finding.key(url)) : item.id == id)
            }
            guard id.isEmpty || index != nil else { throw AppError("No application has that ID.") }
            guard index != nil || !call.isEmpty else { throw AppError("call is missing.") }
            guard index != nil || settings.applications.filter({ $0.person.isSame(as: person) }).count < 100 else { throw AppError("There are already 100 applications. Delete some first.") }
            var item = index.map { settings.applications[$0] } ?? CallApplication(call: call, person: person)
            if !call.isEmpty { item.call = call }
            if !url.isEmpty { item.url = url }
            if !day.isEmpty { item.deadline = day }
            if let status = input["status"]?.string.flatMap(CallApplication.Status.init) { item.status = status }
            let missing = text(input["missing"], 600), next = text(input["next_step"], 300)
            if !missing.isEmpty { item.missing = missing.lowercased() == "none" ? "" : missing }
            if !next.isEmpty { item.next = next.lowercased() == "none" ? "" : next }
            item.updated = Date()
            if let index { settings.applications[index] = item } else { settings.applications.append(item) }
            return "Saved. \(item.summary)"
        case "list_applications":
            let mine = settings.applications.filter { $0.person.isSame(as: person) }
                .sorted { ($0.status.isOpen ? 0 : 1, $0.deadline.isEmpty ? "9" : $0.deadline) < ($1.status.isOpen ? 0 : 1, $1.deadline.isEmpty ? "9" : $1.deadline) }
            return mine.isEmpty ? "No applications yet." : limited(mine.map(\.summary))
        case "delete_record":
            let id = text(input["id"], 20)
            let before = settings.notes.count + settings.contacts.count + settings.applications.count
            settings.notes.removeAll { $0.id == id && $0.person.isSame(as: person) }
            settings.contacts.removeAll { $0.id == id && $0.person.isSame(as: person) }
            settings.applications.removeAll { $0.id == id && $0.person.isSame(as: person) }
            guard settings.notes.count + settings.contacts.count + settings.applications.count < before else { throw AppError("Nothing has that ID.") }
            return "Deleted."
        default: return nil
        }
    }

    /// Kept short enough for a small local model.
    private func limited(_ items: [String]) -> String {
        var shown: [String] = [], length = 0
        for item in items {
            length += item.count
            if length > 7000, !shown.isEmpty { return (shown + ["(\(items.count - shown.count) more not shown)"]).joined(separator: "\n\n") }
            shown.append(item)
        }
        return shown.joined(separator: "\n\n")
    }

    // MARK: Messages it sends by itself

    /// Follow-ups at their time; applications from 9 in the morning.
    func sendNudges() async {
        guard state == .on, settings.assistantOn else { return }
        for contact in settings.contacts where contact.next.map({ $0 <= Date() }) == true && isAllowed(contact.person) {
            let words = "Time to follow up with \(contact.name)." + (contact.latest.map { "\n\nLast note, \($0)" } ?? "") + "\n\nTell me how it went, or when to remind you again."
            guard (try? await send(words, to: contact.person)) != nil else { return }
            noteSent(words, to: contact.person)
            if let index = settings.contacts.firstIndex(where: { $0.id == contact.id && $0.next == contact.next }) { settings.contacts[index].next = nil }
        }
        guard Calendar.current.component(.hour, from: Date()) >= 9 || AppFiles.testHome != nil else { return }
        let due = settings.applications.filter { $0.reason() != nil && isAllowed($0.person) }
        for person in Set(due.map(\.person.id)) {
            let mine = due.filter { $0.person.id == person }.sorted { ($0.deadline.isEmpty ? "9" : $0.deadline) < ($1.deadline.isEmpty ? "9" : $1.deadline) }
            guard let receiver = mine.first?.person else { continue }
            let words = "Your applications\n\n" + mine.map { item in
                ([item.call, item.reason() ?? ""] + [item.missing.isEmpty ? nil : "Missing: \(item.missing)", item.next.isEmpty ? nil : "Next: \(item.next)", item.url.isEmpty ? nil : item.url].compactMap { $0 }).joined(separator: "\n")
            }.joined(separator: "\n\n") + "\n\nTell me what has changed and I'll update it."
            guard (try? await send(words, to: receiver)) != nil else { return }
            noteSent(words, to: receiver)
            for item in mine { if let index = settings.applications.firstIndex(where: { $0.id == item.id }) { settings.applications[index].wasNudged() } }
        }
    }

    private func isAllowed(_ person: Person) -> Bool { settings.allowedPeople.contains { $0.isSame(as: person) } }
}
