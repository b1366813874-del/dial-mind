import Foundation

/// Byte-level Server-Sent Events parser that splits lines on `0x0A` before UTF-8 decoding,
/// preventing split multi-byte CJK characters across network chunk boundaries.
public struct SSEParser: Sendable {
    private var buffer = Data()
    private var currentDataLines: [String] = []

    public init() {}

    /// Feeds raw bytes from the network and returns any completed SSE `data:` event payloads.
    public mutating func feed(_ chunk: Data) -> [String] {
        buffer.append(chunk)
        var events: [String] = []

        while let newlineIndex = buffer.firstIndex(of: 0x0A) {
            var lineData = buffer[buffer.startIndex..<newlineIndex]
            buffer.removeSubrange(buffer.startIndex...newlineIndex)
            if lineData.last == 0x0D {
                lineData = lineData.dropLast()
            }
            if let event = consumeLine(Data(lineData)) {
                events.append(event)
            }
        }
        return events
    }

    /// Flushes any trailing buffered line or pending event payload at EOF.
    public mutating func finish() -> [String] {
        var events: [String] = []
        if !buffer.isEmpty {
            var lineData = buffer
            buffer.removeAll(keepingCapacity: false)
            if lineData.last == 0x0D {
                lineData = lineData.dropLast()
            }
            if let event = consumeLine(lineData) {
                events.append(event)
            }
        }
        if !currentDataLines.isEmpty {
            events.append(currentDataLines.joined(separator: "\n"))
            currentDataLines.removeAll(keepingCapacity: false)
        }
        return events
    }

    private mutating func consumeLine(_ lineData: Data) -> String? {
        let line = String(data: lineData, encoding: .utf8) ?? String(decoding: lineData, as: UTF8.self)
        if line.isEmpty {
            guard !currentDataLines.isEmpty else { return nil }
            let payload = currentDataLines.joined(separator: "\n")
            currentDataLines.removeAll(keepingCapacity: false)
            return payload
        }
        if line.hasPrefix(":") {
            return nil
        }
        if line.hasPrefix("data:") {
            var value = line.dropFirst(5)
            if value.first == " " {
                value = value.dropFirst(1)
            }
            currentDataLines.append(String(value))
        }
        return nil
    }
}

/// Decodes OpenAI-compatible and Gemini native SSE payloads, full responses, and error bodies.
public enum StreamChunkDecoder {
    /// Decodes a single SSE `data:` payload string into a `StreamDelta`.
    public static func decodeSSEPayload(
        _ rawPayload: String,
        protocolKind: APIProtocolKind
    ) -> StreamDelta? {
        let trimmed = rawPayload.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        if trimmed == "[DONE]" {
            return StreamDelta(isDone: true)
        }

        guard let data = trimmed.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }

        switch protocolKind {
        case .openAICompatible:
            guard let choices = json["choices"] as? [[String: Any]],
                  let first = choices.first else {
                return nil
            }
            let deltaDict = first["delta"] as? [String: Any]
            let content = (deltaDict?["content"] as? String) ?? ""
            let reasoning = (deltaDict?["reasoning_content"] as? String) ?? ""
            let hasFinishReason = first["finish_reason"] != nil && !(first["finish_reason"] is NSNull)
            let result = StreamDelta(content: content, reasoning: reasoning, isDone: hasFinishReason)
            return result.isEmpty ? nil : result

        case .geminiNative:
            guard let candidates = json["candidates"] as? [[String: Any]],
                  let first = candidates.first else {
                return nil
            }
            let partsText = extractGeminiText(from: first)
            let hasFinishReason = first["finishReason"] != nil && !(first["finishReason"] is NSNull)
            let result = StreamDelta(content: partsText, reasoning: "", isDone: hasFinishReason)
            return result.isEmpty ? nil : result
        }
    }

    /// Decodes a non-streaming chat completion JSON body into a final `StreamDelta`.
    public static func decodeNonStreamingResponse(
        _ data: Data,
        protocolKind: APIProtocolKind
    ) throws -> StreamDelta {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw DialMindError.invalidResponse("响应不是有效的 JSON 对象")
        }

        switch protocolKind {
        case .openAICompatible:
            guard let choices = json["choices"] as? [[String: Any]],
                  let first = choices.first,
                  let message = first["message"] as? [String: Any] else {
                throw DialMindError.invalidResponse("缺少 choices[0].message 字段")
            }
            let content = (message["content"] as? String) ?? ""
            let reasoning = (message["reasoning_content"] as? String) ?? ""
            return StreamDelta(content: content, reasoning: reasoning, isDone: true)

        case .geminiNative:
            guard let candidates = json["candidates"] as? [[String: Any]],
                  let first = candidates.first else {
                throw DialMindError.invalidResponse("缺少 candidates[0] 字段")
            }
            let text = extractGeminiText(from: first)
            return StreamDelta(content: text, reasoning: "", isDone: true)
        }
    }

    /// Extracts a concise human-readable error message from common LLM API error shapes.
    public static func extractErrorMessage(from data: Data, statusCode: Int) -> String {
        if let json = try? JSONSerialization.jsonObject(with: data) {
            if let dict = json as? [String: Any], let message = extractMessage(from: dict) {
                return message
            }
            if let array = json as? [[String: Any]],
               let first = array.first,
               let message = extractMessage(from: first) {
                return message
            }
        }
        if let text = String(data: data, encoding: .utf8)?
            .trimmingCharacters(in: .whitespacesAndNewlines),
           !text.isEmpty {
            return String(text.prefix(240))
        }
        return "HTTP \(statusCode)"
    }

    private static func extractGeminiText(from candidate: [String: Any]) -> String {
        guard let content = candidate["content"] as? [String: Any],
              let parts = content["parts"] as? [[String: Any]] else {
            return ""
        }
        return parts.compactMap { $0["text"] as? String }.joined()
    }

    private static func extractMessage(from dict: [String: Any]) -> String? {
        if let errObj = dict["error"] as? [String: Any],
           let message = errObj["message"] as? String,
           !message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return message
        }
        if let errText = dict["error"] as? String,
           !errText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return errText
        }
        if let detail = dict["detail"] as? String,
           !detail.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return detail
        }
        if let message = dict["message"] as? String,
           !message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return message
        }
        return nil
    }
}
