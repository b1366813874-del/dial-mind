import Foundation

/// Wire protocol spoken by an API endpoint.
public enum APIProtocolKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case openAICompatible = "openai_compatible"
    case geminiNative = "gemini_native"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .openAICompatible:
            return "OpenAI 兼容"
        case .geminiNative:
            return "Gemini 原生"
        }
    }
}

/// Built-in provider template to accelerate API setup on iPhone and Apple Watch.
public struct ProviderTemplate: Identifiable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let shortName: String
    public let protocolKind: APIProtocolKind
    public let baseURL: String
    public let defaultModel: String
    public let suggestedModels: [String]
    public let keyPlaceholder: String
    public let note: String

    public init(
        id: String,
        name: String,
        shortName: String,
        protocolKind: APIProtocolKind,
        baseURL: String,
        defaultModel: String,
        suggestedModels: [String],
        keyPlaceholder: String,
        note: String
    ) {
        self.id = id
        self.name = name
        self.shortName = shortName
        self.protocolKind = protocolKind
        self.baseURL = baseURL
        self.defaultModel = defaultModel
        self.suggestedModels = suggestedModels
        self.keyPlaceholder = keyPlaceholder
        self.note = note
    }

    public static let all: [ProviderTemplate] = [
        ProviderTemplate(
            id: "openai",
            name: "OpenAI",
            shortName: "OpenAI",
            protocolKind: .openAICompatible,
            baseURL: "https://api.openai.com/v1",
            defaultModel: "gpt-4o-mini",
            suggestedModels: ["gpt-4o-mini", "gpt-4o", "o3-mini"],
            keyPlaceholder: "sk-...",
            note: "官方 OpenAI 接口，兼容大多数代理中转地址"
        ),
        ProviderTemplate(
            id: "deepseek",
            name: "DeepSeek",
            shortName: "DeepSeek",
            protocolKind: .openAICompatible,
            baseURL: "https://api.deepseek.com",
            defaultModel: "deepseek-chat",
            suggestedModels: ["deepseek-chat", "deepseek-reasoner"],
            keyPlaceholder: "sk-...",
            note: "中文体验优秀，支持 deepseek-reasoner 思考过程展示"
        ),
        ProviderTemplate(
            id: "gemini",
            name: "Google Gemini",
            shortName: "Gemini",
            protocolKind: .geminiNative,
            baseURL: "https://generativelanguage.googleapis.com",
            defaultModel: "gemini-2.5-flash",
            suggestedModels: ["gemini-2.5-flash", "gemini-2.5-pro", "gemini-2.0-flash"],
            keyPlaceholder: "AIza...",
            note: "使用 Google Gemini 原生 SSE 接口与 x-goog-api-key 鉴权"
        ),
        ProviderTemplate(
            id: "siliconflow",
            name: "硅基流动 SiliconFlow",
            shortName: "SiliconFlow",
            protocolKind: .openAICompatible,
            baseURL: "https://api.siliconflow.cn/v1",
            defaultModel: "Qwen/Qwen2.5-7B-Instruct",
            suggestedModels: [
                "Qwen/Qwen2.5-7B-Instruct",
                "deepseek-ai/DeepSeek-V3",
                "deepseek-ai/DeepSeek-R1"
            ],
            keyPlaceholder: "sk-...",
            note: "国内直连速度快，聚合 Qwen 与 DeepSeek 系列模型"
        ),
        ProviderTemplate(
            id: "openrouter",
            name: "OpenRouter",
            shortName: "OpenRouter",
            protocolKind: .openAICompatible,
            baseURL: "https://openrouter.ai/api/v1",
            defaultModel: "openai/gpt-4o-mini",
            suggestedModels: [
                "openai/gpt-4o-mini",
                "anthropic/claude-sonnet-4",
                "google/gemini-2.5-flash"
            ],
            keyPlaceholder: "sk-or-v1-...",
            note: "单一 API Key 切换全球主流大模型"
        ),
        ProviderTemplate(
            id: "custom",
            name: "自定义 / OneAPI / Ollama",
            shortName: "自定义",
            protocolKind: .openAICompatible,
            baseURL: "http://192.168.1.10:11434/v1",
            defaultModel: "qwen2.5:7b",
            suggestedModels: ["gpt-4o-mini", "qwen2.5:7b", "llama3.2"],
            keyPlaceholder: "本地服务可留空",
            note: "支持 OneAPI、NewAPI、LM Studio、Ollama 等局域网或自建端点"
        )
    ]

    public func makeProfile(name: String? = nil) -> APIProfile {
        APIProfile(
            name: name ?? self.name,
            protocolKind: protocolKind,
            baseURL: baseURL,
            model: defaultModel
        )
    }
}

/// Non-secret configuration for an API provider profile. API keys live in Keychain.
public struct APIProfile: Codable, Identifiable, Equatable, Hashable, Sendable {
    public var id: UUID
    public var name: String
    public var protocolKind: APIProtocolKind
    public var baseURL: String
    public var model: String
    public var temperature: Double
    public var maxTokens: Int
    public var streamingEnabled: Bool
    public var customHeaders: [String: String]

    public init(
        id: UUID = UUID(),
        name: String,
        protocolKind: APIProtocolKind,
        baseURL: String,
        model: String,
        temperature: Double = 0.7,
        maxTokens: Int = 1024,
        streamingEnabled: Bool = true,
        customHeaders: [String: String] = [:]
    ) {
        self.id = id
        self.name = name
        self.protocolKind = protocolKind
        self.baseURL = baseURL
        self.model = model
        self.temperature = temperature
        self.maxTokens = maxTokens
        self.streamingEnabled = streamingEnabled
        self.customHeaders = customHeaders
    }

    public static func defaultProfiles() -> [APIProfile] {
        [
            APIProfile(
                name: "DeepSeek",
                protocolKind: .openAICompatible,
                baseURL: "https://api.deepseek.com",
                model: "deepseek-chat",
                temperature: 0.7,
                maxTokens: 1024,
                streamingEnabled: true
            ),
            APIProfile(
                name: "OpenAI",
                protocolKind: .openAICompatible,
                baseURL: "https://api.openai.com/v1",
                model: "gpt-4o-mini",
                temperature: 0.7,
                maxTokens: 1024,
                streamingEnabled: true
            )
        ]
    }
}

/// Reusable system prompt preset tailored for quick Apple Watch interactions.
public struct AssistantPreset: Codable, Identifiable, Equatable, Hashable, Sendable {
    public var id: UUID
    public var name: String
    public var systemIcon: String
    public var systemPrompt: String
    public var quickStarters: [String]

    public init(
        id: UUID = UUID(),
        name: String,
        systemIcon: String,
        systemPrompt: String,
        quickStarters: [String] = []
    ) {
        self.id = id
        self.name = name
        self.systemIcon = systemIcon
        self.systemPrompt = systemPrompt
        self.quickStarters = quickStarters
    }

    public static func defaultPresets() -> [AssistantPreset] {
        [
            AssistantPreset(
                name: "腕上速答",
                systemIcon: "bolt.fill",
                systemPrompt: "你是运行在 Apple Watch 上的简洁 AI 助手。请用清晰、直接、适合小屏幕快速阅读的中文回答，优先给出结论，避免冗长铺垫。",
                quickStarters: [
                    "总结一下今天要专注的三件事",
                    "帮我写一句简短的晚安消息",
                    "快速解释什么是量子纠缠"
                ]
            ),
            AssistantPreset(
                name: "随身翻译",
                systemIcon: "globe",
                systemPrompt: "你是一位专业的中英互译助手。用户输入中文则翻译为地道自然的英文，输入外文则翻译为流畅准确的中文，仅在必要时补充一条简短用法说明。",
                quickStarters: [
                    "帮我把“稍后回你电话”翻成英文",
                    "翻译：Could you double-check the schedule?"
                ]
            ),
            AssistantPreset(
                name: "灵感整理",
                systemIcon: "sparkles",
                systemPrompt: "你是随身灵感记录助手。请把用户口述的零散想法整理成 2–4 条简洁要点，并给出 1 条下一步行动建议。",
                quickStarters: [
                    "周末想学做一道快手菜",
                    "整理一个 30 分钟晚间锻炼计划"
                ]
            ),
            AssistantPreset(
                name: "百科问答",
                systemIcon: "book.closed.fill",
                systemPrompt: "你是严谨的百科顾问。请用准确的事实和通俗类比回答问题；如果存在不确定性，请直接说明。",
                quickStarters: [
                    "为什么天空是蓝色的？",
                    "咖啡因大约多久起效？"
                ]
            )
        ]
    }
}

public enum ChatRole: String, Codable, Sendable {
    case system
    case user
    case assistant
}

public struct ChatMessage: Codable, Identifiable, Equatable, Sendable {
    public var id: UUID
    public var role: ChatRole
    public var content: String
    public var reasoning: String?
    public var timestamp: Date
    public var isError: Bool

    public init(
        id: UUID = UUID(),
        role: ChatRole,
        content: String,
        reasoning: String? = nil,
        timestamp: Date = Date(),
        isError: Bool = false
    ) {
        self.id = id
        self.role = role
        self.content = content
        self.reasoning = reasoning
        self.timestamp = timestamp
        self.isError = isError
    }
}

public struct ChatSession: Codable, Identifiable, Equatable, Sendable {
    public var id: UUID
    public var title: String
    public var profileID: UUID?
    public var presetID: UUID?
    public var messages: [ChatMessage]
    public var updatedAt: Date

    public init(
        id: UUID = UUID(),
        title: String = "新对话",
        profileID: UUID? = nil,
        presetID: UUID? = nil,
        messages: [ChatMessage] = [],
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.title = title
        self.profileID = profileID
        self.presetID = presetID
        self.messages = messages
        self.updatedAt = updatedAt
    }
}

/// Platform-independent description of an outbound HTTP request.
public struct HTTPRequestSpec: Equatable, Sendable {
    public let url: URL
    public let method: String
    public let headers: [String: String]
    public let body: Data

    public init(url: URL, method: String = "POST", headers: [String: String], body: Data) {
        self.url = url
        self.method = method
        self.headers = headers
        self.body = body
    }
}

/// Incremental piece of text or reasoning returned by a streaming or non-streaming call.
public struct StreamDelta: Equatable, Sendable {
    public let content: String
    public let reasoning: String
    public let isDone: Bool

    public init(content: String = "", reasoning: String = "", isDone: Bool = false) {
        self.content = content
        self.reasoning = reasoning
        self.isDone = isDone
    }

    public var isEmpty: Bool {
        content.isEmpty && reasoning.isEmpty && !isDone
    }
}

/// Errors surfaced cleanly to both iPhone and Apple Watch UIs.
public enum DialMindError: Error, LocalizedError, Equatable, Sendable {
    case invalidBaseURL(String)
    case emptyModel
    case missingAPIKey(String)
    case invalidResponse(String)
    case httpError(statusCode: Int, message: String)
    case encodingError(String)
    case syncError(String)

    public var errorDescription: String? {
        switch self {
        case .invalidBaseURL(let raw):
            return "API 地址无效：\(raw)"
        case .emptyModel:
            return "请先填写模型名称（例如 deepseek-chat 或 gpt-4o-mini）。"
        case .missingAPIKey(let profileName):
            return "“\(profileName)” 尚未填写 API Key。请在 iPhone 端配置后同步，或在手表端手动填写。"
        case .invalidResponse(let detail):
            return "服务器返回了无法解析的响应：\(detail)"
        case .httpError(let statusCode, let message):
            return "请求失败 (HTTP \(statusCode))：\(message)"
        case .encodingError(let detail):
            return "请求编码失败：\(detail)"
        case .syncError(let detail):
            return "同步失败：\(detail)"
        }
    }
}
