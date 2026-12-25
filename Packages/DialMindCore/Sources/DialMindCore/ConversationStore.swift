import Foundation

/// Pure conversation utilities shared by iOS and watchOS targets.
public enum ConversationHelper {
    /// Trims conversation history to fit both turn and character budgets, preserving newest messages.
    public static func trimContext(
        messages: [ChatMessage],
        maxTurns: Int,
        maxCharacters: Int = 8_000
    ) -> [ChatMessage] {
        let valid = messages.filter { !$0.isError && !$0.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        guard maxTurns > 0, !valid.isEmpty else { return [] }

        let maxMessages = maxTurns * 2
        let tail = valid.suffix(maxMessages)

        var selected: [ChatMessage] = []
        var totalChars = 0

        for message in tail.reversed() {
            let length = message.content.count
            if !selected.isEmpty && totalChars + length > maxCharacters {
                break
            }
            selected.append(message)
            totalChars += length
        }
        var ordered: [ChatMessage] = selected.reversed()
        while let first = ordered.first, first.role != .user {
            ordered.removeFirst()
        }
        return ordered
    }

    /// Generates a concise single-line session title from the first user prompt.
    public static func generateTitle(from prompt: String, maxLength: Int = 18) -> String {
        let singleLine = prompt
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        guard !singleLine.isEmpty else { return "新对话" }
        if singleLine.count <= maxLength {
            return singleLine
        }
        return String(singleLine.prefix(maxLength)) + "…"
    }
}
