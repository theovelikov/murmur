import ActivityKit
import AppIntents

struct DictationActivity: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var phase: Phase
        var text: String
    }

    enum Phase: String, Codable, Hashable {
        case listening
        case copied
        case polished
        case failed
    }
}

struct ToggleDictationIntent: AppIntent {
    static let title: LocalizedStringResource = "Dictate"
    static let description = IntentDescription("Opens Murmur listening. Run it again to stop; the text is on your clipboard.")
    static let supportedModes: IntentModes = .foreground(.immediate)
    static let allowedExecutionTargets: IntentExecutionTargets = .main

    func perform() async throws -> some IntentResult {
        await DictationRemote.toggle()
        return .result()
    }
}
