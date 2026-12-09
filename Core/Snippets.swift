import Foundation

struct Snippet: Codable, Identifiable, Hashable, Sendable {
    var id = UUID()
    var trigger: String
    var text: String
}

struct Snippets: Sendable {
    static let key = "snippets"

    private let rules: [(pattern: NSRegularExpression, text: String)]

    init(_ snippets: [Snippet]) {
        rules = snippets
            .sorted { $0.trigger.count > $1.trigger.count }
            .compactMap { snippet in
                let words = snippet.trigger.split(whereSeparator: { !$0.isLetter && !$0.isNumber })
                guard !words.isEmpty, !snippet.text.isEmpty else { return nil }
                let spoken = words.map { NSRegularExpression.escapedPattern(for: String($0)) }.joined(separator: "[\\s,.\\-]+")
                let pattern = "(?<![\\w])" + spoken + "(?![\\w])(?:[.!?]\\s*$)?"
                return (try? NSRegularExpression(pattern: pattern, options: .caseInsensitive)).map { ($0, snippet.text) }
            }
    }

    static var saved: [Snippet] {
        get {
            guard let data = Preferences.store.data(forKey: key) else { return [] }
            return (try? JSONDecoder().decode([Snippet].self, from: data)) ?? []
        }
        set {
            Preferences.store.set(try? JSONEncoder().encode(newValue), forKey: key)
        }
    }

    func apply(to text: String) -> String {
        rules.reduce(text) { text, rule in
            rule.pattern.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: NSRegularExpression.escapedTemplate(for: rule.text))
        }
    }
}
