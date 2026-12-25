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
            .overlay(alignment: .top) {
                if let banner = appState.statusBanner {
                    HStack(spacing: 8) {
                        Image(systemName: "info.circle.fill")
                            .foregroundStyle(.tint)
                        Text(banner)
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.primary)
                            .lineLimit(2)
                        Spacer(minLength: 4)
                        Button {
                            appState.dismissStatusBanner()
                        } label: {
                            Image(systemName: "xmark")
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(.ultraThinMaterial)
                    .clipShape(RoundedRectangle(cornerRadius: 14))
                    .shadow(color: .black.opacity(0.12), radius: 8, y: 3)
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .transition(.move(edge: .top).combined(with: .opacity))
                }
            }
            .animation(.easeInOut(duration: 0.2), value: appState.statusBanner)
        }
    }
}
