import AppKit
import Foundation

struct AIAnswerConfiguration {
    let baseURL: String
    let model: String
    let systemPrompt: String
    let apiKey: String
}

enum AIAnswerServiceError: LocalizedError {
    case invalidBaseURL
    case emptyOCRText
    case invalidResponse
    case httpError(String)

    var errorDescription: String? {
        switch self {
        case .invalidBaseURL:
            return "Invalid AI endpoint URL."
        case .emptyOCRText:
            return "No text detected in capture."
        case .invalidResponse:
            return "AI response format is invalid."
        case .httpError(let message):
            return message
        }
    }
}

final class AIAnswerService {
    private let imageProcessingService: ImageProcessingService

    init(imageProcessingService: ImageProcessingService = ImageProcessingService()) {
        self.imageProcessingService = imageProcessingService
    }

    func testConnection(configuration: AIAnswerConfiguration) async throws {
        _ = try await sendTextPrompt("Reply with OK.", imageData: nil, configuration: configuration)
    }

    func fetchAvailableModels(configuration: AIAnswerConfiguration) async throws -> [String] {
        guard let baseURL = URL(string: configuration.baseURL.trimmingCharacters(in: .whitespacesAndNewlines)) else {
            throw AIAnswerServiceError.invalidBaseURL
        }

        var request = URLRequest(url: baseURL.appending(path: "models"))
        request.httpMethod = "GET"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(configuration.apiKey)", forHTTPHeaderField: "Authorization")

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse, (200...299).contains(httpResponse.statusCode) else {
            throw AIAnswerServiceError.httpError("Failed to fetch models (status: \((response as? HTTPURLResponse)?.statusCode.description ?? "unknown")).")
        }

        let decoded = try JSONDecoder().decode(ModelsListResponse.self, from: data)
        return decoded.data.map(\.id)
    }

    func answer(ocrText: String, image: NSImage?, configuration: AIAnswerConfiguration) async throws -> String {
        let trimmed = ocrText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty || image != nil else {
            throw AIAnswerServiceError.emptyOCRText
        }

        let imageData: Data? = image.map { imageProcessingService.jpegData(for: $0) } ?? nil
        return try await sendTextPrompt(trimmed, imageData: imageData, configuration: configuration)
    }

    private func sendTextPrompt(_ userPrompt: String, imageData: Data?, configuration: AIAnswerConfiguration) async throws -> String {
        guard let baseURL = URL(string: configuration.baseURL.trimmingCharacters(in: .whitespacesAndNewlines)) else {
            throw AIAnswerServiceError.invalidBaseURL
        }

        let endpoint = baseURL.appending(path: "chat/completions")
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(configuration.apiKey)", forHTTPHeaderField: "Authorization")

        let requestBody: Any
        if let imageData = imageData {
            let base64Image = imageData.base64EncodedString()
            requestBody = [
                "model": configuration.model,
                "messages": [
                    ["role": "system", "content": configuration.systemPrompt],
                    [
                        "role": "user",
                        "content": [
                            ["type": "text", "text": userPrompt],
                            ["type": "image_url", "image_url": ["url": "data:image/jpeg;base64,\(base64Image)"]]
                        ]
                    ]
                ]
            ] as [String: Any]
        } else {
            requestBody = [
                "model": configuration.model,
                "messages": [
                    ["role": "system", "content": configuration.systemPrompt],
                    ["role": "user", "content": userPrompt]
                ]
            ]
        }

        request.httpBody = try JSONSerialization.data(withJSONObject: requestBody)

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse else {
            throw AIAnswerServiceError.invalidResponse
        }

        guard (200...299).contains(httpResponse.statusCode) else {
            let message = String(data: data, encoding: .utf8) ?? "AI request failed with status \(httpResponse.statusCode)."
            throw AIAnswerServiceError.httpError(message)
        }

        let decoded = try JSONDecoder().decode(ChatCompletionsResponse.self, from: data)
        guard let content = decoded.choices.first?.message.content.trimmingCharacters(in: .whitespacesAndNewlines),
              !content.isEmpty else {
            throw AIAnswerServiceError.invalidResponse
        }

        return content
    }
}

private struct ChatCompletionsResponse: Decodable {
    struct Choice: Decodable {
        struct Message: Decodable {
            let content: String
        }

        let message: Message
    }

    let choices: [Choice]
}

private struct ModelsListResponse: Decodable {
    struct Model: Decodable {
        let id: String
    }

    let data: [Model]
}