import ActivityKit
import AppIntents

struct DictationActivity: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var phase: Phase
        var startedAt: Date
        var words = 0
    }

    enum Phase: String, Codable, Hashable {
        case listening
        case finishing
        case copied
        case polished
        case heardNothing
        case failed
    }
}

struct ToggleDictationIntent: AudioRecordingIntent, LiveActivityIntent {
    static let title: LocalizedStringResource = "Dictate"
    static let description = IntentDescription("Start dictating without leaving the app you're in. Run it again to stop; the text is on your clipboard.")
    static let supportedModes: IntentModes = [.background, .foreground(.dynamic)]
    @available(iOS 27.0, *)
    static let allowedExecutionTargets: IntentExecutionTargets = .main

    func perform() async throws -> some IntentResult {
        if await DictationRemote.needsForeground {
            try await continueInForeground(alwaysConfirm: false)
        }
        await DictationRemote.toggle()
        return .result()
    }
}
