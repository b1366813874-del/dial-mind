import SwiftUI
import WatchKit

@main
struct DialMindWatchApp: App {
    @State private var appState: AppState
    @State private var syncManager: WatchSyncManager
    @State private var speaker: SpeechSpeaker

    init() {
        let state = AppState()
        let sync = WatchSyncManager()
        let spk = SpeechSpeaker()
        state.attachSyncManager(sync)
        state.onReplyCompleted = { messageID, reply in
            WKInterfaceDevice.current().play(.success)
            if state.autoSpeakReplies {
                spk.speak(reply, messageID: messageID)
            }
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
            NavigationStack {
                WatchChatView()
            }
            .environment(appState)
            .environment(syncManager)
            .environment(speaker)
        }
    }
}
