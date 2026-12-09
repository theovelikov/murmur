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
        let samples = Self.buffer([(0.3, 0.001), (1.0, 0.1), (1.1, 0.001), (1.0, 0.1)])
        var detector = PauseDetector()
        let cut = detector.nextCut(in: samples, after: 0)
        #expect(cut == 16_000 * 22 / 10)
        #expect(detector.nextCut(in: samples, after: cut ?? 0) == nil)
    }

    @Test func keepsAFewWordsBeforeAThinkingPauseInTheSamePhrase() {
        let samples = Self.buffer([(0.3, 0.001), (0.6, 0.1), (1.5, 0.001), (1.5, 0.1), (1.1, 0.001)])
        var detector = PauseDetector()
        #expect(detector.nextCut(in: samples, after: 0) == 16_000 * 48 / 10)
    }

    @Test func keepsCuttingThroughLongSpeech() {
        var pieces: [(seconds: Double, loudness: Float)] = [(0.3, 0.001)]
        for _ in 0..<8 { pieces += [(2.5, 0.1), (1.1, 0.001)] }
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

    @Test func hearsQuietSpeechFromARawMic() {
        let samples = Self.buffer([(0.5, 0.0006), (1.0, 0.004), (1.1, 0.0006)])
        var detector = PauseDetector()
        #expect(detector.nextCut(in: samples, after: 0) == 16_000 * 24 / 10)
        #expect(detector.lastSpeech == 16_000 * 15 / 10)
    }

    @Test func dotsMoveForQuietSpeechButNotForTheRoom() {
        var loudness = LoudnessScale()
        let room = Self.buffer([(1.0, 0.0006)])
        let speech = Self.buffer([(0.1, 0.004)])
        let chunk = { (samples: SampleBuffer, offset: Int) -> AVAudioPCMBuffer in
            let pcm = AVAudioPCMBuffer(pcmFormat: SpeechEngine.format, frameCapacity: 320)!
            pcm.frameLength = 320
            for (index, value) in samples.slice(offset..<offset + 320).enumerated() { pcm.floatChannelData![0][index] = value }
            return pcm
        }
        let quiet = stride(from: 0, to: 16_000 - 320, by: 320).map { loudness.level(of: chunk(room, $0)) }
        #expect(quiet.suffix(10).allSatisfy { $0 < 0.1 })
        #expect(loudness.level(of: chunk(speech, 0)) > 0.5)
    }

    @Test func keepsAShortReplyAfterALongPauseAQuietPhraseOnlyWhenSureButNotABackgroundVoice() {
        let audio = { (pieces: [(seconds: Double, loudness: Float)]) in
            let samples = Self.buffer(pieces)
            return samples.slice(0..<samples.count)
        }
        var gate = ForegroundGate()
        #expect(gate.confidenceNeeded(for: audio([(1.5, 0.05)])) == 0)
        #expect(gate.confidenceNeeded(for: audio([(5.0, 0.001), (0.3, 0.05), (0.6, 0.001)])) == 0)
        #expect(gate.confidenceNeeded(for: audio([(2.0, 0.015)])) == ForegroundGate.sure)
        #expect(gate.confidenceNeeded(for: audio([(2.0, 0.005)])) == nil)
    }

    @Test func detectsAndKeepsARawIphoneWhisperAfterNormalSpeech() {
        let samples = Self.buffer([(0.5, 0.00005), (1.0, 0.0004), (1.1, 0.00005)])
        var detector = PauseDetector()
        let cut = detector.nextCut(in: samples, after: 0)
        #expect(cut == 16_000 * 24 / 10)
        var gate = ForegroundGate()
        #expect(gate.confidenceNeeded(for: Self.buffer([(1.5, 0.003)]).slice(0..<24_000)) == 0)
        let whisper = Self.buffer([(0.4, 0.00005), (1.2, 0.0004), (0.4, 0.00005)]).slice(0..<32_000)
        #expect(gate.confidenceNeeded(for: whisper) == ForegroundGate.sure)
        let boosted = ForegroundGate.boosted(whisper)
        #expect(ForegroundGate.voiceLevel(boosted) > 0.03)
    }

    @Test func catchesVerySoftWhisperInQuietRoomAfterLoudNormalSpeech() {
        var gate = ForegroundGate()
        #expect(gate.confidenceNeeded(for: Self.buffer([(0.2, 0.00007), (1.2, 0.006), (0.2, 0.00007)]).slice(0..<25_600)) == 0)
        let softWhisper = Self.buffer([(0.4, 0.00007), (0.6, 0.00033), (0.4, 0.00007)]).slice(0..<22_400)
        #expect(gate.confidenceNeeded(for: softWhisper) == ForegroundGate.sure)
    }

    @Test func boostsAQuietPhraseToSpeakingLevelButLeavesSpeechAlone() {
        let quiet = Self.buffer([(1.0, 0.01)])
        let loud = Self.buffer([(1.0, 0.2)])
        let boosted = ForegroundGate.boosted(quiet.slice(0..<quiet.count))
        #expect(abs(ForegroundGate.voiceLevel(boosted) - 0.1) < 0.01)
        #expect(ForegroundGate.boosted(loud.slice(0..<loud.count)) == loud.slice(0..<loud.count))
    }

    @Test func dotsStayStillWhenTheMicOpensOnSilenceInALouderRoom() {
        var loudness = LoudnessScale()
        let room = Self.buffer([(2.0, 0.0015)])
        let chunk = { (samples: SampleBuffer?, offset: Int) -> AVAudioPCMBuffer in
            let pcm = AVAudioPCMBuffer(pcmFormat: SpeechEngine.format, frameCapacity: 341)!
            pcm.frameLength = 341
            for index in 0..<341 { pcm.floatChannelData![0][index] = samples?.slice(offset + index..<offset + index + 1)[0] ?? 0 }
            return pcm
        }
        let opening = (0..<3).map { _ in loudness.level(of: chunk(nil, 0)) }
        let quiet = stride(from: 0, to: 32_000 - 341, by: 341).map { loudness.level(of: chunk(room, $0)) }
        #expect(opening.allSatisfy { $0 == 0 })
        #expect(quiet.allSatisfy { $0 < 0.1 })
    }

    @Test func waveStaysCalmDuringFadeInAndAliveThroughContinuousSpeech() {
        var loudness = LoudnessScale()
        let pcm = { (amplitude: Float) -> AVAudioPCMBuffer in
            let buffer = AVAudioPCMBuffer(pcmFormat: SpeechEngine.format, frameCapacity: 341)!
            buffer.frameLength = 341
            for index in 0..<341 { buffer.floatChannelData![0][index] = amplitude }
            return buffer
        }
        let fadeIn = [Float(0.0), 0.00005, 0.0002, 0.0008, 0.0018, 0.0019, 0.002, 0.0019, 0.002, 0.0021, 0.002]
        let roomLevels = fadeIn.map { loudness.level(of: pcm($0)) } + (0..<15).map { _ in loudness.level(of: pcm(0.002)) }
        #expect(roomLevels.allSatisfy { $0 < 0.1 })
        let speechLevels = (0..<190).map { _ in loudness.level(of: pcm(0.03)) }
        #expect(speechLevels.suffix(30).allSatisfy { $0 > 0.5 })
    }

    @Test func noisyAmbientSceneRequiresHighConfidenceWhileForegroundSpeechPasses() {
        var gate = ForegroundGate()
        let busNoise = Self.buffer([(0.5, 0.03), (0.8, 0.05), (0.5, 0.03)]).slice(0..<28_800)
        #expect(gate.confidenceNeeded(for: busNoise) == ForegroundGate.noisyBackground)
        let foreground = Self.buffer([(0.3, 0.015), (0.8, 0.18), (0.3, 0.015)]).slice(0..<22_400)
        #expect(gate.confidenceNeeded(for: foreground) == 0)
    }

    @Test func ultraQuietRoomHumIsRejectedEvenInQuietRoom() {
        var gate = ForegroundGate()
        #expect(gate.confidenceNeeded(for: Self.buffer([(0.2, 0.00004), (1.0, 0.004), (0.2, 0.00004)]).slice(0..<22_400)) == 0)
        let roomHum = Self.buffer([(1.0, 0.00010)]).slice(0..<16_000)
        #expect(gate.confidenceNeeded(for: roomHum) == nil)
    }

    @Test func waveDropsBackDownToQuietAfterSpeechStops() {
        var loudness = LoudnessScale()
        let pcm = { (amplitude: Float) -> AVAudioPCMBuffer in
            let buffer = AVAudioPCMBuffer(pcmFormat: SpeechEngine.format, frameCapacity: 341)!
            buffer.frameLength = 341
            for index in 0..<341 { buffer.floatChannelData![0][index] = amplitude }
            return buffer
        }
        for _ in 0..<20 { _ = loudness.level(of: pcm(0.0005)) }
        let speaking = (0..<40).map { _ in loudness.level(of: pcm(0.02)) }
        #expect(speaking.suffix(10).allSatisfy { $0 > 0.5 })
        let silentAgain = (0..<20).map { _ in loudness.level(of: pcm(0.0005)) }
        #expect(silentAgain.suffix(10).allSatisfy { $0 < 0.05 })
    }

    @Test func remembersWhereSpeechLastSounded() {
        let samples = Self.buffer([(0.3, 0.001), (1.0, 0.1), (0.4, 0.001)])
        var detector = PauseDetector()
        _ = detector.nextCut(in: samples, after: 0)
        #expect(detector.lastSpeech == 16_000 * 13 / 10)
    }
}
