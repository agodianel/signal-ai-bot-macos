import Foundation

/// A group where the bot answers when someone tags it. Everywhere else it stays silent.
nonisolated struct AnswerGroup: Codable, Hashable, Identifiable, Sendable {
    var id: String              // Signal's group ID
    var name: String
    var dailyLimit = 30
    var day = ""                // the day `used` counts for
    var used = 0
    /// Also use the one message someone replies to. Optional, so older settings still load.
    var readsReplies: Bool?
}

/// A message in a group that tagged the bot. For the group's privacy this and its files are all the bot
/// reads: not earlier messages, not even its own past answers. The message it replies to is added only
/// in groups where the owner turned that on.
nonisolated struct GroupQuestion: Codable, Sendable {
    let groupID: String
    let author: Person
    let text: String            // without the tag itself
    let original: String        // as written, for quoting it back
    let timestamp: Int64        // milliseconds, Signal's ID for the message
    var files: [SharedFile] = []
    var quoted: String?
    var tries = 0

    /// Returns nil unless the bot itself was tagged, by Signal mention or by typing @name.
    init?(message: JSONValue, author: Person, bot: Person, typedName: String) {
        guard let group = message["groupInfo"]?["groupId"]?.string, let body = message["message"]?.string,
              case .int(let timestamp)? = message["timestamp"] else { return nil }

        // Mentions replace part of the text; positions count UTF-16 units. Work backwards so they stay valid.
        let mentions = (message["mentions"]?.array ?? []).compactMap { item -> (range: NSRange, person: Person)? in
            guard case .int(let start)? = item["start"], case .int(let length)? = item["length"] else { return nil }
            return (NSRange(location: Int(start), length: Int(length)),
                    Person(name: item["name"]?.string ?? "", number: item["number"]?.string, aci: item["uuid"]?.string))
        }.sorted { $0.range.location > $1.range.location }

        let question = NSMutableString(string: body), shown = NSMutableString(string: body)
        var tagged = false
        for mention in mentions where mention.range.location >= 0 && NSMaxRange(mention.range) <= question.length {
            let isBot = mention.person.isSame(as: bot)
            tagged = tagged || isBot
            question.replaceCharacters(in: mention.range, with: isBot ? "" : "@\(mention.person.title)")
            shown.replaceCharacters(in: mention.range, with: isBot ? "@\(typedName.isEmpty ? "bot" : typedName)" : "@\(mention.person.title)")
        }
        let name = typedName.trimmingCharacters(in: CharacterSet(charactersIn: "@ "))
        if !name.isEmpty {
            let pattern = "(?<![\\w@.])@" + NSRegularExpression.escapedPattern(for: name) + "(?![\\w-])"
            let hits = question.replaceOccurrences(of: pattern, with: "", options: [.regularExpression, .caseInsensitive],
                                                   range: NSRange(location: 0, length: question.length))
            tagged = tagged || hits > 0
        }
        guard tagged else { return nil }

        groupID = group
        self.author = author
        self.timestamp = timestamp
        text = (question as String).trimmingCharacters(in: .whitespacesAndNewlines)
        original = shown as String
    }

    /// Questions asked while the Mac was off are answered when it's back, up to a week later.
    var isRecent: Bool { Date().timeIntervalSince1970 - Double(timestamp) / 1000 < 7 * 86_400 }

    func isSame(as other: GroupQuestion) -> Bool { timestamp == other.timestamp && author.isSame(as: other.author) }
}

nonisolated struct GroupAnswer: Sendable {
    var text: String
    var sources: [Finding] = []
    var files: [SharedFile] = []
    var checked = false         // the sources were really opened or found, so the Mac needn't visit them
    var byVoice = false         // the person asked to hear it
    var links: String { sources.isEmpty ? "" : "Sources:\n" + sources.map(\.url).joined(separator: "\n") }
    var message: String {
        sources.isEmpty ? text : text + "\n\nSources:\n" + sources.map(\.url).joined(separator: "\n")
    }
}
