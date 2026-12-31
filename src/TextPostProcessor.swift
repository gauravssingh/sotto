import Foundation

struct ReplaceRule: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var find: String
    var replace: String
    var caseSensitive: Bool = false
    var wholeWord: Bool = true
    var enabled: Bool = true
}

enum AICleanupProvider: String, CaseIterable, Identifiable, Codable {
    case off = "off"
    case openAICompatible = "openai_compatible"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .off: return "Off (fastest)"
        case .openAICompatible: return "Local LLM (Ollama / LM Studio / OpenAI-compatible)"
        }
    }
}

struct AICleanupConfig: Codable, Equatable {
    var provider: AICleanupProvider = .off
    var endpointURL: String = "http://127.0.0.1:11434/v1/chat/completions"
    var modelName: String = "qwen2.5:1.5b"
    var apiKey: String = ""
    var timeoutSeconds: Double = 5.0
    var systemPrompt: String = "Clean up this speech-to-text transcript. Fix punctuation, capitalization, obvious homophones, and remove filler words. Preserve the speaker's exact meaning and tone. Return ONLY the cleaned transcript with no quotes, labels, or commentary."
}

enum TextPostProcessor {
    static let defaultRules: [ReplaceRule] = [
        ReplaceRule(find: "herder", replace: "Herdr", caseSensitive: false, wholeWord: true, enabled: true),
        ReplaceRule(find: "soto", replace: "Sotto", caseSensitive: false, wholeWord: true, enabled: true),
        ReplaceRule(find: "get hub", replace: "GitHub", caseSensitive: false, wholeWord: true, enabled: true),
    ]

    private static let fillerPatterns: [String] = [
        #"\b(?:um+|uh+|er+|ah+|hmm+)\b[,\s]*"#,
    ]

    /// Applies deterministic text rules and optional filler-word stripping (zero latency, 100% offline).
    static func applyDeterministic(
        _ input: String,
        rules: [ReplaceRule],
        stripFillers: Bool
    ) -> String {
        var text = input

        if stripFillers {
            for pattern in fillerPatterns {
                if let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) {
                    let range = NSRange(text.startIndex..., in: text)
                    text = regex.stringByReplacingMatches(in: text, options: [], range: range, withTemplate: "")
                }
            }
            // Collapse extra spaces left behind and clean leading space before punctuation
            text = text.replacingOccurrences(of: #" {2,}"#, with: " ", options: .regularExpression)
            text = text.replacingOccurrences(of: #" +([.,!?;:])"#, with: "$1", options: .regularExpression)
            text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        }

        for rule in rules where rule.enabled {
            let find = rule.find.trimmingCharacters(in: .whitespaces)
            guard !find.isEmpty else { continue }

            let escaped = NSRegularExpression.escapedPattern(for: find)
            let pattern = rule.wholeWord ? "\\b\(escaped)\\b" : escaped
            let options: NSRegularExpression.Options = rule.caseSensitive ? [] : [.caseInsensitive]
            guard let regex = try? NSRegularExpression(pattern: pattern, options: options) else { continue }

            let range = NSRange(text.startIndex..., in: text)
            let template = NSRegularExpression.escapedTemplate(for: rule.replace)
            text = regex.stringByReplacingMatches(in: text, options: [], range: range, withTemplate: template)
        }

        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Runs optional local AI cleanup over an OpenAI-compatible chat completions endpoint.
    /// Returns `(cleanedText, didUseAI, errorMessage)`. Falls back gracefully to `input` on any error.
    static func runAICleanup(
        _ input: String,
        config: AICleanupConfig
    ) async -> (text: String, usedAI: Bool, error: String?) {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard config.provider == .openAICompatible, !trimmed.isEmpty else {
            return (trimmed, false, nil)
        }

        guard let url = URL(string: config.endpointURL.trimmingCharacters(in: .whitespacesAndNewlines)) else {
            return (trimmed, false, "Invalid AI endpoint URL")
        }

        var request = URLRequest(url: url, timeoutInterval: max(1.0, config.timeoutSeconds))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let key = config.apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        if !key.isEmpty {
            request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        }

        let payload: [String: Any] = [
            "model": config.modelName.trimmingCharacters(in: .whitespacesAndNewlines),
            "temperature": 0.0,
            "messages": [
                ["role": "system", "content": config.systemPrompt],
                ["role": "user", "content": trimmed],
            ],
        ]

        guard let body = try? JSONSerialization.data(withJSONObject: payload) else {
            return (trimmed, false, "Could not encode request")
        }
        request.httpBody = body

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                return (trimmed, false, "Invalid server response")
            }
            guard (200...299).contains(http.statusCode) else {
                return (trimmed, false, "Server returned HTTP \(http.statusCode)")
            }
            guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let choices = json["choices"] as? [[String: Any]],
                  let first = choices.first,
                  let message = first["message"] as? [String: Any],
                  let content = message["content"] as? String else {
                return (trimmed, false, "Unexpected JSON format from endpoint")
            }
            let cleaned = content.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !cleaned.isEmpty else {
                return (trimmed, false, "Endpoint returned empty text")
            }
            return (cleaned, true, nil)
        } catch {
            return (trimmed, false, error.localizedDescription)
        }
    }
}
