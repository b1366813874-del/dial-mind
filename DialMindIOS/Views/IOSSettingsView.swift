import SwiftUI

struct IOSSettingsView: View {
    @Environment(AppState.self) private var appState
    @Environment(WatchSyncManager.self) private var syncManager

    var body: some View {
        NavigationStack {
            Form {
                Section("Apple Watch 连接状态") {
                    statusRow(title: "支持 WatchConnectivity", ok: syncManager.isSupported)
                    statusRow(title: "会话已激活", ok: syncManager.isActivated)
                    statusRow(title: "已配对 Apple Watch", ok: syncManager.isPaired)
                    statusRow(title: "手表端已安装 DialMind", ok: syncManager.isWatchAppInstalled)
                    statusRow(title: "当前实时可达", ok: syncManager.isReachable)

                    if let lastSync = syncManager.lastSyncDate {
                        HStack {
                            Text("最近同步时间")
                            Spacer()
                            Text(lastSync.formatted(date: .abbreviated, time: .standard))
                                .foregroundStyle(.secondary)
                        }
                    }

                    if let syncNote = syncManager.lastSyncNote {
                        Label(syncNote, systemImage: "clock.badge.checkmark")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    if let syncError = syncManager.lastSyncError {
                        Text(syncError)
                            .font(.caption)
                            .foregroundStyle(.orange)
                    }

                    Button {
                        appState.syncToWatch()
                    } label: {
                        Label("立即全量同步到 Apple Watch", systemImage: "arrow.triangle.2.circlepath.circle.fill")
                    }
                }

                Section("对话偏好（同步至手表）") {
                    Stepper(
                        "携带上下文轮数：\(appState.maxContextTurns)",
                        value: Binding(
                            get: { appState.maxContextTurns },
                            set: { appState.updatePreferences(maxContextTurns: $0) }
                        ),
                        in: 1...20
                    )

                    Toggle(
                        "回复完成后自动语音朗读",
                        isOn: Binding(
                            get: { appState.autoSpeakReplies },
                            set: { appState.updatePreferences(autoSpeakReplies: $0) }
                        )
                    )
                }

                Section("安全与使用提示") {
                    Label("Apple Watch 端支持独立通过 Wi-Fi / 蜂窝网络直连 API，无需时刻靠近 iPhone。", systemImage: "wifi")
                    Label("API Key 仅存储于设备钥匙串 (Keychain)，零第三方后端中转。", systemImage: "lock.shield")
                    Label("若连接局域网 Ollama，请确保手机/手表与电脑处于同一 Wi-Fi。", systemImage: "network")
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            .navigationTitle("手表同步")
        }
    }

    private func statusRow(title: String, ok: Bool) -> some View {
        HStack {
            Text(title)
            Spacer()
            Image(systemName: ok ? "checkmark.circle.fill" : "minus.circle")
                .foregroundStyle(ok ? .green : .secondary)
        }
    }
}
