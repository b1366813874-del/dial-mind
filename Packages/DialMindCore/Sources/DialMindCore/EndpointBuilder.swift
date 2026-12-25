import Foundation

/// Normalizes provider base URLs and builds pure-Foundation HTTP request specs.
public enum EndpointBuilder {
    /// Returns true for localhost, link-local `.local`, and RFC 1918 private LAN addresses.
    public static func isLocalHost(_ host: String) -> Bool {
        let lower = host
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .trimmingCharacters(in: CharacterSet(charactersIn: "[]"))

        if lower == "localhost" || lower == "127.0.0.1" || lower == "::1" || lower.hasSuffix(".local") {
            return true
        }

        let octets = lower.split(separator: ".").compactMap { Int($0) }
        guard octets.count == 4, octets.allSatisfy({ (0...255).contains($0) }) else {
            return false
        }
        if octets[0] == 10 { return true }
        if octets[0] == 192 && octets[1] == 168 { return true }
        if octets[0] == 172 && (16...31).contains(octets[1]) { return true }
        if octets[0] == 127 { return true }
        return false
    }

    /// Resolves the final chat endpoint URL for OpenAI-compatible or Gemini native protocols.
    public static func resolveURL(for profile: APIProfile, streaming: Bool) throws -> URL {
        let trimmedBase = profile.baseURL
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))

        guard let components = URLComponents(string: trimmedBase),
              let scheme = components.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = components.host,
              !host.isEmpty else {
            throw DialMindError.invalidBaseURL(profile.baseURL)
        }

        var normalized = components
        let cleanPath = normalized.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))

        switch profile.protocolKind {
        case .openAICompatible:
            let segments = cleanPath.isEmpty ? [] : cleanPath.split(separator: "/").map(String.init)
            if segments.count >= 2
                && segments[segments.count - 2].lowercased() == "chat"
                && segments[segments.count - 1].lowercased() == "completions" {
                normalized.path = "/" + segments.joined(separator: "/")
            } else if let last = segments.last?.lowercased(),
                      ["v1", "v2", "v4", "v1beta", "openai"].contains(last) {
                normalized.path = "/" + (segments + ["chat", "completions"]).joined(separator: "/")
            } else {
                normalized.path = "/" + (segments + ["v1", "chat", "completions"]).joined(separator: "/")
            }
            guard let url = normalized.url else {
                throw DialMindError.invalidBaseURL(profile.baseURL)
            }
            return url

        case .geminiNative:
            let trimmedModel = profile.model.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmedModel.isEmpty else {
                throw DialMindError.emptyModel
            }
            let modelName = trimmedModel.hasPrefix("models/")
                ? String(trimmedModel.dropFirst("models/".count))
                : trimmedModel

            var segments = cleanPath.isEmpty ? [] : cleanPath.split(separator: "/").map(String.init)
            if let last = segments.last?.lowercased(), last == "v1beta" || last == "v1" {
                segments.removeLast()
            }

            let allowedSegment = CharacterSet.urlPathAllowed
                .subtracting(CharacterSet(charactersIn: "/:?#[]@!$&'()*+,;="))
            let encodedModel = modelName.addingPercentEncoding(withAllowedCharacters: allowedSegment) ?? modelName
            let action = streaming ? "streamGenerateContent" : "generateContent"
            let prefix = segments.isEmpty ? "" : "/" + segments.joined(separator: "/")

            var urlString = "\(scheme)://\(host)"
            if let port = normalized.port {
                urlString += ":\(port)"
            }
            urlString += "\(prefix)/v1beta/models/\(encodedModel):\(action)"
            if streaming {
                urlString += "?alt=sse"
            }
            guard let url = URL(string: urlString) else {
                throw DialMindError.invalidBaseURL(profile.baseURL)
            }
            return url
        }
    }

    /// Builds a chat completion request spec ready to be executed by `URLSession`.
    public static func buildChatRequest(
        profile: APIProfile,
        apiKey: String,
        systemPrompt: String?,
        messages: [ChatMessage],
        streaming: Bool? = nil
    ) throws -> HTTPRequestSpec {
        let model = profile.model.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !model.isEmpty else {
            throw DialMindError.emptyModel
        }

        let effectiveStreaming = streaming ?? profile.streamingEnabled
        let url = try resolveURL(for: profile, streaming: effectiveStreaming)
        let trimmedKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)

        if trimmedKey.isEmpty && !isLocalHost(url.host ?? "") {
            throw DialMindError.missingAPIKey(profile.name)
        }

        var headers: [String: String] = [
            "Content-Type": "application/json",
            "Accept": effectiveStreaming ? "text/event-stream" : "application/json"
        ]

        let bodyObject: [String: Any]
        switch profile.protocolKind {
        case .openAICompatible:
            if !trimmedKey.isEmpty {
                headers["Authorization"] = "Bearer \(trimmedKey)"
            }
            var wireMessages: [[String: String]] = []
            if let system = systemPrompt?.trimmingCharacters(in: .whitespacesAndNewlines), !system.isEmpty {
                wireMessages.append(["role": "system", "content": system])
            }
            for message in messages where !message.isError {
                wireMessages.append([
                    "role": message.role.rawValue,
                    "content": message.content
                ])
            }
            bodyObject = [
                "model": model,
                "messages": wireMessages,
                "temperature": profile.temperature,
                "max_tokens": max(1, profile.maxTokens),
                "stream": effectiveStreaming
            ]

        case .geminiNative:
            if !trimmedKey.isEmpty {
                headers["x-goog-api-key"] = trimmedKey
            }
            var payload: [String: Any] = [
                "generationConfig": [
                    "temperature": profile.temperature,
                    "maxOutputTokens": max(1, profile.maxTokens)
                ]
            ]
            if let system = systemPrompt?.trimmingCharacters(in: .whitespacesAndNewlines), !system.isEmpty {
                payload["system_instruction"] = [
                    "parts": [["text": system]]
                ]
            }
            var contents: [[String: Any]] = []
            for message in messages where !message.isError && message.role != .system {
                let role = message.role == .assistant ? "model" : "user"
                contents.append([
                    "role": role,
                    "parts": [["text": message.content]]
                ])
            }
            payload["contents"] = contents
            bodyObject = payload
        }

        for (rawKey, rawValue) in profile.customHeaders {
            let key = rawKey.trimmingCharacters(in: .whitespacesAndNewlines)
            let value = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
            if !key.isEmpty && !value.isEmpty {
                headers[key] = value
            }
        }

        guard JSONSerialization.isValidJSONObject(bodyObject) else {
            throw DialMindError.encodingError("无效的 JSON 对象")
        }
        let body = try JSONSerialization.data(withJSONObject: bodyObject, options: [])
        return HTTPRequestSpec(url: url, method: "POST", headers: headers, body: body)
    }

    /// Builds a lightweight non-streaming ping request to verify endpoint connectivity and auth.
    public static func buildConnectionTestRequest(
        profile: APIProfile,
        apiKey: String
    ) throws -> HTTPRequestSpec {
        var testProfile = profile
        testProfile.streamingEnabled = false
        testProfile.maxTokens = 16
        testProfile.temperature = 0
        let ping = ChatMessage(role: .user, content: "Reply with OK only.")
        return try buildChatRequest(
            profile: testProfile,
            apiKey: apiKey,
            systemPrompt: nil,
            messages: [ping],
            streaming: false
        )
    }
}
