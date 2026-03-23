import Foundation

class ConfigManager {
    let geminiAPIKey: String?

    private static let defaultPath = NSString("~/.add-to-reminders.conf").expandingTildeInPath

    init(configPath: String? = nil) {
        let path = configPath ?? ConfigManager.defaultPath
        self.geminiAPIKey = ConfigManager.loadKey(from: path)
    }

    private static func loadKey(from path: String) -> String? {
        guard let contents = try? String(contentsOfFile: path, encoding: .utf8) else {
            return nil
        }
        for line in contents.components(separatedBy: .newlines) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("GEMINI_API_KEY=") {
                let value = String(trimmed.dropFirst("GEMINI_API_KEY=".count))
                let cleaned = value.trimmingCharacters(in: .whitespaces)
                return cleaned.isEmpty ? nil : cleaned
            }
        }
        return nil
    }
}
