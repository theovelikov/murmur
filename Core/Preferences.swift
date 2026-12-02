import Foundation

enum AppGroup {
    static let id = "group.com.theovelikov.murmur"

    static var container: URL {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: id) ?? .applicationSupportDirectory
    }

    static var models: URL {
        container.appending(path: "Models", directoryHint: .isDirectory)
    }
}

enum Preferences {
    nonisolated(unsafe) static let store = UserDefaults(suiteName: AppGroup.id) ?? .standard
    static let autoStart = "autoStart"
    static let drawerTestAudio = "drawerTestAudio"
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
        vocabularyTerms(Preferences.store.string(forKey: vocabulary) ?? "")
    }

    static var terms: [String] {
        var seen = Set<String>()
        return (developerTerms + personalTerms).filter { seen.insert($0.lowercased()).inserted }
    }

    static var polishEnabled: Bool {
        Preferences.store.object(forKey: polish) as? Bool ?? true
    }
}
