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

    func start(automatic: Bool = false) async {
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
        do {
            if AVAudioApplication.shared.recordPermission == .undetermined {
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

        let mode = Preferences.polishMode
        if mode != .off {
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
        }
    }

    func cancel() async {
        guard isRecording else { return }
        updates?.cancel()
        updates = nil
        engine.cancel()
        level = 0
        liveText = ""
        phase = .idle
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
