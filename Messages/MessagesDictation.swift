import AVFoundation
import Observation

@MainActor
@Observable
final class MessagesDictation {
    enum Phase {
        case idle
        case listening
        case finishing
    }

    private(set) var phase: Phase = .idle
    private(set) var level: Float = 0
    private(set) var errorMessage: String?

    @ObservationIgnored var insert: (String) -> Void = { _ in }
    @ObservationIgnored private let engine = SpeechEngine()
    @ObservationIgnored private var writer: Task<Void, Never>?

    var modelState: SpeechEngine.ModelState { engine.state }

    func warmUp() {
        engine.warmUp(vocabulary: Preferences.terms)
    }

    func toggle() async {
        if phase == .listening {
            await stop()
        } else {
            await start()
        }
    }

    func start() async {
        guard phase == .idle else { return }
        errorMessage = nil
        if AVAudioApplication.shared.recordPermission == .undetermined {
            _ = await AVAudioApplication.requestRecordPermission()
        }
        let chunks: AsyncStream<String>
        do {
            chunks = try listen()
        } catch {
            MicRelease.request()
            try? await Task.sleep(for: .milliseconds(500))
            do {
                chunks = try listen()
            } catch {
                errorMessage = "Another app is using the microphone. Stop it there, then tap to talk."
                return
            }
        }
        phase = .listening
        writer = Task { [insert] in
            for await chunk in chunks {
                insert(chunk)
            }
        }
    }

    func stop() async {
        guard phase == .listening else { return }
        phase = .finishing
        level = 0
        await engine.finishLive()
        await writer?.value
        writer = nil
        phase = .idle
    }

    func cancel() {
        engine.cancel()
        writer?.cancel()
        writer = nil
        level = 0
        phase = .idle
    }

    private func listen() throws -> AsyncStream<String> {
        try engine.startLive(source: MicrophoneSource(), vocabulary: Preferences.terms) { [weak self] level in
            Task { @MainActor in self?.level = level }
        }
    }
}
