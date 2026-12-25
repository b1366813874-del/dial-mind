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
        let t1 = Date(timeIntervalSince1970: 1_700_000_000.123)
        let t2 = Date(timeIntervalSince1970: 1_700_000_000.456)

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
        let jsonText = try XCTUnwrap(String(data: encoded, encoding: .utf8))
        XCTAssertTrue(jsonText.contains(".456Z"), "Expected millisecond precision in ISO-8601 timestamp, got: \(jsonText)")

        let decoded = try SyncCodec.decode(encoded)
        XCTAssertEqual(decoded.updatedAt.timeIntervalSince1970, t2.timeIntervalSince1970, accuracy: 0.001)
        XCTAssertEqual(decoded.profiles, envelope.profiles)
        XCTAssertEqual(decoded.presets, envelope.presets)

        XCTAssertTrue(SyncCodec.shouldApply(incoming: decoded, currentUpdatedAt: nil))
        XCTAssertTrue(SyncCodec.shouldApply(incoming: decoded, currentUpdatedAt: t1))
        XCTAssertFalse(SyncCodec.shouldApply(incoming: decoded, currentUpdatedAt: decoded.updatedAt))
        XCTAssertFalse(SyncCodec.shouldApply(incoming: decoded, currentUpdatedAt: t2.addingTimeInterval(0.001)))
    }

    func testSyncCodecDecodesLegacyWholeSecondTimestampAndRedactsKeys() throws {
        let legacyJSON = Data(#"{"schemaVersion":1,"updatedAt":"2026-01-01T00:00:00Z","profiles":[],"presets":[],"maxContextTurns":4,"autoSpeakReplies":false}"#.utf8)
        let decoded = try SyncCodec.decode(legacyJSON)
        XCTAssertEqual(decoded.maxContextTurns, 4)

        let futureJSON = Data(#"{"schemaVersion":99,"updatedAt":"2026-01-01T00:00:00Z","profiles":[],"presets":[],"maxContextTurns":4,"autoSpeakReplies":false}"#.utf8)
        XCTAssertThrowsError(try SyncCodec.decode(futureJSON))

        XCTAssertEqual(SyncCodec.redactedKey(""), "未设置")
        XCTAssertEqual(SyncCodec.redactedKey("123456"), "••••••")
        XCTAssertEqual(SyncCodec.redactedKey("sk-1234567890abcd"), "sk-1••••abcd")
    }

    // MARK: - Reasoning Models & Gemini Role Rules

    func testOpenAIReasoningModelUsesMaxCompletionTokensWithoutTemperature() throws {
        for model in ["o1", "o3-mini", "openai/o4-mini"] {
            let profile = APIProfile(
                name: "Reasoning",
                protocolKind: .openAICompatible,
                baseURL: "https://api.openai.com/v1",
                model: model,
                temperature: 0.7,
                maxTokens: 1024
            )
            let spec = try EndpointBuilder.buildChatRequest(
                profile: profile,
                apiKey: "sk-test",
                systemPrompt: "Be concise",
                messages: [ChatMessage(role: .user, content: "Hello")]
            )
            let json = try XCTUnwrap(JSONSerialization.jsonObject(with: spec.body) as? [String: Any])
            XCTAssertEqual(json["max_completion_tokens"] as? Int, 1024, "Expected max_completion_tokens for \(model)")
            XCTAssertNil(json["max_tokens"], "Did not expect max_tokens for \(model)")
            XCTAssertNil(json["temperature"], "Did not expect temperature for \(model)")
        }
    }

    func testConnectionTestBudgetForReasoningModels() throws {
        let o3 = APIProfile(name: "O3", protocolKind: .openAICompatible, baseURL: "https://api.openai.com/v1", model: "o3-mini")
        let o3Spec = try EndpointBuilder.buildConnectionTestRequest(profile: o3, apiKey: "sk-test")
        let o3JSON = try XCTUnwrap(JSONSerialization.jsonObject(with: o3Spec.body) as? [String: Any])
        XCTAssertEqual(o3JSON["max_completion_tokens"] as? Int, 128)
        XCTAssertNil(o3JSON["temperature"])

        let r1 = APIProfile(name: "R1", protocolKind: .openAICompatible, baseURL: "https://api.deepseek.com", model: "deepseek-reasoner")
        let r1Spec = try EndpointBuilder.buildConnectionTestRequest(profile: r1, apiKey: "sk-test")
        let r1JSON = try XCTUnwrap(JSONSerialization.jsonObject(with: r1Spec.body) as? [String: Any])
        XCTAssertEqual(r1JSON["max_tokens"] as? Int, 128)
        XCTAssertNil(r1JSON["temperature"])

        let gem = APIProfile(name: "Gemini", protocolKind: .geminiNative, baseURL: "https://generativelanguage.googleapis.com", model: "gemini-2.5-flash")
        let gemSpec = try EndpointBuilder.buildConnectionTestRequest(profile: gem, apiKey: "AIza-test")
        let gemJSON = try XCTUnwrap(JSONSerialization.jsonObject(with: gemSpec.body) as? [String: Any])
        let genConfig = try XCTUnwrap(gemJSON["generationConfig"] as? [String: Any])
        XCTAssertEqual(genConfig["maxOutputTokens"] as? Int, 128)
        XCTAssertNil(genConfig["temperature"])
    }

    func testGeminiThoughtPartsSeparatedFromContent() throws {
        let payload = #"{"candidates":[{"content":{"parts":[{"text":"内部推理步骤","thought":true},{"text":"最终答案"}]},"finishReason":"STOP"}]}"#
        let sseDelta = StreamChunkDecoder.decodeSSEPayload(payload, protocolKind: .geminiNative)
        XCTAssertEqual(sseDelta?.reasoning, "内部推理步骤")
        XCTAssertEqual(sseDelta?.content, "最终答案")
        XCTAssertEqual(sseDelta?.isDone, true)

        let full = try StreamChunkDecoder.decodeNonStreamingResponse(Data(payload.utf8), protocolKind: .geminiNative)
        XCTAssertEqual(full.reasoning, "内部推理步骤")
        XCTAssertEqual(full.content, "最终答案")
    }

    func testOpenAIThinkTagSplittingNonStreamingRawSSEAndCrossChunk() throws {
        let body = Data(#"{"choices":[{"message":{"content":"<think>先分析一下</think>\n\n最终回答"}}]}"#.utf8)
        let full = try StreamChunkDecoder.decodeNonStreamingResponse(body, protocolKind: .openAICompatible)
        XCTAssertEqual(full.reasoning, "先分析一下")
        XCTAssertEqual(full.content, "最终回答")

        // Streaming SSE payloads stay untouched; APIClient feeds them into a stateful ThinkTagSplitter.
        let inlineSSE = #"{"choices":[{"delta":{"content":"<THINK>单块思考</THINK>\n正文"}}]}"#
        let inlineDelta = StreamChunkDecoder.decodeSSEPayload(inlineSSE, protocolKind: .openAICompatible)
        XCTAssertEqual(inlineDelta?.reasoning, "")
        XCTAssertEqual(inlineDelta?.content, "<THINK>单块思考</THINK>\n正文")

        var splitter = ThinkTagSplitter()
        let chunks = ["<th", "ink>跨块", "推理内容</th", "ink>\n\n你好", "世界"]
        var totalContent = ""
        var totalReasoning = ""
        for chunk in chunks {
            let out = splitter.feed(chunk)
            totalContent += out.content
            totalReasoning += out.reasoning
        }
        let tail = splitter.finish()
        totalContent += tail.content
        totalReasoning += tail.reasoning
        XCTAssertEqual(totalReasoning, "跨块推理内容")
        XCTAssertEqual(totalContent, "你好世界")

        var multiBlockSplitter = ThinkTagSplitter()
        let multiChunks = [
            "<think>第一段",
            "补充</think>\n中间正文\n<think>第二段",
            "收尾</think>\n最终正文"
        ]
        var multiContent = ""
        var multiReasoning = ""
        for chunk in multiChunks {
            let out = multiBlockSplitter.feed(chunk)
            multiContent += out.content
            multiReasoning += out.reasoning
        }
        let multiTail = multiBlockSplitter.finish()
        multiContent += multiTail.content
        multiReasoning += multiTail.reasoning
        XCTAssertEqual(multiReasoning, "第一段补充第二段收尾")
        XCTAssertEqual(multiContent, "中间正文\n\n最终正文")
    }

    func testGeminiMergesAdjacentRolesAndDropsLeadingAssistant() throws {
        let profile = APIProfile(
            name: "Gemini",
            protocolKind: .geminiNative,
            baseURL: "https://generativelanguage.googleapis.com",
            model: "gemini-2.5-flash"
        )
        let spec = try EndpointBuilder.buildChatRequest(
            profile: profile,
            apiKey: "AIza-test",
            systemPrompt: nil,
            messages: [
                ChatMessage(role: .assistant, content: "dangling"),
                ChatMessage(role: .user, content: "u1"),
                ChatMessage(role: .user, content: "u2"),
                ChatMessage(role: .assistant, content: "m1"),
                ChatMessage(role: .assistant, content: "m2"),
                ChatMessage(role: .user, content: "u3")
            ]
        )
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: spec.body) as? [String: Any])
        let contents = try XCTUnwrap(json["contents"] as? [[String: Any]])
        XCTAssertEqual(contents.count, 3)
        XCTAssertEqual(contents[0]["role"] as? String, "user")
        XCTAssertEqual((contents[0]["parts"] as? [[String: String]])?.map { $0["text"] }, ["u1", "u2"])
        XCTAssertEqual(contents[1]["role"] as? String, "model")
        XCTAssertEqual((contents[1]["parts"] as? [[String: String]])?.map { $0["text"] }, ["m1", "m2"])
        XCTAssertEqual(contents[2]["role"] as? String, "user")
    }

    func testSSEParserFeedLineDirect() {
        var parser = SSEParser()
        XCTAssertNil(parser.feedLine(Data(": ping\r".utf8)))
        XCTAssertNil(parser.feedLine(Data("data: {\"ok\":true}\r".utf8)))
        XCTAssertEqual(parser.feedLine(Data()), "{\"ok\":true}")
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

        // When character budget leaves a leading assistant message, it must be dropped.
        let charLimitedTwo = ConversationHelper.trimContext(
            messages: [
                ChatMessage(role: .user, content: String(repeating: "a", count: 50)),
                ChatMessage(role: .assistant, content: String(repeating: "b", count: 50)),
                ChatMessage(role: .user, content: "short")
            ],
            maxTurns: 5,
            maxCharacters: 60
        )
        XCTAssertEqual(charLimitedTwo.map(\.content), ["short"])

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

    // MARK: - SentenceStreamSplitter

    func testSentenceStreamSplitterChineseAndEnglishPunctuation() {
        var splitter = SentenceStreamSplitter()
        let first = splitter.feed("你好世界！今天天气真不错。有什么需要帮忙的吗？请随时告诉我；")
        XCTAssertEqual(first, [
            "你好世界！",
            "今天天气真不错。",
            "有什么需要帮忙的吗？",
            "请随时告诉我；"
        ])

        let second = splitter.feed("Hello there! How are you? Fine. ")
        XCTAssertEqual(second, [
            "Hello there!",
            "How are you?",
            "Fine."
        ])

        let third = splitter.feed("First line\nSecond line")
        XCTAssertEqual(third, ["First line"])
        XCTAssertEqual(splitter.finish(), ["Second line"])
    }

    func testSentenceStreamSplitterProtectsDecimalsVersionsAbbreviationsAndLists() {
        var decimals = SentenceStreamSplitter()
        XCTAssertEqual(decimals.feed("圆周率约是 3."), [])
        XCTAssertEqual(decimals.feed("14159，"), [])
        XCTAssertEqual(decimals.feed("版本 v1."), [])
        XCTAssertEqual(decimals.feed("0.2 已发布。"), ["圆周率约是 3.14159，版本 v1.0.2 已发布。"])
        XCTAssertEqual(decimals.finish(), [])

        var abbrev = SentenceStreamSplitter()
        XCTAssertEqual(
            abbrev.feed("Dr. Smith said e.g. SwiftUI works well in the U.S. market. "),
            ["Dr. Smith said e.g. SwiftUI works well in the U.S. market."]
        )
        XCTAssertEqual(abbrev.finish(), [])

        var ellipsisAndURL = SentenceStreamSplitter()
        XCTAssertEqual(
            ellipsisAndURL.feed("Wait... really? Visit https://example.com/a?x=1 now."),
            ["Wait... really?"]
        )
        XCTAssertEqual(ellipsisAndURL.finish(), ["Visit https://example.com/a?x=1 now."])

        var numberedList = SentenceStreamSplitter()
        XCTAssertEqual(numberedList.feed("1. 第一步\n2. 第二步"), ["1. 第一步"])
        XCTAssertEqual(numberedList.finish(), ["2. 第二步"])
    }

    func testSentenceStreamSplitterMergesShortFragmentsAndFlushesOnNewlineOrFinish() {
        var shortMerge = SentenceStreamSplitter()
        XCTAssertEqual(shortMerge.feed("好。"), [])
        XCTAssertEqual(shortMerge.feed("今天开始。"), ["好。今天开始。"])
        XCTAssertEqual(shortMerge.feed("Hi!"), [])
        XCTAssertEqual(shortMerge.feed("Ready?"), ["Hi! Ready?"])
        XCTAssertEqual(shortMerge.finish(), [])

        var heading = SentenceStreamSplitter()
        XCTAssertEqual(heading.feed("# 标题\n正文内容"), ["标题"])
        XCTAssertEqual(heading.finish(), ["正文内容"])

        var trailingShort = SentenceStreamSplitter()
        XCTAssertEqual(trailingShort.feed("嗯。"), [])
        XCTAssertEqual(trailingShort.finish(), ["嗯。"])
    }

    func testSentenceStreamSplitterSanitizesMarkdownAndCrossChunkBoundaries() {
        XCTAssertEqual(
            SentenceStreamSplitter.sanitizeForSpeech("**粗体** __下划线__ `代码` [链接](https://example.com) *斜体* 2 * 3"),
            "粗体 下划线 代码 链接 斜体 2 * 3"
        )
        XCTAssertEqual(SentenceStreamSplitter.sanitizeForSpeech("# 标题"), "标题")
        XCTAssertEqual(SentenceStreamSplitter.sanitizeForSpeech("- 列表项"), "列表项")
        XCTAssertEqual(SentenceStreamSplitter.sanitizeForSpeech("```swift"), "")

        let sample = "```swift\nlet x = 1\n```\n- **你好**，这是 `3.14` 和 *重点*！\n# 总结\n查看 [文档](https://example.com/docs) 吧。"
        var splitter = SentenceStreamSplitter()
        var collected: [String] = []
        var cursor = sample.startIndex
        while cursor < sample.endIndex {
            let next = sample.index(cursor, offsetBy: 2, limitedBy: sample.endIndex) ?? sample.endIndex
            collected.append(contentsOf: splitter.feed(String(sample[cursor..<next])))
            cursor = next
        }
        collected.append(contentsOf: splitter.finish())
        XCTAssertEqual(collected, [
            "let x = 1",
            "你好，这是 3.14 和 重点！",
            "总结",
            "查看 文档 吧。"
        ])

        var singleAsterisk = SentenceStreamSplitter()
        XCTAssertEqual(singleAsterisk.feed("你好世界。*重点*来了。"), ["你好世界。", "重点来了。"])
        XCTAssertEqual(singleAsterisk.finish(), [])
    }
}
