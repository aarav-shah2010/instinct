import Foundation

/// A language model is optional and has exactly one job: suggesting a nicer name and some phrases for a skill.
/// It sees the rule in words, never the examples, and its answer is only ever text the user can edit.
/// Learning and running skills do not use a model.
public struct ProviderSettings: Codable, Hashable, Sendable {
    public enum Kind: String, Codable, CaseIterable, Sendable { case none, ollama, anthropic, openAICompatible }
    public var kind: Kind = .none
    public var model = "", endpoint = ""
    public init() {}
    public var defaultModel: String { switch kind { case .none: ""; case .ollama: "qwen3.5:4b"; case .anthropic: "claude-sonnet-4-5-20250929"; case .openAICompatible: "gpt-4o-mini" } }
    public var defaultEndpoint: String { switch kind { case .none: ""; case .ollama: "http://localhost:11434"; case .anthropic: "https://api.anthropic.com"; case .openAICompatible: "https://api.openai.com" } }
}

public struct NameSuggestion: Codable, Hashable, Sendable { public var name: String; public var phrases: [String] }

public struct Provider: Sendable {
    public var settings: ProviderSettings, key: String?
    public init(_ s: ProviderSettings, key: String? = nil) { settings = s; self.key = key }

    /// The exact text that leaves this process, so it can be shown first.
    public static func prompt(for skill: Skill) -> String {
        "Name this personal automation the way its owner would say it out loud.\n\nWhat it does:\n" + Explain.skill(skill).prefix(12).map { "- " + $0 }.joined(separator: "\n")
        + "\n\nGive a name of two to five words in sentence case, and three short phrases someone might say to run it."
    }

    static var schema: [String: Any] {
        ["type": "object", "properties": ["name": ["type": "string"], "phrases": ["type": "array", "items": ["type": "string"]]],
         "required": ["name", "phrases"], "additionalProperties": false] }

    public func request(for skill: Skill) throws -> URLRequest {
        let model = settings.model.isEmpty ? settings.defaultModel : settings.model
        let base = settings.endpoint.isEmpty ? settings.defaultEndpoint : settings.endpoint
        guard settings.kind != .none, !model.isEmpty, let root = URL(string: base), let host = root.host else { throw InstinctError.refused("Choose a model in Settings first.") }
        let local = ["localhost", "127.0.0.1", "::1"].contains(host)
        guard root.scheme == "https" || local else { throw InstinctError.refused("Use an https address, or a model on this Mac.") }
        let messages: [[String: Any]] = [["role": "user", "content": Self.prompt(for: skill)]]
        var body: [String: Any] = ["model": model, "messages": messages], headers = ["content-type": "application/json"], path = ""
        switch settings.kind {
        case .none: break
        case .ollama: path = "api/chat"; body["stream"] = false; body["think"] = false; body["format"] = Self.schema
        case .anthropic:
            guard let key, !key.isEmpty else { throw InstinctError.refused("Add your API key in Settings.") }
            path = "v1/messages"; headers["x-api-key"] = key; headers["anthropic-version"] = "2023-06-01"
            body["max_tokens"] = 1024; body["system"] = "Respond with valid JSON matching {\"name\": string, \"phrases\": string[]} only."
        case .openAICompatible:
            path = "v1/chat/completions"; if let key, !key.isEmpty { headers["authorization"] = "Bearer \(key)" }
            body["response_format"] = ["type": "json_schema", "json_schema": ["name": "suggestion", "strict": true, "schema": Self.schema]]
        }
        var r = URLRequest(url: root.appendingPathComponent(path), timeoutInterval: 45); r.httpMethod = "POST"
        headers.forEach { r.setValue($1, forHTTPHeaderField: $0) }
        r.httpBody = try JSONSerialization.data(withJSONObject: body, options: [.sortedKeys]); return r
    }

    public static func parse(_ d: Data, kind: ProviderSettings.Kind) throws -> NameSuggestion {
        let j = try JSONSerialization.jsonObject(with: d) as? [String: Any] ?? [:]
        var text: String?
        switch kind {
        case .ollama: text = (j["message"] as? [String: Any])?["content"] as? String
        case .anthropic:
            guard j["stop_reason"] as? String == "end_turn" else { throw InstinctError.unreadable("The model did not finish its answer.") }
            text = (j["content"] as? [[String: Any]])?.last { $0["type"] as? String == "text" }?["text"] as? String
        case .openAICompatible: text = (((j["choices"] as? [[String: Any]])?.first)?["message"] as? [String: Any])?["content"] as? String
        case .none: break
        }
        guard let text, var s = try? JSONDecoder().decode(NameSuggestion.self, from: Data(text.utf8)) else { throw InstinctError.unreadable("The model’s answer was not usable.") }
        func tidy(_ s: String) -> String { String(s.components(separatedBy: .newlines).joined(separator: " ").trimmingCharacters(in: .whitespaces).prefix(60)) }
        s.name = tidy(s.name); s.phrases = s.phrases.map(tidy).filter { !$0.isEmpty }.prefix(4).map { $0 }
        guard !s.name.isEmpty else { throw InstinctError.unreadable("The model’s answer was not usable.") }
        return s
    }

    public func suggestName(for skill: Skill) async throws -> NameSuggestion {
        let (d, r) = try await URLSession.shared.data(for: request(for: skill))
        guard let h = r as? HTTPURLResponse, h.statusCode == 200 else { throw InstinctError.unreadable("The model service answered with an error (\((r as? HTTPURLResponse)?.statusCode ?? 0)).") }
        return try Self.parse(d, kind: settings.kind)
    }
}
