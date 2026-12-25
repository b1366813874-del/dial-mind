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
    @State private var newStarter = ""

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

                Section("快捷开场白 (Quick Starters)") {
                    ForEach(Array(draft.quickStarters.enumerated()), id: \.offset) { index, starter in
                        Text(starter)
                            .font(.subheadline)
                            .contextMenu {
                                Button(role: .destructive) {
                                    draft.quickStarters.remove(at: index)
                                } label: {
                                    Label("删除", systemImage: "trash")
                                }
                            }
                    }
                    .onDelete { offsets in
                        draft.quickStarters.remove(atOffsets: offsets)
                    }

                    HStack(spacing: 8) {
                        TextField("添加一句常用提问…", text: $newStarter)
                        Button {
                            addStarter()
                        } label: {
                            Image(systemName: "plus.circle.fill")
                                .foregroundStyle(.tint)
                        }
                        .disabled(newStarter.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }

                Section {
                    Button("设为当前默认预设") {
                        commitPendingStarter()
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
                        commitPendingStarter()
                        appState.upsertPreset(draft)
                        dismiss()
                    }
                    .disabled(draft.name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }

    private func addStarter() {
        let trimmed = newStarter.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        draft.quickStarters.append(trimmed)
        newStarter = ""
    }

    private func commitPendingStarter() {
        addStarter()
    }
}
