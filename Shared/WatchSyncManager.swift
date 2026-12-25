import Foundation
import Observation
import WatchConnectivity
import DialMindCore

@MainActor
@Observable
final class WatchSyncManager: NSObject {
    private(set) var isSupported = WCSession.isSupported()
    private(set) var isActivated = false
    private(set) var isReachable = false
    private(set) var lastSyncDate: Date?
    private(set) var lastSyncError: String?
    private(set) var lastSyncNote: String?

    #if os(iOS)
    private(set) var isPaired = false
    private(set) var isWatchAppInstalled = false
    #endif

    @ObservationIgnored
    private var onReceiveEnvelope: ((SyncEnvelope) -> Bool)?

    @ObservationIgnored
    private var pendingEnvelope: SyncEnvelope?

    nonisolated private static let payloadKey = "dialmind_sync_envelope_v1"

    @ObservationIgnored
    private var session: WCSession?

    override init() {
        super.init()
        guard WCSession.isSupported() else { return }
        let wcSession = WCSession.default
        self.session = wcSession
        wcSession.delegate = self
        wcSession.activate()
    }

    /// Registers the envelope consumer, immediately replays any cached envelope, and checks
    /// `receivedApplicationContext` so early WCSession activation never drops initial config.
    func setReceiveHandler(_ handler: @escaping (SyncEnvelope) -> Bool) {
        self.onReceiveEnvelope = handler

        if let pending = pendingEnvelope {
            pendingEnvelope = nil
            if handler(pending) {
                lastSyncDate = Date()
                lastSyncError = nil
                lastSyncNote = nil
            }
        }

        if let data = session?.receivedApplicationContext[Self.payloadKey] as? Data {
            handleIncoming(data: data)
        }
    }

    func sendEnvelope(_ envelope: SyncEnvelope) {
        guard let session, session.activationState == .activated else {
            lastSyncError = "WatchConnectivity 尚未激活，请稍后再试。"
            return
        }
        #if os(iOS)
        refreshStatus()
        guard session.isPaired else {
            lastSyncError = "当前未配对 Apple Watch。"
            return
        }
        #endif

        do {
            let data = try SyncCodec.encode(envelope)
            let dict: [String: Any] = [Self.payloadKey: data]
            try session.updateApplicationContext(dict)
            lastSyncDate = Date()
            lastSyncError = nil
            if session.isReachable {
                lastSyncNote = nil
                session.sendMessage(dict, replyHandler: nil) { [weak self] _ in
                    Task { @MainActor in
                        // Background application context already succeeded; do not treat unreachable sendMessage as failure.
                        self?.lastSyncNote = "已排队后台同步，手表连上后将自动接收"
                    }
                }
            } else {
                lastSyncNote = "已排队后台同步，手表连上后将自动接收"
            }
        } catch {
            lastSyncError = error.localizedDescription
        }
    }

    private func refreshStatus() {
        guard let session else { return }
        isActivated = (session.activationState == .activated)
        isReachable = session.isReachable
        #if os(iOS)
        isPaired = session.isPaired
        isWatchAppInstalled = session.isWatchAppInstalled
        #endif
    }

    private func handleIncoming(data: Data) {
        do {
            let envelope = try SyncCodec.decode(data)
            lastSyncError = nil
            if let onReceiveEnvelope {
                if onReceiveEnvelope(envelope) {
                    lastSyncDate = Date()
                    lastSyncNote = nil
                }
            } else if SyncCodec.shouldApply(incoming: envelope, currentUpdatedAt: pendingEnvelope?.updatedAt) {
                pendingEnvelope = envelope
            }
        } catch {
            lastSyncError = error.localizedDescription
        }
    }
}

extension WatchSyncManager: WCSessionDelegate {
    nonisolated func session(
        _ session: WCSession,
        activationDidCompleteWith activationState: WCSessionActivationState,
        error: Error?
    ) {
        let errMessage = error?.localizedDescription
        let receivedData = session.receivedApplicationContext[Self.payloadKey] as? Data
        Task { @MainActor in
            self.refreshStatus()
            if let errMessage {
                self.lastSyncError = errMessage
            }
            if let receivedData {
                self.handleIncoming(data: receivedData)
            }
        }
    }

    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        Task { @MainActor in
            self.refreshStatus()
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        guard let data = applicationContext[Self.payloadKey] as? Data else { return }
        Task { @MainActor in
            self.handleIncoming(data: data)
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        guard let data = message[Self.payloadKey] as? Data else { return }
        Task { @MainActor in
            self.handleIncoming(data: data)
        }
    }

    #if os(iOS)
    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {
        Task { @MainActor in
            self.refreshStatus()
        }
    }

    nonisolated func sessionDidDeactivate(_ session: WCSession) {
        session.activate()
        Task { @MainActor in
            self.refreshStatus()
        }
    }

    nonisolated func sessionWatchStateDidChange(_ session: WCSession) {
        Task { @MainActor in
            self.refreshStatus()
        }
    }
    #endif
}
