import AVFoundation
import Foundation
import Testing
@testable import Murmur

@MainActor
private final class FakeAudioSource: AudioSource {
    enum Mode {
        case immediate
        case fail(Error)
        case gated
    }

    var mode: Mode
    private(set) var startCalls = 0
    private(set) var stopCalls = 0
    private(set) var finishCalls = 0
    private var gate: CheckedContinuation<Void, Error>?
    private var onBuffer: BufferSink?

    init(mode: Mode = .immediate) {
        self.mode = mode
    }

    func start(format: AVAudioFormat, onBuffer: @escaping BufferSink, onLevel: @escaping LevelSink) async throws {
        startCalls += 1
        self.onBuffer = onBuffer
        switch mode {
        case .immediate:
            return
        case .fail(let error):
            throw error
        case .gated:
            try await withCheckedThrowingContinuation { continuation in
                gate = continuation
            }
        }
    }

    func releaseGate(throwing error: Error? = nil) {
        guard let gate else { return }
        self.gate = nil
        if let error {
            gate.resume(throwing: error)
        } else {
            gate.resume()
        }
    }

    func stop() {
        stopCalls += 1
        releaseGate(throwing: CancellationError())
    }

    func finish() async {
        finishCalls += 1
    }
}

@MainActor
@Suite(.serialized)
struct LifecycleTests {
    @Test func liveDictationStartStopCycleWithNoSpeechReturnsToIdleWithMessage() async {
        let source = FakeAudioSource()
        let dictation = LiveDictation(delivery: .asSpoken, refreshSamples: 8_000, engine: SpeechEngine()) { source }
        var startedTyping = 0
        dictation.startTyping = { startedTyping += 1 }

        await dictation.start()
        #expect(dictation.phase == .listening)
        #expect(dictation.isActive)
        #expect(startedTyping == 1)
        #expect(source.startCalls == 1)

        await dictation.stop()
        #expect(dictation.phase == .idle)
        #expect(!dictation.isActive)
        #expect(source.finishCalls == 1)
        #expect(dictation.errorMessage == "Didn't catch that. Tap to try again.")
    }

    @Test func liveDictationStopWhileStartingCancelsCleanlyAndStopsSource() async {
        let source = FakeAudioSource(mode: .gated)
        let dictation = LiveDictation(delivery: .asSpoken, refreshSamples: 8_000, engine: SpeechEngine()) { source }
        var cancelledTyping = 0
        dictation.cancelTyping = { cancelledTyping += 1 }

        let startTask = Task { await dictation.start() }
        while dictation.phase != .starting || source.startCalls == 0 {
            await Task.yield()
        }

        await dictation.stop()
        #expect(dictation.phase == .idle)
        #expect(dictation.errorMessage == "The mic wasn't ready yet. Tap to try again.")
        #expect(cancelledTyping == 1)
        #expect(source.stopCalls >= 1)

        source.releaseGate()
        await startTask.value
        #expect(dictation.phase == .idle)
    }

    @Test func liveDictationFailWhileListeningSurfacesErrorAndStops() async {
        let source = FakeAudioSource()
        let dictation = LiveDictation(delivery: .asSpoken, refreshSamples: 8_000, engine: SpeechEngine()) { source }

        await dictation.start()
        #expect(dictation.phase == .listening)

        await dictation.fail("The microphone stopped. Tap to talk again.")
        #expect(dictation.phase == .idle)
        #expect(dictation.errorMessage == "The microphone stopped. Tap to talk again.")
        #expect(source.finishCalls == 1)
    }

    @Test func liveDictationRecoversAfterSourceFailure() async {
        let failing = FakeAudioSource(mode: .fail(AudioSourceError.microphoneDenied))
        let working = FakeAudioSource()
        var sources: [FakeAudioSource] = [failing, working]
        let dictation = LiveDictation(delivery: .asSpoken, refreshSamples: 8_000, engine: SpeechEngine()) {
            sources.removeFirst()
        }

        await dictation.start()
        #expect(dictation.phase == .idle)
        #expect(dictation.errorMessage == AudioSourceError.microphoneDenied.errorDescription)

        await dictation.start()
        #expect(dictation.phase == .listening)
        #expect(dictation.errorMessage == nil)

        await dictation.stop()
        #expect(dictation.phase == .idle)
    }

    @Test func liveDictationSurvivesRapidAppSwitchStartStopCycles() async {
        var created: [FakeAudioSource] = []
        let dictation = LiveDictation(delivery: .asSpoken, refreshSamples: 8_000, engine: SpeechEngine()) {
            let source = FakeAudioSource()
            created.append(source)
            return source
        }

        for cycle in 0..<5 {
            await dictation.start()
            #expect(dictation.phase == .listening)
            if cycle.isMultiple(of: 2) {
                await dictation.stop()
            } else {
                dictation.cancel()
            }
            #expect(dictation.phase == .idle)
        }

        #expect(created.count == 5)
        for source in created {
            #expect(source.startCalls == 1)
            #expect(source.stopCalls + source.finishCalls >= 1)
        }
    }

    @Test func speechEngineCancelDuringInFlightStartStopsLateSourceAndRecovers() async throws {
        let engine = SpeechEngine()
        let gated = FakeAudioSource(mode: .gated)
        let startTask = Task {
            try await engine.startPhrases(source: gated, vocabulary: [], refreshSamples: 8_000) { _ in }
        }
        while gated.startCalls == 0 {
            await Task.yield()
        }

        engine.cancel()
        do {
            _ = try await startTask.value
            Issue.record("Expected CancellationError when SpeechEngine is cancelled mid-start")
        } catch is CancellationError {
            // Expected
        }
        #expect(gated.stopCalls >= 1)

        let next = FakeAudioSource()
        _ = try await engine.startPhrases(source: next, vocabulary: [], refreshSamples: 8_000) { _ in }
        await engine.finishLive()
        #expect(next.finishCalls == 1)
    }

    @Test func dictationControllerHandlesPermissionDeniedAndCancelWhileStarting() async {
        let controller = DictationController()
        controller.makeSource = { FakeAudioSource(mode: .fail(AudioSourceError.microphoneDenied)) }
        await controller.start()
        #expect(controller.phase == .idle)
        #expect(controller.needsMicrophoneAccess)

        let gated = FakeAudioSource(mode: .gated)
        controller.makeSource = { gated }
        let startTask = Task { await controller.start() }
        while controller.phase != .starting || gated.startCalls == 0 {
            await Task.yield()
        }
        await controller.cancel()
        await startTask.value
        #expect(controller.phase == .idle)
        #expect(!controller.needsMicrophoneAccess)
    }

    @Test func liveDictationResetOnControllerSwitchStartsCleanlyForNewController() async {
        let first = FakeAudioSource()
        let second = FakeAudioSource()
        var sources = [first, second]
        let dictation = LiveDictation(delivery: .asSpoken, refreshSamples: 8_000, engine: SpeechEngine()) {
            sources.removeFirst()
        }

        await dictation.start()
        #expect(dictation.phase == .listening)

        // Simulate VC2.viewWillAppear overtaking VC1 while VC1 is still listening
        dictation.cancel()
        await dictation.start()
        #expect(dictation.phase == .listening)
        #expect(first.stopCalls >= 1)
        #expect(second.startCalls == 1)

        await dictation.stop()
        #expect(dictation.phase == .idle)
    }

    @Test func appBundleIncludesPrivacyManifestAndDefaultsDiagnosticAudioOff() {
        #expect(Bundle.main.url(forResource: "PrivacyInfo", withExtension: "xcprivacy") != nil)
        #expect(Diagnostics.maxBytes <= 1_000_000)
        Preferences.store.removeObject(forKey: Preferences.saveDiagnosticAudioKey)
        #expect(!Preferences.saveDiagnosticAudio)
    }
}
