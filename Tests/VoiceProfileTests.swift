import Foundation
import Testing
@testable import Murmur

struct VoiceProfileTests {
    private static func voice(_ axis: Int, wobble: Float = 0) -> VoicePrint {
        var vector = [Float](repeating: 0, count: 192)
        vector[axis] = 1
        vector[(axis + 1) % 192] = wobble
        return VoicePrint(whole: vector, loud: vector)
    }

    private static let tenSeconds = 160_000

    @Test func typesEveryVoiceUntilItKnowsTheOwner() {
        var profile = VoiceProfile()
        for _ in 0..<2 {
            let typed = profile.hear(Self.voice(0), samples: Self.tenSeconds, recording: UUID())
            #expect(typed)
        }
        #expect(profile.owner == nil)
        #expect(profile.accepts(Self.voice(7)))
    }

    @Test func skipsOtherVoicesOnceItKnowsTheOwner() {
        var profile = VoiceProfile()
        for step in 0..<3 {
            _ = profile.hear(Self.voice(0, wobble: Float(step) * 0.1), samples: Self.tenSeconds, recording: UUID())
        }
        #expect(profile.owner != nil)
        #expect(profile.accepts(Self.voice(0, wobble: 0.3)))
        #expect(!profile.accepts(Self.voice(7)))
    }

    @Test func shortPhrasesAreCheckedButNotLearned() {
        var profile = VoiceProfile()
        for _ in 0..<5 {
            _ = profile.hear(Self.voice(0), samples: VoiceProfile.shortestLesson - 1, recording: UUID())
        }
        #expect(profile.voices.isEmpty)
    }

    @Test func anotherVoiceTakesOverOnlyAfterTwiceAsManyRecordings() {
        var profile = VoiceProfile()
        let owner = Self.voice(0)
        let video = Self.voice(7)
        for _ in 0..<3 {
            _ = profile.hear(owner, samples: Self.tenSeconds, recording: UUID())
        }
        for _ in 0..<5 {
            _ = profile.hear(video, samples: Self.tenSeconds, recording: UUID())
        }
        #expect(profile.accepts(owner))
        #expect(!profile.accepts(video))
        _ = profile.hear(video, samples: Self.tenSeconds, recording: UUID())
        #expect(profile.accepts(video))
    }

    @Test func countsARecordingOnceHoweverManyPhrasesItHas() {
        var profile = VoiceProfile()
        let recording = UUID()
        for _ in 0..<6 {
            _ = profile.hear(Self.voice(0), samples: Self.tenSeconds, recording: recording)
        }
        #expect(profile.voices.first?.recordings == 1)
        #expect(profile.owner == nil)
    }

    @Test func picksTheLoudestFramesForTheSecondPrint() {
        var audio = [Float](repeating: 0.001, count: 16_000)
        audio += [Float](repeating: 0.2, count: 9_600)
        let loud = VoicePrinter.loudest(audio)
        #expect(loud.count == 9_600)
        #expect(loud.allSatisfy { $0 == 0.2 })
    }

    @Test func printsAtMostEightSecondsOfALongPhrase() {
        let audio = (0..<(16_000 * 25)).map { Float($0 % 1_600) / 1_600 }
        #expect(VoicePrinter.spread(audio).count == 128_000)
        #expect(VoicePrinter.loudest(audio).count == 128_000)
    }
}
