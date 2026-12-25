import SwiftUI

enum IOSTab: Hashable {
    case chat
    case profiles
    case presets
    case settings
}

@main
struct DialMindIOSApp: App {
    @State private var appState: AppState
    @State private var syncManager: WatchSyncManager
    @State private var speaker: SpeechSpeaker
    @State private var selectedTab: IOSTab = .chat
    @State private var focusComposerNonce = 0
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
        _appState = State(initialValue: state)
        _syncManager = State(initialValue: sync)
        _speaker = State(initialValue: spk)
    }

    var body: some Scene {
        WindowGroup {
            TabView(selection: $selectedTab) {
                IOSChatView(focusComposerNonce: focusComposerNonce)
                    .tabItem {
                        Label("对话", systemImage: "bubble.left.and.bubble.right.fill")
                    }
                    .tag(IOSTab.chat)

                IOSProfilesView()
                    .tabItem {
                        Label("API 配置", systemImage: "server.rack")
                    }
                    .tag(IOSTab.profiles)

                IOSPresetsView()
                    .tabItem {
                        Label("预设", systemImage: "sparkles")
                    }
                    .tag(IOSTab.presets)

                IOSSettingsView()
                    .tabItem {
                        Label("手表同步", systemImage: "applewatch.radiowaves.left.and.right")
                    }
                    .tag(IOSTab.settings)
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

    private func handleLaunchAction(_ action: DialMindLaunchAction) {
        selectedTab = .chat
        if action == .newChat && (!appState.currentMessages.isEmpty || appState.isStreaming) {
            appState.startNewSession()
        }
        focusComposerNonce &+= 1
    }
}
