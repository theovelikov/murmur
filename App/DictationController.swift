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
    private(set) var startedAt = Date.now
    private(set) var polishFailed = false
    private(set) var polishedCopied = false
    private(set) var heardNothing = false
    private(set) var needsMicrophoneAccess = false
    private(set) var fromFile = false

    @ObservationIgnored var container: ModelContainer?
    @ObservationIgnored var makeSource: () -> AudioSource = { MicrophoneSource() }
    @ObservationIgnored private let engine = SpeechEngine()
    @ObservationIgnored private let polisher = Polisher()
    @ObservationIgnored private var updates: Task<Void, Never>?
    @ObservationIgnored private var stopRequested = false
    @ObservationIgnored private var typer = PhraseTyper()
    @ObservationIgnored private var buffer = TranscriptBuffer()
    @ObservationIgnored private var shortcutMayEcho = false

    var isRecording: Bool { phase == .starting || phase == .listening }
    var modelState: SpeechEngine.ModelState { engine.state }
    var hasPolishKey: Bool { !(Keychain.apiKey ?? "").isEmpty }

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

    func toggleFromShortcut() async {
        if isRecording, shortcutMayEcho, Date.now.timeIntervalSince(startedAt) < 1.5 {
            shortcutMayEcho = false
            return
        }
        await toggle()
    }

    func transcribe(_ url: URL) async {
        await start(source: {
            FileSource(url: url, pace: .milliseconds(8)) { @MainActor in
                await DictationController.shared.stop()
            }
        })
    }

    func start(automatic: Bool = false, source: (() -> AudioSource)? = nil) async {
        guard !isRecording, phase != .finishing else { return }
        shortcutMayEcho = automatic
        phase = .starting
        polishFailed = false
        polishedCopied = false
        heardNothing = false
        needsMicrophoneAccess = false
        stopRequested = false
        typer = PhraseTyper()
        buffer = TranscriptBuffer()
        typer.startRecording()
        liveText = ""
        errorMessage = nil
        current = nil
        startedAt = .now
        fromFile = source != nil
        if source == nil { LiveActivity.begin(at: startedAt) }
        let makeSource = source ?? makeSource
        do {
            if source == nil, AVAudioApplication.shared.recordPermission == .undetermined {
                _ = await AVAudioApplication.requestRecordPermission()
            }
            let passes = try await MicRelease.start(releasing: .drawer, while: { phase == .starting }) {
                try await engine.startPhrases(source: makeSource(), vocabulary: Preferences.terms, refreshSamples: 12_000) { [weak self] level in
                    Task { @MainActor in self?.level = level }
                }
            }
            phase = .listening
            Diagnostics.log("listening \(Int(Date.now.timeIntervalSince(startedAt) * 1000)) ms after start")
            updates = Task { [weak self] in
                for await pass in passes {
                    self?.show(pass)
                }
            }
            if stopRequested { await stop() }
        } catch is CancellationError {
            LiveActivity.dismiss()
            return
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
        level = 0
        LiveActivity.update(.finishing)
        let stoppedAt = ContinuousClock.now
        let seconds = Date.now.timeIntervalSince(startedAt)
        await engine.finishLive()
        await updates?.value
        updates = nil
        let raw = buffer.textBefore.trimmingCharacters(in: .whitespacesAndNewlines)
        liveText = raw
        guard !raw.isEmpty else {
            heardNothing = true
            phase = .idle
            LiveActivity.finish(.heardNothing)
            return
        }
        UIPasteboard.general.string = raw
        let pasteboardChange = UIPasteboard.general.changeCount
        let latency = ContinuousClock.now - stoppedAt
        copyLatency = latency
        Diagnostics.log("copied \(Int(seconds)) s of speech \(Int(latency / .milliseconds(1))) ms after stop")
        let dictation = Dictation(raw: raw, seconds: seconds)
        container?.mainContext.insert(dictation)
        try? container?.mainContext.save()
        current = dictation
        phase = .done
        let words = Cleanup.words(raw).count

        let mode = Preferences.polishMode
        guard mode != .off else {
            LiveActivity.finish(.copied, words: words)
            return
        }
        LiveActivity.update(.copied, words: words)
        polishing = dictation
        let result = await polisher.clean(raw, vocabulary: Preferences.terms, apiKey: Keychain.apiKey, mode: mode, timeout: 10)
        if let result, result.text != raw {
            dictation.polished = result.text
            try? container?.mainContext.save()
            if UIPasteboard.general.changeCount == pasteboardChange {
                UIPasteboard.general.string = result.text
                if current === dictation { polishedCopied = true }
            }
        }
        if current === dictation { polishFailed = result == nil && mode == .auto && hasPolishKey }
        if polishing === dictation { polishing = nil }
        LiveActivity.finish(dictation.polished == nil ? .copied : .polished, words: words)
    }

    func cancel() async {
        guard isRecording else { return }
        updates?.cancel()
        updates = nil
        engine.cancel()
        level = 0
        liveText = ""
        phase = .idle
        LiveActivity.dismiss()
    }

    func forget(_ dictation: Dictation) {
        if current === dictation { current = nil }
        if polishing === dictation { polishing = nil }
    }

    func copy(_ dictation: Dictation, original: Bool) {
        UIPasteboard.general.string = original ? dictation.raw : dictation.text
        if dictation === current { polishedCopied = !original && dictation.polished != nil }
    }

    private func show(_ pass: SpeechEngine.Pass) {
        let text = pass.text.trimmingCharacters(in: .whitespaces)
        typer.show(text, final: pass.final, in: buffer)
        liveText = buffer.textBefore
    }

    private func fail(_ error: Error) {
        needsMicrophoneAccess = (error as? AudioSourceError) == .microphoneDenied
        errorMessage = needsMicrophoneAccess ? "Murmur needs microphone access. Tap to open Settings." : error.localizedDescription
        phase = .idle
        level = 0
        updates?.cancel()
        LiveActivity.finish(.failed)
    }
}

@MainActor
private final class TranscriptBuffer: TypingTarget {
    var textBefore = ""
    let selection = ""

    func type(_ text: String) {
        textBefore += text
    }

    func deleteBackward() {
        guard !textBefore.isEmpty else { return }
        textBefore.removeLast()
    }
}

@MainActor
enum LiveActivity {
    private static var activity: Activity<DictationActivity>?

    static func endLeftovers() {
        Task {
            for activity in Activity<DictationActivity>.activities {
                await activity.end(nil, dismissalPolicy: .immediate)
            }
        }
    }

    static func begin(at start: Date) {
        dismiss()
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        do {
            activity = try Activity.request(attributes: DictationActivity(), content: content(.listening, startedAt: start))
        } catch {
            Diagnostics.log("live activity failed: \(Diagnostics.describe(error))")
        }
    }

    static func update(_ phase: DictationActivity.Phase, words: Int = 0) {
        guard let activity else { return }
        let next = content(phase, startedAt: activity.content.state.startedAt, words: words)
        let id = activity.id
        Task.detached { await Self.find(id)?.update(next) }
    }

    static func finish(_ phase: DictationActivity.Phase, words: Int = 0) {
        guard let activity else { return }
        self.activity = nil
        let last = content(phase, startedAt: activity.content.state.startedAt, words: words)
        let id = activity.id
        Task.detached { await Self.find(id)?.end(last, dismissalPolicy: .after(.now + 4)) }
    }

    static func dismiss() {
        guard let activity else { return }
        self.activity = nil
        let id = activity.id
        Task.detached { await Self.find(id)?.end(nil, dismissalPolicy: .immediate) }
    }

    private nonisolated static func find(_ id: String) -> Activity<DictationActivity>? {
        Activity<DictationActivity>.activities.first { $0.id == id }
    }

    private static func content(_ phase: DictationActivity.Phase, startedAt: Date, words: Int = 0) -> ActivityContent<DictationActivity.ContentState> {
        ActivityContent(state: .init(phase: phase, startedAt: startedAt, words: words), staleDate: nil)
    }
}

enum DictationRemote {
    @MainActor
    static var needsForeground: Bool {
        AVAudioApplication.shared.recordPermission != .granted && !DictationController.shared.isRecording
    }

    @MainActor
    static func toggle() async {
        await DictationController.shared.toggleFromShortcut()
    }
}
