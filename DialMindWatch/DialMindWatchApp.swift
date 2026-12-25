import SwiftUI
import WatchKit

@main
struct DialMindWatchApp: App {
    @State private var appState = AppState()
    @State private var syncManager = WatchSyncManager()
    @State private var speaker = SpeechSpeaker()

    var body: some Scene {
        WindowGroup {
            NavigationStack {
                WatchChatView()
            }
            .environment(appState)
            .environment(syncManager)
            .environment(speaker)
            .onAppear {
                appState.attachSyncManager(syncManager)
                appState.onReplyCompleted = { reply in
                    WKInterfaceDevice.current().play(.success)
                    if appState.autoSpeakReplies {
                        speaker.speak(reply)
                    }
                }
                appState.onReplyError = { _ in
                    WKInterfaceDevice.current().play(.failure)
                }
            }
        }
    }
}
