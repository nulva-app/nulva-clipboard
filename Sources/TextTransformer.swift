import Foundation

enum TextTransformKind: String, CaseIterable, Identifiable {
    case uppercase
    case lowercase
    case titleCase
    case camelCase
    case snakeCase
    case kebabCase
    case unwrapPdfLineBreaks
    case markdownList
    case markdownQuote

    var id: String { rawValue }
}

/// Pure local Unicode-aware text transformations (Latin, Cyrillic, and arbitrary Unicode scripts).
enum TextTransformer {
    static func transform(_ text: String, kind: TextTransformKind) -> String {
        switch kind {
        case .uppercase:
            return text.uppercased()
        case .lowercase:
            return text.lowercased()
        case .titleCase:
            return toTitleCase(text)
        case .camelCase:
            return transformPerLine(text) { toCamelCase($0) }
        case .snakeCase:
            return transformPerLine(text) { toDelimitedCase($0, separator: "_") }
        case .kebabCase:
            return transformPerLine(text) { toDelimitedCase($0, separator: "-") }
        case .unwrapPdfLineBreaks:
            return unwrapPdfLineBreaks(text)
        case .markdownList:
            return toMarkdownList(text)
        case .markdownQuote:
            return toMarkdownQuote(text)
        }
    }

    // MARK: - Title Case (Unicode & apostrophe aware)

    static func toTitleCase(_ text: String) -> String {
        guard !text.isEmpty else { return text }
        var result = ""
        result.reserveCapacity(text.count)
        let chars = Array(text)
        var inWord = false

        for i in 0..<chars.count {
            let ch = chars[i]
            if isWordCharacter(ch) {
                if !inWord {
                    result.append(String(ch).uppercased())
                    inWord = true
                } else {
                    result.append(String(ch).lowercased())
                }
            } else if (ch == "'" || ch == "\u{2019}") && inWord && i + 1 < chars.count && isWordCharacter(chars[i + 1]) {
                result.append(ch)
            } else {
                result.append(ch)
                inWord = false
            }
        }
        return result
    }

    // MARK: - Case Converters (camelCase / snake_case / kebab-case)

    private static func transformPerLine(_ text: String, _ fn: (String) -> String) -> String {
        let normalized = normalizeNewlines(text)
        if !normalized.contains("\n") {
            return fn(normalized)
        }
        return normalized
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map { line in
                let s = String(line)
                return s.trimmingCharacters(in: .whitespaces).isEmpty ? s : fn(s)
            }
            .joined(separator: "\n")
    }

    static func toCamelCase(_ text: String) -> String {
        let words = splitIntoWords(text)
        guard !words.isEmpty else { return text }
        var parts: [String] = []
        parts.reserveCapacity(words.count)
        for (idx, word) in words.enumerated() {
            let lower = word.lowercased()
            if idx == 0 {
                parts.append(lower)
            } else if let first = lower.first {
                parts.append(String(first).uppercased() + String(lower.dropFirst()))
            }
        }
        return parts.joined()
    }

    static func toDelimitedCase(_ text: String, separator: String) -> String {
        let words = splitIntoWords(text)
        guard !words.isEmpty else { return text }
        return words.map { $0.lowercased() }.joined(separator: separator)
    }

    /// Splits arbitrary Latin/Cyrillic text into semantic words across punctuation, whitespace,
    /// camelCase/PascalCase boundaries, acronym transitions (e.g. parseHTMLString -> parse HTML String),
    /// and letter/digit transitions.
    static func splitIntoWords(_ text: String) -> [String] {
        var words: [String] = []
        var current: [Character] = []

        func flush() {
            if !current.isEmpty {
                words.append(String(current))
                current.removeAll(keepingCapacity: true)
            }
        }

        let chars = Array(text)
        for i in 0..<chars.count {
            let ch = chars[i]
            guard isWordCharacter(ch) else {
                flush()
                continue
            }

            if let prev = current.last {
                let prevIsLetter = isLetter(prev)
                let curIsLetter = isLetter(ch)
                let prevIsDigit = isDigit(prev)
                let curIsDigit = isDigit(ch)

                if prevIsLetter && curIsDigit {
                    flush()
                } else if prevIsDigit && curIsLetter {
                    flush()
                } else if isLowercaseLetter(prev) && isUppercaseLetter(ch) {
                    // camelCase boundary: "helloWorld" or "приветМир"
                    flush()
                } else if isUppercaseLetter(prev) && isUppercaseLetter(ch),
                          i + 1 < chars.count,
                          isLowercaseLetter(chars[i + 1]) {
                    // Acronym boundary: "HTMLParser" -> "HTML" + "Parser"
                    flush()
                }
            }
            current.append(ch)
        }
        flush()
        return words
    }

    // MARK: - PDF Line-Break Unwrapping

    /// Unwraps hard line breaks copied from PDFs while preserving paragraphs (\n\n),
    /// list markers (-, *, •, 1., a)), and headings.
    static func unwrapPdfLineBreaks(_ text: String) -> String {
        let normalized = normalizeNewlines(text)
        guard normalized.contains("\n") else { return normalized }

        let rawLines = normalized.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        var paragraphs: [[String]] = []
        var currentParagraph: [String] = []

        for rawLine in rawLines {
            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty {
                if !currentParagraph.isEmpty {
                    paragraphs.append(currentParagraph)
                    currentParagraph.removeAll(keepingCapacity: true)
                }
            } else {
                currentParagraph.append(trimmed)
            }
        }
        if !currentParagraph.isEmpty {
            paragraphs.append(currentParagraph)
        }

        let processedParagraphs = paragraphs.map { unwrapParagraphLines($0) }
        return processedParagraphs.joined(separator: "\n\n")
    }

    private static func unwrapParagraphLines(_ lines: [String]) -> String {
        guard let first = lines.first else { return "" }
        if lines.count == 1 { return first }

        var outputLines: [String] = [first]
        var prevSourceLine = first

        for i in 1..<lines.count {
            let line = lines[i]
            let prevIndex = outputLines.count - 1

            let keepBreak =
                isListLine(line) ||
                isMarkdownHeading(line) ||
                isMarkdownHeading(prevSourceLine) ||
                isStandaloneHeading(prevSourceLine, nextLine: line)

            if keepBreak {
                outputLines.append(line)
            } else if shouldJoinHyphenatedWord(previous: outputLines[prevIndex], next: line) {
                outputLines[prevIndex].removeLast() // drop trailing '-' or soft hyphen in-place
                outputLines[prevIndex].append(line)
            } else {
                outputLines[prevIndex].append(" ")
                outputLines[prevIndex].append(line)
            }

            prevSourceLine = line
        }

        return outputLines.joined(separator: "\n")
    }

    private static func isListLine(_ line: String) -> Bool {
        if line.hasPrefix("- ") || line.hasPrefix("– ") || line.hasPrefix("— ") ||
           line.hasPrefix("* ") || line.hasPrefix("• ") || line.hasPrefix("▪ ") ||
           line.hasPrefix("◦ ") || line.hasPrefix("· ") {
            return true
        }
        if line.range(of: #"^(?:\d{1,3}[\.\)]|[A-Za-zА-Яа-яЁё]\))\s+"#, options: .regularExpression) != nil {
            return true
        }
        return false
    }

    private static func isMarkdownHeading(_ line: String) -> Bool {
        line.range(of: #"^#{1,6}\s+"#, options: .regularExpression) != nil
    }

    private static func isStandaloneHeading(_ line: String, nextLine: String) -> Bool {
        guard !line.isEmpty, line.count <= 60 else { return false }
        // Lines ending with trailing colon often introduce lists or sections
        if line.hasSuffix(":") { return true }
        // Lines ending in continuation punctuation or hyphen are not headings
        if let last = line.last, last == "," || last == ";" || last == "-" || last == "\u{00AD}" {
            return false
        }
        // ALL-CAPS heading line (at least 3 letters)
        let letters = line.filter { isLetter($0) }
        if letters.count >= 3 && letters.allSatisfy({ isUppercaseLetter($0) }) {
            return true
        }
        // Short numbered/chapter title followed by a capitalized sentence start
        let startsWithChapter = line.range(
            of: #"^(?:Chapter|Section|Part|Глава|Раздел|Часть)\s+\d+"#,
            options: [.regularExpression, .caseInsensitive]
        ) != nil
        if startsWithChapter {
            return true
        }
        // Very short title without sentence-ending period, followed by an uppercase line
        let wordCount = line.split(whereSeparator: { $0.isWhitespace }).count
        if wordCount <= 5,
           line.count <= 40,
           let last = line.last,
           last != "." && last != "!" && last != "?",
           let firstCur = line.first, isUppercaseLetter(firstCur),
           let firstNext = nextLine.first, isUppercaseLetter(firstNext),
           !isListLine(line) {
            return true
        }
        return false
    }

    private static func shouldJoinHyphenatedWord(previous: String, next: String) -> Bool {
        guard let beforeLastIdx = previous.index(previous.endIndex, offsetBy: -2, limitedBy: previous.startIndex),
              let last = previous.last,
              last == "-" || last == "\u{00AD}" else {
            return false
        }
        let beforeLast = previous[beforeLastIdx]
        guard isLetter(beforeLast), let nextFirst = next.first, isLowercaseLetter(nextFirst) else {
            return false
        }
        return true
    }

    // MARK: - Markdown List & Quote

    static func toMarkdownList(_ text: String) -> String {
        let normalized = normalizeNewlines(text)
        let lines = normalized.split(separator: "\n", omittingEmptySubsequences: false)
        var result: [String] = []
        for raw in lines {
            let trimmed = raw.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty else { continue }
            if trimmed.hasPrefix("- ") {
                result.append(trimmed)
            } else if trimmed.hasPrefix("• ") || trimmed.hasPrefix("* ") {
                result.append("- " + trimmed.dropFirst(2).trimmingCharacters(in: .whitespaces))
            } else {
                result.append("- " + trimmed)
            }
        }
        return result.joined(separator: "\n")
    }

    static func toMarkdownQuote(_ text: String) -> String {
        let normalized = normalizeNewlines(text)
        let lines = normalized.split(separator: "\n", omittingEmptySubsequences: false)
        return lines.map { raw in
            let line = String(raw)
            if line.trimmingCharacters(in: .whitespaces).isEmpty {
                return ">"
            }
            return "> " + line
        }.joined(separator: "\n")
    }

    // MARK: - Unicode Character Helpers

    private static func normalizeNewlines(_ text: String) -> String {
        text.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
    }

    private static func isLetter(_ ch: Character) -> Bool {
        ch.unicodeScalars.contains(where: { CharacterSet.letters.contains($0) })
    }

    private static func isDigit(_ ch: Character) -> Bool {
        ch.unicodeScalars.allSatisfy { CharacterSet.decimalDigits.contains($0) }
    }

    private static func isWordCharacter(_ ch: Character) -> Bool {
        isLetter(ch) || isDigit(ch)
    }

    private static func isUppercaseLetter(_ ch: Character) -> Bool {
        isLetter(ch) && ch.unicodeScalars.contains(where: { CharacterSet.uppercaseLetters.contains($0) })
    }

    private static func isLowercaseLetter(_ ch: Character) -> Bool {
        isLetter(ch) && ch.unicodeScalars.contains(where: { CharacterSet.lowercaseLetters.contains($0) })
    }
}
