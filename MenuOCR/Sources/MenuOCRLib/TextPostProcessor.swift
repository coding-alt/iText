import Foundation
import CoreGraphics

public struct OCRLine: Equatable {
    /// Recognized text of a single visual line.
    public var text: String
    /// Normalized bounding box in top-left origin coordinates (0...1).
    public var x: CGFloat
    public var y: CGFloat
    public var width: CGFloat
    public var height: CGFloat
    public var confidence: Float

    public init(text: String, x: CGFloat, y: CGFloat, width: CGFloat, height: CGFloat, confidence: Float = 1) {
        self.text = text
        self.x = x
        self.y = y
        self.width = width
        self.height = height
        self.confidence = confidence
    }

    public var centerY: CGFloat { y + height / 2 }
    public var maxY: CGFloat { y + height }
    public var maxX: CGFloat { x + width }
}

public enum TextPostProcessor {
    private static let cjkClass = "[\\p{Han}\\p{Hiragana}\\p{Katakana}\\p{Hangul}]"
    private static let terminalPunctuation = CharacterSet(charactersIn: "。！？.!?：:；;")

    public static func isCJK(_ character: Character) -> Bool {
        guard let scalar = character.unicodeScalars.first else { return false }
        let v = scalar.value
        return (0x4E00...0x9FFF).contains(v) || (0x3400...0x4DBF).contains(v) ||
               (0x3040...0x30FF).contains(v) || (0xAC00...0xD7AF).contains(v) ||
               (0xF900...0xFAFF).contains(v) || (0x20000...0x2FA1F).contains(v)
    }

    /// Reconstructs visual rows from OCR lines, then groups rows into paragraphs
    /// using vertical gaps, and finally applies text cleanup.
    public static func layout(lines: [OCRLine], optimize: Bool = true) -> String {
        let cleaned = lines
            .map { line -> OCRLine in
                var copy = line
                copy.text = line.text.trimmingCharacters(in: .whitespacesAndNewlines)
                return copy
            }
            .filter { !$0.text.isEmpty }
        guard !cleaned.isEmpty else { return "" }

        struct Row {
            var lines: [OCRLine]
            var minY: CGFloat { lines.map(\.y).min() ?? 0 }
            var maxY: CGFloat { lines.map(\.maxY).max() ?? 0 }
            var centerY: CGFloat { (minY + maxY) / 2 }
            var height: CGFloat { max(0.001, maxY - minY) }
        }

        // 1. Cluster into visual rows by vertical overlap.
        var rows: [Row] = []
        for line in cleaned.sorted(by: { $0.centerY < $1.centerY }) {
            if let index = rows.firstIndex(where: { row in
                let tolerance = max(row.height, line.height) * 0.55
                return abs(row.centerY - line.centerY) <= tolerance
            }) {
                rows[index].lines.append(line)
            } else {
                rows.append(Row(lines: [line]))
            }
        }
        rows.sort { $0.centerY < $1.centerY }

        // 2. Join segments within each row.
        var rowTexts: [String] = []
        for row in rows {
            let sorted = row.lines.sorted { $0.x < $1.x }
            var text = ""
            var previous: OCRLine?
            for line in sorted {
                if let prev = previous {
                    let gap = line.x - prev.maxX
                    let threshold = max(prev.height, line.height) * 0.30
                    if gap > threshold {
                        text += " "
                    }
                }
                text += line.text
                previous = line
            }
            rowTexts.append(text)
        }

        let heights = rows.map(\.height).sorted()
        let medianHeight = heights.isEmpty ? 0.04 : max(0.008, heights[heights.count / 2])

        // 3. Group rows into paragraphs by vertical gaps.
        var paragraphs: [String] = []
        var currentParagraph = ""
        var previousRow: Row?
        for (row, rowText) in zip(rows, rowTexts) {
            guard let prev = previousRow else {
                currentParagraph = rowText
                previousRow = row
                continue
            }
            let gap = row.minY - prev.maxY
            let largeGap = gap > medianHeight * 0.92
            let sentenceEndGap = gap > medianHeight * 0.50 && endsWithTerminalPunctuation(currentParagraph)
            if largeGap || sentenceEndGap {
                if !currentParagraph.isEmpty { paragraphs.append(currentParagraph) }
                currentParagraph = rowText
            } else {
                currentParagraph = joinWrapped(currentParagraph, rowText)
            }
            previousRow = row
        }
        if !currentParagraph.isEmpty { paragraphs.append(currentParagraph) }

        let joined = paragraphs.joined(separator: "\n\n")
        return optimize ? normalize(joined) : joined
    }

    private static func endsWithTerminalPunctuation(_ text: String) -> Bool {
        guard let last = text.trimmingCharacters(in: .whitespaces).last else { return false }
        return String(last).rangeOfCharacter(from: terminalPunctuation) != nil
    }

    private static func joinWrapped(_ previous: String, _ next: String) -> String {
        let trimmedPrev = previous.trimmingCharacters(in: .whitespaces)
        let trimmedNext = next.trimmingCharacters(in: .whitespaces)
        guard let last = trimmedPrev.last, let first = trimmedNext.first else {
            return trimmedPrev + trimmedNext
        }
        // De-hyphenate English words split across lines.
        if last == "-", trimmedPrev.count > 1 {
            let beforeHyphen = trimmedPrev[trimmedPrev.index(trimmedPrev.endIndex, offsetBy: -2)]
            if beforeHyphen.isLetter && first.isLowercase {
                return String(trimmedPrev.dropLast()) + trimmedNext
            }
        }
        if isCJK(last) || isCJK(first) {
            return trimmedPrev + trimmedNext
        }
        return trimmedPrev + " " + trimmedNext
    }

    /// Text cleanup mirroring iText's documented post-processing:
    /// - collapse redundant whitespace
    /// - remove spaces between CJK characters and between text and punctuation
    /// - use full-width punctuation in Chinese contexts
    /// - insert spaces between CJK and Latin letters / digits
    /// - capitalize English sentence starts
    public static func normalize(_ input: String, optimize: Bool = true) -> String {
        guard !input.isEmpty else { return "" }
        var text = input.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        if !optimize {
            return text.trimmingCharacters(in: .whitespacesAndNewlines)
        }

        // Collapse horizontal whitespace, keep line breaks.
        text = replace(text, pattern: "[ \\t\\x{00A0}]+", with: " ")
        // Normalize spaces around line breaks.
        text = replace(text, pattern: " *\\n *", with: "\n")
        text = replace(text, pattern: "\\n{3,}", with: "\n\n")

        // Remove spaces between CJK characters.
        text = removeSpacesBetweenCJK(text)

        // Remove spaces before closing punctuation / after opening punctuation.
        text = replace(text, pattern: "[ \\t]+(?=[，。！？；：、）》】」』”’.,!?;:])", with: "")
        text = replace(text, pattern: "(?<=[（《【「『“‘(\\[\\{])[ \\t]+", with: "")

        // Full-width punctuation in Chinese context.
        text = replaceCJKAdjacentPunctuation(text)

        // Spaces between CJK and Latin/digits.
        text = insertCJKLatinSpaces(text)

        // Remove spaces between CJK and surrounding punctuation.
        text = replace(text, pattern: "(\(cjkClass))[ \\t]+(?=[，。！？；：、）》】」』])", with: "$1")
        text = removeSpacesBetweenCJK(text)

        // Capitalize English sentence starts. Do this line-wise for clarity.
        text = capitalizeSentenceStarts(text)

        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func removeSpacesBetweenCJK(_ text: String) -> String {
        let chars = Array(text)
        var out = ""
        out.reserveCapacity(chars.count)
        var i = 0
        while i < chars.count {
            let c = chars[i]
            if c == " " || c == "\t" {
                let prev = out.last
                var j = i
                while j < chars.count && (chars[j] == " " || chars[j] == "\t") { j += 1 }
                let next = j < chars.count ? chars[j] : nil
                if let p = prev, let n = next, isCJK(p) && isCJK(n) {
                    i = j
                    continue
                }
            }
            out.append(c)
            i += 1
        }
        return out
    }

    private static func insertCJKLatinSpaces(_ text: String) -> String {
        let chars = Array(text)
        var out = ""
        out.reserveCapacity(chars.count + 8)
        for (index, c) in chars.enumerated() {
            if index > 0 {
                let prev = chars[index - 1]
                let cjkAndLatin = (isCJK(prev) && isLatinOrDigit(c)) || (isLatinOrDigit(prev) && isCJK(c))
                if cjkAndLatin && out.last != " " {
                    out.append(" ")
                }
            }
            out.append(c)
        }
        return out
    }

    private static func isLatinOrDigit(_ c: Character) -> Bool {
        guard let scalar = c.unicodeScalars.first, c.unicodeScalars.count == 1 else { return false }
        let v = scalar.value
        if (0x30...0x39).contains(v) { return true }
        if (0x41...0x5A).contains(v) || (0x61...0x7A).contains(v) { return true }
        if (0x00C0...0x024F).contains(v) { return true } // accented Latin
        return false
    }

    private static func replaceCJKAdjacentPunctuation(_ text: String) -> String {
        let halfToFull: [Character: Character] = [",": "，", ";": "；", ":": "：", "?": "？", "!": "！"]
        // Apply Chinese punctuation per line/paragraph so an English question in a
        // separate paragraph is not turned into a full-width question mark.
        let convertedLines: [String] = text.components(separatedBy: "\n").map { line in
            let chars = Array(line)
            let lineHasCJK = chars.contains(where: isCJK)
            var out = ""
            for (i, c) in chars.enumerated() {
                let prev = i > 0 ? chars[i - 1] : nil
                let next = i + 1 < chars.count ? chars[i + 1] : nil
                let prevCJK = prev.map(isCJK) ?? false
                let nextCJK = next.map(isCJK) ?? false
                let chineseContext = lineHasCJK || prevCJK || nextCJK
                if let full = halfToFull[c], chineseContext {
                    out.append(full)
                } else if c == ".", prevCJK, next == nil || next == " " || next.map(isCJK) == true || next == "." {
                    // Do not touch decimal points or version numbers.
                    out.append("。")
                } else if c == "(" && chineseContext {
                    out.append("（")
                } else if c == ")" && chineseContext {
                    out.append("）")
                } else {
                    out.append(c)
                }
            }
            return out
        }
        var result = convertedLines.joined(separator: "\n")
        // Remove accidental spaces between full-width punctuation and CJK.
        result = replace(result, pattern: "(\(cjkClass))[ \\t]+(?=[，。！？；：、（）《》【】「」『』])", with: "$1")
        result = replace(result, pattern: "(?<=[，。！？；：、（）《》【】「」『』])[ \\t]+(?=\(cjkClass))", with: "")
        result = replace(result, pattern: "(?<=[，。！？；：、（）《》【】「」『』])[ \\t]+(?=[，。！？；：、（）《》【】「」『』])", with: "")
        return result
    }

    private static func capitalizeSentenceStarts(_ text: String) -> String {
        let chars = Array(text)
        var out = ""
        var sentenceStart = true
        for (i, c) in chars.enumerated() {
            if c == "\n" {
                out.append(c)
                sentenceStart = true
                continue
            }
            if sentenceStart && c.isWhitespace {
                out.append(c)
                continue
            }
            if sentenceStart {
                if c.isLowercase && c.isLetter {
                    // Do not capitalize inside a URL or file path.
                    let prefix = String(chars[max(0, i - 8)..<i]).lowercased()
                    if prefix.hasSuffix("http://") || prefix.hasSuffix("https://") || prefix.hasSuffix("www.") {
                        out.append(c)
                    } else {
                        out.append(Character(c.uppercased()))
                    }
                } else {
                    out.append(c)
                }
                sentenceStart = false
            } else {
                out.append(c)
                if c == "." || c == "!" || c == "?" || c == "。" || c == "！" || c == "？" {
                    // Only treat as sentence end when followed by whitespace / newline / end.
                    let next = i + 1 < chars.count ? chars[i + 1] : nil
                    if next == nil || next == " " || next == "\n" || next == "\t" {
                        sentenceStart = true
                    }
                }
            }
        }
        return out
    }

    private static func replace(_ text: String, pattern: String, with template: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: []) else { return text }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        return regex.stringByReplacingMatches(in: text, options: [], range: range, withTemplate: template)
    }
}
