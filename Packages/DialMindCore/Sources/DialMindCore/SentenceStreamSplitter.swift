import Foundation

/// Incrementally splits streaming LLM text into clean, speakable sentences for low-latency TTS.
public struct SentenceStreamSplitter: Sendable {
    public let minSentenceLength: Int

    private var buffer: String = ""
    private var pendingShort: String = ""

    private static let cjkTerminators: Set<Character> = ["。", "！", "？", "；"]
    private static let closingQuotesAndBrackets: Set<Character> = [
        "”", "’", "」", "』", "》", "）", ")", "\"", "'", "]"
    ]
    private static let markdownWrappers: Set<Character> = ["*", "_", "`", "~"]
    private static let leadingWrappers: Set<Character> = [
        "*", "_", "`", "~", "(", "[", "\"", "'", "“", "‘", "（", "「", "『", "《"
    ]
    private static let abbreviations: Set<String> = [
        "mr", "mrs", "ms", "dr", "prof", "sr", "jr", "st", "vs", "etc",
        "eg", "ie", "e.g", "i.e", "u.s", "u.k", "a.m", "p.m", "ph.d",
        "no", "fig", "inc", "ltd", "co", "corp", "dept", "est", "vol",
        "jan", "feb", "mar", "apr", "jun", "jul", "aug", "sep", "sept",
        "oct", "nov", "dec"
    ]

    private static let codeFenceMarkerRegex = try! NSRegularExpression(pattern: "```")
    private static let headingRegex = try! NSRegularExpression(pattern: "^[ \\t]*#{1,6}[ \\t]+")
    private static let blockquoteRegex = try! NSRegularExpression(pattern: "^[ \\t]*(?:>[ \\t]*)+")
    private static let bulletListRegex = try! NSRegularExpression(pattern: "^[ \\t]*[-*+][ \\t]+")
    private static let imageRegex = try! NSRegularExpression(pattern: "!\\[([^\\]]*)\\]\\([^)]*\\)")
    private static let linkRegex = try! NSRegularExpression(pattern: "\\[([^\\]]+)\\]\\([^)]*\\)")
    private static let italicAsteriskRegex = try! NSRegularExpression(pattern: "\\*([^\\s*](?:[^*\\n]*[^\\s*])?)\\*")
    private static let multiWhitespaceRegex = try! NSRegularExpression(pattern: "\\s+")

    public init(minSentenceLength: Int = 4) {
        self.minSentenceLength = max(1, minSentenceLength)
    }

    /// Feeds a new streaming text chunk and returns any complete, sanitized sentences ready for speech.
    public mutating func feed(_ chunk: String) -> [String] {
        guard !chunk.isEmpty else { return [] }
        let normalized = chunk
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        buffer.append(normalized)
        return drain(isFinal: false)
    }

    /// Flushes any trailing buffered text at the end of a stream.
    public mutating func finish() -> [String] {
        var output = drain(isFinal: true)
        if !buffer.isEmpty {
            let remainder = Self.sanitizeForSpeech(buffer)
            buffer = ""
            if !remainder.isEmpty {
                if !pendingShort.isEmpty {
                    output.append(Self.joinFragments(pendingShort, remainder))
                    pendingShort = ""
                } else {
                    output.append(remainder)
                }
            }
        }
        if !pendingShort.isEmpty {
            output.append(pendingShort)
            pendingShort = ""
        }
        return output
    }

    /// Removes lightweight Markdown syntax and collapses whitespace so text sounds natural when spoken.
    public static func sanitizeForSpeech(_ text: String) -> String {
        guard !text.isEmpty else { return "" }
        let normalized = text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")

        var cleanedLines: [String] = []
        for rawLine in normalized.split(separator: "\n", omittingEmptySubsequences: false) {
            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty { continue }
            if Self.isPureCodeFenceLine(trimmed) || Self.isHorizontalRule(trimmed) {
                continue
            }

            var line = String(rawLine)
            line = Self.replace(regex: codeFenceMarkerRegex, in: line, with: "")
            line = Self.replace(regex: headingRegex, in: line, with: "")
            line = Self.replace(regex: blockquoteRegex, in: line, with: "")
            line = Self.replace(regex: bulletListRegex, in: line, with: "")
            line = Self.replace(regex: imageRegex, in: line, with: "$1")
            line = Self.replace(regex: linkRegex, in: line, with: "$1")
            line = line
                .replacingOccurrences(of: "***", with: "")
                .replacingOccurrences(of: "**", with: "")
                .replacingOccurrences(of: "__", with: "")
                .replacingOccurrences(of: "~~", with: "")
                .replacingOccurrences(of: "`", with: "")
            line = Self.replace(regex: italicAsteriskRegex, in: line, with: "$1")

            let lineTrimmed = line.trimmingCharacters(in: .whitespaces)
            if !lineTrimmed.isEmpty {
                cleanedLines.append(lineTrimmed)
            }
        }

        let joined = cleanedLines.joined(separator: " ")
        let collapsed = Self.replace(regex: multiWhitespaceRegex, in: joined, with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        guard collapsed.contains(where: { $0.isLetter || $0.isNumber }) else {
            return ""
        }
        return collapsed
    }

    // MARK: - Internal Scanning

    private mutating func drain(isFinal: Bool) -> [String] {
        var emitted: [String] = []

        while let split = findNextSplit(in: buffer, isFinal: isFinal) {
            let rawSegment = String(buffer[..<split.endIndex])
            buffer.removeSubrange(..<split.endIndex)
            let cleaned = Self.sanitizeForSpeech(rawSegment)

            if cleaned.isEmpty {
                if split.isNewlineBreak && !pendingShort.isEmpty {
                    emitted.append(pendingShort)
                    pendingShort = ""
                }
                continue
            }

            let combined: String
            if pendingShort.isEmpty {
                combined = cleaned
            } else {
                combined = Self.joinFragments(pendingShort, cleaned)
                pendingShort = ""
            }

            if !split.isNewlineBreak && combined.count < minSentenceLength {
                pendingShort = combined
            } else {
                emitted.append(combined)
            }
        }

        return emitted
    }

    private struct SplitPoint {
        let endIndex: String.Index
        let isNewlineBreak: Bool
    }

    private func findNextSplit(in text: String, isFinal: Bool) -> SplitPoint? {
        var idx = text.startIndex
        while idx < text.endIndex {
            let ch = text[idx]

            // 1. Newline always ends the current segment.
            if ch == "\n" {
                return SplitPoint(endIndex: text.index(after: idx), isNewlineBreak: true)
            }

            // 2. CJK sentence terminators split immediately.
            if Self.cjkTerminators.contains(ch) {
                let end = consumeTrailing(in: text, from: text.index(after: idx), segmentPrefix: text[..<idx], repeatTerminators: true)
                return SplitPoint(endIndex: end, isNewlineBreak: false)
            }

            // 3. ASCII '!' and '?'
            if ch == "!" || ch == "?" {
                if shouldSkipASCIIExclamationOrQuestion(in: text, at: idx) {
                    idx = text.index(after: idx)
                    continue
                }
                let after = text.index(after: idx)
                let end = consumeTrailing(in: text, from: after, segmentPrefix: text[..<idx], repeatTerminators: true)
                if end == text.endIndex {
                    let prevChar = idx > text.startIndex ? text[text.index(before: idx)] : nil
                    if let prevChar, prevChar.isLetter || prevChar.isNumber || Self.closingQuotesAndBrackets.contains(prevChar) || Self.markdownWrappers.contains(prevChar) {
                        return SplitPoint(endIndex: end, isNewlineBreak: false)
                    }
                    idx = after
                    continue
                }
                let nextChar = text[end]
                if nextChar.isWhitespace || nextChar == "\n" || !nextChar.isASCII {
                    return SplitPoint(endIndex: end, isNewlineBreak: false)
                }
                idx = after
                continue
            }

            // 4. ASCII '.'
            if ch == "." {
                if let end = periodSplitEnd(in: text, at: idx, isFinal: isFinal) {
                    return SplitPoint(endIndex: end, isNewlineBreak: false)
                }
                idx = text.index(after: idx)
                continue
            }

            idx = text.index(after: idx)
        }
        return nil
    }

    private func shouldSkipASCIIExclamationOrQuestion(in text: String, at idx: String.Index) -> Bool {
        if idx == text.startIndex { return true }
        let prev = text[text.index(before: idx)]
        if prev.isWhitespace || prev == "\n" {
            return true
        }
        if chEquals(text, idx, "!") {
            let nextIdx = text.index(after: idx)
            if nextIdx < text.endIndex {
                let next = text[nextIdx]
                // Protect != and Markdown image syntax ![alt](url).
                if next == "=" || next == "[" {
                    return true
                }
            }
        }
        if Self.tokenBeforeContainsURLScheme(in: text, upTo: idx) {
            return true
        }
        return false
    }

    private func chEquals(_ text: String, _ idx: String.Index, _ expected: Character) -> Bool {
        text[idx] == expected
    }

    private func periodSplitEnd(in text: String, at idx: String.Index, isFinal: Bool) -> String.Index? {
        // Protect ellipses ("...").
        if idx > text.startIndex && text[text.index(before: idx)] == "." {
            return nil
        }
        let after = text.index(after: idx)
        if after < text.endIndex && text[after] == "." {
            return nil
        }

        let end = consumeTrailing(in: text, from: after, segmentPrefix: text[..<idx], repeatTerminators: false)
        if end == text.endIndex {
            // Wait for subsequent chunk during streaming so decimals like "3." + "14" or "v1." + "0" never split.
            guard isFinal else { return nil }
        } else {
            let nextChar = text[end]
            guard nextChar == " " || nextChar == "\t" || nextChar == "\n" else {
                return nil
            }
        }

        // Protect URLs like https://example.com
        if Self.tokenBeforeContainsURLScheme(in: text, upTo: idx) {
            return nil
        }

        // Protect numbered list markers ("1. ", "2. ", "10. ").
        let trimmedPrefix = text[..<idx].trimmingCharacters(in: .whitespaces)
        if (1...3).contains(trimmedPrefix.count) && trimmedPrefix.allSatisfy({ $0.isASCII && $0.isNumber }) {
            return nil
        }

        // Protect common abbreviations and single-letter initials.
        let word = Self.wordBefore(in: text, upTo: idx)
        if word.isEmpty {
            return nil
        }
        let lower = word.lowercased()
        if Self.abbreviations.contains(lower) {
            return nil
        }
        if lower.count == 1 && lower.allSatisfy({ $0.isASCII && $0.isLetter }) {
            return nil
        }
        if Self.isAlternatingInitialism(lower) {
            return nil
        }

        return end
    }

    private func consumeTrailing(
        in text: String,
        from start: String.Index,
        segmentPrefix: Substring,
        repeatTerminators: Bool
    ) -> String.Index {
        var cursor = start
        while cursor < text.endIndex {
            let ch = text[cursor]
            if repeatTerminators && (Self.cjkTerminators.contains(ch) || ch == "!" || ch == "?") {
                cursor = text.index(after: cursor)
                continue
            }
            if Self.closingQuotesAndBrackets.contains(ch) {
                cursor = text.index(after: cursor)
                continue
            }
            if Self.markdownWrappers.contains(ch) && segmentPrefix.contains(ch) {
                cursor = text.index(after: cursor)
                continue
            }
            break
        }
        return cursor
    }

    private static func tokenBeforeContainsURLScheme(in text: String, upTo idx: String.Index) -> Bool {
        var cursor = idx
        while cursor > text.startIndex {
            let prev = text.index(before: cursor)
            if text[prev].isWhitespace || text[prev] == "\n" {
                break
            }
            cursor = prev
        }
        return text[cursor...idx].contains("://")
    }

    private static func wordBefore(in text: String, upTo idx: String.Index) -> String {
        var cursor = idx
        while cursor > text.startIndex {
            let prev = text.index(before: cursor)
            if text[prev].isWhitespace || text[prev] == "\n" {
                break
            }
            cursor = prev
        }
        var word = Substring(text[cursor..<idx])
        while let first = word.first, leadingWrappers.contains(first) {
            word = word.dropFirst()
        }
        return String(word)
    }

    private static func isAlternatingInitialism(_ lower: String) -> Bool {
        let parts = lower.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count >= 2 else { return false }
        return parts.allSatisfy { $0.count == 1 && $0.allSatisfy { $0.isASCII && $0.isLetter } }
    }

    private static func isPureCodeFenceLine(_ trimmed: String) -> Bool {
        guard trimmed.hasPrefix("```") else { return false }
        let rest = trimmed.dropFirst(3)
        return !rest.contains("`") && !rest.contains(where: \.isWhitespace)
    }

    private static func isHorizontalRule(_ trimmed: String) -> Bool {
        let compact = trimmed.filter { !$0.isWhitespace }
        guard compact.count >= 3, let first = compact.first else { return false }
        guard first == "-" || first == "*" || first == "_" else { return false }
        return compact.allSatisfy { $0 == first }
    }

    private static func joinFragments(_ lhs: String, _ rhs: String) -> String {
        guard let last = lhs.last, let first = rhs.first else {
            return lhs + rhs
        }
        if last.isASCII && first.isASCII && (first.isLetter || first.isNumber) {
            return lhs + " " + rhs
        }
        return lhs + rhs
    }

    private static func replace(regex: NSRegularExpression, in text: String, with template: String) -> String {
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        return regex.stringByReplacingMatches(in: text, options: [], range: range, withTemplate: template)
    }
}
