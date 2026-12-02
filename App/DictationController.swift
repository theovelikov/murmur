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
    @ObservationIgnored private var updates: Task<Void, Never>?
    @ObservationIgnored private var startedAt = Date.now
    @ObservationIgnored private var stopRequested = false

    var isRecording: Bool { phase == .starting || phase == .listening }
    var modelState: SpeechEngine.ModelState { engine.state }

    func warmUp() {
        Task { await SpeechEngine.prefetch(.tdtCtc110m) }
        engine.warmUp(vocabulary: Preferences.terms)
    }

    func toggle() async {
        if isRecording {
            await stop()
        } else {
            await start()
        }
    }

    func toggleFromShortcut() async {
        if isRecording, Date.now.timeIntervalSince(startedAt) < 1.5 { return }
        await toggle()
    }

    func start() async {
        guard !isRecording, phase != .finishing else { return }
        phase = .starting
        stopRequested = false
        liveText = ""
        errorMessage = nil
        current = nil
        startedAt = .now
        do {
            if AVAudioApplication.shared.recordPermission == .undetermined {
                _ = await AVAudioApplication.requestRecordPermission()
            }
            let stream = try await MicRelease.start(releasing: .drawer, while: { phase == .starting }) {
                try engine.start(source: makeSource(), vocabulary: Preferences.terms) { [weak self] level in
                    Task { @MainActor in self?.level = level }
                }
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
        let raw: String
        do {
            raw = try await engine.stop()
        } catch {
            fail(error)
            return
        }
        updates?.cancel()
        level = 0
        liveText = raw
        guard !raw.isEmpty else {
            phase = .idle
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
            }
            if polishing === dictation { polishing = nil }
        }
    }

    func cancel() async {
        guard isRecording else { return }
        updates?.cancel()
        engine.cancel()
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
    }

    private func fail(_ error: Error) {
        let message = error.localizedDescription
        errorMessage = message
        phase = .idle
        level = 0
        updates?.cancel()
    }
}

enum LiveActivity {
    static func endLeftovers() {
        Task {
            for activity in Activity<DictationActivity>.activities {
                await activity.end(nil, dismissalPolicy: .immediate)
            }
        }
    }
}

enum DictationRemote {
    @MainActor
    static func toggle() async {
        await DictationController.shared.toggleFromShortcut()
    }
}
