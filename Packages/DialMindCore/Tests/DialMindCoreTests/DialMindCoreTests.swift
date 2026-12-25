import XCTest
@testable import DialMindCore

final class DialMindCoreTests: XCTestCase {
    // MARK: - Endpoint Resolution

    func testResolveOpenAIURLNormalization() throws {
        let cases: [(String, String)] = [
            ("https://api.openai.com/v1", "https://api.openai.com/v1/chat/completions"),
            ("https://api.openai.com/v1/", "https://api.openai.com/v1/chat/completions"),
            ("https://api.deepseek.com", "https://api.deepseek.com/v1/chat/completions"),
            ("https://api.deepseek.com/", "https://api.deepseek.com/v1/chat/completions"),
            ("https://openrouter.ai/api/v1", "https://openrouter.ai/api/v1/chat/completions"),
            ("https://proxy.example.com/openai", "https://proxy.example.com/openai/chat/completions"),
            ("https://open.bigmodel.cn/api/paas/v4", "https://open.bigmodel.cn/api/paas/v4/chat/completions"),
            ("https://custom.example.com/v1/chat/completions", "https://custom.example.com/v1/chat/completions"),
            ("http://192.168.1.10:11434/v1", "http://192.168.1.10:11434/v1/chat/completions")
        ]
        for (base, expected) in cases {
            let profile = APIProfile(name: "Test", protocolKind: .openAICompatible, baseURL: base, model: "gpt-4o-mini")
            let url = try EndpointBuilder.resolveURL(for: profile, streaming: true)
            XCTAssertEqual(url.absoluteString, expected, "Failed for base URL: \(base)")
        }
    }

    func testResolveGeminiURLStreamingAndNonStreaming() throws {
        let profile = APIProfile(
            name: "Gemini",
            protocolKind: .geminiNative,
            baseURL: "https://generativelanguage.googleapis.com/v1beta/",
            model: "models/gemini-2.5-flash"
        )
        let streamURL = try EndpointBuilder.resolveURL(for: profile, streaming: true)
        XCTAssertEqual(
            streamURL.absoluteString,
            "https://generativelanguage.googleapis.com/v1beta/models/gemini-2.5-flash:streamGenerateContent?alt=sse"
        )
        let plainURL = try EndpointBuilder.resolveURL(for: profile, streaming: false)
        XCTAssertEqual(
            plainURL.absoluteString,
            "https://generativelanguage.googleapis.com/v1beta/models/gemini-2.5-flash:generateContent"
        )
    }

    func testResolveURLRejectsInvalidSchemesAndHosts() {
        let badURLs = ["ftp://api.openai.com/v1", "api.openai.com", "https://", ""]
        for raw in badURLs {
            let profile = APIProfile(name: "Bad", protocolKind: .openAICompatible, baseURL: raw, model: "m")
            XCTAssertThrowsError(try EndpointBuilder.resolveURL(for: profile, streaming: false)) { error in
                guard case DialMindError.invalidBaseURL = error else {
                    return XCTFail("Expected invalidBaseURL for \(raw), got \(error)")
                }
            }
        }
    }

    func testLocalHostDetectionAndMissingAPIKeyGuard() throws {
        XCTAssertTrue(EndpointBuilder.isLocalHost("localhost"))
        XCTAssertTrue(EndpointBuilder.isLocalHost("127.0.0.1"))
        XCTAssertTrue(EndpointBuilder.isLocalHost("::1"))
        XCTAssertTrue(EndpointBuilder.isLocalHost("macbook.local"))
        XCTAssertTrue(EndpointBuilder.isLocalHost("192.168.1.42"))
        XCTAssertTrue(EndpointBuilder.isLocalHost("10.0.0.5"))
        XCTAssertTrue(EndpointBuilder.isLocalHost("172.16.0.1"))
        XCTAssertTrue(EndpointBuilder.isLocalHost("172.31.255.1"))
        XCTAssertFalse(EndpointBuilder.isLocalHost("172.32.0.1"))
        XCTAssertFalse(EndpointBuilder.isLocalHost("api.openai.com"))

        let local = APIProfile(
            name: "Ollama",
            protocolKind: .openAICompatible,
            baseURL: "http://192.168.1.20:11434/v1",
            model: "qwen2.5:7b"
        )
        let localSpec = try EndpointBuilder.buildChatRequest(
            profile: local,
            apiKey: "",
            systemPrompt: "hi",
            messages: [ChatMessage(role: .user, content: "ping")]
        )
        XCTAssertNil(localSpec.headers["Authorization"])

        let cloud = APIProfile(
            name: "OpenAI",
            protocolKind: .openAICompatible,
            baseURL: "https://api.openai.com/v1",
            model: "gpt-4o-mini"
        )
        XCTAssertThrowsError(
            try EndpointBuilder.buildChatRequest(
                profile: cloud,
                apiKey: "   ",
                systemPrompt: nil,
                messages: [ChatMessage(role: .user, content: "ping")]
            )
        ) { error in
            XCTAssertEqual(error as? DialMindError, .missingAPIKey("OpenAI"))
        }
    }

    // MARK: - Request Builders

    func testBuildOpenAIChatRequestPayloadAndHeaders() throws {
        let profile = APIProfile(
            name: "DeepSeek",
            protocolKind: .openAICompatible,
            baseURL: "https://api.deepseek.com",
            model: "deepseek-chat",
            temperature: 0.5,
            maxTokens: 512,
            streamingEnabled: true,
            customHeaders: ["X-Custom": "watch"]
        )
        let spec = try EndpointBuilder.buildChatRequest(
            profile: profile,
            apiKey: "sk-test-123",
            systemPrompt: "请简短回答",
            messages: [
                ChatMessage(role: .user, content: "你好"),
                ChatMessage(role: .assistant, content: "你好！"),
                ChatMessage(role: .user, content: "error", isError: true)
            ]
        )
        XCTAssertEqual(spec.method, "POST")
        XCTAssertEqual(spec.headers["Authorization"], "Bearer sk-test-123")
        XCTAssertEqual(spec.headers["Accept"], "text/event-stream")
        XCTAssertEqual(spec.headers["X-Custom"], "watch")

        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: spec.body) as? [String: Any])
        XCTAssertEqual(json["model"] as? String, "deepseek-chat")
        XCTAssertEqual(json["stream"] as? Bool, true)
        XCTAssertEqual(json["max_tokens"] as? Int, 512)
        let messages = try XCTUnwrap(json["messages"] as? [[String: String]])
        XCTAssertEqual(messages.count, 3)
        XCTAssertEqual(messages[0]["role"], "system")
        XCTAssertEqual(messages[1]["content"], "你好")
        XCTAssertEqual(messages[2]["role"], "assistant")
    }

    func testBuildGeminiChatRequestPayloadAndHeaders() throws {
        let profile = APIProfile(
            name: "Gemini",
            protocolKind: .geminiNative,
            baseURL: "https://generativelanguage.googleapis.com",
            model: "gemini-2.5-flash",
            temperature: 0.2,
            maxTokens: 256,
            streamingEnabled: false
        )
        let spec = try EndpointBuilder.buildChatRequest(
            profile: profile,
            apiKey: "AIza-test",
            systemPrompt: "Be brief.",
            messages: [
                ChatMessage(role: .user, content: "Hi"),
                ChatMessage(role: .assistant, content: "Hello")
            ]
        )
        XCTAssertEqual(spec.headers["x-goog-api-key"], "AIza-test")
        XCTAssertNil(spec.headers["Authorization"])
        XCTAssertEqual(spec.headers["Accept"], "application/json")

        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: spec.body) as? [String: Any])
        let contents = try XCTUnwrap(json["contents"] as? [[String: Any]])
        XCTAssertEqual(contents.count, 2)
        XCTAssertEqual(contents[0]["role"] as? String, "user")
        XCTAssertEqual(contents[1]["role"] as? String, "model")
        let sys = try XCTUnwrap(json["system_instruction"] as? [String: Any])
        let sysParts = try XCTUnwrap(sys["parts"] as? [[String: String]])
        XCTAssertEqual(sysParts.first?["text"], "Be brief.")
    }

    func testBuildConnectionTestRequestUsesNonStreamingSmallBudget() throws {
        let profile = APIProfile(
            name: "OpenAI",
            protocolKind: .openAICompatible,
            baseURL: "https://api.openai.com/v1",
            model: "gpt-4o-mini",
            maxTokens: 2048,
            streamingEnabled: true
        )
        let spec = try EndpointBuilder.buildConnectionTestRequest(profile: profile, apiKey: "sk-abc")
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: spec.body) as? [String: Any])
        XCTAssertEqual(json["stream"] as? Bool, false)
        XCTAssertEqual(json["max_tokens"] as? Int, 16)
    }

    func testEmptyModelRejected() {
        let profile = APIProfile(name: "Test", protocolKind: .openAICompatible, baseURL: "https://api.openai.com/v1", model: "  ")
        XCTAssertThrowsError(
            try EndpointBuilder.buildChatRequest(profile: profile, apiKey: "sk-1", systemPrompt: nil, messages: [])
        ) { error in
            XCTAssertEqual(error as? DialMindError, .emptyModel)
        }
    }

    // MARK: - SSE Parser & Decoders

    func testSSEParserHandlesSplitMultiByteCJKChunksAndCRLF() {
        let fullStream = ": keep-alive\r\ndata: {\"choices\":[{\"delta\":{\"content\":\"你好世界\"}}]}\r\n\r\ndata: [DONE]\r\n\r\n"
        let bytes = Array(fullStream.utf8)

        var parser = SSEParser()
        var collected: [String] = []
        // Feed 3 bytes at a time so multi-byte UTF-8 CJK characters are split across chunks.
        for start in stride(from: 0, to: bytes.count, by: 3) {
            let end = min(start + 3, bytes.count)
            collected.append(contentsOf: parser.feed(Data(bytes[start..<end])))
        }
        collected.append(contentsOf: parser.finish())

        XCTAssertEqual(collected.count, 2)
        let delta = StreamChunkDecoder.decodeSSEPayload(collected[0], protocolKind: .openAICompatible)
        XCTAssertEqual(delta?.content, "你好世界")
        let done = StreamChunkDecoder.decodeSSEPayload(collected[1], protocolKind: .openAICompatible)
        XCTAssertEqual(done?.isDone, true)
    }

    func testDecodeOpenAIReasoningDelta() {
        let payload = #"{"choices":[{"delta":{"reasoning_content":"先思考一步","content":""},"finish_reason":null}]}"#
        let delta = StreamChunkDecoder.decodeSSEPayload(payload, protocolKind: .openAICompatible)
        XCTAssertEqual(delta?.reasoning, "先思考一步")
        XCTAssertEqual(delta?.content, "")
        XCTAssertEqual(delta?.isDone, false)
    }

    func testDecodeGeminiSSEAndNonStreamingResponse() throws {
        let sse = #"{"candidates":[{"content":{"parts":[{"text":"腕上"},{"text":"助手"}]},"finishReason":"STOP"}]}"#
        let delta = StreamChunkDecoder.decodeSSEPayload(sse, protocolKind: .geminiNative)
        XCTAssertEqual(delta?.content, "腕上助手")
        XCTAssertEqual(delta?.isDone, true)

        let body = Data(sse.utf8)
        let full = try StreamChunkDecoder.decodeNonStreamingResponse(body, protocolKind: .geminiNative)
        XCTAssertEqual(full.content, "腕上助手")
        XCTAssertTrue(full.isDone)
    }

    func testDecodeOpenAINonStreamingResponse() throws {
        let body = Data(#"{"choices":[{"message":{"content":"OK","reasoning_content":"checked"}}]}"#.utf8)
        let delta = try StreamChunkDecoder.decodeNonStreamingResponse(body, protocolKind: .openAICompatible)
        XCTAssertEqual(delta.content, "OK")
        XCTAssertEqual(delta.reasoning, "checked")
        XCTAssertTrue(delta.isDone)
    }

    func testExtractErrorMessageFormats() {
        let openAIErr = Data(#"{"error":{"message":"Invalid API key"}}"#.utf8)
        XCTAssertEqual(StreamChunkDecoder.extractErrorMessage(from: openAIErr, statusCode: 401), "Invalid API key")

        let geminiArrayErr = Data(#"[{"error":{"message":"API key not valid."}}]"#.utf8)
        XCTAssertEqual(StreamChunkDecoder.extractErrorMessage(from: geminiArrayErr, statusCode: 400), "API key not valid.")

        let detailErr = Data(#"{"detail":"Rate limited"}"#.utf8)
        XCTAssertEqual(StreamChunkDecoder.extractErrorMessage(from: detailErr, statusCode: 429), "Rate limited")

        let plain = Data("Bad gateway".utf8)
        XCTAssertEqual(StreamChunkDecoder.extractErrorMessage(from: plain, statusCode: 502), "Bad gateway")
    }

    // MARK: - Sync & Redaction

    func testSyncEnvelopeRoundTripAndConflictResolution() throws {
        let profile = APIProfile(name: "DeepSeek", protocolKind: .openAICompatible, baseURL: "https://api.deepseek.com", model: "deepseek-chat")
        let preset = AssistantPreset.defaultPresets()[0]
        let t1 = Date(timeIntervalSince1970: 1_700_000_000)
        let t2 = Date(timeIntervalSince1970: 1_700_000_100)

        let envelope = SyncEnvelope(
            updatedAt: t2,
            profiles: [SyncedProfileItem(profile: profile, apiKey: "sk-secret-9999")],
            activeProfileID: profile.id,
            presets: [preset],
            activePresetID: preset.id,
            maxContextTurns: 6,
            autoSpeakReplies: true
        )
        let encoded = try SyncCodec.encode(envelope)
        let decoded = try SyncCodec.decode(encoded)
        XCTAssertEqual(decoded, envelope)

        XCTAssertTrue(SyncCodec.shouldApply(incoming: decoded, currentUpdatedAt: nil))
        XCTAssertTrue(SyncCodec.shouldApply(incoming: decoded, currentUpdatedAt: t1))
        XCTAssertTrue(SyncCodec.shouldApply(incoming: decoded, currentUpdatedAt: t2))
        XCTAssertFalse(SyncCodec.shouldApply(incoming: decoded, currentUpdatedAt: t2.addingTimeInterval(1)))
    }

    func testSyncCodecRejectsFutureSchemaVersionAndRedactsKeys() {
        let json = Data(#"{"schemaVersion":99,"updatedAt":"2026-01-01T00:00:00Z","profiles":[],"presets":[],"maxContextTurns":4,"autoSpeakReplies":false}"#.utf8)
        XCTAssertThrowsError(try SyncCodec.decode(json))

        XCTAssertEqual(SyncCodec.redactedKey(""), "未设置")
        XCTAssertEqual(SyncCodec.redactedKey("123456"), "••••••")
        XCTAssertEqual(SyncCodec.redactedKey("sk-1234567890abcd"), "sk-1••••abcd")
    }

    // MARK: - Conversation Helper

    func testConversationTrimContextAndTitle() {
        let messages: [ChatMessage] = (1...6).flatMap { idx in
            [
                ChatMessage(role: .user, content: "Q\(idx)"),
                ChatMessage(role: .assistant, content: "A\(idx)")
            ]
        } + [ChatMessage(role: .assistant, content: "boom", isError: true)]

        let trimmed = ConversationHelper.trimContext(messages: messages, maxTurns: 2)
        XCTAssertEqual(trimmed.map(\.content), ["Q5", "A5", "Q6", "A6"])

        let charLimitedTwo = ConversationHelper.trimContext(
            messages: [
                ChatMessage(role: .user, content: String(repeating: "a", count: 50)),
                ChatMessage(role: .assistant, content: String(repeating: "b", count: 50)),
                ChatMessage(role: .user, content: "short")
            ],
            maxTurns: 5,
            maxCharacters: 60
        )
        XCTAssertEqual(charLimitedTwo.map(\.content), [String(repeating: "b", count: 50), "short"])

        let charLimitedOne = ConversationHelper.trimContext(
            messages: [
                ChatMessage(role: .user, content: String(repeating: "a", count: 50)),
                ChatMessage(role: .assistant, content: String(repeating: "b", count: 50)),
                ChatMessage(role: .user, content: "short")
            ],
            maxTurns: 5,
            maxCharacters: 40
        )
        XCTAssertEqual(charLimitedOne.map(\.content), ["short"])

        XCTAssertEqual(ConversationHelper.generateTitle(from: "  你好\n  世界  "), "你好 世界")
        XCTAssertEqual(ConversationHelper.generateTitle(from: "这是一段非常非常非常长而且需要截断的提问标题", maxLength: 8), "这是一段非常非常…")
        XCTAssertEqual(ConversationHelper.generateTitle(from: "   "), "新对话")
    }
}
