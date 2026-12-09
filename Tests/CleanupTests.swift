import Foundation
import Synchronization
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
        ("I think there were some awkward periods in punctuation and grammarical Grammatical mistakes in that transcription.",
         "I think there were some awkward periods, punctuation, and grammatical mistakes in that transcription."),
        ("Do you think it's worth having the alumn cleanup?",
         "Do you think it's worth having the LLM cleanup?"),
        ("Look, take him back. It seems like that LM did a good traveller? Transcribing that and correcting a mistake.",
         "Look, take it back. It seems like that LLM did a good job transcribing that and correcting a mistake."),
        ("There's one error I said okay I take it back not look take it back but like overall mint good. Like for example one I would like to see how it does the making list two I want to see if it properly punctuates stuff.",
         "There's one error: I said \"Okay, I take it back,\" not \"Look, take it back.\" But like, overall, mint, good. Like, for example:\n\n1. I would like to see how it does the making list.\n2. I want to see if it properly punctuates stuff."),
    ])
    func acceptsRealCleanups(raw: String, cleaned: String) {
        #expect(Cleanup.accept(raw: raw, cleaned: cleaned) == cleaned)
    }

    @Test func instructionsIncludeGlossaryAndContextualTerms() {
        let prompt = Cleanup.instructions(vocabulary: Preferences.developerTerms)
        #expect(prompt.contains("T3 Code"))
        #expect(prompt.contains("LLM"))
        #expect(prompt.contains("MCP"))
        #expect(prompt.contains("voice-to-text"))
        #expect(prompt.contains("Cursor"))
        #expect(prompt.contains("Linear"))
    }

    @Test func promptIncludesSurroundingContextWhenProvided() {
        let prompt = Cleanup.prompt(for: "sounds good", contextBefore: "See you at 5?")
        #expect(prompt.contains("<context_before>\nSee you at 5?\n</context_before>"))
        #expect(prompt.contains("<transcript>\nsounds good\n</transcript>"))
    }

    @Test func stripsXmlTagsAndCodeFencesFromModelResponses() {
        let raw = "Alright, let's try this thing. Seems like it's working well so far."
        let wrapped = "<clean_transcript>\nAlright, let's try this thing. Seems like it's working well so far.\n</clean_transcript>"
        #expect(Cleanup.accept(raw: raw, cleaned: wrapped) == raw)
        let fenced = "```\n<transcript>\n\(raw)\n</transcript>\n```"
        #expect(Cleanup.accept(raw: raw, cleaned: fenced) == raw)
    }

    @Test func rejectsAnAnswerInsteadOfACleanup() {
        let raw = "What's the capital of France, um, I forget."
        #expect(Cleanup.accept(raw: raw, cleaned: "The capital of France is Paris, a city known for the Eiffel Tower and its museums.") == nil)
    }

    @Test func rejectsAPreamble() {
        let raw = "Um, call mom."
        #expect(Cleanup.accept(raw: raw, cleaned: "Here is the cleaned transcript: Call mom.") == nil)
    }

    @Test func rejectsEmptyOrOverExpandedOutput() {
        let raw = "Ship the build tonight."
        #expect(Cleanup.accept(raw: raw, cleaned: "   \n  ") == nil)
        #expect(Cleanup.accept(raw: raw, cleaned: "Ship the build tonight and make sure to also update the documentation, notify the whole team on Slack, and celebrate.") == nil)
    }

    @Test func rejectsTruncatedParagraphThatDropsSentences() {
        let raw = "Nice, proud of you man. This is feeling really good. How can we try to turn this production ready. I don't want to come up with like a promo video like the only true. Boys tox keyboard. That puts dictation first. Don't drink. Local Voice Ducks keyboard."
        let truncated = "Nice. Proud of you. How can we turn this production ready? I do not want to create a promo video like the one that puts dictation first. Do not drink."
        #expect(Cleanup.accept(raw: raw, cleaned: truncated) == nil)
    }

    @Test func bundlesTheDeveloperTerms() {
        #expect(Preferences.developerTerms.contains("TypeScript"))
        #expect(Preferences.developerTerms.contains("voice-to-text"))
        #expect(Preferences.developerTerms.count > 100)
    }
}

private final class MockClaudeProtocol: URLProtocol, @unchecked Sendable {
    typealias Handler = @Sendable (URLRequest) throws -> (Int, Data)
    static let handler = Mutex<Handler?>(nil)
    static let requests = Mutex<[URLRequest]>([])
    static let bodies = Mutex<[Data]>([])

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        Self.requests.withLock { $0.append(request) }
        Self.bodies.withLock { $0.append(Self.body(of: request)) }
        guard let handler = Self.handler.withLock({ $0 }) else {
            client?.urlProtocol(self, didFailWithError: URLError(.cannotConnectToHost))
            return
        }
        do {
            let (status, data) = try handler(request)
            let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}

    private static func body(of request: URLRequest) -> Data {
        if let body = request.httpBody { return body }
        guard let stream = request.httpBodyStream else { return Data() }
        stream.open()
        defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while stream.hasBytesAvailable {
            let read = stream.read(&buffer, maxLength: buffer.count)
            guard read > 0 else { break }
            data.append(buffer, count: read)
        }
        return data
    }
}

@Suite(.serialized)
struct PolisherTests {
    private static func makeSession(handler: @escaping MockClaudeProtocol.Handler) -> URLSession {
        MockClaudeProtocol.requests.withLock { $0 = [] }
        MockClaudeProtocol.bodies.withLock { $0 = [] }
        MockClaudeProtocol.handler.withLock { $0 = handler }
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockClaudeProtocol.self]
        return URLSession(configuration: config)
    }

    private static func claudeJSON(text: String, stopReason: String = "end_turn") -> Data {
        let payload: [String: Any] = [
            "content": [["type": "text", "text": text]],
            "stop_reason": stopReason,
        ]
        return try! JSONSerialization.data(withJSONObject: payload)
    }

    @Test func offModeAndSingleWordNeverCallNetworkOrOnDevice() async {
        let onDeviceCalled = Mutex(false)
        let session = Self.makeSession { _ in (200, Self.claudeJSON(text: "unused")) }
        let polisher = Polisher(session: session) { _, _, _ in
            onDeviceCalled.withLock { $0 = true }
            return "unused"
        }
        #expect(await polisher.clean("Ship the build.", vocabulary: [], apiKey: "sk-test", mode: .off) == nil)
        #expect(await polisher.clean("Hello.", vocabulary: [], apiKey: "sk-test", mode: .auto) == nil)
        let requestsEmpty = MockClaudeProtocol.requests.withLock { $0.isEmpty }
        let ranOnDevice = onDeviceCalled.withLock { $0 }
        #expect(requestsEmpty)
        #expect(!ranOnDevice)
    }

    @Test func autoWithKeyUsesClaudePromptCachingAndStripsWrappers() async throws {
        let raw = "Do you think it's worth having the alumn cleanup?"
        let cleaned = "Do you think it's worth having the LLM cleanup?"
        let session = Self.makeSession { _ in
            (200, Self.claudeJSON(text: "<clean_transcript>\n\(cleaned)\n</clean_transcript>"))
        }
        let polisher = Polisher(session: session) { _, _, _ in "should not run" }
        let result = try #require(await polisher.clean(raw, vocabulary: ["LLM"], apiKey: "sk-ant-test", mode: .auto))
        #expect(result.source == "claude")
        #expect(result.text == cleaned)
        let request = try #require(MockClaudeProtocol.requests.withLock { $0.first })
        #expect(request.value(forHTTPHeaderField: "x-api-key") == "sk-ant-test")
        #expect(request.value(forHTTPHeaderField: "anthropic-version") == "2026-10-21")
        #expect(request.value(forHTTPHeaderField: "anthropic-beta") == nil)
        let bodyData = try #require(MockClaudeProtocol.bodies.withLock { $0.first })
        let body = try #require(try JSONSerialization.jsonObject(with: bodyData) as? [String: Any])
        #expect(body["model"] as? String == Polisher.primaryModel)
        #expect((body["thinking"] as? [String: String])?["type"] == "disabled")
        #expect(body["fallbacks"] == nil)
    }

    @Test func rejectedKeyIsRememberedUntilAReplySucceeds() async {
        let raw = "so i was thinking we should ship the build tonight"
        let rejecting = Self.makeSession { _ in
            (401, Data("{\"type\":\"error\",\"error\":{\"type\":\"authentication_error\"}}".utf8))
        }
        #expect(await Polisher(session: rejecting).clean(raw, vocabulary: [], apiKey: "sk-ant-revoked", mode: .auto) == nil)
        #expect(Preferences.polishKeyRejected)
        let accepting = Self.makeSession { _ in (200, Self.claudeJSON(text: "So I was thinking we should ship the build tonight.")) }
        #expect(await Polisher(session: accepting).clean(raw, vocabulary: [], apiKey: "sk-ant-good", mode: .auto) != nil)
        #expect(!Preferences.polishKeyRejected)
    }

    @Test func replyCutOffAtMaxTokensIsNotUsed() async {
        let raw = "so i was thinking we should ship the build tonight and then tell the team in the morning"
        let session = Self.makeSession { _ in
            (200, Self.claudeJSON(text: "So I was thinking we should ship the build tonight and then tell the team", stopReason: "max_tokens"))
        }
        let polisher = Polisher(session: session) { _, _, _ in "should not run" }
        #expect(await polisher.clean(raw, vocabulary: [], apiKey: "sk-ant-test", mode: .auto) == nil)
    }

    @Test func haiku55FallsBackToHaiku45OnHttp404() async throws {
        let raw = "I don't know what WhisperKit Cloe does."
        let cleaned = "I don't know what Wispr Flow does."
        let attempt = Mutex(0)
        let session = Self.makeSession { _ in
            let current = attempt.withLock { value -> Int in
                value += 1
                return value
            }
            if current == 1 {
                return (404, Data("{\"error\":{\"type\":\"not_found_error\"}}".utf8))
            }
            return (200, Self.claudeJSON(text: cleaned))
        }
        let polisher = Polisher(session: session)
        let result = try #require(await polisher.clean(raw, vocabulary: ["Wispr Flow"], apiKey: "sk-ant-test", mode: .auto))
        #expect(result.source == "claude")
        #expect(result.text == cleaned)
        let count = MockClaudeProtocol.requests.withLock { $0.count }
        #expect(count == 2)
    }

    @Test func autoWithKeyNeverSilentlyFallsBackToAppleOnTimeoutOrError() async {
        let onDeviceCalled = Mutex(false)
        let raw = "Nice, proud of you man. This is feeling really good. How can we turn this production ready?"
        let failures: [MockClaudeProtocol.Handler] = [
            { _ in throw URLError(.timedOut) },
            { _ in (500, Data("{\"error\":\"overloaded\"}".utf8)) },
            { _ in (429, Data()) },
            { _ in (200, Self.claudeJSON(text: "Refused", stopReason: "refusal")) },
            { _ in (200, Self.claudeJSON(text: "Nice.")) },
        ]
        for failure in failures {
            let session = Self.makeSession(handler: failure)
            let polisher = Polisher(session: session) { _, _, _ in
                onDeviceCalled.withLock { $0 = true }
                return raw
            }
            let result = await polisher.clean(raw, vocabulary: [], apiKey: "sk-ant-test", mode: .auto, timeout: 1)
            #expect(result == nil)
        }
        let ranOnDevice = onDeviceCalled.withLock { $0 }
        #expect(!ranOnDevice)
    }

    @Test func autoWithoutKeyAndOnDeviceModeUseOnDeviceWithoutNetwork() async throws {
        let raw = "Um, call mom tomorrow."
        let session = Self.makeSession { _ in (200, Self.claudeJSON(text: "wrong")) }
        let polisher = Polisher(session: session) { _, _, _ in "Call mom tomorrow." }
        let autoNoKey = try #require(await polisher.clean(raw, vocabulary: [], apiKey: nil, mode: .auto))
        #expect(autoNoKey.source == "apple")
        #expect(autoNoKey.text == "Call mom tomorrow.")
        let onDeviceOnly = try #require(await polisher.clean(raw, vocabulary: [], apiKey: "sk-ant-test", mode: .onDevice))
        #expect(onDeviceOnly.source == "apple")
        let requestsEmpty = MockClaudeProtocol.requests.withLock { $0.isEmpty }
        #expect(requestsEmpty)
    }

    private static let apiKey = ProcessInfo.processInfo.environment["ANTHROPIC_API_KEY"]

    @Test(.enabled(if: apiKey != nil))
    func claudeFixesMisheardTerms() async throws {
        let raw = "Writer rejects that matches the commit hash and Stripe it from the log output."
        let polished = try #require(await Polisher().polish(raw, vocabulary: Preferences.developerTerms, apiKey: Self.apiKey!))
        #expect(polished.contains("regex"))
        #expect(polished.contains("strip"))
    }
}
