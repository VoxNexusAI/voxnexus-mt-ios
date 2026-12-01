import Foundation
#if canImport(NaturalLanguage)
import NaturalLanguage
#endif

/// Splits text that is too long for one engine call. The model reads at most 512 tokens per call and was trained
/// on single sentences or lines, so a long line is cut into sentences, and a sentence that is still too long into
/// pieces of at most `maxChars` characters, preferably at spaces.
public enum Segmenter {
    public static let defaultMaxChars = 200

    public static func sentences(_ text: String, language: String) -> [String] {
        var out: [String] = []
        #if canImport(NaturalLanguage)
        let tokenizer = NLTokenizer(unit: .sentence)
        tokenizer.string = text
        tokenizer.setLanguage(NLLanguage(rawValue: language))
        tokenizer.enumerateTokens(in: text.startIndex..<text.endIndex) { range, _ in
            let s = text[range].trimmingCharacters(in: .whitespacesAndNewlines)
            if !s.isEmpty { out.append(s) }
            return true
        }
        #else
        out = punctuationSentences(text)
        #endif
        return out.isEmpty ? [text.trimmed] : out
    }

    /// Sentences ended by . ! ? before white space or the end, or by a full-width full stop, exclamation or question mark; a stand-in for
    /// NLTokenizer where NaturalLanguage is missing (the Linux tests).
    static func punctuationSentences(_ text: String) -> [String] {
        let narrow: Set<Character> = [".", "!", "?"]
        let wide: Set<Character> = ["\u{3002}", "\u{FF01}", "\u{FF1F}"]
        let closers: Set<Character> = ["\"", "'", ")", "]", "\u{201D}", "\u{2019}", "\u{300D}", "\u{300F}", "\u{FF09}"]
        let chars = Array(text)
        var out: [String] = []
        var start = 0
        var i = 0
        func emit(_ end: Int) {
            let s = String(chars[start..<end]).trimmed
            if !s.isEmpty { out.append(s) }
            start = end
        }
        while i < chars.count {
            let c = chars[i]
            guard narrow.contains(c) || wide.contains(c) else {
                i += 1
                continue
            }
            var j = i + 1
            while j < chars.count && (narrow.contains(chars[j]) || wide.contains(chars[j])) { j += 1 }
            while j < chars.count && closers.contains(chars[j]) { j += 1 }
            if wide.contains(c) || j == chars.count || chars[j].isWhitespace { emit(j) }
            i = j
        }
        emit(chars.count)
        return out
    }

    public static func chunks(_ text: String, maxChars: Int = defaultMaxChars) -> [String] {
        precondition(maxChars > 0)
        var out: [String] = []
        var rest = Array(text.trimmed)
        while rest.count > maxChars {
            // the last space at or before maxChars, if it leaves a piece of more than half the length
            var cut = maxChars
            if let space = rest[0...maxChars].lastIndex(of: " "), space > maxChars / 2 { cut = space }
            out.append(String(rest[0..<cut]).trimmed)
            rest = Array(String(rest[cut...]).trimmed)
        }
        if !rest.isEmpty { out.append(String(rest)) }
        return out
    }

    /// How translated pieces are joined: scripts written without spaces between sentences get none.
    public static func joiner(_ target: String) -> String {
        noSpaceLanguages.contains(LocaleTag(target).language) ? "" : " "
    }

    private static let noSpaceLanguages: Set<String> = ["zh", "ja", "th", "lo", "km", "my"]
}

/// The subtags of a locale identifier such as "zh-Hant-TW", "zh_TW" or "en_US@calendar=gregorian".
public struct LocaleTag: Equatable {
    public var language = ""
    public var script = ""
    public var region = ""

    public init(_ identifier: String) {
        let base = identifier.split(separator: "@", maxSplits: 1).first.map(String.init) ?? ""
        let parts = base.split(whereSeparator: { $0 == "-" || $0 == "_" }).map(String.init)
        guard let first = parts.first else { return }
        language = first.lowercased()
        for part in parts.dropFirst() {
            if part.count == 4, part.allSatisfy(\.isLetter), script.isEmpty, region.isEmpty {
                script = part.prefix(1).uppercased() + part.dropFirst().lowercased()
            } else if region.isEmpty, (part.count == 2 && part.allSatisfy(\.isLetter)) ||
                (part.count == 3 && part.allSatisfy(\.isNumber)) {
                region = part.uppercased()
            }
        }
    }
}
