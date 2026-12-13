import Foundation

/// Перекладач через OpenAI-сумісний API (`/chat/completions`).
struct CloudTranslator: Sendable {
    let baseURL: URL
    let apiKey: String
    let model: String

    private struct Message: Codable {
        let role: String
        let content: String
    }

    private struct RequestBody: Encodable {
        let model: String
        let messages: [Message]
    }

    private struct ResponseBody: Decodable {
        struct Choice: Decodable { let message: Message }
        let choices: [Choice]
    }

    func translate(_ text: String, targetName: String, context: String?) async throws -> String {
        var instruction = "You are a literary translator. Translate the user's text into \(targetName). "
            + "Preserve tone, idioms and meaning. Reply with the translation only."
        if let context {
            instruction += " The text is a single word taken from this sentence, translate it in that sense: \(context)"
        }

        var request = URLRequest(url: baseURL.appendingPathComponent("chat/completions"))
        request.httpMethod = "POST"
        request.timeoutInterval = 60
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(RequestBody(model: model, messages: [
            Message(role: "system", content: instruction),
            Message(role: "user", content: text),
        ]))

        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else { throw TranslatorError.server(status) }

        let body = try JSONDecoder().decode(ResponseBody.self, from: data)
        let result = body.choices.first?.message.content.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !result.isEmpty else { throw TranslatorError.emptyResponse }
        return result
    }
}
