import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

struct Polisher: Sendable {
    private static let defaultSession: URLSession = {
        let config = URLSessionConfiguration.default
        config.waitsForConnectivity = false
        config.httpMaximumConnectionsPerHost = 2
        return URLSession(configuration: config)
    }()

    private let session: URLSession
    private let onDeviceOverride: (@Sendable (String, [String], String) async -> String?)?

    init(
        session: URLSession = Polisher.defaultSession,
        onDevice: (@Sendable (String, [String], String) async -> String?)? = nil
    ) {
        self.session = session
        self.onDeviceOverride = onDevice
    }

    static let primaryModel = "claude-haiku-5-5"
    static let fallbackModel = "claude-haiku-4-5"

    private struct Request: Encodable {
        struct SystemBlock: Encodable {
            struct CacheControl: Encodable {
                let type = "ephemeral"
            }

            let type = "text"
            let text: String
            let cache_control = CacheControl()
        }

        struct Message: Encodable {
            let role: String
            let content: String
        }

        struct Thinking: Encodable {
            let type = "disabled"
        }

        let model: String
        let max_tokens: Int
        let thinking = Thinking()
        let system: [SystemBlock]
        let messages: [Message]
    }

    private struct Response: Decodable {
        struct Block: Decodable {
            let type: String
            let text: String?
        }

        let content: [Block]
        let stop_reason: String?
    }

    struct Result: Sendable {
        let text: String
        let source: String
    }

    func polish(_ raw: String, vocabulary: [String], apiKey: String, contextBefore: String = "", context: WritingContext = .general, timeout: TimeInterval = 6) async -> String? {
        await polish(raw, vocabulary: vocabulary, apiKey: apiKey, contextBefore: contextBefore, context: context, timeout: timeout, model: Self.primaryModel)
    }

    private func polish(
        _ raw: String,
        vocabulary: [String],
        apiKey: String,
        contextBefore: String,
        context: WritingContext,
        timeout: TimeInterval,
        model: String
    ) async -> String? {
        let body = Request(
            model: model,
            max_tokens: max(128, min(2048, raw.count * 2)),
            system: [.init(text: Cleanup.instructions(vocabulary: vocabulary, context: context))],
            messages: [.init(role: "user", content: Cleanup.prompt(for: raw, contextBefore: contextBefore))]
        )
        var request = URLRequest(url: URL(string: "https://api.anthropic.com/v1/messages")!, timeoutInterval: timeout)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "content-type")
        request.setValue(apiKey, forHTTPHeaderField: "x-api-key")
        request.setValue("2026-10-21", forHTTPHeaderField: "anthropic-version")
        guard let encoded = try? JSONEncoder().encode(body) else { return nil }
        request.httpBody = encoded
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            Diagnostics.log("claude polish [\(model)] error: \(Diagnostics.describe(error))")
            return nil
        }
        let status = (response as? HTTPURLResponse)?.statusCode ?? -1
        Preferences.polishKeyRejected = status == 401
        guard status == 200 else {
            let snippet = String(data: data.prefix(200), encoding: .utf8) ?? ""
            Diagnostics.log("claude polish [\(model)] http \(status): \(snippet)")
            if status == 404, model != Self.fallbackModel {
                return await polish(raw, vocabulary: vocabulary, apiKey: apiKey, contextBefore: contextBefore, context: context, timeout: timeout, model: Self.fallbackModel)
            }
            return nil
        }
        guard let decoded = try? JSONDecoder().decode(Response.self, from: data),
              decoded.stop_reason != "refusal"
        else {
            Diagnostics.log("claude polish [\(model)] refused or unreadable")
            return nil
        }
        guard decoded.stop_reason != "max_tokens" else {
            Diagnostics.log("claude polish [\(model)] cut off at max_tokens")
            return nil
        }
        let text = decoded.content.filter { $0.type == "text" }.compactMap(\.text).joined()
        let accepted = Cleanup.accept(raw: raw, cleaned: text)
        if accepted == nil {
            Diagnostics.log("claude polish [\(model)] rejected by guard: \(text)")
        }
        return accepted
    }

    static var onDeviceAvailable: Bool {
        #if canImport(FoundationModels) && !targetEnvironment(simulator)
        SystemLanguageModel.default.isAvailable
        #else
        false
        #endif
    }

    func polishOnDevice(_ raw: String, vocabulary: [String], contextBefore: String = "", context: WritingContext = .general) async -> String? {
        if let onDeviceOverride {
            guard let response = await onDeviceOverride(raw, vocabulary, contextBefore) else { return nil }
            return Cleanup.accept(raw: raw, cleaned: response)
        }
        #if canImport(FoundationModels) && !targetEnvironment(simulator)
        guard SystemLanguageModel.default.isAvailable else { return nil }
        do {
            let session = LanguageModelSession(instructions: Cleanup.onDeviceInstructions(vocabulary: vocabulary, context: context))
            let response = try await session.respond(to: Cleanup.prompt(for: raw, contextBefore: contextBefore))
            return Cleanup.accept(raw: raw, cleaned: response.content)
        } catch {
            Diagnostics.log("on-device polish failed: \(Diagnostics.describe(error))")
            return nil
        }
        #else
        return nil
        #endif
    }

    func clean(
        _ raw: String,
        vocabulary: [String],
        apiKey: String?,
        mode: Preferences.PolishMode,
        contextBefore: String = "",
        context: WritingContext = .general,
        timeout: TimeInterval = 6
    ) async -> Result? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard mode != .off, context.polishes, Cleanup.words(trimmed).count >= 2 else { return nil }
        if mode == .auto, let apiKey, !apiKey.isEmpty {
            if let cleaned = await polish(trimmed, vocabulary: vocabulary, apiKey: apiKey, contextBefore: contextBefore, context: context, timeout: timeout) {
                return Result(text: cleaned, source: "claude")
            }
            return nil
        }
        if let cleaned = await polishOnDevice(trimmed, vocabulary: vocabulary, contextBefore: contextBefore, context: context) {
            return Result(text: cleaned, source: "apple")
        }
        return nil
    }
}
