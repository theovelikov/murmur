import Foundation
import SwiftData

@Model
final class Dictation {
    var createdAt: Date
    var raw: String
    var polished: String?
    var seconds: Double

    init(raw: String, seconds: Double) {
        createdAt = .now
        self.raw = raw
        self.seconds = seconds
    }

    var text: String { polished ?? raw }
}

enum Preferences {
    static let autoStart = "autoStart"
    static let polish = "polish"
    static let vocabulary = "vocabulary"

    static func vocabularyTerms(_ text: String) -> [String] {
        text.split(whereSeparator: { $0 == "\n" || $0 == "," })
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }

    static let developerTerms: [String] = {
        guard let url = Bundle.main.url(forResource: "DeveloperTerms", withExtension: "txt"),
              let text = try? String(contentsOf: url, encoding: .utf8)
        else { return [] }
        return vocabularyTerms(text)
    }()

    static var personalTerms: [String] {
        vocabularyTerms(UserDefaults.standard.string(forKey: vocabulary) ?? "")
    }

    static var terms: [String] {
        var seen = Set<String>()
        return (developerTerms + personalTerms).filter { seen.insert($0.lowercased()).inserted }
    }

    static var polishEnabled: Bool {
        UserDefaults.standard.object(forKey: polish) as? Bool ?? true
    }
}
