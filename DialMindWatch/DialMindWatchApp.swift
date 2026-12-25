import SwiftUI
import WatchKit

enum WatchRoute: Hashable {
    case history
    case settings
    case manualSetup(UUID?)
}

@main
struct DialMindWatchApp: App {
    @State private var appState: AppState
    @State private var syncManager: WatchSyncManager
    @State private var speaker: SpeechSpeaker
    @State private var navigationPath = NavigationPath()
    @State private var askHighlightNonce = 0
    @State private var launchBridge = LaunchActionBridge.shared

    init() {
        let state = AppState()
        let sync = WatchSyncManager()
        let spk = SpeechSpeaker()
        state.attachSyncManager(sync)
        state.onSpeakSentence = { messageID, sentence in
            spk.enqueue(sentence, messageID: messageID)
        }
        state.onStopSpeaking = {
            spk.stop()
        }
        state.onReplyCompleted = { _, _ in
            WKInterfaceDevice.current().play(.success)
        }
        state.onReplyError = { _ in
            WKInterfaceDevice.current().play(.failure)
        }
        _appState = State(initialValue: state)
        _syncManager = State(initialValue: sync)
        _speaker = State(initialValue: spk)
    }

    var body: some Scene {
        WindowGroup {
            NavigationStack(path: $navigationPath) {
                WatchChatView(askHighlightNonce: askHighlightNonce)
                    .navigationDestination(for: WatchRoute.self) { route in
                        switch route {
                        case .history:
                            WatchHistoryView()
                        case .settings:
                            WatchSwitchView()
                        case .manualSetup(let profileID):
                            let editing = profileID.flatMap { targetID in
                                appState.profiles.first(where: { $0.id == targetID })
                            }
                            WatchManualSetupView(editingProfile: editing)
                        }
                    }
            }
            .environment(appState)
            .environment(syncManager)
            .environment(speaker)
            .onOpenURL { url in
                if let action = LaunchActionBridge.parseDeepLink(url) {
                    handleLaunchAction(action)
                }
            }
            .onAppear {
                if let action = launchBridge.consume() {
                    handleLaunchAction(action)
                }
            }
            .onChange(of: launchBridge.actionNonce) {
                if let action = launchBridge.consume() {
                    handleLaunchAction(action)
                }
            }
        }
    }

    private func handleLaunchAction(_ action: DialMindLaunchAction) {
        navigationPath = NavigationPath()
        if action == .newChat && (!appState.currentMessages.isEmpty || appState.isStreaming) {
            appState.startNewSession()
        }
        askHighlightNonce &+= 1
        WKInterfaceDevice.current().play(.click)
    }
}
