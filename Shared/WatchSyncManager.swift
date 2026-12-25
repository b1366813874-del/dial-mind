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

    @ObservationIgnored
    private let payloadKey = "dialmind_sync_envelope_v1"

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
        refreshStatus(from: session)
        guard session.isPaired else {
            lastSyncError = "当前未配对 Apple Watch。"
            return
        }
        #endif

        do {
            let data = try SyncCodec.encode(envelope)
            let dict: [String: Any] = [payloadKey: data]
            try session.updateApplicationContext(dict)
            if session.isReachable {
                session.sendMessage(dict, replyHandler: nil) { [weak self] error in
                    Task { @MainActor in
                        self?.lastSyncError = error.localizedDescription
                    }
                }
            }
            lastSyncDate = Date()
            lastSyncError = nil
        } catch {
            lastSyncError = error.localizedDescription
        }
    }

    private func refreshStatus(from session: WCSession) {
        isActivated = (session.activationState == .activated)
        isReachable = session.isReachable
        #if os(iOS)
        isPaired = session.isPaired
        isWatchAppInstalled = session.isWatchAppInstalled
        #endif
    }

    private func handleIncoming(dictionary: [String: Any]) {
        guard let data = dictionary[payloadKey] as? Data else { return }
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
        Task { @MainActor in
            self.refreshStatus(from: session)
            if let errMessage {
                self.lastSyncError = errMessage
            }
            let received = session.receivedApplicationContext
            if !received.isEmpty {
                self.handleIncoming(dictionary: received)
            }
        }
    }

    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        Task { @MainActor in
            self.refreshStatus(from: session)
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        nonisolated(unsafe) let box = applicationContext
        Task { @MainActor in
            self.handleIncoming(dictionary: box)
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        nonisolated(unsafe) let box = message
        Task { @MainActor in
            self.handleIncoming(dictionary: box)
        }
    }

    #if os(iOS)
    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {
        Task { @MainActor in
            self.refreshStatus(from: session)
        }
    }

    nonisolated func sessionDidDeactivate(_ session: WCSession) {
        session.activate()
        Task { @MainActor in
            self.refreshStatus(from: session)
        }
    }

    nonisolated func sessionWatchStateDidChange(_ session: WCSession) {
        Task { @MainActor in
            self.refreshStatus(from: session)
        }
    }
    #endif
}
