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
            let lineData = buffer[buffer.startIndex..<newlineIndex]
            buffer.removeSubrange(buffer.startIndex...newlineIndex)
            if let event = feedLine(Data(lineData)) {
                events.append(event)
            }
        }
        return events
    }

    /// Feeds a single line of bytes (without trailing `\n`) to avoid redundant newline scanning.
    public mutating func feedLine(_ lineData: Data) -> String? {
        var trimmed = lineData
        if trimmed.last == 0x0D {
            trimmed = trimmed.dropLast()
        }
        return consumeLine(Data(trimmed))
    }

    /// Flushes any trailing buffered line or pending event payload at EOF.
    public mutating func finish() -> [String] {
        var events: [String] = []
        if !buffer.isEmpty {
            let lineData = buffer
            buffer.removeAll(keepingCapacity: false)
            if let event = feedLine(lineData) {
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

/// Incrementally splits inline `<think>...</think>` blocks from streamed or complete model output.
public struct ThinkTagSplitter: Sendable {
    private static let openTag = "<think>"
    private static let closeTag = "</think>"

    private var buffer = ""
    private var inThink = false
    private var hasEmittedContent = false
    private var pendingTrimLeadingNewlines = false

    public init() {}

    /// Processes the next chunk of text and returns separated `(content, reasoning)`.
    public mutating func feed(_ text: String) -> (content: String, reasoning: String) {
        guard !text.isEmpty else { return ("", "") }
        buffer.append(text)

        var contentOut = ""
        var reasoningOut = ""

        while !buffer.isEmpty {
            if inThink {
                if let range = buffer.range(of: Self.closeTag, options: .caseInsensitive) {
                    reasoningOut.append(contentsOf: buffer[..<range.lowerBound])
                    buffer.removeSubrange(..<range.upperBound)
                    inThink = false
                    pendingTrimLeadingNewlines = !hasEmittedContent
                } else {
                    let holdLength = Self.partialSuffixLength(of: buffer, matching: Self.closeTag)
                    if holdLength > 0 {
                        let splitIdx = buffer.index(buffer.endIndex, offsetBy: -holdLength)
                        reasoningOut.append(contentsOf: buffer[..<splitIdx])
                        buffer = String(buffer[splitIdx...])
                    } else {
                        reasoningOut.append(buffer)
                        buffer.removeAll(keepingCapacity: true)
                    }
                    break
                }
            } else {
                if let range = buffer.range(of: Self.openTag, options: .caseInsensitive) {
                    let before = String(buffer[..<range.lowerBound])
                    appendContent(before, into: &contentOut)
                    buffer.removeSubrange(..<range.upperBound)
                    inThink = true
                } else {
                    let holdLength = Self.partialSuffixLength(of: buffer, matching: Self.openTag)
                    if holdLength > 0 {
                        let splitIdx = buffer.index(buffer.endIndex, offsetBy: -holdLength)
                        appendContent(String(buffer[..<splitIdx]), into: &contentOut)
                        buffer = String(buffer[splitIdx...])
                    } else {
                        appendContent(buffer, into: &contentOut)
                        buffer.removeAll(keepingCapacity: true)
                    }
                    break
                }
            }
        }

        return (contentOut, reasoningOut)
    }

    /// Flushes any buffered trailing text when the stream finishes.
    public mutating func finish() -> (content: String, reasoning: String) {
        guard !buffer.isEmpty else { return ("", "") }
        let remaining = buffer
        buffer.removeAll(keepingCapacity: false)
        if inThink {
            return ("", remaining)
        }
        var contentOut = ""
        appendContent(remaining, into: &contentOut)
        return (contentOut, "")
    }

    /// Splits a complete response string into `(content, reasoning)`.
    public static func splitComplete(_ text: String) -> (content: String, reasoning: String) {
        var splitter = ThinkTagSplitter()
        let first = splitter.feed(text)
        let tail = splitter.finish()
        return (first.content + tail.content, first.reasoning + tail.reasoning)
    }

    private mutating func appendContent(_ chunk: String, into output: inout String) {
        guard !chunk.isEmpty else { return }
        var slice = chunk[...]
        if pendingTrimLeadingNewlines {
            while let first = slice.first, first == "\n" || first == "\r" {
                slice = slice.dropFirst()
            }
            if slice.isEmpty {
                return
            }
            pendingTrimLeadingNewlines = false
        }
        hasEmittedContent = true
        output.append(contentsOf: slice)
    }

    private static func partialSuffixLength(of text: String, matching tag: String) -> Int {
        let maxLen = min(text.count, tag.count - 1)
        guard maxLen > 0 else { return 0 }
        let lowerTag = tag.lowercased()
        for len in stride(from: maxLen, through: 1, by: -1) {
            let start = text.index(text.endIndex, offsetBy: -len)
            if lowerTag.hasPrefix(String(text[start...]).lowercased()) {
                return len
            }
        }
        return 0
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
            var content = (deltaDict?["content"] as? String) ?? ""
            var reasoning = (deltaDict?["reasoning_content"] as? String) ?? ""

            if content.range(of: "<think>", options: .caseInsensitive) != nil,
               content.range(of: "</think>", options: .caseInsensitive) != nil {
                let split = ThinkTagSplitter.splitComplete(content)
                content = split.content
                reasoning = combineReasoning(reasoning, split.reasoning)
            }

            let hasFinishReason = first["finish_reason"] != nil && !(first["finish_reason"] is NSNull)
            let result = StreamDelta(content: content, reasoning: reasoning, isDone: hasFinishReason)
            return result.isEmpty ? nil : result

        case .geminiNative:
            guard let candidates = json["candidates"] as? [[String: Any]],
                  let first = candidates.first else {
                return nil
            }
            let parts = extractGeminiParts(from: first)
            let hasFinishReason = first["finishReason"] != nil && !(first["finishReason"] is NSNull)
            let result = StreamDelta(content: parts.content, reasoning: parts.reasoning, isDone: hasFinishReason)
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
            var content = (message["content"] as? String) ?? ""
            var reasoning = (message["reasoning_content"] as? String) ?? ""

            if content.range(of: "<think>", options: .caseInsensitive) != nil {
                let split = ThinkTagSplitter.splitComplete(content)
                content = split.content
                reasoning = combineReasoning(reasoning, split.reasoning)
            }

            return StreamDelta(content: content, reasoning: reasoning, isDone: true)

        case .geminiNative:
            guard let candidates = json["candidates"] as? [[String: Any]],
                  let first = candidates.first else {
                throw DialMindError.invalidResponse("缺少 candidates[0] 字段")
            }
            let parts = extractGeminiParts(from: first)
            return StreamDelta(content: parts.content, reasoning: parts.reasoning, isDone: true)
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

    private static func combineReasoning(_ existing: String, _ extracted: String) -> String {
        if existing.isEmpty { return extracted }
        if extracted.isEmpty { return existing }
        return existing + extracted
    }

    private static func extractGeminiParts(from candidate: [String: Any]) -> (content: String, reasoning: String) {
        guard let content = candidate["content"] as? [String: Any],
              let parts = content["parts"] as? [[String: Any]] else {
            return ("", "")
        }
        var textOut = ""
        var thoughtOut = ""
        for part in parts {
            guard let text = part["text"] as? String else { continue }
            if (part["thought"] as? Bool) == true {
                thoughtOut.append(text)
            } else {
                textOut.append(text)
            }
        }
        return (textOut, thoughtOut)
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
