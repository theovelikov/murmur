import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

struct Polisher: Sendable {
    private static let session: URLSession = {
        let config = URLSessionConfiguration.default
        config.waitsForConnectivity = false
        config.httpMaximumConnectionsPerHost = 2
        return URLSession(configuration: config)
    }()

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
        guard let (data, response) = try? await Self.session.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let decoded = try? JSONDecoder().decode(Response.self, from: data),
              decoded.stop_reason != "refusal"
        else { return nil }
        let text = decoded.content.filter { $0.type == "text" }.compactMap(\.text).joined()
        return Cleanup.accept(raw: raw, cleaned: text)
    }

    func polishOnDevice(_ raw: String, vocabulary: [String], contextBefore: String = "") async -> String? {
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
        timeout: TimeInterval = 4.5
    ) async -> Result? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard mode != .off, Cleanup.words(trimmed).count >= 2 else { return nil }
        if mode == .auto, let apiKey, !apiKey.isEmpty {
            if let cleaned = await polish(trimmed, vocabulary: vocabulary, apiKey: apiKey, contextBefore: contextBefore, timeout: timeout) {
                return Result(text: cleaned, source: "claude")
            }
        }
        if let cleaned = await polishOnDevice(trimmed, vocabulary: vocabulary, contextBefore: contextBefore) {
            return Result(text: cleaned, source: "apple")
        }
        return nil
    }
}
