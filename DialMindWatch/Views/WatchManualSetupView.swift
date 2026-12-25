import SwiftUI
import WatchKit
import DialMindCore

struct WatchManualSetupView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss

    private let editingProfile: APIProfile?

    @State private var selectedTemplateID: String
    @State private var name: String
    @State private var baseURL: String
    @State private var model: String
    @State private var apiKey: String
    @State private var protocolKind: APIProtocolKind
    @State private var didLoadExistingKey = false

    init(editingProfile: APIProfile? = nil) {
        self.editingProfile = editingProfile
        if let profile = editingProfile {
            _selectedTemplateID = State(initialValue: Self.matchTemplateID(for: profile))
            _name = State(initialValue: profile.name)
            _baseURL = State(initialValue: profile.baseURL)
            _model = State(initialValue: profile.model)
            _apiKey = State(initialValue: "")
            _protocolKind = State(initialValue: profile.protocolKind)
        } else {
            let defaultTemplate = ProviderTemplate.all[1]
            _selectedTemplateID = State(initialValue: defaultTemplate.id)
            _name = State(initialValue: defaultTemplate.shortName)
            _baseURL = State(initialValue: defaultTemplate.baseURL)
            _model = State(initialValue: defaultTemplate.defaultModel)
            _apiKey = State(initialValue: "")
            _protocolKind = State(initialValue: defaultTemplate.protocolKind)
        }
    }

    var body: some View {
        Form {
            if editingProfile == nil {
                Section("模板") {
                    Picker("服务商", selection: $selectedTemplateID) {
                        ForEach(ProviderTemplate.all) { template in
                            Text(template.shortName).tag(template.id)
                        }
                    }
                    .onChange(of: selectedTemplateID) {
                        if let tpl = ProviderTemplate.all.first(where: { $0.id == selectedTemplateID }) {
                            name = tpl.shortName
                            baseURL = tpl.baseURL
                            model = tpl.defaultModel
                            protocolKind = tpl.protocolKind
                        }
                    }
                }
            }

            Section("连接参数") {
                TextField("名称", text: $name)
                Picker("协议", selection: $protocolKind) {
                    ForEach(APIProtocolKind.allCases) { kind in
                        Text(kind.displayName).tag(kind)
                    }
                }
                TextField("Base URL", text: $baseURL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                TextField("模型", text: $model)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                SecureField("API Key", text: $apiKey)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            }

            Section {
                Button(editingProfile == nil ? "保存并启用" : "保存修改") {
                    let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
                    let finalName = trimmedName.isEmpty ? "自定义" : trimmedName
                    let profile = APIProfile(
                        id: editingProfile?.id ?? UUID(),
                        name: finalName,
                        protocolKind: protocolKind,
                        baseURL: baseURL,
                        model: model,
                        temperature: editingProfile?.temperature ?? 0.7,
                        maxTokens: editingProfile?.maxTokens ?? 1024,
                        streamingEnabled: editingProfile?.streamingEnabled ?? true,
                        customHeaders: editingProfile?.customHeaders ?? [:]
                    )
                    appState.upsertProfile(profile, apiKey: apiKey)
                    appState.selectProfile(profile.id)
                    WKInterfaceDevice.current().play(.success)
                    dismiss()
                }
                .buttonStyle(.borderedProminent)

                if let existing = editingProfile {
                    Button("删除此配置", role: .destructive) {
                        appState.deleteProfile(existing)
                        WKInterfaceDevice.current().play(.directionDown)
                        dismiss()
                    }
                }
            }
        }
        .navigationTitle(editingProfile == nil ? "添加 API" : "修改 API")
        .onAppear {
            if !didLoadExistingKey, let existing = editingProfile {
                apiKey = appState.apiKey(for: existing.id)
                didLoadExistingKey = true
            }
        }
    }

    private static func matchTemplateID(for profile: APIProfile) -> String {
        ProviderTemplate.all.first {
            $0.protocolKind == profile.protocolKind &&
            ($0.shortName == profile.name || $0.name == profile.name)
        }?.id ?? ProviderTemplate.all.last?.id ?? "custom"
    }
}
