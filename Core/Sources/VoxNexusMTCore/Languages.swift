import Foundation

/// The source and target language of a translation, with the rules of the language card.
public struct LanguagePair: Equatable, Sendable {
    public enum Side: Sendable { case source, target }

    public var source: String
    public var target: String

    public init(_ source: String, _ target: String) {
        self.source = source
        self.target = target
    }

    public static let `default` = LanguagePair("zh-Hans", "en")

    public func swapped() -> LanguagePair { LanguagePair(target, source) }

    /// Picks `code` for one side; picking the language of the other side swaps the pair.
    public func pick(_ side: Side, _ code: String) -> LanguagePair {
        switch side {
        case .source: return code == target ? LanguagePair(code, source) : LanguagePair(code, target)
        case .target: return code == source ? LanguagePair(target, code) : LanguagePair(source, code)
        }
    }

    /// This pair if the model supports it, else the default pair, else the first two languages.
    public func supported(by languages: [String]) -> LanguagePair {
        if languages.contains(source) && languages.contains(target) && source != target { return self }
        if languages.contains(Self.default.source) && languages.contains(Self.default.target) { return Self.default }
        switch languages.count {
        case 0: return self
        case 1: return LanguagePair(languages[0], languages[0])
        default: return LanguagePair(languages[0], languages[1])
        }
    }
}

/// Display names for the model's language codes (BCP 47, e.g. "zh-Hans", "fil").
public enum Languages {
    /// The language's name in itself (endonym), e.g. the Japanese name of Japanese, written in its own script.
    public static func nativeName(_ code: String) -> String {
        if let names = chinese[code] { return names.native }
        let locale = Locale(identifier: code)
        return capitalize(name(of: code, in: locale), locale)
    }

    /// The language's name in the UI language, e.g. "Japanese".
    public static func localName(_ code: String, ui: Locale) -> String {
        if let names = chinese[code] {
            switch LocaleTag(ui.identifier).language {
            case "zh": return isTraditional(ui) ? names.traditional : names.simplified
            case "en": return names.english
            default: break
            }
        }
        return capitalize(name(of: code, in: ui), ui)
    }

    public static func matches(_ code: String, query: String, ui: Locale) -> Bool {
        let q = query.trimmed
        if q.isEmpty { return true }
        return [code, nativeName(code), localName(code, ui: ui), localName(code, ui: english)]
            .contains { $0.range(of: q, options: [.caseInsensitive]) != nil }
    }

    /// The codes sorted by their name in the UI language, with that language's collation.
    public static func sorted(_ codes: [String], ui: Locale) -> [String] {
        let names = Dictionary(codes.map { ($0, localName($0, ui: ui)) }, uniquingKeysWith: { a, _ in a })
        return codes.sorted { a, b in
            names[a]!.compare(names[b]!, options: [], range: nil, locale: ui) == .orderedAscending
        }
    }

    /// True for Chinese written in traditional characters: zh-Hant, or Taiwan, Hong Kong and Macao without a script.
    public static func isTraditional(_ ui: Locale) -> Bool {
        let tag = LocaleTag(ui.identifier)
        return tag.script == "Hant" || (tag.script.isEmpty && traditionalRegions.contains(tag.region))
    }

    private struct Names {
        let native: String
        let english: String
        let simplified: String
        let traditional: String
    }

    private static let english = Locale(identifier: "en")
    private static let traditionalRegions: Set<String> = ["TW", "HK", "MO"]

    // The system spells these "Chinese, Simplified" and similar; the shorter forms are used in English and
    // Chinese UIs, the system's names elsewhere.
    private static let chinese: [String: Names] = [
        "zh-Hans": Names(
            native: "\u{7b80}\u{4f53}\u{4e2d}\u{6587}",
            english: "Chinese (Simplified)",
            simplified: "\u{7b80}\u{4f53}\u{4e2d}\u{6587}",
            traditional: "\u{7c21}\u{9ad4}\u{4e2d}\u{6587}"
        ),
        "zh-Hant": Names(
            native: "\u{7e41}\u{9ad4}\u{4e2d}\u{6587}",
            english: "Chinese (Traditional)",
            simplified: "\u{7e41}\u{4f53}\u{4e2d}\u{6587}",
            traditional: "\u{7e41}\u{9ad4}\u{4e2d}\u{6587}"
        ),
    ]

    private static func name(of code: String, in locale: Locale) -> String {
        let name = locale.localizedString(forIdentifier: code) ?? ""
        return name.isEmpty ? code : name
    }

    private static func capitalize(_ s: String, _ locale: Locale) -> String {
        guard let first = s.first, first.isLowercase else { return s }
        return String(first).uppercased(with: locale) + s.dropFirst()
    }
}
