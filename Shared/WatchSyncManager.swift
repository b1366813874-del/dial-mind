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

    #if os(iOS)
    private(set) var isPaired = false
    private(set) var isWatchAppInstalled = false
    #endif

    @ObservationIgnored
    var onReceiveEnvelope: ((SyncEnvelope) -> Void)?

    private static let payloadKey = "dialmind_sync_envelope_v1"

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
            if session.isReachable {
                session.sendMessage(dict, replyHandler: nil) { [weak self] error in
                    let errMessage = error.localizedDescription
                    Task { @MainActor in
                        self?.lastSyncError = errMessage
                    }
                }
            }
            lastSyncDate = Date()
            lastSyncError = nil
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
            lastSyncDate = Date()
            lastSyncError = nil
            onReceiveEnvelope?(envelope)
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
