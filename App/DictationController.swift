import ActivityKit
import AVFoundation
import Observation
import SwiftData
import UIKit

@MainActor
@Observable
final class DictationController {
    static let shared = DictationController()

    enum Phase: Equatable {
        case idle
        case starting
        case listening
        case finishing
        case done
    }

    private(set) var phase: Phase = .idle
    private(set) var liveText = ""
    private(set) var level: Float = 0
    private(set) var current: Dictation?
    private(set) var polishing: Dictation?
    private(set) var errorMessage: String?
    private(set) var copyLatency: Duration?

    @ObservationIgnored var container: ModelContainer?
    @ObservationIgnored var makeSource: () -> AudioSource = { MicrophoneSource() }
    @ObservationIgnored private let engine = SpeechEngine()
    @ObservationIgnored private let polisher = Polisher()
    @ObservationIgnored private var activity: String?
    @ObservationIgnored private var updates: Task<Void, Never>?
    @ObservationIgnored private var startedAt = Date.now
    @ObservationIgnored private var stopRequested = false
    @ObservationIgnored private var lastActivityText = Date.distantPast

    var isRecording: Bool { phase == .starting || phase == .listening }
    var modelState: SpeechEngine.ModelState { engine.state }

    func warmUp() {
        engine.warmUp(vocabulary: Preferences.terms)
    }

    func toggle() async {
        if isRecording {
            await stop()
        } else {
            await start()
        }
    }

    func start() async {
        guard !isRecording, phase != .finishing else { return }
        phase = .starting
        stopRequested = false
        liveText = ""
        errorMessage = nil
        current = nil
        startedAt = .now
        activity = LiveActivity.start()
        do {
            let source = makeSource()
            if source is MicrophoneSource, AVAudioApplication.shared.recordPermission == .undetermined {
                _ = await AVAudioApplication.requestRecordPermission()
            }
            let stream = try engine.start(source: source, vocabulary: Preferences.terms) { [weak self] level in
                Task { @MainActor in self?.level = level }
            }
            phase = .listening
            updates = Task { [weak self] in
                for await update in stream {
                    self?.show(update)
                }
            }
            if stopRequested { await stop() }
        } catch {
            fail(error)
        }
    }

    func stop() async {
        guard isRecording else { return }
        guard phase == .listening else {
            stopRequested = true
            return
        }
        phase = .finishing
        let stoppedAt = ContinuousClock.now
        let seconds = Date.now.timeIntervalSince(startedAt)
        let activity = activity
        self.activity = nil
        let raw: String
        do {
            raw = try await engine.stop()
        } catch {
            fail(error, activity: activity)
            return
        }
        updates?.cancel()
        level = 0
        liveText = raw
        guard !raw.isEmpty else {
            phase = .idle
            await LiveActivity.end(activity)
            return
        }
        UIPasteboard.general.string = raw
        var pasteboardChange = UIPasteboard.general.changeCount
        copyLatency = ContinuousClock.now - stoppedAt
        let dictation = Dictation(raw: raw, seconds: seconds)
        container?.mainContext.insert(dictation)
        try? container?.mainContext.save()
        current = dictation
        phase = .done
        await LiveActivity.update(activity, .copied, raw)

        if Preferences.polishEnabled, let apiKey = Keychain.apiKey {
            polishing = dictation
            if let polished = await polisher.polish(raw, vocabulary: Preferences.terms, apiKey: apiKey),
               polished != raw {
                dictation.polished = polished
                try? container?.mainContext.save()
                if UIPasteboard.general.changeCount == pasteboardChange {
                    UIPasteboard.general.string = polished
                    pasteboardChange = UIPasteboard.general.changeCount
                }
                await LiveActivity.update(activity, .polished, polished)
            }
            if polishing === dictation { polishing = nil }
        }
        await LiveActivity.end(activity, after: 4)
    }

    func cancel() async {
        guard isRecording else { return }
        updates?.cancel()
        engine.cancel()
        await LiveActivity.end(activity)
        activity = nil
        level = 0
        liveText = ""
        phase = .idle
    }

    func copy(_ dictation: Dictation) {
        UIPasteboard.general.string = dictation.text
    }

    private func show(_ preview: String) {
        guard phase == .listening else { return }
        liveText = preview
        guard let activity, Date.now.timeIntervalSince(lastActivityText) > 1 else { return }
        lastActivityText = .now
        let tail = String(liveText.suffix(90))
        Task { await LiveActivity.update(activity, .listening, tail) }
    }

    private func fail(_ error: Error, activity: String? = nil) {
        let message = error.localizedDescription
        errorMessage = message
        phase = .idle
        level = 0
        updates?.cancel()
        let activity = activity ?? self.activity
        self.activity = nil
        Task {
            await LiveActivity.update(activity, .failed, message)
            await LiveActivity.end(activity, after: 4)
        }
    }
}

enum LiveActivity {
    static func start() -> String? {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return nil }
        let activity = try? Activity.request(
            attributes: DictationActivity(),
            content: .init(state: .init(phase: .listening, text: ""), staleDate: nil)
        )
        return activity?.id
    }

    static func update(_ id: String?, _ phase: DictationActivity.Phase, _ text: String) async {
        await find(id)?.update(.init(state: .init(phase: phase, text: text), staleDate: nil))
    }

    static func end(_ id: String?, after seconds: Double = 0) async {
        await find(id)?.end(nil, dismissalPolicy: seconds > 0 ? .after(.now + seconds) : .immediate)
    }

    private static func find(_ id: String?) -> Activity<DictationActivity>? {
        Activity<DictationActivity>.activities.first { $0.id == id }
    }
}

enum DictationRemote {
    @MainActor
    static func toggle() async {
        await DictationController.shared.toggle()
    }
}
