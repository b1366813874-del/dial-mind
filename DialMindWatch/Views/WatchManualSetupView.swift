import SwiftUI
import WatchKit
import DialMindCore

struct WatchManualSetupView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss

    @State private var selectedTemplateID = ProviderTemplate.all[1].id
    @State private var name = "DeepSeek"
    @State private var baseURL = "https://api.deepseek.com"
    @State private var model = "deepseek-chat"
    @State private var apiKey = ""
    @State private var protocolKind: APIProtocolKind = .openAICompatible

    var body: some View {
        Form {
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

            Section("连接参数") {
                TextField("名称", text: $name)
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
                Button("保存并启用") {
                    let profile = APIProfile(
                        name: name.trimmingCharacters(in: .whitespaces).isEmpty ? "自定义" : name,
                        protocolKind: protocolKind,
                        baseURL: baseURL,
                        model: model
                    )
                    appState.upsertProfile(profile, apiKey: apiKey)
                    appState.selectProfile(profile.id)
                    WKInterfaceDevice.current().play(.success)
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .navigationTitle("手动配置")
    }
}
