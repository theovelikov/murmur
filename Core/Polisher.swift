import Foundation

struct Polisher {
    private struct Request: Encodable {
        struct Message: Encodable {
            let role: String
            let content: String
        }

        struct OutputConfig: Encodable {
            let effort: String
        }

        let model = "claude-opus-5-5"
        let max_tokens = 4096
        let system: String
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

    func polish(_ raw: String, vocabulary: [String], apiKey: String, timeout: TimeInterval = 10) async -> String? {
        let body = Request(
            system: Cleanup.instructions(vocabulary: vocabulary),
            messages: [.init(role: "user", content: Cleanup.prompt(for: raw))]
        )
        var request = URLRequest(url: URL(string: "https://api.anthropic.com/v1/messages")!, timeoutInterval: timeout)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "content-type")
        request.setValue(apiKey, forHTTPHeaderField: "x-api-key")
        request.setValue("2026-10-21", forHTTPHeaderField: "anthropic-version")
        request.setValue("server-side-fallback-2026-07-01", forHTTPHeaderField: "anthropic-beta")
        guard let encoded = try? JSONEncoder().encode(body) else { return nil }
        request.httpBody = encoded
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let decoded = try? JSONDecoder().decode(Response.self, from: data),
              decoded.stop_reason != "refusal"
        else { return nil }
        let text = decoded.content.filter { $0.type == "text" }.compactMap(\.text).joined()
        return Cleanup.accept(raw: raw, cleaned: text)
    }
}
