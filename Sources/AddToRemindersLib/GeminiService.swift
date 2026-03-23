import Foundation

struct ParsedReminder {
    let title: String
    let notes: String?
    let dueDate: Date?
    let list: String?
}

enum GeminiError: Error, LocalizedError {
    case missingAPIKey
    case networkError(String)
    case parseError(String)

    var errorDescription: String? {
        switch self {
        case .missingAPIKey:
            return "No API key configured"
        case .networkError(let msg):
            return "Network error: \(msg)"
        case .parseError(let msg):
            return msg
        }
    }
}

class GeminiService {
    private let apiKey: String
    private let endpoint = "https://generativelanguage.googleapis.com/v1beta/models/gemini-2.0-flash:generateContent"

    init(apiKey: String) {
        self.apiKey = apiKey
    }

    /// Parse the JSON string returned by Gemini into a ParsedReminder.
    static func parseReminderJSON(_ jsonString: String) throws -> ParsedReminder {
        guard let data = jsonString.data(using: .utf8) else {
            throw GeminiError.parseError("Couldn't parse content — try again")
        }

        let json: [String: Any]
        do {
            guard let parsed = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                throw GeminiError.parseError("Couldn't parse content — try again")
            }
            json = parsed
        } catch {
            throw GeminiError.parseError("Couldn't parse content — try again")
        }

        guard let title = json["title"] as? String, !title.isEmpty else {
            throw GeminiError.parseError("Couldn't parse content — try again")
        }

        let notes = json["notes"] as? String
        let list = json["list"] as? String

        var dueDate: Date? = nil
        if let dateString = json["dueDate"] as? String {
            let formatter = DateFormatter()
            formatter.dateFormat = "yyyy-MM-dd'T'HH:mm:ss"
            formatter.timeZone = TimeZone.current
            dueDate = formatter.date(from: dateString)
        }

        return ParsedReminder(title: title, notes: notes, dueDate: dueDate, list: list)
    }

    /// Send clipboard content to Gemini and get a parsed reminder back.
    func parseClipboardContent(_ content: ClipboardContent, completion: @escaping (Result<ParsedReminder, Error>) -> Void) {
        let now = DateFormatter.localizedString(from: Date(), dateStyle: .full, timeStyle: .short)
        let tz = TimeZone.current.identifier

        let systemPrompt = """
        You are a reminder extraction assistant. Analyze the provided content and extract reminder information.
        Return a JSON object with these fields:
        - "title": (required) a short summary for the reminder
        - "notes": (optional, null if none) any extra detail
        - "dueDate": (optional, null if none) ISO 8601 datetime as "YYYY-MM-DDTHH:MM:SS" with NO timezone offset
        - "list": (optional, null if none) a specific Reminders list name ONLY if the user explicitly mentions one

        Current date/time: \(now)
        User's timezone: \(tz)

        Return ONLY the JSON object, no other text.
        """

        var parts: [[String: Any]] = [
            ["text": systemPrompt]
        ]

        switch content {
        case .image(let jpegData):
            parts.append([
                "inline_data": [
                    "mime_type": "image/jpeg",
                    "data": jpegData.base64EncodedString()
                ]
            ])
            parts.append(["text": "Extract reminder information from this image."])
        case .text(let text):
            parts.append(["text": "Extract reminder information from this text:\n\n\(text)"])
        }

        let requestBody: [String: Any] = [
            "contents": [
                ["parts": parts]
            ],
            "generationConfig": [
                "responseMimeType": "application/json"
            ]
        ]

        guard let url = URL(string: "\(endpoint)?key=\(apiKey)") else {
            completion(.failure(GeminiError.networkError("Invalid URL")))
            return
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        do {
            request.httpBody = try JSONSerialization.data(withJSONObject: requestBody)
        } catch {
            completion(.failure(GeminiError.networkError("Failed to encode request")))
            return
        }

        URLSession.shared.dataTask(with: request) { data, response, error in
            if let error = error {
                completion(.failure(GeminiError.networkError(error.localizedDescription)))
                return
            }

            guard let data = data else {
                completion(.failure(GeminiError.networkError("No data received")))
                return
            }

            // Parse the Gemini API response envelope
            do {
                guard let responseJSON = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let candidates = responseJSON["candidates"] as? [[String: Any]],
                      let firstCandidate = candidates.first,
                      let candidateContent = firstCandidate["content"] as? [String: Any],
                      let responseParts = candidateContent["parts"] as? [[String: Any]],
                      let textPart = responseParts.first?["text"] as? String else {

                    // Check for error response from API
                    if let responseJSON = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                       let error = responseJSON["error"] as? [String: Any],
                       let message = error["message"] as? String {
                        completion(.failure(GeminiError.networkError(message)))
                        return
                    }

                    completion(.failure(GeminiError.parseError("Couldn't parse content — try again")))
                    return
                }

                let reminder = try GeminiService.parseReminderJSON(textPart)
                completion(.success(reminder))
            } catch {
                completion(.failure(error))
            }
        }.resume()
    }
}
