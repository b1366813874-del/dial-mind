import SwiftUI
import UIKit
import DialMindCore

struct IOSChatView: View {
    var focusComposerNonce: Int = 0

    @Environment(AppState.self) private var appState
    @Environment(SpeechSpeaker.self) private var speaker

    @State private var draft = ""
    @State private var showHistory = false
    @State private var isAutoScrollEnabled = true
    @State private var lastScrollOffset: CGFloat = 0
    @State private var lastHandledFocusNonce = 0
    @FocusState private var isComposerFocused: Bool

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if !appState.activeAPIKeyConfigured {
                    configWarningBanner
                }

                GeometryReader { outer in
                    let viewportHeight = outer.size.height
                    ScrollViewReader { proxy in
                        ZStack(alignment: .bottomTrailing) {
                            ScrollView {
                                LazyVStack(alignment: .leading, spacing: 12) {
                                    if appState.currentMessages.isEmpty {
                                        emptyStateView
                                    } else {
                                        ForEach(appState.currentMessages) { message in
                                            IOSMessageBubble(
                                                message: message,
                                                isStreaming: appState.isStreaming && message.id == appState.currentMessages.last?.id,
                                                isSpeaking: speaker.isSpeaking && speaker.speakingMessageID == message.id,
                                                onCopy: {
                                                    UIPasteboard.general.string = message.content
                                                    appState.showStatusBanner("已复制到剪贴板", autoDismissSeconds: 1.8)
                                                },
                                                onSpeak: {
                                                    speaker.toggleSpeak(message.content, messageID: message.id)
                                                },
                                                onRetry: message.isError ? {
                                                    appState.retryLastMessage()
                                                } : nil
                                            )
                                            .id(message.id)
                                        }
                                    }
                                    Color.clear
                                        .frame(height: 1)
                                        .id("bottom")
                                }
                                .padding(.horizontal, 16)
                                .padding(.vertical, 12)
                                .background(
                                    GeometryReader { geo in
                                        let frame = geo.frame(in: .named("iosChatScroll"))
                                        Color.clear.preference(
                                            key: ScrollMetricsPreferenceKey.self,
                                            value: ScrollMetrics(minY: frame.minY, maxY: frame.maxY)
                                        )
                                    }
                                )
                            }
                            .coordinateSpace(name: "iosChatScroll")
                            .simultaneousGesture(
                                DragGesture(minimumDistance: 6)
                                    .onChanged { value in
                                        if value.translation.height > 8 && isAutoScrollEnabled {
                                            isAutoScrollEnabled = false
                                        }
                                    }
                            )
                            .onPreferenceChange(ScrollMetricsPreferenceKey.self) { metrics in
                                let scrollOffset = -metrics.minY
                                let distanceFromBottom = metrics.maxY - viewportHeight
                                if distanceFromBottom <= 36 {
                                    if !isAutoScrollEnabled {
                                        isAutoScrollEnabled = true
                                    }
                                } else if scrollOffset < lastScrollOffset - 4 {
                                    if isAutoScrollEnabled {
                                        isAutoScrollEnabled = false
                                    }
                                }
                                lastScrollOffset = scrollOffset
                            }
                            .onChange(of: appState.activeSessionID) {
                                isAutoScrollEnabled = true
                                lastScrollOffset = 0
                                proxy.scrollTo("bottom", anchor: .bottom)
                            }
                            .onChange(of: appState.currentMessages.last?.content) {
                                if isAutoScrollEnabled {
                                    proxy.scrollTo("bottom", anchor: .bottom)
                                }
                            }
                            .onChange(of: appState.currentMessages.last?.reasoning) {
                                if isAutoScrollEnabled {
                                    proxy.scrollTo("bottom", anchor: .bottom)
                                }
                            }
                            .onChange(of: appState.currentMessages.count) {
                                if isAutoScrollEnabled {
                                    proxy.scrollTo("bottom", anchor: .bottom)
                                }
                            }
                            .onAppear {
                                consumeFocusIfNeeded(proxy: proxy)
                            }
                            .onChange(of: focusComposerNonce) {
                                consumeFocusIfNeeded(proxy: proxy)
                            }

                            if !isAutoScrollEnabled && !appState.currentMessages.isEmpty {
                                Button {
                                    isAutoScrollEnabled = true
                                    withAnimation(.easeOut(duration: 0.2)) {
                                        proxy.scrollTo("bottom", anchor: .bottom)
                                    }
                                } label: {
                                    Label("回到底部", systemImage: "arrow.down")
                                        .font(.caption.weight(.semibold))
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 7)
                                        .background(.ultraThinMaterial)
                                        .clipShape(Capsule())
                                        .shadow(radius: 3, y: 1)
                                }
                                .buttonStyle(.plain)
                                .padding(.trailing, 14)
                                .padding(.bottom, 10)
                            }
                        }
                    }
                }

                Divider()
                composerBar
            }
            .navigationTitle(appState.activePreset?.name ?? "DialMind")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        showHistory = true
                    } label: {
                        Image(systemName: "clock.arrow.circlepath")
                    }
                }
                ToolbarItem(placement: .principal) {
                    profilePresetMenu
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        speaker.stop()
                        appState.startNewSession()
                    } label: {
                        Image(systemName: "square.and.pencil")
                    }
                }
            }
            .sheet(isPresented: $showHistory) {
                IOSSessionHistorySheet()
            }
        }
    }

    private func consumeFocusIfNeeded(proxy: ScrollViewProxy) {
        guard focusComposerNonce != lastHandledFocusNonce else { return }
        lastHandledFocusNonce = focusComposerNonce
        isAutoScrollEnabled = true
        lastScrollOffset = 0
        proxy.scrollTo("bottom", anchor: .bottom)
        isComposerFocused = true
    }

    private var configWarningBanner: some View {
        HStack(spacing: 8) {
            Image(systemName: "key.fill")
                .foregroundStyle(.orange)
            Text("当前配置尚未填写 API Key，请前往“API 配置”标签完成填写。")
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(Color.orange.opacity(0.12))
    }

    private var profilePresetMenu: some View {
        Menu {
            Section("切换 API / 模型") {
                ForEach(appState.profiles) { profile in
                    Button {
                        appState.selectProfile(profile.id)
                    } label: {
                        Label(
                            "\(profile.name) · \(profile.model)",
                            systemImage: profile.id == appState.activeProfile?.id ? "checkmark" : "server.rack"
                        )
                    }
                }
            }
            Section("切换提示词预设") {
                ForEach(appState.presets) { preset in
                    Button {
                        appState.selectPreset(preset.id)
                    } label: {
                        Label(
                            preset.name,
                            systemImage: preset.id == appState.activePreset?.id ? "checkmark" : preset.systemIcon
                        )
                    }
                }
            }
        } label: {
            VStack(spacing: 1) {
                HStack(spacing: 4) {
                    Text(appState.activeProfile?.name ?? "未配置")
                        .font(.subheadline.weight(.semibold))
                    Image(systemName: "chevron.down")
                        .font(.caption2.weight(.bold))
                }
                Text(appState.activePreset?.name ?? "腕上速答")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            .foregroundStyle(.primary)
        }
    }

    private var emptyStateView: some View {
        VStack(spacing: 18) {
            Spacer(minLength: 36)
            Image(systemName: appState.activePreset?.systemIcon ?? "sparkles")
                .font(.system(size: 42))
                .foregroundStyle(.tint)
            VStack(spacing: 6) {
                Text("DialMind · 腕智")
                    .font(.title3.weight(.semibold))
                Text("当前模型：\(appState.activeProfile?.model ?? "未选择")")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            if let starters = appState.activePreset?.quickStarters, !starters.isEmpty {
                VStack(spacing: 8) {
                    ForEach(starters, id: \.self) { prompt in
                        Button {
                            appState.sendMessage(prompt)
                        } label: {
                            HStack {
                                Text(prompt)
                                    .font(.subheadline)
                                    .multilineTextAlignment(.leading)
                                Spacer()
                                Image(systemName: "arrow.up.circle.fill")
                                    .foregroundStyle(.tint)
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 10)
                            .background(Color(.secondarySystemBackground))
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.top, 8)
            }
        }
        .frame(maxWidth: .infinity)
    }

    private var composerBar: some View {
        HStack(alignment: .bottom, spacing: 10) {
            TextField("输入消息或用键盘听写…", text: $draft, axis: .vertical)
                .lineLimit(1...5)
                .focused($isComposerFocused)
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .background(Color(.secondarySystemBackground))
                .clipShape(RoundedRectangle(cornerRadius: 18))

            if appState.isStreaming {
                Button {
                    appState.stopStreaming()
                } label: {
                    Image(systemName: "stop.circle.fill")
                        .font(.system(size: 32))
                        .foregroundStyle(.red)
                }
            } else {
                Button {
                    sendCurrentDraft()
                } label: {
                    Image(systemName: "arrow.up.circle.fill")
                        .font(.system(size: 32))
                        .foregroundStyle(canSend ? Color.accentColor : Color.secondary.opacity(0.4))
                }
                .disabled(!canSend)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Color(.systemBackground))
    }

    private var canSend: Bool {
        !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func sendCurrentDraft() {
        let text = draft
        draft = ""
        isComposerFocused = false
        isAutoScrollEnabled = true
        lastScrollOffset = 0
        appState.sendMessage(text)
    }
}

private struct IOSMessageBubble: View {
    let message: ChatMessage
    let isStreaming: Bool
    let isSpeaking: Bool
    let onCopy: () -> Void
    let onSpeak: () -> Void
    let onRetry: (() -> Void)?

    @State private var showReasoning = false

    var body: some View {
        HStack {
            if message.role == .user {
                Spacer(minLength: 42)
            }

            VStack(alignment: message.role == .user ? .trailing : .leading, spacing: 6) {
                if let reasoning = message.reasoning, !reasoning.isEmpty {
                    DisclosureGroup("思考过程", isExpanded: $showReasoning) {
                        Text(reasoning)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.top, 4)
                    }
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                    .padding(10)
                    .background(Color(.tertiarySystemBackground))
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                }

                Group {
                    if message.content.isEmpty && isStreaming {
                        HStack(spacing: 6) {
                            ProgressView()
                                .controlSize(.small)
                            Text("正在思考…")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                    } else if message.isError {
                        Text(message.content)
                            .font(.body)
                            .textSelection(.enabled)
                    } else {
                        MarkdownText(text: message.content)
                            .font(.body)
                            .textSelection(.enabled)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .foregroundStyle(bubbleTextColor)
                .background(bubbleBackground)
                .clipShape(RoundedRectangle(cornerRadius: 16))

                if message.role == .assistant && !isStreaming && !message.content.isEmpty {
                    HStack(spacing: 14) {
                        Button(action: onCopy) {
                            Label("复制", systemImage: "doc.on.doc")
                        }
                        Button(action: onSpeak) {
                            Label(
                                isSpeaking ? "停止" : "朗读",
                                systemImage: isSpeaking ? "speaker.slash.fill" : "speaker.wave.2"
                            )
                        }
                        .foregroundStyle(isSpeaking ? Color.accentColor : .secondary)
                        if let onRetry {
                            Button(action: onRetry) {
                                Label("重试", systemImage: "arrow.clockwise")
                            }
                            .foregroundStyle(.orange)
                        }
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .buttonStyle(.plain)
                    .padding(.horizontal, 4)
                }
            }

            if message.role != .user {
                Spacer(minLength: 42)
            }
        }
    }

    private var bubbleTextColor: Color {
        if message.role == .user { return .white }
        if message.isError { return .red }
        return .primary
    }

    private var bubbleBackground: Color {
        if message.role == .user { return .accentColor }
        if message.isError { return Color.red.opacity(0.12) }
        return Color(.secondarySystemBackground)
    }
}

private struct IOSSessionHistorySheet: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                ForEach(appState.sessions) { session in
                    Button {
                        appState.selectSession(session.id)
                        dismiss()
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(session.title)
                                    .font(.headline)
                                    .foregroundStyle(.primary)
                                Text("\(session.messages.count) 条消息 · \(session.updatedAt.formatted(date: .abbreviated, time: .shortened))")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            if session.id == appState.activeSession?.id {
                                Image(systemName: "checkmark.circle.fill")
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
            .navigationTitle("历史对话")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("关闭") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("新对话") {
                        appState.startNewSession()
                        dismiss()
                    }
                }
            }
        }
    }
}
