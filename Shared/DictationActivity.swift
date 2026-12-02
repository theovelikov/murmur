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

struct ToggleDictationIntent: AudioRecordingIntent {
    static let title: LocalizedStringResource = "Dictate"
    static let description = IntentDescription("Start or stop dictation. When you stop, the text is on your clipboard.")
    static let supportedModes: IntentModes = .background

    func perform() async throws -> some IntentResult {
        await DictationRemote.toggle()
        return .result()
    }
}
