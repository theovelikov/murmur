import AVFoundation
import Testing
@testable import Murmur

struct PauseDetectorTests {
    private static func buffer(_ pieces: [(seconds: Double, loudness: Float)]) -> SampleBuffer {
        let samples = SampleBuffer()
        for piece in pieces {
            let count = Int(piece.seconds * 16_000)
            let pcm = AVAudioPCMBuffer(pcmFormat: SpeechEngine.format, frameCapacity: AVAudioFrameCount(count))!
            pcm.frameLength = AVAudioFrameCount(count)
            for index in 0..<count {
                pcm.floatChannelData![0][index] = piece.loudness * sin(Float(index) * 0.3)
            }
            samples.append(pcm)
        }
        return samples
    }

    @Test func cutsAfterSpeechFollowedByAPause() {
        let samples = Self.buffer([(0.3, 0.001), (1.0, 0.1), (0.8, 0.001), (1.0, 0.1)])
        var detector = PauseDetector()
        let cut = detector.nextCut(in: samples, after: 0)
        #expect(cut == 16_000 * 19 / 10)
        #expect(detector.nextCut(in: samples, after: cut ?? 0) == nil)
    }

    @Test func keepsCuttingThroughLongSpeech() {
        var pieces: [(seconds: Double, loudness: Float)] = [(0.3, 0.001)]
        for _ in 0..<8 { pieces += [(2.5, 0.1), (0.8, 0.001)] }
        let samples = Self.buffer(pieces)
        var detector = PauseDetector()
        var cuts = 0
        var committed = 0
        while let cut = detector.nextCut(in: samples, after: committed) {
            committed = cut
            cuts += 1
        }
        #expect(cuts == 8)
    }

    @Test func ignoresSilence() {
        let samples = Self.buffer([(3.0, 0.001)])
        var detector = PauseDetector()
        #expect(detector.nextCut(in: samples, after: 0) == nil)
        #expect(detector.lastSpeech == 0)
    }

    @Test func remembersWhereSpeechLastSounded() {
        let samples = Self.buffer([(0.3, 0.001), (1.0, 0.1), (0.4, 0.001)])
        var detector = PauseDetector()
        _ = detector.nextCut(in: samples, after: 0)
        #expect(detector.lastSpeech == 16_000 * 13 / 10)
    }
}

struct LiveWordsTests {
    @Test func insertsWordsOnceTwoReadsAgree() {
        var words = LiveWords()
        #expect(words.update("Run", final: false) == nil)
        #expect(words.update("Run cargo", final: false) == "Run ")
        #expect(words.update("Run cargo build", final: false) == "cargo ")
        #expect(words.update("Run Cargo build dash", final: false) == "build ")
        #expect(words.update("Run cargo build dash dash release.", final: true) == "dash dash release. ")
    }

    @Test func holdsBackWordsThatChange() {
        var words = LiveWords()
        #expect(words.update("Deploy the", final: false) == nil)
        #expect(words.update("Deploy next", final: false) == "Deploy ")
        #expect(words.update("Deploy next.js app", final: false) == nil)
        #expect(words.update("Deploy next.js app to", final: false) == "next.js app ")
    }
}

