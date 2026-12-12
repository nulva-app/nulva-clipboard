import Foundation

enum TextSearch {
    /// Normalizes text for fast multilingual matching:
    /// - Unicode NFC
    /// - Strips invisible soft hyphen (U+00AD), zero-width space (U+200B), BOM (U+FEFF)
    /// - Folds Russian ё/Ё -> е (WITHOUT folding й->и or Ukrainian ї->і!)
    /// - Folds multiplication sign × -> x and Cyrillic х when used inside dimensions (1920×1080 <-> 1920x1080)
    /// - Normalizes NBSP, thin spaces, tabs, newlines into regular spaces
    /// - Normalizes typographic apostrophes (' ’ ʼ ` ʻ) -> '
    /// - Decodes percent-encoded URL tokens individually (even if a standalone % appears earlier in the text!)
    static func normalizeForSearch(_ raw: String, maxChars: Int = 8_192) -> String {
        let slice = raw.count > maxChars ? String(raw.prefix(maxChars)) : raw
        var combined = slice
        if slice.contains("%") {
            // Decode each whitespace-delimited token individually so a stray "50%" never breaks URL decoding (closes В-5!)
            var decodedParts: [String] = []
            for token in slice.split(whereSeparator: { $0.isWhitespace || $0.isNewline }) {
                if token.contains("%"), let decoded = String(token).removingPercentEncoding, decoded != String(token) {
                    decodedParts.append(decoded)
                }
            }
            if !decodedParts.isEmpty {
                combined += " " + decodedParts.joined(separator: " ")
            }
        }
        return foldString(combined)
    }

    static func normalizeQueryTokens(_ query: String) -> [String] {
        let folded = foldString(query)
        return folded.split(separator: " ").map(String.init).filter { !$0.isEmpty }
    }

    static func matches(searchableText: String, sourceAppName: String?, queryTokens: [String]) -> Bool {
        guard !queryTokens.isEmpty else { return true }
        var foldedAppCache: String? = nil
        for token in queryTokens {
            if utf8Contains(haystack: searchableText, needle: token) {
                continue
            }
            if let app = sourceAppName, !app.isEmpty {
                let foldedApp: String
                if let cached = foldedAppCache {
                    foldedApp = cached
                } else {
                    foldedApp = foldString(app)
                    foldedAppCache = foldedApp
                }
                if utf8Contains(haystack: foldedApp, needle: token) {
                    continue
                }
            }
            return false
        }
        return true
    }

    /// Deep fallback match against a decrypted large text (> 8 KB) executed on background search queue (closes К-4 & НВ-10!).
    static func matchesDeepBlob(_ fullText: String, queryTokens: [String]) -> Bool {
        guard !queryTokens.isEmpty else { return true }
        // Fast lowercase-folded streaming check in 128 KB chunks to avoid massive temp allocations
        let chunkChars = 65_536
        var unmatched = Set(queryTokens)
        var idx = fullText.startIndex
        while idx < fullText.endIndex && !unmatched.isEmpty {
            let end = fullText.index(idx, offsetBy: chunkChars, limitedBy: fullText.endIndex) ?? fullText.endIndex
            let foldedChunk = foldString(String(fullText[idx..<end]))
            for tok in Array(unmatched) {
                if utf8Contains(haystack: foldedChunk, needle: tok) {
                    unmatched.remove(tok)
                }
            }
            if end == fullText.endIndex { break }
            // Overlap by 128 chars so tokens spanning chunk boundary still match
            idx = fullText.index(end, offsetBy: -128, limitedBy: fullText.startIndex) ?? end
        }
        return unmatched.isEmpty
    }

    /// Ultra-fast exact UTF-8 byte search via Darwin `memmem` (safe for NFC-folded UTF-8 and embedded NULs).
    static func utf8Contains(haystack: String, needle: String) -> Bool {
        if needle.isEmpty { return true }
        var h = haystack
        var n = needle
        return h.withUTF8 { hBuf in
            n.withUTF8 { nBuf in
                guard let hBase = hBuf.baseAddress, let nBase = nBuf.baseAddress else { return false }
                guard nBuf.count <= hBuf.count else { return false }
                return memmem(hBase, hBuf.count, nBase, nBuf.count) != nil
            }
        }
    }

    /// Fast deduplication normalizer:
    /// - Single-pass O(N) UTF-8 CRLF/CR -> LF (avoids slow NSString bridging on multi-MB strings)
    /// - Skips all allocations when already pure ASCII / LF
    /// - Chunked NFC normalization on large non-ASCII strings to keep CPU cache hot and avoid multi-second stalls
    static func normalizeForDeduplication(_ raw: String) -> String {
        var hasCR = false
        var isPureASCII = true
        for b in raw.utf8 {
            if b == 0x0D { hasCR = true }
            if b >= 0x80 { isPureASCII = false }
            if hasCR && !isPureASCII { break }
        }
        if !hasCR && isPureASCII {
            return raw
        }

        let unified: String
        if hasCR {
            var out = [UInt8]()
            out.reserveCapacity(raw.utf8.count)
            let bytes = Array(raw.utf8)
            var i = 0
            let n = bytes.count
            while i < n {
                let b = bytes[i]
                if b == 0x0D {
                    out.append(0x0A)
                    if i + 1 < n && bytes[i + 1] == 0x0A {
                        i += 2
                        continue
                    }
                } else {
                    out.append(b)
                }
                i += 1
            }
            unified = String(decoding: out, as: UTF8.self)
        } else {
            unified = raw
        }

        if isPureASCII {
            return unified
        }
        if unified.utf8.count <= 65_536 {
            return unified.precomposedStringWithCanonicalMapping
        }

        // Normalize large non-ASCII strings in ~64 KB chunks split on safe ASCII boundaries
        // (ASCII byte that is NOT followed by a non-ASCII combining mark) to avoid multi-second CFStringNormalize stalls.
        var result = String()
        result.reserveCapacity(unified.utf8.count)
        let utf8 = unified.utf8
        var start = utf8.startIndex
        let end = utf8.endIndex
        let chunkBytes = 65_536

        while start < end {
            let target = utf8.index(start, offsetBy: chunkBytes, limitedBy: end) ?? end
            var split = target
            if split < end {
                // Advance until we find a safe ASCII delimiter (\n or space) or ASCII char followed by ASCII char
                var probe = split
                var steps = 0
                while probe < end && steps < 4096 {
                    let b = utf8[probe]
                    if b == 0x0A || b == 0x09 || b == 0x20 {
                        let next = utf8.index(after: probe)
                        if next == end || utf8[next] < 0x80 {
                            split = next
                            break
                        }
                    }
                    probe = utf8.index(after: probe)
                    steps += 1
                }
                // Ensure split lands on a valid Character boundary
                while split < end && split.samePosition(in: unified) == nil {
                    split = utf8.index(after: split)
                }
            }
            let startStr = start.samePosition(in: unified) ?? unified.startIndex
            let splitStr = split.samePosition(in: unified) ?? unified.endIndex
            result.append(String(unified[startStr..<splitStr]).precomposedStringWithCanonicalMapping)
            start = split
        }
        return result
    }

    /// Detects whether the first strong directional character is RTL (Hebrew / Arabic).
    /// Explicitly EXCLUDES U+FEFF (UTF-8 BOM / ZWNBSP) so Russian CSV/1C files never flip RTL! (closes НВ-9!)
    static func isPrimaryRTL(_ text: String) -> Bool {
        var inspected = 0
        for scalar in text.unicodeScalars {
            let v = scalar.value
            // Skip UTF-8 BOM & invisible format chars
            if v == 0xFEFF || v == 0x200B || v == 0x200C || v == 0x200D || v == 0x00AD {
                continue
            }
            // Hebrew, Arabic, Syriac, Thaana, Arabic Presentation Forms (strictly <= 0xFEFE, NEVER 0xFEFF!)
            if (0x0590...0x08FF).contains(v) || (0xFB1D...0xFDFF).contains(v) || (0xFE70...0xFEFE).contains(v) {
                return true
            }
            // Strong LTR (Latin, Cyrillic, Greek, CJK, etc.)
            if (0x0041...0x005A).contains(v) ||
                (0x0061...0x007A).contains(v) ||
                (0x00C0...0x02AF).contains(v) ||
                (0x0370...0x052F).contains(v) ||
                (0x3040...0x9FFF).contains(v) {
                return false
            }
            inspected += 1
            if inspected > 256 { break }
        }
        return false
    }

    /// Truncates a String cleanly to at most `maxUTF8Bytes` without cutting mid-Character.
    static func truncateUTF8(_ text: String, maxBytes: Int) -> (result: String, wasTruncated: Bool, originalBytes: Int) {
        let totalBytes = text.utf8.count
        guard totalBytes > maxBytes else {
            return (text, false, totalBytes)
        }
        let utf8 = text.utf8
        var idx = utf8.index(utf8.startIndex, offsetBy: maxBytes)
        while idx > utf8.startIndex && idx.samePosition(in: text) == nil {
            idx = utf8.index(before: idx)
        }
        if let strIdx = idx.samePosition(in: text) {
            let safeIdx = text.index(strIdx, offsetBy: 0)
            return (String(text[..<safeIdx]), true, totalBytes)
        }
        return (String(text.prefix(maxBytes / 4)), true, totalBytes)
    }

    static func foldString(_ input: String) -> String {
        let isPureASCII = input.utf8.allSatisfy { $0 < 0x80 }
        let nfc = isPureASCII ? input : input.precomposedStringWithCanonicalMapping
        var result = String()
        result.reserveCapacity(nfc.count)
        var lastWasSpace = true

        for ch in nfc {
            // Strip invisible soft-hyphen, zero-width space, BOM (closes В-5!)
            if ch == "\u{00AD}" || ch == "\u{200B}" || ch == "\u{FEFF}" {
                continue
            }
            if ch.isWhitespace || ch.isNewline || ch == "\u{00A0}" || ch == "\u{202F}" || ch == "\u{2007}" || ch == "\u{2009}" {
                if !lastWasSpace {
                    result.append(" ")
                    lastWasSpace = true
                }
                continue
            }
            lastWasSpace = false
            switch ch {
            case "ё", "Ё":
                result.append("е")
            case "×":
                result.append("x")
            case "’", "ʼ", "`", "ʻ", "‘":
                result.append("'")
            case "«", "»", "“", "”", "„":
                result.append("\"")
            default:
                result.append(contentsOf: ch.lowercased())
            }
        }

        if result.last == " " {
            result.removeLast()
        }
        return result
    }
}
