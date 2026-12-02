import AVFoundation

typealias BufferSink = @Sendable (AVAudioPCMBuffer) -> Void
typealias LevelSink = @Sendable (Float) -> Void

@MainActor
protocol AudioSource: AnyObject {
    func start(format: AVAudioFormat, onBuffer: @escaping BufferSink, onLevel: @escaping LevelSink) throws
    func stop()
}

enum AudioSourceError: LocalizedError {
    case noConverter
    case microphoneDenied
    case microphoneBusy

    var errorDescription: String? {
        switch self {
        case .noConverter: "This microphone's audio format isn't supported."
        case .microphoneDenied: "Murmur needs microphone access. Turn it on in Settings."
        case .microphoneBusy: "The microphone is busy. End any call or recording in another app, then tap again."
        }
    }
}

final class BufferConverter: @unchecked Sendable {
    private let converter: AVAudioConverter
    private let output: AVAudioFormat

    init(from input: AVAudioFormat, to output: AVAudioFormat) throws {
        guard let converter = AVAudioConverter(from: input, to: output) else { throw AudioSourceError.noConverter }
        converter.primeMethod = .none
        self.converter = converter
        self.output = output
    }

    func convert(_ buffer: AVAudioPCMBuffer) -> AVAudioPCMBuffer? {
        if buffer.format == output { return buffer }
        let ratio = output.sampleRate / buffer.format.sampleRate
        let capacity = AVAudioFrameCount((Double(buffer.frameLength) * ratio).rounded(.up)) + 16
        guard let converted = AVAudioPCMBuffer(pcmFormat: output, frameCapacity: capacity) else { return nil }
        nonisolated(unsafe) var supplied = false
        var error: NSError?
        converter.convert(to: converted, error: &error) { _, status in
            if supplied {
                status.pointee = .noDataNow
                return nil
            }
            supplied = true
            status.pointee = .haveData
            return buffer
        }
        return error == nil && converted.frameLength > 0 ? converted : nil
    }

    static func level(of buffer: AVAudioPCMBuffer) -> Float {
        guard let samples = buffer.floatChannelData?[0], buffer.frameLength > 0 else { return 0 }
        var sum: Float = 0
        for i in 0..<Int(buffer.frameLength) { sum += samples[i] * samples[i] }
        let rms = (sum / Float(buffer.frameLength)).squareRoot()
        return min(1, max(0, (20 * log10(max(rms, 1e-6)) + 55) / 50))
    }
}

@MainActor
final class MicrophoneSource: AudioSource {
    private let engine = AVAudioEngine()

    func start(format: AVAudioFormat, onBuffer: @escaping BufferSink, onLevel: @escaping LevelSink) throws {
        guard AVAudioApplication.shared.recordPermission != .denied else { throw AudioSourceError.microphoneDenied }
        try Self.activateSession()
        let input = engine.inputNode
        let inputFormat = input.outputFormat(forBus: 0)
        let converter = try BufferConverter(from: inputFormat, to: format)
        input.installTap(onBus: 0, bufferSize: 1024, format: inputFormat, block: Self.tap(converter, onBuffer, onLevel))
        engine.prepare()
        do {
            try engine.start()
        } catch {
            Diagnostics.log("engine start failed: \(Diagnostics.describe(error))")
            stop()
            throw error
        }
        Diagnostics.log("microphone running at \(inputFormat.sampleRate) Hz")
    }

    private static func activateSession() throws {
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playAndRecord, mode: .default, options: [.duckOthers, .allowBluetoothHFP, .defaultToSpeaker])
            try session.setActive(true)
        } catch {
            Diagnostics.log("session failed: \(Diagnostics.describe(error))")
            throw error
        }
    }

    func stop() {
        engine.stop()
        engine.inputNode.removeTap(onBus: 0)
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    private nonisolated static func tap(_ converter: BufferConverter, _ onBuffer: @escaping BufferSink, _ onLevel: @escaping LevelSink) -> AVAudioNodeTapBlock {
        { buffer, _ in
            onLevel(BufferConverter.level(of: buffer))
            if let converted = converter.convert(buffer) { onBuffer(converted) }
        }
    }
}

@MainActor
final class FileSource: AudioSource {
    private let url: URL
    private let onEnd: @Sendable () async -> Void
    private var feeder: Task<Void, Never>?

    init(url: URL, onEnd: @escaping @Sendable () async -> Void) {
        self.url = url
        self.onEnd = onEnd
    }

    func start(format: AVAudioFormat, onBuffer: @escaping BufferSink, onLevel: @escaping LevelSink) throws {
        let file = try AVAudioFile(forReading: url)
        let converter = try BufferConverter(from: file.processingFormat, to: format)
        let chunk = AVAudioFrameCount(file.processingFormat.sampleRate / 10)
        let onEnd = onEnd
        feeder = Task.detached {
            defer { if !Task.isCancelled { Task { await onEnd() } } }
            while !Task.isCancelled, let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: chunk) {
                guard (try? file.read(into: buffer, frameCount: chunk)) != nil, buffer.frameLength > 0 else { break }
                onLevel(BufferConverter.level(of: buffer))
                if let converted = converter.convert(buffer) { onBuffer(converted) }
                try? await Task.sleep(for: .milliseconds(100))
            }
        }
    }

    func stop() {
        feeder?.cancel()
    }
}
