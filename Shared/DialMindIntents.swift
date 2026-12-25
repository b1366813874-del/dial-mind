import AppIntents
import Foundation
import DialMindCore

struct AskDialMindIntent: AppIntent {
    static let title: LocalizedStringResource = "问一下腕智"
    static let description = IntentDescription("向当前激活的 AI 模型提问，直接通过 Siri 或快捷指令返回回答。")
    static let openAppWhenRun: Bool = false

    @Parameter(
        title: "提问内容",
        description: "想发送给 AI 的问题",
        requestValueDialog: IntentDialog("想问腕智什么？")
    )
    var prompt: String

    static var parameterSummary: some ParameterSummary {
        Summary("向腕智提问 \(\.$prompt)")
    }

    init() {}

    init(prompt: String) {
        self.prompt = prompt
    }

    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        let trimmedPrompt = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedPrompt.isEmpty else {
            let message = "请提供想提问的内容。"
            return .result(value: message, dialog: IntentDialog(stringLiteral: message))
        }

        let snapshot = AppState.loadPersistedSnapshot()
        let profile = Self.resolveActiveProfile(from: snapshot)
        guard let profile else {
            let message = "尚未配置 API，请先打开 DialMind 完成设置。"
            return .result(value: message, dialog: IntentDialog(stringLiteral: message))
        }

        let apiKey = KeychainStore.load(for: profile.id).trimmingCharacters(in: .whitespacesAndNewlines)
        if apiKey.isEmpty {
            let isLocal: Bool
            if let url = try? EndpointBuilder.resolveURL(for: profile, streaming: false),
               let host = url.host {
                isLocal = EndpointBuilder.isLocalHost(host)
            } else {
                isLocal = false
            }
            if !isLocal {
                let message = "尚未为「\(profile.name)」配置 API Key，请先打开 DialMind 填写。"
                return .result(value: message, dialog: IntentDialog(stringLiteral: message))
            }
        }

        let systemPrompt = Self.resolveActivePreset(from: snapshot)?.systemPrompt
        let config = URLSessionConfiguration.ephemeral
        config.waitsForConnectivity = false
        config.timeoutIntervalForRequest = 20
        config.timeoutIntervalForResource = 20
        let session = URLSession(configuration: config)
        defer { session.finishTasksAndInvalidate() }

        let client = APIClient(session: session)
        do {
            let delta = try await client.sendChatOnce(
                profile: profile,
                apiKey: apiKey,
                systemPrompt: systemPrompt,
                messages: [ChatMessage(role: .user, content: trimmedPrompt)],
                timeoutInterval: 20
            )
            let answer = delta.content.trimmingCharacters(in: .whitespacesAndNewlines)
            if answer.isEmpty {
                let hasReasoning = !delta.reasoning.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                if hasReasoning {
                    let message = "（思考已完成，无正文输出）"
                    return .result(value: message, dialog: "思考已完成，但模型未输出正文。")
                }
                let message = "模型未返回有效内容，请稍后再试。"
                return .result(value: message, dialog: IntentDialog(stringLiteral: message))
            }
            let spoken = SentenceStreamSplitter.sanitizeForSpeech(answer)
            let dialogText = spoken.isEmpty ? answer : spoken
            return .result(value: answer, dialog: IntentDialog(stringLiteral: dialogText))
        } catch {
            let message = "请求失败：\(error.localizedDescription)"
            return .result(value: message, dialog: IntentDialog(stringLiteral: message))
        }
    }

    private static func resolveActiveProfile(from snapshot: AppSnapshot?) -> APIProfile? {
        if let snapshot {
            if let activeID = snapshot.activeProfileID,
               let active = snapshot.profiles.first(where: { $0.id == activeID }) {
                return active
            }
            if let first = snapshot.profiles.first {
                return first
            }
        }
        return APIProfile.defaultProfiles().first
    }

    private static func resolveActivePreset(from snapshot: AppSnapshot?) -> AssistantPreset? {
        if let snapshot {
            if let activeID = snapshot.activePresetID,
               let active = snapshot.presets.first(where: { $0.id == activeID }) {
                return active
            }
            if let first = snapshot.presets.first {
                return first
            }
        }
        return AssistantPreset.defaultPresets().first
    }
}

struct OpenDialMindIntent: AppIntent {
    static let title: LocalizedStringResource = "打开腕智新对话"
    static let description = IntentDescription("一键打开 DialMind 并开启新对话，适合绑定到 Apple Watch Ultra 操作按钮。")
    static let openAppWhenRun: Bool = true

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult {
        LaunchActionBridge.shared.trigger(.newChat)
        return .result()
    }
}

struct DialMindShortcuts: AppShortcutsProvider {
    static var shortcutTileColor: ShortcutTileColor { .teal }

    @AppShortcutsBuilder
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: AskDialMindIntent(),
            phrases: [
                "问一下 \(.applicationName)",
                "用 \(.applicationName) 提问",
                "向 \(.applicationName) 提问"
            ],
            shortTitle: "问一下腕智",
            systemImageName: "sparkles"
        )
        AppShortcut(
            intent: OpenDialMindIntent(),
            phrases: [
                "打开 \(.applicationName)",
                "用 \(.applicationName) 开始新对话"
            ],
            shortTitle: "打开腕智",
            systemImageName: "mic.fill"
        )
    }
}
