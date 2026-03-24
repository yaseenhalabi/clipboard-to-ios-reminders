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
    private let endpoint = "https://generativelanguage.googleapis.com/v1beta/models/gemini-3.1-flash-lite-preview:generateContent"

    init(apiKey: String) {
        self.apiKey = apiKey
    }

    /// Parse a single JSON object into a ParsedReminder.
    private static func parseOneReminder(_ json: [String: Any]) throws -> ParsedReminder {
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

    /// Parse the JSON string returned by Gemini into an array of ParsedReminders.
    static func parseRemindersJSON(_ jsonString: String) throws -> [ParsedReminder] {
        guard let data = jsonString.data(using: .utf8) else {
            throw GeminiError.parseError("Couldn't parse content — try again")
        }

        let parsed: Any
        do {
            parsed = try JSONSerialization.jsonObject(with: data)
        } catch {
            throw GeminiError.parseError("Couldn't parse content — try again")
        }

        // Handle bare array, wrapper object with an array value, or single object
        if let array = parsed as? [[String: Any]] {
            guard !array.isEmpty else {
                throw GeminiError.parseError("Couldn't parse content — try again")
            }
            return try array.map { try parseOneReminder($0) }
        } else if let wrapper = parsed as? [String: Any] {
            // Gemini sometimes wraps the array in an object like {"reminders": [...]}
            // Look for the first value that is an array of dictionaries
            for value in wrapper.values {
                if let array = value as? [[String: Any]], !array.isEmpty {
                    return try array.map { try parseOneReminder($0) }
                }
            }
            // Otherwise treat it as a single reminder object
            return [try parseOneReminder(wrapper)]
        } else {
            throw GeminiError.parseError("Couldn't parse content — try again")
        }
    }

    /// Send clipboard content to Gemini and get a parsed reminder back.
    func parseClipboardContent(_ content: ClipboardContent, completion: @escaping (Result<[ParsedReminder], Error>) -> Void) {
        let now = DateFormatter.localizedString(from: Date(), dateStyle: .full, timeStyle: .short)
        let tz = TimeZone.current.identifier

        let systemPrompt = """
        You are a reminder extraction assistant. Analyze the provided content and extract ALL reminders.
        Return a JSON array of objects. Each object has these fields:
        - "title": (required) a short summary for the reminder
        - "notes": (optional, null if none) any extra detail
        - "dueDate": (optional, null if none) ISO 8601 datetime as "YYYY-MM-DDTHH:MM:SS" with NO timezone offset
        - "list": (optional, null if none) a specific Reminders list name ONLY if the user explicitly mentions one

        If there is only one reminder, still return it inside an array.

        Current date/time: \(now)
        User's timezone: \(tz)

        Return ONLY the JSON array, no other text.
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
            let rawResponse = String(data: data, encoding: .utf8) ?? "<non-utf8>"
            do {
                // Write debug output to /tmp for diagnosis
                let debugLog = "/tmp/add-to-reminders-debug.log"
                let timestamp = ISO8601DateFormatter().string(from: Date())
                var debugText = "[\(timestamp)] Raw API response:\n\(rawResponse)\n\n"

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

                    debugText += "FAILED: envelope parsing failed\n"
                    try? debugText.write(toFile: debugLog, atomically: true, encoding: .utf8)
                    completion(.failure(GeminiError.parseError("Couldn't parse content — try again")))
                    return
                }

                debugText += "Gemini text content:\n\(textPart)\n\n"
                let reminders = try GeminiService.parseRemindersJSON(textPart)
                debugText += "Parsed \(reminders.count) reminder(s)\n"
                try? debugText.write(toFile: debugLog, atomically: true, encoding: .utf8)
                completion(.success(reminders))
            } catch {
                let debugLog = "/tmp/add-to-reminders-debug.log"
                let timestamp = ISO8601DateFormatter().string(from: Date())
                let debugText = "[\(timestamp)] Parse error: \(error.localizedDescription)\nRaw response:\n\(rawResponse)\n"
                try? debugText.write(toFile: debugLog, atomically: true, encoding: .utf8)
                completion(.failure(error))
            }
        }.resume()
    }
}
