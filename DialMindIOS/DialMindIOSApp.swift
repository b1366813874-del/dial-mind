import SwiftUI

@main
struct DialMindIOSApp: App {
    @State private var appState: AppState
    @State private var syncManager: WatchSyncManager
    @State private var speaker: SpeechSpeaker

    init() {
        let state = AppState()
        let sync = WatchSyncManager()
        let spk = SpeechSpeaker()
        state.attachSyncManager(sync)
        state.onReplyCompleted = { messageID, reply in
            if state.autoSpeakReplies {
                spk.speak(reply, messageID: messageID)
            }
        }
        _appState = State(initialValue: state)
        _syncManager = State(initialValue: sync)
        _speaker = State(initialValue: spk)
    }

    var body: some Scene {
        WindowGroup {
            TabView {
                IOSChatView()
                    .tabItem {
                        Label("对话", systemImage: "bubble.left.and.bubble.right.fill")
                    }

                IOSProfilesView()
                    .tabItem {
                        Label("API 配置", systemImage: "server.rack")
                    }

                IOSPresetsView()
                    .tabItem {
                        Label("预设", systemImage: "sparkles")
                    }

                IOSSettingsView()
                    .tabItem {
                        Label("手表同步", systemImage: "applewatch.radiowaves.left.and.right")
                    }
            }
            .environment(appState)
            .environment(syncManager)
            .environment(speaker)
        }
    }
}
