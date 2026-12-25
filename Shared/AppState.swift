import Foundation
import Observation
import DialMindCore

struct AppSnapshot: Codable, Sendable {
    var profiles: [APIProfile]
    var activeProfileID: UUID?
    var presets: [AssistantPreset]
    var activePresetID: UUID?
    var sessions: [ChatSession]
    var activeSessionID: UUID?
    var maxContextTurns: Int
    var autoSpeakReplies: Bool
    var lastSyncUpdatedAt: Date?
    var hasInitializedDefaults: Bool

    init(
        profiles: [APIProfile],
        activeProfileID: UUID?,
        presets: [AssistantPreset],
        activePresetID: UUID?,
        sessions: [ChatSession],
        activeSessionID: UUID?,
        maxContextTurns: Int,
        autoSpeakReplies: Bool,
        lastSyncUpdatedAt: Date?,
        hasInitializedDefaults: Bool = true
    ) {
        self.profiles = profiles
        self.activeProfileID = activeProfileID
        self.presets = presets
        self.activePresetID = activePresetID
        self.sessions = sessions
        self.activeSessionID = activeSessionID
        self.maxContextTurns = maxContextTurns
        self.autoSpeakReplies = autoSpeakReplies
        self.lastSyncUpdatedAt = lastSyncUpdatedAt
        self.hasInitializedDefaults = hasInitializedDefaults
    }

    enum CodingKeys: String, CodingKey {
        case profiles
        case activeProfileID
        case presets
        case activePresetID
        case sessions
        case activeSessionID
        case maxContextTurns
        case autoSpeakReplies
        case lastSyncUpdatedAt
        case hasInitializedDefaults
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        profiles = try container.decode([APIProfile].self, forKey: .profiles)
        activeProfileID = try container.decodeIfPresent(UUID.self, forKey: .activeProfileID)
        presets = try container.decode([AssistantPreset].self, forKey: .presets)
        activePresetID = try container.decodeIfPresent(UUID.self, forKey: .activePresetID)
        sessions = try container.decode([ChatSession].self, forKey: .sessions)
        activeSessionID = try container.decodeIfPresent(UUID.self, forKey: .activeSessionID)
        maxContextTurns = try container.decode(Int.self, forKey: .maxContextTurns)
        autoSpeakReplies = try container.decode(Bool.self, forKey: .autoSpeakReplies)
        lastSyncUpdatedAt = try container.decodeIfPresent(Date.self, forKey: .lastSyncUpdatedAt)
        hasInitializedDefaults = try container.decodeIfPresent(Bool.self, forKey: .hasInitializedDefaults)
            ?? (!profiles.isEmpty || !presets.isEmpty || lastSyncUpdatedAt != nil)
    }
}

private actor SnapshotPersistence {
    private var lastSavedGeneration: UInt64 = 0

    func save(_ snapshot: AppSnapshot, generation: UInt64, to url: URL) {
        guard generation > lastSavedGeneration else { return }
        lastSavedGeneration = generation
        let encoder = SyncCodec.makeJSONEncoder()
        if let data = try? encoder.encode(snapshot) {
            try? data.write(to: url, options: .atomic)
        }
    }
}

@MainActor
private final class StreamBuffer {
    var content = ""
    var reasoning = ""
    var hasFlushedInitial = false
    var flushTask: Task<Void, Never>?
}

@MainActor
@Observable
final class AppState {
    var profiles: [APIProfile] = []
    var activeProfileID: UUID?
    var presets: [AssistantPreset] = []
    var activePresetID: UUID?
    var sessions: [ChatSession] = []
    var activeSessionID: UUID?
    var maxContextTurns: Int = 6
    var autoSpeakReplies: Bool = false
    var lastSyncUpdatedAt: Date?

    var isStreaming: Bool = false
    var statusBanner: String?

    private var apiKeyCache: [UUID: String] = [:]

    @ObservationIgnored
    var onReplyCompleted: ((UUID, String) -> Void)?

    @ObservationIgnored
    var onReplyError: ((String) -> Void)?

    @ObservationIgnored
    var onSpeakSentence: ((UUID, String) -> Void)?

    @ObservationIgnored
    var onStopSpeaking: (() -> Void)?

    @ObservationIgnored
    private let apiClient = APIClient()

    @ObservationIgnored
    private let persistence = SnapshotPersistence()

    @ObservationIgnored
    private var streamTask: Task<Void, Never>?

    @ObservationIgnored
    private var activeStreamID: UUID?

    @ObservationIgnored
    private var saveGeneration: UInt64 = 0

    @ObservationIgnored
    private var hasInitializedDefaults: Bool = false

    @ObservationIgnored
    private var bannerDismissTask: Task<Void, Never>?

    @ObservationIgnored
    private weak var syncManager: WatchSyncManager?

    init() {
        loadSnapshot()
        ensureDefaults()
        preloadAPIKeys()
    }

    func attachSyncManager(_ manager: WatchSyncManager) {
        self.syncManager = manager
        manager.setReceiveHandler { [weak self] envelope in
            self?.applyIncomingSync(envelope) ?? false
        }
    }

    // MARK: - Status Banner

    func showStatusBanner(_ message: String, autoDismissSeconds: Double = 3.5) {
        bannerDismissTask?.cancel()
        statusBanner = message
        if autoDismissSeconds > 0 {
            let delayMs = Int(autoDismissSeconds * 1000)
            bannerDismissTask = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(delayMs))
                guard !Task.isCancelled else { return }
                self?.statusBanner = nil
            }
        }
    }

    func dismissStatusBanner() {
        bannerDismissTask?.cancel()
        bannerDismissTask = nil
        statusBanner = nil
    }

    // MARK: - Computed Properties

    var activeProfile: APIProfile? {
        profiles.first(where: { $0.id == activeProfileID }) ?? profiles.first
    }

    var activePreset: AssistantPreset? {
        presets.first(where: { $0.id == activePresetID }) ?? presets.first
    }

    var activeSession: ChatSession? {
        sessions.first(where: { $0.id == activeSessionID }) ?? sessions.first
    }

    var currentMessages: [ChatMessage] {
        activeSession?.messages ?? []
    }

    var activeAPIKeyConfigured: Bool {
        guard let profile = activeProfile else { return false }
        let key = apiKey(for: profile.id)
        if !key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return true
        }
        if let url = try? EndpointBuilder.resolveURL(for: profile, streaming: false),
           let host = url.host {
            return EndpointBuilder.isLocalHost(host)
        }
        return false
    }

    // MARK: - Keychain Cache Access

    func apiKey(for profileID: UUID) -> String {
        if let cached = apiKeyCache[profileID] {
            return cached
        }
        let loaded = KeychainStore.load(for: profileID)
        apiKeyCache[profileID] = loaded
        return loaded
    }

    private func preloadAPIKeys() {
        var cache: [UUID: String] = [:]
        for profile in profiles {
            cache[profile.id] = KeychainStore.load(for: profile.id)
        }
        apiKeyCache = cache
    }

    private func nextSyncTimestamp() -> Date {
        let now = Date()
        if let last = lastSyncUpdatedAt, now <= last {
            return last.addingTimeInterval(0.001)
        }
        return now
    }

    // MARK: - Profiles & Presets

    func upsertProfile(_ profile: APIProfile, apiKey: String, activate: Bool = false) {
        if let idx = profiles.firstIndex(where: { $0.id == profile.id }) {
            profiles[idx] = profile
        } else {
            profiles.append(profile)
        }
        let trimmedKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            try KeychainStore.save(apiKey: trimmedKey, for: profile.id)
            apiKeyCache[profile.id] = trimmedKey
        } catch {
            showStatusBanner(error.localizedDescription, autoDismissSeconds: 5)
        }
        if activate || activeProfileID == nil {
            activeProfileID = profile.id
            if let idx = sessions.firstIndex(where: { $0.id == activeSessionID }) {
                sessions[idx].profileID = profile.id
            }
        }
        lastSyncUpdatedAt = nextSyncTimestamp()
        persist()
        syncToWatch()
    }

    func deleteProfile(_ profile: APIProfile) {
        profiles.removeAll { $0.id == profile.id }
        KeychainStore.delete(for: profile.id)
        apiKeyCache.removeValue(forKey: profile.id)
        if activeProfileID == profile.id {
            activeProfileID = profiles.first?.id
        }
        lastSyncUpdatedAt = nextSyncTimestamp()
        persist()
        syncToWatch()
    }

    func selectProfile(_ id: UUID) {
        guard profiles.contains(where: { $0.id == id }) else { return }
        activeProfileID = id
        if let idx = sessions.firstIndex(where: { $0.id == activeSessionID }) {
            sessions[idx].profileID = id
        }
        lastSyncUpdatedAt = nextSyncTimestamp()
        persist()
        syncToWatch()
    }

    func upsertPreset(_ preset: AssistantPreset, activate: Bool = false) {
        if let idx = presets.firstIndex(where: { $0.id == preset.id }) {
            presets[idx] = preset
        } else {
            presets.append(preset)
        }
        if activate || activePresetID == nil {
            activePresetID = preset.id
            if let idx = sessions.firstIndex(where: { $0.id == activeSessionID }) {
                sessions[idx].presetID = preset.id
            }
        }
        lastSyncUpdatedAt = nextSyncTimestamp()
        persist()
        syncToWatch()
    }

    func deletePreset(_ preset: AssistantPreset) {
        presets.removeAll { $0.id == preset.id }
        if activePresetID == preset.id {
            activePresetID = presets.first?.id
        }
        lastSyncUpdatedAt = nextSyncTimestamp()
        persist()
        syncToWatch()
    }

    func selectPreset(_ id: UUID) {
        guard presets.contains(where: { $0.id == id }) else { return }
        activePresetID = id
        if let idx = sessions.firstIndex(where: { $0.id == activeSessionID }) {
            sessions[idx].presetID = id
        }
        lastSyncUpdatedAt = nextSyncTimestamp()
        persist()
        syncToWatch()
    }

    func updatePreferences(maxContextTurns: Int? = nil, autoSpeakReplies: Bool? = nil) {
        if let maxContextTurns {
            self.maxContextTurns = max(1, min(20, maxContextTurns))
        }
        if let autoSpeakReplies {
            self.autoSpeakReplies = autoSpeakReplies
            if !autoSpeakReplies {
                onStopSpeaking?()
            }
        }
        lastSyncUpdatedAt = nextSyncTimestamp()
        persist()
        syncToWatch()
    }

    // MARK: - Sessions & Chat

    func startNewSession() {
        stopStreaming()
        let session = ChatSession(
            title: "新对话",
            profileID: activeProfileID,
            presetID: activePresetID
        )
        sessions.insert(session, at: 0)
        activeSessionID = session.id
        persist()
    }

    func selectSession(_ id: UUID) {
        guard sessions.contains(where: { $0.id == id }) else { return }
        stopStreaming()
        activeSessionID = id
        persist()
    }

    func deleteSession(_ id: UUID) {
        if activeSessionID == id {
            stopStreaming()
        }
        sessions.removeAll { $0.id == id }
        if activeSessionID == id {
            activeSessionID = sessions.first?.id
        }
        if sessions.isEmpty {
            startNewSession()
        } else {
            persist()
        }
    }

    func sendMessage(_ rawText: String) {
        let prompt = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !prompt.isEmpty else { return }

        guard let profile = activeProfile else {
            showStatusBanner("请先添加一个 API 配置。")
            onReplyError?("请先添加一个 API 配置。")
            return
        }

        stopStreaming()
        dismissStatusBanner()

        let sessionIndex = ensureActiveSessionIndex()
        let sessionID = sessions[sessionIndex].id

        let userMessage = ChatMessage(role: .user, content: prompt)
        sessions[sessionIndex].messages.append(userMessage)
        if sessions[sessionIndex].messages.filter({ $0.role == .user }).count == 1 {
            sessions[sessionIndex].title = ConversationHelper.generateTitle(from: prompt)
        }
        sessions[sessionIndex].profileID = profile.id
        sessions[sessionIndex].presetID = activePresetID
        sessions[sessionIndex].updatedAt = Date()

        let placeholder = ChatMessage(role: .assistant, content: "")
        let assistantID = placeholder.id
        sessions[sessionIndex].messages.append(placeholder)
        persist()

        let contextMessages = ConversationHelper.trimContext(
            messages: Array(sessions[sessionIndex].messages.dropLast()),
            maxTurns: maxContextTurns
        )
        let key = apiKey(for: profile.id)
        let systemPrompt = activePreset?.systemPrompt

        let streamID = UUID()
        activeStreamID = streamID
        isStreaming = true
        streamTask = Task { @MainActor [weak self] in
            guard let self else { return }
            let buffer = StreamBuffer()
            var sentenceSplitter = SentenceStreamSplitter()

            @MainActor
            func flushNow() {
                buffer.flushTask?.cancel()
                buffer.flushTask = nil
                self.updateAssistantMessage(
                    sessionID: sessionID,
                    messageID: assistantID,
                    content: buffer.content,
                    reasoning: buffer.reasoning.isEmpty ? nil : buffer.reasoning,
                    isError: false
                )
            }

            @MainActor
            func scheduleFlush() {
                if !buffer.hasFlushedInitial {
                    buffer.hasFlushedInitial = true
                    flushNow()
                    return
                }
                guard buffer.flushTask == nil else { return }
                buffer.flushTask = Task { @MainActor [weak self, buffer] in
                    try? await Task.sleep(for: .milliseconds(60))
                    guard !Task.isCancelled, let self, self.activeStreamID == streamID else { return }
                    self.updateAssistantMessage(
                        sessionID: sessionID,
                        messageID: assistantID,
                        content: buffer.content,
                        reasoning: buffer.reasoning.isEmpty ? nil : buffer.reasoning,
                        isError: false
                    )
                    buffer.flushTask = nil
                }
            }

            do {
                let stream = self.apiClient.streamChat(
                    profile: profile,
                    apiKey: key,
                    systemPrompt: systemPrompt,
                    messages: contextMessages
                )
                for try await delta in stream {
                    try Task.checkCancellation()
                    var changed = false
                    if !delta.reasoning.isEmpty {
                        buffer.reasoning += delta.reasoning
                        changed = true
                    }
                    if !delta.content.isEmpty {
                        buffer.content += delta.content
                        changed = true
                        if self.autoSpeakReplies && self.activeStreamID == streamID {
                            for sentence in sentenceSplitter.feed(delta.content) {
                                self.onSpeakSentence?(assistantID, sentence)
                            }
                        }
                    }
                    if changed {
                        scheduleFlush()
                    }
                }

                buffer.flushTask?.cancel()
                buffer.flushTask = nil

                if buffer.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    let fallback = buffer.reasoning.isEmpty ? "（模型未返回文本内容）" : "（思考已完成，无正文输出）"
                    self.updateAssistantMessage(
                        sessionID: sessionID,
                        messageID: assistantID,
                        content: fallback,
                        reasoning: buffer.reasoning.isEmpty ? nil : buffer.reasoning,
                        isError: false
                    )
                } else {
                    flushNow()
                }

                self.persist()
                guard self.activeStreamID == streamID else { return }
                if self.autoSpeakReplies {
                    for sentence in sentenceSplitter.finish() {
                        self.onSpeakSentence?(assistantID, sentence)
                    }
                }
                self.activeStreamID = nil
                self.streamTask = nil
                self.isStreaming = false
                self.onReplyCompleted?(assistantID, buffer.content)
            } catch is CancellationError {
                buffer.flushTask?.cancel()
                buffer.flushTask = nil
                let isEmpty = buffer.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    && buffer.reasoning.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                if isEmpty {
                    self.removeMessage(sessionID: sessionID, messageID: assistantID)
                } else {
                    flushNow()
                }
                self.persist()
                guard self.activeStreamID == streamID else { return }
                self.activeStreamID = nil
                self.streamTask = nil
                self.isStreaming = false
            } catch {
                buffer.flushTask?.cancel()
                buffer.flushTask = nil
                let message = error.localizedDescription
                self.updateAssistantMessage(
                    sessionID: sessionID,
                    messageID: assistantID,
                    content: message,
                    reasoning: buffer.reasoning.isEmpty ? nil : buffer.reasoning,
                    isError: true
                )
                self.persist()
                guard self.activeStreamID == streamID else { return }
                self.onStopSpeaking?()
                self.activeStreamID = nil
                self.streamTask = nil
                self.isStreaming = false
                self.onReplyError?(message)
            }
        }
    }

    func retryLastMessage() {
        guard let sessionIdx = sessions.firstIndex(where: { $0.id == activeSessionID }),
              let lastUserIdx = sessions[sessionIdx].messages.lastIndex(where: { $0.role == .user }) else {
            return
        }
        let prompt = sessions[sessionIdx].messages[lastUserIdx].content
        sessions[sessionIdx].messages.removeSubrange(lastUserIdx..<sessions[sessionIdx].messages.count)
        persist()
        sendMessage(prompt)
    }

    func stopStreaming() {
        activeStreamID = nil
        streamTask?.cancel()
        streamTask = nil
        isStreaming = false
        onStopSpeaking?()
    }

    // MARK: - Connectivity Testing

    func testConnection(profile: APIProfile, apiKey: String) async throws -> ConnectionTestResult {
        try await apiClient.testConnection(profile: profile, apiKey: apiKey)
    }

    // MARK: - WatchConnectivity Sync

    func buildSyncEnvelope() -> SyncEnvelope {
        let items = profiles.map { SyncedProfileItem(profile: $0, apiKey: apiKey(for: $0.id)) }
        return SyncEnvelope(
            updatedAt: lastSyncUpdatedAt ?? Date(),
            profiles: items,
            activeProfileID: activeProfileID,
            presets: presets,
            activePresetID: activePresetID,
            maxContextTurns: maxContextTurns,
            autoSpeakReplies: autoSpeakReplies
        )
    }

    func syncToWatch() {
        syncManager?.sendEnvelope(buildSyncEnvelope())
    }

    @discardableResult
    func applyIncomingSync(_ envelope: SyncEnvelope) -> Bool {
        guard SyncCodec.shouldApply(incoming: envelope, currentUpdatedAt: lastSyncUpdatedAt) else {
            return false
        }

        let oldIDs = Set(profiles.map(\.id))
        let newIDs = Set(envelope.profiles.map(\.id))
        for removedID in oldIDs.subtracting(newIDs) {
            KeychainStore.delete(for: removedID)
            apiKeyCache.removeValue(forKey: removedID)
        }

        self.profiles = envelope.profiles.map(\.profile)
        for item in envelope.profiles {
            let trimmedKey = item.apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
            do {
                try KeychainStore.save(apiKey: trimmedKey, for: item.profile.id)
                apiKeyCache[item.profile.id] = trimmedKey
            } catch {
                showStatusBanner(error.localizedDescription, autoDismissSeconds: 5)
            }
        }

        if let incomingProfileID = envelope.activeProfileID,
           profiles.contains(where: { $0.id == incomingProfileID }) {
            self.activeProfileID = incomingProfileID
        } else {
            self.activeProfileID = profiles.first?.id
        }

        if !envelope.presets.isEmpty {
            self.presets = envelope.presets
        }
        if let incomingPresetID = envelope.activePresetID,
           presets.contains(where: { $0.id == incomingPresetID }) {
            self.activePresetID = incomingPresetID
        } else {
            self.activePresetID = presets.first?.id
        }

        self.maxContextTurns = max(1, min(20, envelope.maxContextTurns))
        self.autoSpeakReplies = envelope.autoSpeakReplies
        self.lastSyncUpdatedAt = envelope.updatedAt
        self.hasInitializedDefaults = true
        persist()
        showStatusBanner("已接收最新同步配置（\(profiles.count) 个 API）")
        return true
    }

    // MARK: - Persistence

    private func ensureDefaults() {
        if !hasInitializedDefaults {
            if profiles.isEmpty {
                profiles = APIProfile.defaultProfiles()
            }
            if presets.isEmpty {
                presets = AssistantPreset.defaultPresets()
            }
            hasInitializedDefaults = true
        }

        if let id = activeProfileID, !profiles.contains(where: { $0.id == id }) {
            activeProfileID = profiles.first?.id
        } else if activeProfileID == nil {
            activeProfileID = profiles.first?.id
        }

        if let id = activePresetID, !presets.contains(where: { $0.id == id }) {
            activePresetID = presets.first?.id
        } else if activePresetID == nil {
            activePresetID = presets.first?.id
        }

        if sessions.isEmpty {
            let initial = ChatSession(
                title: "新对话",
                profileID: activeProfileID,
                presetID: activePresetID
            )
            sessions = [initial]
            activeSessionID = initial.id
        } else if activeSessionID == nil {
            activeSessionID = sessions.first?.id
        }
        persist()
    }

    private func ensureActiveSessionIndex() -> Int {
        if let idx = sessions.firstIndex(where: { $0.id == activeSessionID }) {
            return idx
        }
        let session = ChatSession(
            title: "新对话",
            profileID: activeProfileID,
            presetID: activePresetID
        )
        sessions.insert(session, at: 0)
        activeSessionID = session.id
        return 0
    }

    private func updateAssistantMessage(
        sessionID: UUID,
        messageID: UUID,
        content: String,
        reasoning: String?,
        isError: Bool
    ) {
        guard let sIdx = sessions.firstIndex(where: { $0.id == sessionID }),
              let mIdx = sessions[sIdx].messages.firstIndex(where: { $0.id == messageID }) else {
            return
        }
        sessions[sIdx].messages[mIdx].content = content
        sessions[sIdx].messages[mIdx].reasoning = reasoning
        sessions[sIdx].messages[mIdx].isError = isError
        sessions[sIdx].updatedAt = Date()
    }

    private func removeMessage(sessionID: UUID, messageID: UUID) {
        guard let sIdx = sessions.firstIndex(where: { $0.id == sessionID }) else {
            return
        }
        sessions[sIdx].messages.removeAll { $0.id == messageID }
    }

    nonisolated static func stateFileURL(createDirectory: Bool = true) -> URL? {
        guard let appSupport = FileManager.default.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        ).first else {
            return nil
        }
        let dir = appSupport.appendingPathComponent("DialMind", isDirectory: true)
        if createDirectory {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        return dir.appendingPathComponent("state.json")
    }

    nonisolated static func loadPersistedSnapshot() -> AppSnapshot? {
        guard let url = stateFileURL(createDirectory: false),
              let data = try? Data(contentsOf: url) else {
            return nil
        }
        let decoder = SyncCodec.makeJSONDecoder()
        return try? decoder.decode(AppSnapshot.self, from: data)
    }

    private func loadSnapshot() {
        guard let snapshot = Self.loadPersistedSnapshot() else {
            return
        }
        self.profiles = snapshot.profiles
        self.activeProfileID = snapshot.activeProfileID
        self.presets = snapshot.presets
        self.activePresetID = snapshot.activePresetID
        self.sessions = snapshot.sessions
        self.activeSessionID = snapshot.activeSessionID
        self.maxContextTurns = snapshot.maxContextTurns
        self.autoSpeakReplies = snapshot.autoSpeakReplies
        self.lastSyncUpdatedAt = snapshot.lastSyncUpdatedAt
        self.hasInitializedDefaults = snapshot.hasInitializedDefaults
    }

    private func persist() {
        guard let url = Self.stateFileURL(createDirectory: true) else { return }
        saveGeneration &+= 1
        let generation = saveGeneration
        let snapshot = AppSnapshot(
            profiles: profiles,
            activeProfileID: activeProfileID,
            presets: presets,
            activePresetID: activePresetID,
            sessions: Array(sessions.prefix(30)),
            activeSessionID: activeSessionID,
            maxContextTurns: maxContextTurns,
            autoSpeakReplies: autoSpeakReplies,
            lastSyncUpdatedAt: lastSyncUpdatedAt,
            hasInitializedDefaults: hasInitializedDefaults
        )
        let persistence = self.persistence
        Task.detached(priority: .utility) {
            await persistence.save(snapshot, generation: generation, to: url)
        }
    }
}
