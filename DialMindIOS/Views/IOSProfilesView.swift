import SwiftUI
import DialMindCore

struct IOSProfilesView: View {
    @Environment(AppState.self) private var appState

    @State private var editingProfile: APIProfile?
    @State private var showTemplatePicker = false

    var body: some View {
        NavigationStack {
            List {
                Section("已配置接口（保存后自动同步手表）") {
                    ForEach(appState.profiles) { profile in
                        Button {
                            editingProfile = profile
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: profile.id == appState.activeProfile?.id ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(profile.id == appState.activeProfile?.id ? Color.accentColor : .secondary)
                                    .onTapGesture {
                                        appState.selectProfile(profile.id)
                                    }

                                VStack(alignment: .leading, spacing: 3) {
                                    HStack(spacing: 6) {
                                        Text(profile.name)
                                            .font(.headline)
                                            .foregroundStyle(.primary)
                                        Text(profile.protocolKind.displayName)
                                            .font(.caption2)
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(Color.accentColor.opacity(0.14))
                                            .clipShape(Capsule())
                                    }
                                    Text(profile.model)
                                        .font(.subheadline)
                                        .foregroundStyle(.secondary)
                                    let masked = SyncCodec.redactedKey(appState.apiKey(for: profile.id))
                                    Text("Key: \(masked)")
                                        .font(.caption)
                                        .foregroundStyle(masked == "未设置" ? .orange : .secondary)
                                }
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.caption)
                                    .foregroundStyle(.tertiary)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                    .onDelete { offsets in
                        let targets = offsets.map { appState.profiles[$0] }
                        targets.forEach { appState.deleteProfile($0) }
                    }
                }

                Section("一键模板") {
                    ForEach(ProviderTemplate.all) { template in
                        Button {
                            editingProfile = template.makeProfile()
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(template.name)
                                    .font(.body.weight(.medium))
                                    .foregroundStyle(.primary)
                                Text(template.note)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
            .navigationTitle("API 配置")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showTemplatePicker = true
                    } label: {
                        Image(systemName: "plus")
                    }
                }
            }
            .confirmationDialog("选择服务商模板", isPresented: $showTemplatePicker, titleVisibility: .visible) {
                ForEach(ProviderTemplate.all) { template in
                    Button(template.name) {
                        editingProfile = template.makeProfile()
                    }
                }
                Button("取消", role: .cancel) {}
            }
            .sheet(item: $editingProfile) { profile in
                IOSProfileEditorView(
                    profile: profile,
                    initialAPIKey: appState.apiKey(for: profile.id)
                )
            }
        }
    }
}

struct IOSProfileEditorView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss

    @State private var draft: APIProfile
    @State private var apiKey: String
    @State private var isTesting = false
    @State private var testResultText: String?
    @State private var testSucceeded = false

    init(profile: APIProfile, initialAPIKey: String) {
        _draft = State(initialValue: profile)
        _apiKey = State(initialValue: initialAPIKey)
    }

    private var matchedTemplate: ProviderTemplate? {
        ProviderTemplate.all.first {
            $0.protocolKind == draft.protocolKind &&
            ($0.name == draft.name || draft.baseURL.contains($0.baseURL.replacingOccurrences(of: "https://", with: "")))
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("基础信息") {
                    TextField("显示名称", text: $draft.name)
                    Picker("接口协议", selection: $draft.protocolKind) {
                        ForEach(APIProtocolKind.allCases) { kind in
                            Text(kind.displayName).tag(kind)
                        }
                    }
                    TextField("Base URL（如 https://api.deepseek.com）", text: $draft.baseURL)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }

                Section("鉴权与模型") {
                    SecureField("API Key（本地 Ollama 可留空）", text: $apiKey)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()

                    TextField("模型名称", text: $draft.model)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()

                    if let models = matchedTemplate?.suggestedModels, !models.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(models, id: \.self) { model in
                                    Button(model) {
                                        draft.model = model
                                    }
                                    .font(.caption)
                                    .buttonStyle(.bordered)
                                    .tint(draft.model == model ? .accentColor : .secondary)
                                }
                            }
                            .padding(.vertical, 2)
                        }
                    }
                }

                Section("生成参数") {
                    Toggle("启用 SSE 流式输出", isOn: $draft.streamingEnabled)

                    VStack(alignment: .leading) {
                        HStack {
                            Text("温度 (Temperature)")
                            Spacer()
                            Text(String(format: "%.2f", draft.temperature))
                                .foregroundStyle(.secondary)
                        }
                        Slider(value: $draft.temperature, in: 0...1.5, step: 0.05)
                    }

                    Stepper("最大输出 Token：\(draft.maxTokens)", value: $draft.maxTokens, in: 128...8192, step: 128)
                }

                Section("连通性测试") {
                    Button {
                        runConnectionTest()
                    } label: {
                        HStack {
                            Label("测试 API 连接", systemImage: "network")
                            Spacer()
                            if isTesting {
                                ProgressView()
                            }
                        }
                    }
                    .disabled(isTesting)

                    if let testResultText {
                        Text(testResultText)
                            .font(.caption)
                            .foregroundStyle(testSucceeded ? .green : .red)
                    }
                }

                Section {
                    Text("API Key 仅保存在本机钥匙串 (Keychain)，并通过 Apple WatchConnectivity 加密通道同步至你配对的手表，不会上传至任何第三方服务器。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("编辑 API 配置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("保存并同步") {
                        appState.upsertProfile(draft, apiKey: apiKey)
                        dismiss()
                    }
                    .disabled(draft.name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }

    private func runConnectionTest() {
        isTesting = true
        testResultText = nil
        let snapshotProfile = draft
        let snapshotKey = apiKey
        Task {
            do {
                let result = try await appState.testConnection(profile: snapshotProfile, apiKey: snapshotKey)
                testSucceeded = true
                testResultText = "连接成功（\(result.latencyMs) ms）：\(result.preview)"
            } catch {
                testSucceeded = false
                testResultText = error.localizedDescription
            }
            isTesting = false
        }
    }
}
