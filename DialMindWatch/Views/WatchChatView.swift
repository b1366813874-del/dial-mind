import SwiftUI
import WatchKit
import DialMindCore

struct WatchChatView: View {
    var askHighlightNonce: Int = 0

    @Environment(AppState.self) private var appState
    @Environment(SpeechSpeaker.self) private var speaker

    @State private var isAutoScrollEnabled = true
    @State private var lastScrollOffset: CGFloat = 0
    @State private var isAskButtonHighlighted = false
    @State private var highlightResetTask: Task<Void, Never>?
    @State private var lastHandledHighlightNonce = 0

    var body: some View {
        GeometryReader { outer in
            let viewportHeight = outer.size.height
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 8) {
                        activeHeaderPill

                        if let banner = appState.statusBanner {
                            statusBannerCard(banner)
                        }

                        if !appState.activeAPIKeyConfigured {
                            missingKeyCard
                        }

                        if appState.currentMessages.isEmpty {
                            emptyPromptSection
                        } else {
                            ForEach(appState.currentMessages) { message in
                                WatchMessageBubble(
                                    message: message,
                                    isStreaming: appState.isStreaming && message.id == appState.currentMessages.last?.id,
                                    isSpeaking: speaker.isSpeaking && speaker.speakingMessageID == message.id,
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

                        actionControls
                            .id("bottom")
                    }
                    .padding(.horizontal, 4)
                    .padding(.bottom, 12)
                    .background(
                        GeometryReader { geo in
                            let frame = geo.frame(in: .named("watchChatScroll"))
                            Color.clear.preference(
                                key: ScrollMetricsPreferenceKey.self,
                                value: ScrollMetrics(minY: frame.minY, maxY: frame.maxY)
                            )
                        }
                    )
                }
                .coordinateSpace(name: "watchChatScroll")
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
                    if distanceFromBottom <= 28 {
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
                .onChange(of: appState.isStreaming) { _, streaming in
                    if streaming {
                        clearAskHighlight()
                    }
                }
                .onAppear {
                    consumeAskHighlightIfNeeded(proxy: proxy)
                }
                .onChange(of: askHighlightNonce) {
                    consumeAskHighlightIfNeeded(proxy: proxy)
                }
            }
        }
        .navigationTitle("腕智")
        .onDisappear {
            highlightResetTask?.cancel()
            highlightResetTask = nil
        }
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                NavigationLink(value: WatchRoute.history) {
                    Image(systemName: "clock")
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                NavigationLink(value: WatchRoute.settings) {
                    Image(systemName: "slider.horizontal.3")
                }
            }
        }
    }

    private func consumeAskHighlightIfNeeded(proxy: ScrollViewProxy) {
        guard askHighlightNonce != lastHandledHighlightNonce else { return }
        lastHandledHighlightNonce = askHighlightNonce
        isAutoScrollEnabled = true
        lastScrollOffset = 0
        proxy.scrollTo("bottom", anchor: .bottom)
        triggerAskHighlight()
    }

    private func triggerAskHighlight() {
        highlightResetTask?.cancel()
        isAskButtonHighlighted = true
        highlightResetTask = Task {
            try? await Task.sleep(for: .milliseconds(3500))
            guard !Task.isCancelled else { return }
            isAskButtonHighlighted = false
        }
    }

    private func clearAskHighlight() {
        highlightResetTask?.cancel()
        highlightResetTask = nil
        isAskButtonHighlighted = false
    }

    private func statusBannerCard(_ message: String) -> some View {
        HStack(alignment: .top, spacing: 6) {
            Image(systemName: "checkmark.circle.fill")
                .font(.caption2)
                .foregroundStyle(.tint)
            Text(message)
                .font(.caption2)
                .foregroundStyle(.primary)
                .lineLimit(2)
            Spacer(minLength: 0)
            Button {
                appState.dismissStatusBanner()
            } label: {
                Image(systemName: "xmark")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
        }
        .padding(7)
        .background(Color.accentColor.opacity(0.16))
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }

    private var activeHeaderPill: some View {
        NavigationLink(value: WatchRoute.settings) {
            HStack(spacing: 4) {
                Image(systemName: appState.activePreset?.systemIcon ?? "bolt.fill")
                    .font(.caption2)
                    .foregroundStyle(.tint)
                Text(appState.activeProfile?.name ?? "未配置")
                    .font(.caption2.weight(.semibold))
                    .lineLimit(1)
                Text("·")
                    .foregroundStyle(.secondary)
                Text(appState.activePreset?.name ?? "速答")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(Color.secondary.opacity(0.18))
            .clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private var missingKeyCard: some View {
        VStack(alignment: .leading, spacing: 4) {
            Label("尚未配置 Key", systemImage: "key.fill")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.orange)
            Text("可在 iPhone 端配置并自动同步，或在“设置”里手动填写。")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.orange.opacity(0.15))
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }

    private var emptyPromptSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("点按下方语音提问，或选一句快速开始：")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .padding(.top, 2)

            if let starters = appState.activePreset?.quickStarters.prefix(2) {
                ForEach(Array(starters), id: \.self) { prompt in
                    Button {
                        WKInterfaceDevice.current().play(.click)
                        isAutoScrollEnabled = true
                        lastScrollOffset = 0
                        appState.sendMessage(prompt)
                    } label: {
                        Text(prompt)
                            .font(.caption2)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .lineLimit(2)
                    }
                    .buttonStyle(.bordered)
                }
            }
        }
    }

    private var actionControls: some View {
        VStack(spacing: 6) {
            if appState.isStreaming {
                Button(role: .destructive) {
                    appState.stopStreaming()
                    WKInterfaceDevice.current().play(.stop)
                } label: {
                    Label("停止生成", systemImage: "stop.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(.red)
            } else {
                if isAskButtonHighlighted {
                    Text("轻点下方按钮即可语音提问")
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.tint)
                        .frame(maxWidth: .infinity, alignment: .center)
                        .transition(.opacity)
                }
                TextFieldLink(prompt: Text("语音提问或输入内容")) {
                    Label("语音 / 提问", systemImage: "mic.fill")
                        .frame(maxWidth: .infinity)
                } onSubmit: { text in
                    clearAskHighlight()
                    WKInterfaceDevice.current().play(.click)
                    isAutoScrollEnabled = true
                    lastScrollOffset = 0
                    appState.sendMessage(text)
                }
                .buttonStyle(.borderedProminent)
                .tint(.accentColor)
                .overlay(
                    Capsule()
                        .stroke(Color.accentColor, lineWidth: isAskButtonHighlighted ? 2.5 : 0)
                        .padding(-2)
                )
                .scaleEffect(isAskButtonHighlighted ? 1.03 : 1.0)
                .animation(.easeInOut(duration: 0.25), value: isAskButtonHighlighted)
            }

            if !appState.currentMessages.isEmpty && !appState.isStreaming {
                HStack(spacing: 6) {
                    Button {
                        speaker.stop()
                        appState.startNewSession()
                    } label: {
                        Image(systemName: "plus.bubble")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)

                    if let lastAssistant = appState.currentMessages.last(where: { $0.role == .assistant && !$0.content.isEmpty }) {
                        let isSpeakingLast = speaker.isSpeaking && speaker.speakingMessageID == lastAssistant.id
                        Button {
                            speaker.toggleSpeak(lastAssistant.content, messageID: lastAssistant.id)
                        } label: {
                            Image(systemName: isSpeakingLast ? "speaker.slash.fill" : "speaker.wave.2.fill")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                    }
                }
            }
        }
        .padding(.top, 4)
    }
}

private struct WatchMessageBubble: View {
    let message: ChatMessage
    let isStreaming: Bool
    let isSpeaking: Bool
    let onSpeak: () -> Void
    let onRetry: (() -> Void)?

    @State private var showReasoning = false

    var body: some View {
        VStack(alignment: message.role == .user ? .trailing : .leading, spacing: 4) {
            if let reasoning = message.reasoning, !reasoning.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Button {
                        withAnimation(.easeInOut(duration: 0.15)) {
                            showReasoning.toggle()
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: showReasoning ? "chevron.down" : "chevron.right")
                                .font(.caption2.weight(.semibold))
                            Text("思考")
                                .font(.caption2.weight(.medium))
                            Spacer(minLength: 0)
                        }
                        .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)

                    if showReasoning {
                        Text(reasoning)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(Color.secondary.opacity(0.14))
                .clipShape(RoundedRectangle(cornerRadius: 8))
            }

            Group {
                if message.content.isEmpty && isStreaming {
                    HStack(spacing: 6) {
                        ProgressView()
                        Text("思考中…")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                } else if message.isError {
                    Text(message.content)
                        .font(.footnote)
                } else {
                    MarkdownText(text: message.content)
                        .font(.footnote)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, alignment: message.role == .user ? .trailing : .leading)
            .foregroundStyle(textColor)
            .background(backgroundColor)
            .clipShape(RoundedRectangle(cornerRadius: 12))

            if message.role == .assistant && !isStreaming && !message.content.isEmpty {
                HStack(spacing: 10) {
                    Button(action: onSpeak) {
                        Image(systemName: isSpeaking ? "speaker.slash.fill" : "speaker.wave.2")
                            .font(.caption2)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(isSpeaking ? Color.accentColor : .secondary)

                    if let onRetry {
                        Button(action: onRetry) {
                            Label("重试", systemImage: "arrow.clockwise")
                                .font(.caption2)
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(.orange)
                    }
                }
                .padding(.horizontal, 4)
            }
        }
    }

    private var textColor: Color {
        if message.role == .user { return .white }
        if message.isError { return .red }
        return .primary
    }

    private var backgroundColor: Color {
        if message.role == .user { return .accentColor }
        if message.isError { return Color.red.opacity(0.2) }
        return Color.secondary.opacity(0.22)
    }
}
