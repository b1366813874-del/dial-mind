import Foundation
import DialMindCore

struct ConnectionTestResult: Sendable {
    let latencyMs: Int
    let preview: String
}

final class APIClient: Sendable {
    private let session: URLSession

    init(session: URLSession = .shared) {
        self.session = session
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
                        var lineBuffer = Data()
                        for try await byte in bytes {
                            try Task.checkCancellation()
                            lineBuffer.append(byte)
                            if byte == 0x0A {
                                let events = parser.feed(lineBuffer)
                                lineBuffer.removeAll(keepingCapacity: true)
                                for event in events {
                                    if let delta = StreamChunkDecoder.decodeSSEPayload(
                                        event,
                                        protocolKind: profile.protocolKind
                                    ) {
                                        continuation.yield(delta)
                                    }
                                }
                            }
                        }
                        if !lineBuffer.isEmpty {
                            for event in parser.feed(lineBuffer) {
                                if let delta = StreamChunkDecoder.decodeSSEPayload(
                                    event,
                                    protocolKind: profile.protocolKind
                                ) {
                                    continuation.yield(delta)
                                }
                            }
                        }
                        for event in parser.finish() {
                            if let delta = StreamChunkDecoder.decodeSSEPayload(
                                event,
                                protocolKind: profile.protocolKind
                            ) {
                                continuation.yield(delta)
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
        request.timeoutInterval = 20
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
        let preview = delta.content.trimmingCharacters(in: .whitespacesAndNewlines)
        return ConnectionTestResult(latencyMs: latencyMs, preview: preview.isEmpty ? "OK" : preview)
    }
}
