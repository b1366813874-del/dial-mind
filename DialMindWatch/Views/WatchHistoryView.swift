import SwiftUI
import DialMindCore

struct WatchHistoryView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        List {
            Button {
                appState.startNewSession()
                dismiss()
            } label: {
                Label("开启新对话", systemImage: "plus.bubble.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tint)
            }

            Section("最近对话") {
                ForEach(appState.sessions) { session in
                    Button {
                        appState.selectSession(session.id)
                        dismiss()
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(session.title)
                                    .font(.caption)
                                    .lineLimit(1)
                                Text("\(session.messages.count) 条消息")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            if session.id == appState.activeSession?.id {
                                Image(systemName: "checkmark")
                                    .foregroundStyle(.tint)
                            }
                        }
                    }
                }
                .onDelete { offsets in
                    let ids = offsets.map { appState.sessions[$0].id }
                    ids.forEach { appState.deleteSession($0) }
                }
            }
        }
        .navigationTitle("历史")
    }
}
