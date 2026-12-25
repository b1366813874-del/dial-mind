import Foundation
import DialMindCore

struct ConnectionTestResult: Sendable {
    let latencyMs: Int
    let preview: String
}

final class APIClient: Sendable {
    private let session: URLSession

    init(session: URLSession? = nil) {
        if let session {
            self.session = session
        } else {
            let config = URLSessionConfiguration.default
            config.waitsForConnectivity = true
            config.timeoutIntervalForRequest = 60
            config.timeoutIntervalForResource = 300
            self.session = URLSession(configuration: config)
        }
    }

    func streamChat(
        profile: APIProfile,
        apiKey: String,
        systemPrompt: String?,
        messages: [ChatMessage]
    ) -> AsyncThrowingStream<StreamDelta, Error> {
        let session = self.session
        return AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    let spec = try EndpointBuilder.buildChatRequest(
                        profile: profile,
                        apiKey: apiKey,
                        systemPrompt: systemPrompt,
                        messages: messages
                    )
                    var request = URLRequest(url: spec.url)
                    request.httpMethod = spec.method
                    request.httpBody = spec.body
                    request.timeoutInterval = 90
                    for (key, value) in spec.headers {
                        request.setValue(value, forHTTPHeaderField: key)
                    }

                    if profile.streamingEnabled {
                        let (bytes, response) = try await session.bytes(for: request)
                        guard let http = response as? HTTPURLResponse else {
                            throw DialMindError.invalidResponse("非 HTTP 响应")
                        }
                        guard (200...299).contains(http.statusCode) else {
                            var errorData = Data()
                            for try await byte in bytes {
                                errorData.append(byte)
                                if errorData.count >= 16_384 {
                                    break
                                }
                            }
                            let message = StreamChunkDecoder.extractErrorMessage(
                                from: errorData,
                                statusCode: http.statusCode
                            )
                            throw DialMindError.httpError(statusCode: http.statusCode, message: message)
                        }

                        var parser = SSEParser()
                        var thinkSplitter = ThinkTagSplitter()
                        var lineBuffer = Data()

                        func emit(event: String) {
                            guard let delta = StreamChunkDecoder.decodeSSEPayload(
                                event,
                                protocolKind: profile.protocolKind
                            ) else { return }

                            if profile.protocolKind == .openAICompatible && !delta.content.isEmpty {
                                let split = thinkSplitter.feed(delta.content)
                                let combinedReasoning = Self.combine(delta.reasoning, split.reasoning)
                                let emitted = StreamDelta(
                                    content: split.content,
                                    reasoning: combinedReasoning,
                                    isDone: delta.isDone
                                )
                                if !emitted.isEmpty {
                                    continuation.yield(emitted)
                                }
                            } else {
                                continuation.yield(delta)
                            }
                        }

                        for try await byte in bytes {
                            try Task.checkCancellation()
                            if byte == 0x0A {
                                if let event = parser.feedLine(lineBuffer) {
                                    emit(event: event)
                                }
                                lineBuffer.removeAll(keepingCapacity: true)
                            } else {
                                lineBuffer.append(byte)
                            }
                        }
                        if !lineBuffer.isEmpty, let event = parser.feedLine(lineBuffer) {
                            emit(event: event)
                        }
                        for event in parser.finish() {
                            emit(event: event)
                        }
                        if profile.protocolKind == .openAICompatible {
                            let tail = thinkSplitter.finish()
                            if !tail.content.isEmpty || !tail.reasoning.isEmpty {
                                continuation.yield(StreamDelta(content: tail.content, reasoning: tail.reasoning))
                            }
                        }
                    } else {
                        let (data, response) = try await session.data(for: request)
                        guard let http = response as? HTTPURLResponse else {
                            throw DialMindError.invalidResponse("非 HTTP 响应")
                        }
                        guard (200...299).contains(http.statusCode) else {
                            let message = StreamChunkDecoder.extractErrorMessage(
                                from: data,
                                statusCode: http.statusCode
                            )
                            throw DialMindError.httpError(statusCode: http.statusCode, message: message)
                        }
                        let delta = try StreamChunkDecoder.decodeNonStreamingResponse(
                            data,
                            protocolKind: profile.protocolKind
                        )
                        continuation.yield(delta)
                    }

                    continuation.finish()
                } catch is CancellationError {
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }

            continuation.onTermination = { @Sendable _ in
                task.cancel()
            }
        }
    }

    func testConnection(profile: APIProfile, apiKey: String) async throws -> ConnectionTestResult {
        let spec = try EndpointBuilder.buildConnectionTestRequest(profile: profile, apiKey: apiKey)
        var request = URLRequest(url: spec.url)
        request.httpMethod = spec.method
        request.httpBody = spec.body
        request.timeoutInterval = 25
        for (key, value) in spec.headers {
            request.setValue(value, forHTTPHeaderField: key)
        }

        let start = Date()
        let (data, response) = try await session.data(for: request)
        let latencyMs = max(1, Int(Date().timeIntervalSince(start) * 1000))

        guard let http = response as? HTTPURLResponse else {
            throw DialMindError.invalidResponse("非 HTTP 响应")
        }
        guard (200...299).contains(http.statusCode) else {
            let message = StreamChunkDecoder.extractErrorMessage(from: data, statusCode: http.statusCode)
            throw DialMindError.httpError(statusCode: http.statusCode, message: message)
        }

        let delta = try StreamChunkDecoder.decodeNonStreamingResponse(data, protocolKind: profile.protocolKind)
        let contentPreview = delta.content.trimmingCharacters(in: .whitespacesAndNewlines)
        let reasoningPreview = delta.reasoning.trimmingCharacters(in: .whitespacesAndNewlines)
        if !contentPreview.isEmpty {
            return ConnectionTestResult(latencyMs: latencyMs, preview: contentPreview)
        }
        if !reasoningPreview.isEmpty {
            return ConnectionTestResult(latencyMs: latencyMs, preview: "（思考响应正常）")
        }
        throw DialMindError.invalidResponse("模型返回了空内容")
    }

    func sendChatOnce(
        profile: APIProfile,
        apiKey: String,
        systemPrompt: String?,
        messages: [ChatMessage],
        timeoutInterval: TimeInterval = 20
    ) async throws -> StreamDelta {
        let spec = try EndpointBuilder.buildChatRequest(
            profile: profile,
            apiKey: apiKey,
            systemPrompt: systemPrompt,
            messages: messages,
            streaming: false
        )
        var request = URLRequest(url: spec.url)
        request.httpMethod = spec.method
        request.httpBody = spec.body
        request.timeoutInterval = timeoutInterval
        for (key, value) in spec.headers {
            request.setValue(value, forHTTPHeaderField: key)
        }

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw DialMindError.invalidResponse("非 HTTP 响应")
        }
        guard (200...299).contains(http.statusCode) else {
            let message = StreamChunkDecoder.extractErrorMessage(from: data, statusCode: http.statusCode)
            throw DialMindError.httpError(statusCode: http.statusCode, message: message)
        }

        return try StreamChunkDecoder.decodeNonStreamingResponse(data, protocolKind: profile.protocolKind)
    }

    private static func combine(_ first: String, _ second: String) -> String {
        if first.isEmpty { return second }
        if second.isEmpty { return first }
        return first + second
    }
}
