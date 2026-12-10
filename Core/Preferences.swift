import Foundation

enum AppGroup {
    static let id = "group.com.theovelikov.murmur"

    static var container: URL {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: id) ?? .applicationSupportDirectory
    }
}

enum Preferences {
    enum SpeechBackend: String, CaseIterable, Identifiable {
        case parakeet
        case apple

        var id: String { rawValue }
        var label: String {
            switch self {
            case .parakeet: "Built-in (Recommended)"
            case .apple: "Apple Speech (Experimental)"
            }
        }
    }

    enum PolishMode: String, CaseIterable, Identifiable {
        case auto
        case onDevice
        case off

        var id: String { rawValue }
        var label: String {
            switch self {
            case .auto: "Automatic"
            case .onDevice: "On This iPhone Only"
            case .off: "Off"
            }
        }
    }

    nonisolated(unsafe) static let store = UserDefaults(suiteName: AppGroup.id) ?? .standard
    static let autoStart = "autoStart"
    static let drawerTestAudio = "drawerTestAudio"
    static let polish = "polish"
    static let polishModeKey = "polishMode"
    static let speechBackendKey = "speechBackend"
    static let saveDiagnosticAudioKey = "saveDiagnosticAudio"
    static let onlyMyVoiceKey = "onlyMyVoice"
    static let hasCompletedOnboardingKey = "hasCompletedOnboarding"
    static let vocabulary = "vocabulary"
    static let polishKeyRejectedKey = "polishKeyRejected"
    static let polishKeyRejectedMessage = "Claude rejected your API key. Paste a new one in Murmur settings."

    static var polishKeyRejected: Bool {
        get { store.bool(forKey: polishKeyRejectedKey) }
        set { store.set(newValue, forKey: polishKeyRejectedKey) }
    }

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

    static let brandTerms: [String] = {
        guard let url = Bundle.main.url(forResource: "BrandCasing", withExtension: "txt"),
              let text = try? String(contentsOf: url, encoding: .utf8)
        else { return [] }
        return text.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }()

    static var personalTerms: [String] {
        vocabularyTerms(Preferences.store.string(forKey: vocabulary) ?? "")
    }

    static var terms: [String] {
        var seen = Set<String>()
        return (developerTerms + personalTerms + LearnedWords.entries).filter { seen.insert($0.lowercased()).inserted }
    }

    static var polishEnabled: Bool {
        Preferences.store.object(forKey: polish) as? Bool ?? true
    }

    static var polishMode: PolishMode {
        if let raw = Preferences.store.string(forKey: polishModeKey), let mode = PolishMode(rawValue: raw) {
            return mode
        }
        return polishEnabled ? .auto : .off
    }

    static var speechBackend: SpeechBackend {
        if let raw = Preferences.store.string(forKey: speechBackendKey), let backend = SpeechBackend(rawValue: raw) {
            return backend
        }
        return .parakeet
    }

    static var onlyMyVoice: Bool {
        Preferences.store.object(forKey: onlyMyVoiceKey) as? Bool ?? true
    }

    static var saveDiagnosticAudio: Bool {
        Preferences.store.bool(forKey: saveDiagnosticAudioKey)
    }

    static var hasCompletedOnboarding: Bool {
        Preferences.store.bool(forKey: hasCompletedOnboardingKey)
    }
}
