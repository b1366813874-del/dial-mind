import SwiftUI
import WatchKit
import DialMindCore

struct WatchSwitchView: View {
    @Environment(AppState.self) private var appState
    @Environment(WatchSyncManager.self) private var syncManager
    @Environment(\.dismiss) private var dismiss

    @State private var isTesting = false
    @State private var testStatus: String?

    var body: some View {
        List {
            Section("切换 API 模型") {
                ForEach(appState.profiles) { profile in
                    Button {
                        WKInterfaceDevice.current().play(.click)
                        appState.selectProfile(profile.id)
                        dismiss()
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 1) {
                                Text(profile.name)
                                    .font(.caption.weight(.semibold))
                                Text(profile.model)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            Spacer()
                            if profile.id == appState.activeProfile?.id {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundStyle(.tint)
                            }
                        }
                    }
                }
            }

            Section("切换提示词预设") {
                ForEach(appState.presets) { preset in
                    Button {
                        WKInterfaceDevice.current().play(.click)
                        appState.selectPreset(preset.id)
                        dismiss()
                    } label: {
                        HStack {
                            Label(preset.name, systemImage: preset.systemIcon)
                                .font(.caption)
                            Spacer()
                            if preset.id == appState.activePreset?.id {
                                Image(systemName: "checkmark")
                                    .foregroundStyle(.tint)
                            }
                        }
                    }
                }
            }

            Section("偏好与状态") {
                Toggle(
                    "自动朗读回复",
                    isOn: Binding(
                        get: { appState.autoSpeakReplies },
                        set: { appState.updatePreferences(autoSpeakReplies: $0) }
                    )
                )
                .font(.caption)

                HStack {
                    Text("手机同步")
                        .font(.caption)
                    Spacer()
                    Image(systemName: syncManager.isReachable ? "wifi" : "iphone.slash")
                        .foregroundStyle(syncManager.isReachable ? .green : .secondary)
                }

                if let note = syncManager.lastSyncNote {
                    Text(note)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }

                Button {
                    runQuickTest()
                } label: {
                    HStack {
                        Text(isTesting ? "测试中…" : "测试当前连接")
                            .font(.caption)
                        Spacer()
                        if isTesting {
                            ProgressView()
                        } else {
                            Image(systemName: "network")
                        }
                    }
                }
                .disabled(isTesting)

                if let testStatus {
                    Text(testStatus)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }

            Section("独立配置") {
                if let active = appState.activeProfile {
                    NavigationLink {
                        WatchManualSetupView(editingProfile: active)
                    } label: {
                        Label("修改当前 API", systemImage: "pencil.circle")
                            .font(.caption)
                    }
                }
                NavigationLink {
                    WatchManualSetupView()
                } label: {
                    Label("添加新 API", systemImage: "plus.circle")
                        .font(.caption)
                }
            }
        }
        .navigationTitle("设置")
    }

    private func runQuickTest() {
        guard let profile = appState.activeProfile else {
            testStatus = "未选择配置"
            return
        }
        isTesting = true
        testStatus = nil
        let key = appState.apiKey(for: profile.id)
        Task {
            do {
                let res = try await appState.testConnection(profile: profile, apiKey: key)
                testStatus = "OK (\(res.latencyMs)ms)"
                WKInterfaceDevice.current().play(.success)
            } catch {
                testStatus = error.localizedDescription
                WKInterfaceDevice.current().play(.failure)
            }
            isTesting = false
        }
    }
}
