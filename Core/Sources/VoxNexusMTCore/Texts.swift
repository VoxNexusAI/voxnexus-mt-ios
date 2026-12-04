import Foundation

/// Fills the printf-style templates of the string catalog with arguments that are already formatted: `%@`, `%d`,
/// `%ld`, `%lld` and `%s`, also positional (`%1$@`); `%%` is a percent sign. Plurals are resolved by the app.
public enum Template {
    public static func fill(_ template: String, _ args: [String]) -> String {
        var out = ""
        var next = 0
        var rest = Substring(template)
        while let percent = rest.firstIndex(of: "%") {
            out += rest[..<percent]
            var i = rest.index(after: percent)
            if i < rest.endIndex, rest[i] == "%" {
                out += "%"
                rest = rest[rest.index(after: i)...]
                continue
            }
            var digits = ""
            var j = i
            while j < rest.endIndex, rest[j].isNumber {
                digits.append(rest[j])
                j = rest.index(after: j)
            }
            var position: Int?
            if !digits.isEmpty, j < rest.endIndex, rest[j] == "$" {
                position = Int(digits)
                i = rest.index(after: j)
            }
            var spec = ""
            var k = i
            while k < rest.endIndex, rest[k] == "l" {
                spec.append("l")
                k = rest.index(after: k)
            }
            guard k < rest.endIndex, ["@", "d", "s", "i", "u"].contains(rest[k]) else {
                out += "%"
                rest = rest[rest.index(after: percent)...]
                continue
            }
            let index = position.map { $0 - 1 } ?? next
            next += 1
            out += args.indices.contains(index) ? args[index] : ""
            rest = rest[rest.index(after: k)...]
        }
        out += rest
        return out
    }
}

/// A localized message decided in the model layer and resolved in the UI: a string catalog key and its arguments.
public struct UiText: Equatable, Sendable {
    public let key: String
    public let args: [String]

    public init(_ key: String, _ args: [String] = []) {
        self.key = key
        self.args = args
    }
}

public enum Messages {
    /// The message for a failed model load or import.
    public static func model(_ e: Error) -> UiText {
        if let e = e as? ModelError {
            switch e.kind {
            case .noModel: return UiText("error_no_model")
            case .notEnoughSpace: return UiText("error_space", [String(mb(e.bytes))])
            case .notGGUF: return UiText("error_not_gguf")
            case .damaged: return UiText("error_damaged")
            case .io: return UiText("error_io")
            case .download: return UiText("error_download")
            }
        }
        if let e = e as? VoxNexusMtError, e.status == Status.modelUnsupported {
            return UiText("error_unsupported", [detail(e)])
        }
        return UiText("error_load", [detail(e)])
    }

    /// The message for a failed translation.
    public static func translation(_ e: Error) -> UiText {
        if let e = e as? VoxNexusMtError {
            switch e.status {
            case Status.language: return UiText("error_language")
            case Status.inputTooLong: return UiText("error_too_long")
            case Status.invalidArgument: return UiText("error_invalid_text")
            default: break
            }
        }
        return UiText("error_inference", [detail(e)])
    }

    /// The message for a hold that failed.
    public static func speech(_ e: Error) -> UiText {
        if e is MicError { return UiText("speech_mic") }
        if e is AsrModelError { return asrModel(e) }
        return UiText("speech_failed", [detail(e)])
    }

    /// The message for a speech model that could not be imported or loaded.
    public static func asrModel(_ e: Error) -> UiText {
        guard let e = e as? AsrModelError else { return UiText("speech_failed", [detail(e)]) }
        switch e.kind {
        case .noModel: return UiText("speech_no_model")
        case .notAsrModel: return UiText("error_not_asr_model")
        case .zipped: return UiText("error_asr_zipped")
        case .notEnoughSpace: return UiText("error_space", [String(mb(e.bytes))])
        case .io: return UiText("error_asr_io")
        case .load: return UiText("error_asr_load")
        }
    }

    /// Bytes as MB, rounded up.
    public static func mb(_ bytes: Int64) -> Int64 { (bytes + (1 << 20) - 1) >> 20 }

    private static func detail(_ e: Error) -> String { String(String(describing: e).prefix(160)) }
}

/// Localized templates of the stats line, so the formatting can be tested without the app.
public struct StatsStrings: Sendable {
    public var stopped: String
    public var truncated: String
    /// one integer: milliseconds
    public var encode: String
    /// one integer: milliseconds
    public var firstToken: String
    /// one string: tokens per second
    public var speed: String
    /// one string: seconds
    public var total: String
    public var separator: String

    public init(
        stopped: String, truncated: String, encode: String, firstToken: String, speed: String, total: String,
        separator: String
    ) {
        self.stopped = stopped
        self.truncated = truncated
        self.encode = encode
        self.firstToken = firstToken
        self.speed = speed
        self.total = total
        self.separator = separator
    }
}

public enum Stats {
    /// "encode 26 ms . first token 32 ms . 185 tok/s . 0.12 s"; a stopped translation only shows its time.
    public static func format(_ r: Translation, _ s: StatsStrings) -> String {
        let total = Template.fill(s.total, [String(format: "%.2f", r.wallMs / 1000)])
        if r.cancelled { return [s.stopped, total].joined(separator: s.separator) }
        var parts: [String] = []
        if r.truncated { parts.append(s.truncated) }
        parts.append(Template.fill(s.encode, [String(Int(r.encodeMs))]))
        parts.append(Template.fill(s.firstToken, [String(Int(r.firstTokenMs))]))
        parts.append(Template.fill(s.speed, [String(format: "%.0f", r.tokensPerSecond)]))
        parts.append(total)
        return parts.joined(separator: s.separator)
    }
}

/// One case of a test file (tools/cases.tsv):
/// `id <TAB> source <TAB> target <TAB> text [<TAB> cancel_after_ms]`, with `\n` for a line break in the text.
public struct TestCase: Equatable, Sendable {
    public var id: String
    public var source: String
    public var target: String
    public var text: String
    public var cancelAfterMs: Int?

    public init(id: String, source: String, target: String, text: String, cancelAfterMs: Int? = nil) {
        self.id = id
        self.source = source
        self.target = target
        self.text = text
        self.cancelAfterMs = cancelAfterMs
    }
}

public enum TestCases {
    /// Parses the lines of a test file; blank lines, `#` comments and lines with fewer than 4 fields are skipped.
    public static func parse(_ lines: [String]) -> [TestCase] {
        lines.compactMap { line in
            if line.trimmed.isEmpty || line.hasPrefix("#") { return nil }
            let f = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
            if f.count < 4 { return nil }
            return TestCase(
                id: f[0],
                source: f[1],
                target: f[2],
                text: f[3].replacingOccurrences(of: "\\n", with: "\n"),
                cancelAfterMs: f.count > 4 ? Int(f[4].trimmed) : nil
            )
        }
    }
}

/// Web pages the app links to, written without the scheme as they are shown; links open them over https in the
/// browser. The app itself has no network access.
public enum Links {
    /// Hugging Face repository with VoxNexus-MT-0.6B-Q4_0.gguf (sign-in and license acceptance needed to download).
    public static let model = "huggingface.co/voxnexusai/VoxNexus-MT-0.6B-GGUF"
    public static let modelLicense = "\(model)/blob/main/LICENSE"
    public static let gemmaTerms = "gemma.ai/resources/terms"
    public static let gemmaPolicy = "gemma.ai/resources/prohibited-use"

    /// The open-source speech models (sign-in and license acceptance needed to download), by language.
    public static let asrModels = [
        "zh": "huggingface.co/voxnexusai/VoxNexus-ASR-zh-28M-v1",
        "en": "huggingface.co/voxnexusai/VoxNexus-ASR-en-24M-v1",
    ]
    public static let asrLicense = "huggingface.co/voxnexusai/VoxNexus-ASR-zh-28M-v1/blob/main/LICENSE"

    /// The file to download from `asrModels` for a language.
    public static func asrZip(_ language: String) -> String { "VoxNexus-ASR-\(language)-mnn.zip" }

    /// Where to apply for the VoxHub SDK, which covers speech in the other languages.
    public static let voxhubEmail = "partner@voxnexus.ai"
    public static let voxhubSubject = "VoxHub SDK"
}
