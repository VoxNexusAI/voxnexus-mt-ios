import Foundation

/// Outcome of translating one input, which may span several lines.
public struct Translation: Equatable, Sendable {
    public var text: String
    public var cancelled: Bool
    public var truncated: Bool
    public var inputTokens: Int
    public var outputTokens: Int
    public var encodeMs: Double
    public var firstTokenMs: Double
    public var decodeMs: Double
    public var wallMs: Double
    /// Set when a piece failed; `text` then holds what was translated before it.
    public var failure: VoxNexusMtError?

    public init(
        text: String, cancelled: Bool, truncated: Bool, inputTokens: Int, outputTokens: Int, encodeMs: Double,
        firstTokenMs: Double, decodeMs: Double, wallMs: Double, failure: VoxNexusMtError? = nil
    ) {
        self.text = text
        self.cancelled = cancelled
        self.truncated = truncated
        self.inputTokens = inputTokens
        self.outputTokens = outputTokens
        self.encodeMs = encodeMs
        self.firstTokenMs = firstTokenMs
        self.decodeMs = decodeMs
        self.wallMs = wallMs
        self.failure = failure
    }

    /// Decoder speed over all pieces, tokens per second.
    public var tokensPerSecond: Double { decodeMs > 0 ? Double(outputTokens) * 1000 / decodeMs : 0 }
}

/// Translates with one loaded model. Every engine call runs on `queue`, a serial queue, so calls never overlap;
/// `cancel()` may be called from any thread.
public final class Translator: @unchecked Sendable {
    /// The engine queue. Loading, translating and freeing a model all run here, one at a time.
    public static let engine = DispatchQueue(label: "voxnexus-mt", qos: .userInitiated)

    private let backend: TranslationBackend
    private let queue: DispatchQueue
    private let clock: () -> UInt64
    private let maxChars: Int
    private let lock = NSLock()
    /// The running call's cancel flag; created on the caller's side so an early cancel is never lost.
    private var current: Flag?

    public init(
        backend: TranslationBackend,
        queue: DispatchQueue = Translator.engine,
        clock: @escaping () -> UInt64 = { DispatchTime.now().uptimeNanoseconds },
        maxChars: Int = Segmenter.defaultMaxChars
    ) {
        self.backend = backend
        self.queue = queue
        self.clock = clock
        self.maxChars = maxChars
    }

    public var languages: [String] { backend.languages }

    /// Translates `text` from `source` to `target`. The model was trained on single lines, so every line is
    /// translated on its own and the line breaks are kept; a line the engine rejects as too long is split into
    /// sentences. `onPartial` receives the whole translation so far, on the engine queue.
    public func translate(
        _ text: String, source: String, target: String, onPartial: @escaping (String) -> Void = { _ in }
    ) async throws -> Translation {
        let stop = Flag()
        setCurrent(stop)
        defer { clearCurrent(stop) }
        return try await perform(on: queue) { try self.run(text, source, target, stop, onPartial) }
    }

    /// Stops the running translation, if any; its partial text comes back as cancelled.
    public func cancel() {
        lock.lock()
        let flag = current
        lock.unlock()
        flag?.set()
        backend.cancel()
    }

    /// Frees the model; call it on the engine queue, after the last translation.
    public func close() { backend.close() }

    private func setCurrent(_ flag: Flag) {
        lock.lock()
        current = flag
        lock.unlock()
    }

    private func clearCurrent(_ flag: Flag) {
        lock.lock()
        if current === flag { current = nil }
        lock.unlock()
    }

    private final class Totals {
        var inputTokens = 0
        var outputTokens = 0
        var encodeMs = 0.0
        var decodeMs = 0.0
        var firstTokenMs = -1.0
        var truncated = false
    }

    private final class Buffer {
        var text = ""
    }

    private func run(
        _ text: String, _ source: String, _ target: String, _ stop: Flag, _ onPartial: @escaping (String) -> Void
    ) throws -> Translation {
        let t0 = clock()
        let totals = Totals()
        var done: [String] = []
        var cancelled = false
        var failure: VoxNexusMtError?

        for line in Self.lines(text) {
            if stop.isSet {
                cancelled = true
                break
            }
            if line.trimmed.isEmpty {
                done.append("")
                continue
            }
            let prefix = done.isEmpty ? "" : done.joined(separator: "\n") + "\n"
            let out = Buffer()
            do {
                cancelled = try translateLine(line.trimmed, source, target, stop, totals, t0, prefix, out, onPartial)
            } catch let e as VoxNexusMtError {
                failure = e
            }
            done.append(out.text)
            if cancelled || failure != nil { break }
        }

        let result = done.joined(separator: "\n")
        onPartial(result)
        return Translation(
            text: result,
            cancelled: cancelled,
            truncated: totals.truncated,
            inputTokens: totals.inputTokens,
            outputTokens: totals.outputTokens,
            encodeMs: totals.encodeMs,
            firstTokenMs: max(totals.firstTokenMs, 0),
            decodeMs: totals.decodeMs,
            wallMs: Double(clock() &- t0) / 1e6,
            failure: failure
        )
    }

    /// Translates one line into `out`; returns true when it was cancelled.
    private func translateLine(
        _ line: String, _ source: String, _ target: String, _ stop: Flag, _ totals: Totals, _ t0: UInt64,
        _ prefix: String, _ out: Buffer, _ onPartial: @escaping (String) -> Void
    ) throws -> Bool {
        var whole: NativeResult?
        do {
            whole = try call(line, source, target, stop, totals, t0) { onPartial(prefix + $0) }
        } catch let e as VoxNexusMtError where e.status == Status.inputTooLong {
            whole = nil
        }
        if let whole {
            out.text += whole.text
            return whole.cancelled
        }
        // too long for one call: sentence by sentence, cutting sentences that are still too long
        let joiner = Segmenter.joiner(target)
        let pieces = Segmenter.sentences(line, language: source).flatMap { s in
            s.count > maxChars ? Segmenter.chunks(s, maxChars: maxChars) : [s]
        }
        for piece in pieces {
            if stop.isSet { return true }
            let sep = out.text.isEmpty ? "" : joiner
            let head = prefix + out.text + sep
            let r = try call(piece, source, target, stop, totals, t0) { onPartial(head + $0) }
            out.text += sep + r.text
            if r.cancelled { return true }
        }
        return false
    }

    private func call(
        _ text: String, _ source: String, _ target: String, _ stop: Flag, _ totals: Totals, _ t0: UInt64,
        _ onPartial: @escaping (String) -> Void
    ) throws -> NativeResult {
        let start = clock()
        let r = try backend.translate(text, source: source, target: target) { partial in
            onPartial(partial)
            return !stop.isSet
        }
        if totals.firstTokenMs < 0 && r.nOutputTokens > 0 {
            totals.firstTokenMs = Double(start &- t0) / 1e6 + r.firstTokenMs
        }
        totals.inputTokens += r.nInputTokens
        totals.outputTokens += r.nOutputTokens
        totals.encodeMs += r.encodeMs
        totals.decodeMs += r.decodeMs
        totals.truncated = totals.truncated || r.truncated
        return r
    }

    /// The lines of `text`; CR LF and a lone CR count as one line break. A trailing break gives an empty last line.
    static func lines(_ text: String) -> [String] {
        var lines: [String] = []
        var line = String.UnicodeScalarView()
        var afterCR = false
        for c in text.unicodeScalars {
            if c == "\n" && afterCR {
                afterCR = false
                continue
            }
            afterCR = c == "\r"
            if c == "\n" || c == "\r" {
                lines.append(String(line))
                line = String.UnicodeScalarView()
            } else {
                line.append(c)
            }
        }
        lines.append(String(line))
        return lines
    }
}

extension String {
    /// Without leading and trailing white space and line breaks.
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}
