import Testing
import UIKit
@testable import Murmur

struct CorrectionLearnerTests {
    private let dictionary: Set<String> = ["the", "cluster", "is", "down", "ask", "about", "it", "call", "me", "on", "my", "phone", "joe", "a", "meeting", "with", "tomorrow", "super", "base"]

    private func corrections(_ typed: String, _ now: String) -> [CorrectionLearner.Correction] {
        CorrectionLearner.corrections(typed: typed, now: now) { dictionary.contains($0) }
    }

    @Test func learnsANameAndWhatItWasHeardAs() {
        #expect(corrections("The Kuberneties cluster is down.", "The Kubernetes cluster is down.") == [.init(heard: "Kuberneties", term: "Kubernetes")])
    }

    @Test func learnsAJoinedWordWithoutAliasingRealWords() {
        #expect(corrections("Ask Super base about it.", "Ask Supabase about it.") == [.init(heard: "", term: "Supabase")])
    }

    @Test func learnsCasing() {
        #expect(corrections("Call me on my iphone.", "Call me on my iPhone.") == [.init(heard: "", term: "iPhone")])
        #expect(corrections("A meeting with joe tomorrow.", "A meeting with Joe tomorrow.") == [.init(heard: "", term: "Joe")])
    }

    @Test func ignoresRewritesAndOrdinaryWordFixes() {
        #expect(corrections("The cluster is down.", "The cluster is up.").isEmpty)
        #expect(corrections("Call me on my phone.", "Call me tomorrow.").isEmpty)
        #expect(corrections("The cluster is down.", "Some other text. The cluster is down. More text").isEmpty)
    }

    @Test func ignoresTextThatScrolledOutOfView() {
        #expect(corrections("The Kuberneties cluster is down.", "cluster is down.").isEmpty)
    }
}

struct WritingContextTests {
    @Test func readsTheFieldItIsTypingInto() {
        #expect(WritingContext(.init()) == .general)
        #expect(WritingContext(.init(returnKeyType: .send)) == .message(people: []))
        #expect(WritingContext(.init(people: ["Sam Lee"])) == .message(people: ["Sam Lee"]))
        #expect(WritingContext(.init(keyboardType: .webSearch)) == .search)
        #expect(WritingContext(.init(returnKeyType: .search)) == .search)
        #expect(WritingContext(.init(autocorrection: .no, spellChecking: .no)) == .code)
        #expect(WritingContext(.init(keyboardType: .URL)) == .address)
        #expect(WritingContext(.init(contentType: .emailAddress)) == .address)
    }

    @Test func addressFieldsAreNeverPolished() async {
        let polisher = Polisher(onDevice: { _, _, _ in "Should not run." })
        #expect(await polisher.clean("go to example dot com now", vocabulary: [], apiKey: nil, mode: .onDevice, context: .address) == nil)
    }

    @Test func promptNamesTheContextAndPeople() {
        let message = Cleanup.instructions(vocabulary: [], context: .message(people: ["Priya Raman"]))
        #expect(message.contains("chat message"))
        #expect(message.contains("Priya Raman"))
        #expect(!Cleanup.instructions(vocabulary: []).contains("coding tool"))
        #expect(Cleanup.instructions(vocabulary: [], context: .code).contains("coding tool"))
    }
}

struct SnippetTests {
    private let snippets = Snippets([
        Snippet(trigger: "my address", text: "1 Infinite Loop, Cupertino, CA 95014"),
        Snippet(trigger: "my calendar link", text: "https://cal.com/me"),
    ])

    @Test func expandsASpokenTriggerAnywhereInThePhrase() {
        #expect(snippets.apply(to: "Send it to my address.") == "Send it to 1 Infinite Loop, Cupertino, CA 95014")
        #expect(snippets.apply(to: "My calendar link.") == "https://cal.com/me")
        #expect(snippets.apply(to: "Book with my, calendar link please") == "Book with https://cal.com/me please")
        #expect(snippets.apply(to: "Mail my address. Thanks.") == "Mail 1 Infinite Loop, Cupertino, CA 95014. Thanks.")
    }

    @Test func leavesOtherWordsAlone() {
        #expect(snippets.apply(to: "My addresses changed.") == "My addresses changed.")
        #expect(snippets.apply(to: "What is your address?") == "What is your address?")
    }
}
