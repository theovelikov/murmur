import Foundation
import Testing
@testable import Murmur

struct CleanupTests {
    @Test(arguments: [
        ("Writer rejects that matches the commit hash and Stripe it from the log output.",
         "Write a regex that matches the commit hash and strip it from the log output."),
        ("Bun cargo build dash dash release on minion and copy the binary to Anvil.",
         "Run `cargo build --release` on minion and copy the binary to anvil."),
        ("Add a ZOD schema for the request body and return a 400 if it Rails to parse.",
         "Add a Zod schema for the request body and return a 400 if it fails to parse."),
        ("Um, so make the meeting at 3, sorry, 4 p.m. tomorrow.",
         "Make the meeting at 4 p.m. tomorrow."),
    ])
    func acceptsRealCleanups(raw: String, cleaned: String) {
        #expect(Cleanup.accept(raw: raw, cleaned: cleaned) == cleaned)
    }

    @Test func rejectsAnAnswerInsteadOfACleanup() {
        let raw = "What's the capital of France, um, I forget."
        #expect(Cleanup.accept(raw: raw, cleaned: "The capital of France is Paris, a city known for the Eiffel Tower and its museums.") == nil)
    }

    @Test func rejectsAPreamble() {
        let raw = "Um, call mom."
        #expect(Cleanup.accept(raw: raw, cleaned: "Here is the cleaned transcript: Call mom.") == nil)
    }

    @Test func bundlesTheDeveloperTerms() {
        #expect(Preferences.developerTerms.contains("TypeScript"))
        #expect(Preferences.developerTerms.count > 100)
    }
}

struct PolisherTests {
    private static let apiKey = ProcessInfo.processInfo.environment["ANTHROPIC_API_KEY"]

    @Test(.enabled(if: apiKey != nil))
    func claudeFixesMisheardTerms() async throws {
        let raw = "Writer rejects that matches the commit hash and Stripe it from the log output."
        let polished = try #require(await Polisher().polish(raw, vocabulary: Preferences.developerTerms, apiKey: Self.apiKey!))
        #expect(polished.contains("regex"))
        #expect(polished.contains("strip"))
    }
}
