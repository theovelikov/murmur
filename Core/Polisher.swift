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

        struct OutputConfig: Encodable {
            let effort: String
        }

        let model = "claude-opus-5-5"
        let max_tokens: Int
        let system: [SystemBlock]
        let messages: [Message]
        let output_config = OutputConfig(effort: "low")
        let fallbacks = "default"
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

    func polish(_ raw: String, vocabulary: [String], apiKey: String, contextBefore: String = "", timeout: TimeInterval = 10) async -> String? {
        let body = Request(
            max_tokens: max(128, min(2048, raw.count * 2)),
            system: [.init(text: Cleanup.instructions(vocabulary: vocabulary))],
            messages: [.init(role: "user", content: Cleanup.prompt(for: raw, contextBefore: contextBefore))]
        )
        var request = URLRequest(url: URL(string: "https://api.anthropic.com/v1/messages")!, timeoutInterval: timeout)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "content-type")
        request.setValue(apiKey, forHTTPHeaderField: "x-api-key")
        request.setValue("2026-10-21", forHTTPHeaderField: "anthropic-version")
        request.setValue("server-side-fallback-2026-07-01", forHTTPHeaderField: "anthropic-beta")
        guard let encoded = try? JSONEncoder().encode(body) else { return nil }
        request.httpBody = encoded
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            Diagnostics.log("claude polish error: \(Diagnostics.describe(error))")
            return nil
        }
        let status = (response as? HTTPURLResponse)?.statusCode ?? -1
        guard status == 200 else {
            Diagnostics.log("claude polish http \(status)")
            return nil
        }
        guard let decoded = try? JSONDecoder().decode(Response.self, from: data),
              decoded.stop_reason != "refusal"
        else {
            Diagnostics.log("claude polish refused or unreadable")
            return nil
        }
        let text = decoded.content.filter { $0.type == "text" }.compactMap(\.text).joined()
        let accepted = Cleanup.accept(raw: raw, cleaned: text)
        if accepted == nil {
            Diagnostics.log("claude polish rejected by guard: \(text)")
        }
        return accepted
    }

    func polishOnDevice(_ raw: String, vocabulary: [String], contextBefore: String = "") async -> String? {
        if let onDeviceOverride {
            guard let response = await onDeviceOverride(raw, vocabulary, contextBefore) else { return nil }
            return Cleanup.accept(raw: raw, cleaned: response)
        }
        #if canImport(FoundationModels) && !targetEnvironment(simulator)
        guard SystemLanguageModel.default.isAvailable else { return nil }
        do {
            let session = LanguageModelSession(instructions: Cleanup.onDeviceInstructions(vocabulary: vocabulary))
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
        timeout: TimeInterval = 8
    ) async -> Result? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard mode != .off, Cleanup.words(trimmed).count >= 2 else { return nil }
        if mode == .auto, let apiKey, !apiKey.isEmpty {
            if let cleaned = await polish(trimmed, vocabulary: vocabulary, apiKey: apiKey, contextBefore: contextBefore, timeout: timeout) {
                return Result(text: cleaned, source: "claude")
            }
            return nil
        }
        if let cleaned = await polishOnDevice(trimmed, vocabulary: vocabulary, contextBefore: contextBefore) {
            return Result(text: cleaned, source: "apple")
        }
        return nil
    }
}
