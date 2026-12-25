import SwiftUI
import DialMindCore

struct IOSPresetsView: View {
    @Environment(AppState.self) private var appState
    @State private var editingPreset: AssistantPreset?

    var body: some View {
        NavigationStack {
            List {
                ForEach(appState.presets) { preset in
                    Button {
                        editingPreset = preset
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: preset.systemIcon)
                                .font(.title3)
                                .foregroundStyle(.tint)
                                .frame(width: 28)
                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 6) {
                                    Text(preset.name)
                                        .font(.headline)
                                        .foregroundStyle(.primary)
                                    if preset.id == appState.activePreset?.id {
                                        Text("当前使用")
                                            .font(.caption2)
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(Color.accentColor.opacity(0.14))
                                            .clipShape(Capsule())
                                    }
                                }
                                Text(preset.systemPrompt)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(2)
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
                    let targets = offsets.map { appState.presets[$0] }
                    targets.forEach { appState.deletePreset($0) }
                }
            }
            .navigationTitle("提示词预设")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        editingPreset = AssistantPreset(
                            name: "新预设",
                            systemIcon: "sparkles",
                            systemPrompt: "请用简洁友好的中文回答用户问题。"
                        )
                    } label: {
                        Image(systemName: "plus")
                    }
                }
            }
            .sheet(item: $editingPreset) { preset in
                IOSPresetEditorView(preset: preset)
            }
        }
    }
}

private struct IOSPresetEditorView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss

    @State private var draft: AssistantPreset

    private let iconOptions = [
        "bolt.fill", "sparkles", "globe", "book.closed.fill",
        "brain.head.profile", "lightbulb.fill", "terminal.fill", "heart.text.square.fill"
    ]

    init(preset: AssistantPreset) {
        _draft = State(initialValue: preset)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("预设名称与图标") {
                    TextField("预设名称", text: $draft.name)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 12) {
                            ForEach(iconOptions, id: \.self) { icon in
                                Button {
                                    draft.systemIcon = icon
                                } label: {
                                    Image(systemName: icon)
                                        .font(.title3)
                                        .frame(width: 40, height: 40)
                                        .background(draft.systemIcon == icon ? Color.accentColor.opacity(0.2) : Color(.secondarySystemBackground))
                                        .clipShape(RoundedRectangle(cornerRadius: 10))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }

                Section("System Prompt（系统提示词）") {
                    TextEditor(text: $draft.systemPrompt)
                        .frame(minHeight: 140)
                }

                Section {
                    Button("设为当前默认预设") {
                        appState.upsertPreset(draft)
                        appState.selectPreset(draft.id)
                        dismiss()
                    }
                }
            }
            .navigationTitle("编辑预设")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("保存") {
                        appState.upsertPreset(draft)
                        dismiss()
                    }
                    .disabled(draft.name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }
}
