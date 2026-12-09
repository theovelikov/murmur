import AVFoundation
import Synchronization

typealias BufferSink = @Sendable (AVAudioPCMBuffer) -> Void
typealias LevelSink = @Sendable (Float) -> Void

@MainActor
protocol AudioSource: AnyObject {
    func start(format: AVAudioFormat, onBuffer: @escaping BufferSink, onLevel: @escaping LevelSink) async throws
    func stop()
    func finish() async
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
    private let microphone = Microphone()

    func start(format: AVAudioFormat, onBuffer: @escaping BufferSink, onLevel: @escaping LevelSink) async throws {
        guard AVAudioApplication.shared.recordPermission != .denied else { throw AudioSourceError.microphoneDenied }
        try await microphone.start(format: format, onBuffer: onBuffer, onLevel: LevelMeter(onLevel).sink)
    }

    func stop() {
        microphone.stop()
    }

    func finish() async {
        await microphone.finish()
    }
}

final class Microphone: @unchecked Sendable {
    private let engine = AVAudioEngine()
    private static let queue = DispatchQueue(label: "com.theovelikov.murmur.microphone", qos: .userInitiated)

    func start(format: AVAudioFormat, onBuffer: @escaping BufferSink, onLevel: @escaping LevelSink) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            Self.queue.async {
                continuation.resume(with: Result { try self.run(format: format, onBuffer: onBuffer, onLevel: onLevel) })
            }
        }
    }

    func stop() {
        Self.queue.async { self.halt() }
    }

    func finish() async {
        await withCheckedContinuation { continuation in
            Self.queue.async {
                self.halt()
                continuation.resume()
            }
        }
    }

    private func run(format: AVAudioFormat, onBuffer: @escaping BufferSink, onLevel: @escaping LevelSink) throws {
        try Self.activateSession()
        let input = engine.inputNode
        let inputFormat = input.outputFormat(forBus: 0)
        let converter = try BufferConverter(from: inputFormat, to: format)
        input.installTap(onBus: 0, bufferSize: 1024, format: inputFormat) { buffer, _ in
            onLevel(BufferConverter.level(of: buffer))
            if let converted = converter.convert(buffer) { onBuffer(converted) }
        }
        engine.prepare()
        do {
            try engine.start()
        } catch {
            Diagnostics.log("engine start failed: \(Diagnostics.describe(error))")
            halt()
            throw error
        }
        Diagnostics.log("microphone running at \(inputFormat.sampleRate) Hz")
    }

    private func halt() {
        engine.stop()
        engine.inputNode.removeTap(onBus: 0)
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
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
}

struct LoudnessScale {
    private static let micFadeIn = 2_400
    private static let warmupChunks = 4
    private var seen = 0
    private var warmup: [Float] = []
    private var floor: Float?
    private var peak: Float = -40

    mutating func level(of buffer: AVAudioPCMBuffer) -> Float {
        guard let samples = buffer.floatChannelData?[0], buffer.frameLength > 0 else { return 0 }
        var sum: Float = 0
        for i in 0..<Int(buffer.frameLength) { sum += samples[i] * samples[i] }
        let decibels = 20 * log10(max((sum / Float(buffer.frameLength)).squareRoot(), 1e-6))
        seen += Int(buffer.frameLength)
        guard seen > Self.micFadeIn, decibels > -90 else { return 0 }
        guard var currentFloor = floor else {
            warmup.append(decibels)
            if warmup.count >= Self.warmupChunks {
                let initial = min(warmup.sorted()[warmup.count / 2], -45)
                floor = initial
                peak = initial + 24
            }
            return 0
        }
        if decibels < currentFloor {
            currentFloor += (decibels - currentFloor) * 0.25
        } else if decibels < currentFloor + 12 {
            currentFloor += 0.03
        } else {
            currentFloor += 0.005
        }
        floor = currentFloor
        peak = max(decibels, peak - 0.08, currentFloor + 22)
        let above = decibels - currentFloor - 6
        guard above > 0 else { return 0 }
        let span = max(12, peak - currentFloor - 6)
        return pow(min(1, above / span), 0.85)
    }
}

final class LevelMeter: Sendable {
    private let state = Mutex((peak: Float(0), since: ContinuousClock.now))
    private let forward: LevelSink

    init(_ forward: @escaping LevelSink) {
        self.forward = forward
    }

    var sink: LevelSink {
        { [self] level in record(level) }
    }

    private func record(_ level: Float) {
        let due: Float? = state.withLock { meter in
            meter.peak = max(meter.peak, level)
            guard ContinuousClock.now - meter.since >= .milliseconds(60) else { return nil }
            defer { meter = (0, .now) }
            return meter.peak
        }
        if let due { forward(due) }
    }
}

@MainActor
final class FileSource: AudioSource {
    private let url: URL
    private let pace: Duration
    private let onEnd: @Sendable () async -> Void
    private var feeder: Task<Void, Never>?

    init(url: URL, pace: Duration = .milliseconds(100), onEnd: @escaping @Sendable () async -> Void) {
        self.url = url
        self.pace = pace
        self.onEnd = onEnd
    }

    func start(format: AVAudioFormat, onBuffer: @escaping BufferSink, onLevel: @escaping LevelSink) throws {
        let file = try AVAudioFile(forReading: url)
        let converter = try BufferConverter(from: file.processingFormat, to: format)
        let chunk = AVAudioFrameCount(file.processingFormat.sampleRate / 10)
        let onEnd = onEnd
        let pace = pace
        feeder = Task.detached {
            defer { if !Task.isCancelled { Task { await onEnd() } } }
            while !Task.isCancelled, let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: chunk) {
                guard (try? file.read(into: buffer, frameCount: chunk)) != nil, buffer.frameLength > 0 else { break }
                onLevel(BufferConverter.level(of: buffer))
                if let converted = converter.convert(buffer) { onBuffer(converted) }
                try? await Task.sleep(for: pace)
            }
        }
    }

    func stop() {
        feeder?.cancel()
    }

    func finish() async {
        stop()
    }
}
