import Foundation

/// Combines a profile's non-secret configuration with its API key strictly for WatchConnectivity transport.
public struct SyncedProfileItem: Codable, Identifiable, Equatable, Sendable {
    public var profile: APIProfile
    public var apiKey: String

    public var id: UUID { profile.id }

    public init(profile: APIProfile, apiKey: String) {
        self.profile = profile
        self.apiKey = apiKey
    }
}

/// Versioned payload sent between the iPhone companion app and Apple Watch.
public struct SyncEnvelope: Codable, Equatable, Sendable {
    public static let currentSchemaVersion = 1

    public var schemaVersion: Int
    public var updatedAt: Date
    public var profiles: [SyncedProfileItem]
    public var activeProfileID: UUID?
    public var presets: [AssistantPreset]
    public var activePresetID: UUID?
    public var maxContextTurns: Int
    public var autoSpeakReplies: Bool

    public init(
        schemaVersion: Int = SyncEnvelope.currentSchemaVersion,
        updatedAt: Date = Date(),
        profiles: [SyncedProfileItem],
        activeProfileID: UUID?,
        presets: [AssistantPreset],
        activePresetID: UUID?,
        maxContextTurns: Int,
        autoSpeakReplies: Bool
    ) {
        self.schemaVersion = schemaVersion
        self.updatedAt = updatedAt
        self.profiles = profiles
        self.activeProfileID = activeProfileID
        self.presets = presets
        self.activePresetID = activePresetID
        self.maxContextTurns = maxContextTurns
        self.autoSpeakReplies = autoSpeakReplies
    }
}

/// Encodes, decodes, compares timestamps, and redacts API keys for display/logging.
public enum SyncCodec {
    public static func encode(_ envelope: SyncEnvelope) throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(envelope)
    }

    public static func decode(_ data: Data) throws -> SyncEnvelope {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let envelope = try decoder.decode(SyncEnvelope.self, from: data)
        guard envelope.schemaVersion <= SyncEnvelope.currentSchemaVersion else {
            throw DialMindError.syncError("同步数据版本过新 (v\(envelope.schemaVersion))，请升级应用。")
        }
        return envelope
    }

    /// Applies an incoming envelope only if it is newer than (or equal to) the local snapshot timestamp.
    public static func shouldApply(incoming: SyncEnvelope, currentUpdatedAt: Date?) -> Bool {
        guard let currentUpdatedAt else { return true }
        return incoming.updatedAt >= currentUpdatedAt
    }

    /// Returns a masked key preview suitable for UI status rows without exposing secrets.
    public static func redactedKey(_ apiKey: String) -> String {
        let trimmed = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "未设置" }
        if trimmed.count <= 8 {
            return String(repeating: "•", count: trimmed.count)
        }
        let prefix = trimmed.prefix(4)
        let suffix = trimmed.suffix(4)
        return "\(prefix)••••\(suffix)"
    }
}
