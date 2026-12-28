import Foundation

/// A search service for AIs that can't search by themselves. Claude has its own search and never uses this.
nonisolated enum SearchService: String, Codable, CaseIterable, Sendable {
    case none, tavily, brave
    var label: String {
        switch self {
        case .none: "Off"
        case .tavily: "Tavily"
        case .brave: "Brave Search"
        }
    }
    var keyName: String { "search-key \(rawValue)" }
    var website: URL? {
        switch self {
        case .none: nil
        case .tavily: URL(string: "https://app.tavily.com")
        case .brave: URL(string: "https://api-dashboard.search.brave.com")
        }
    }
}

nonisolated struct WebSearch: Sendable {
    let service: SearchService
    let key: String

    static let tool: JSONValue = .object([
        "name": .string("web_search"),
        "description": .string("Searches the web and gives you titles, links and short extracts. The words go to a search company, so never put private details in them."),
        "input_schema": .object(["type": .string("object"), "additionalProperties": .bool(false), "required": .array([.string("query")]),
                                 "properties": .object(["query": .object(["type": .string("string"), "description": .string("A few search words.")])])]),
    ])

    func find(_ query: String, news: Bool = false) async throws -> [Finding] {
        let query = String(MacTools.oneLine(query).trimmingCharacters(in: .whitespaces).prefix(380))
        guard !query.isEmpty else { throw AppError("query is missing.") }
        var request: URLRequest
        switch service {
        case .none: throw AppError("Web search is off.")
        case .tavily:
            request = URLRequest(url: AppFiles.searchAddress ?? URL(string: "https://api.tavily.com/search")!, timeoutInterval: 40)
            request.httpMethod = "POST"
            request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            var body: [String: JSONValue] = ["query": .string(query), "max_results": .int(6), "safe_search": .bool(true)]
            if news { body["topic"] = .string("news"); body["time_range"] = .string("day") }
            request.httpBody = try JSONEncoder().encode(JSONValue.object(body))
        case .brave:
            var parts = URLComponents(url: AppFiles.searchAddress ?? URL(string: "https://api.search.brave.com/res/v1/web/search")!, resolvingAgainstBaseURL: false)!
            parts.queryItems = [URLQueryItem(name: "q", value: query), URLQueryItem(name: "count", value: "6"), URLQueryItem(name: "text_decorations", value: "false"),
                                URLQueryItem(name: "country", value: "ALL")]
                + (news ? [URLQueryItem(name: "freshness", value: "pd")] : [])
            request = URLRequest(url: parts.url!, timeoutInterval: 40)
            request.setValue(key, forHTTPHeaderField: "X-Subscription-Token")
            request.setValue("application/json", forHTTPHeaderField: "Accept")
        }
        let (data, status) = try await SafeSession.data(for: request)
        switch status {
        case 200: break
        case 401, 403, 404, 422: throw AppError("\(service.label) didn't accept the key. Check it on the AI page.")
        case 429, 432, 433: throw AppError("The search limit at \(service.label) is used up for now.")
        default: throw AppError("\(service.label) reported a problem (HTTP \(status)).")
        }
        guard let reply = try? JSONDecoder().decode(JSONValue.self, from: data) else { throw AppError("The search results couldn't be read.") }
        return (reply["results"]?.array ?? reply["web"]?["results"]?.array ?? []).prefix(6).compactMap { item in
            guard let url = item["url"]?.string, LinkCheck.isPublic(url) != nil else { return nil }
            let date = item["published_date"]?.string ?? item["page_age"]?.string
            let words = String(MacTools.oneLine(item["content"]?.string ?? item["description"]?.string ?? "").prefix(500))
            return Finding(title: MacTools.oneLine(item["title"]?.string ?? url), url: url, summary: (date.map { "(\($0)) " } ?? "") + words, deadline: "")
        }
    }

    static func text(_ found: [Finding]) -> String {
        found.isEmpty ? "Nothing was found. Try other words." : found.map { "\($0.title)\n\($0.url)\n\($0.summary)" }.joined(separator: "\n\n")
    }
}
