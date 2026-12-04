import Foundation

/// The sample rate of the VoxNexus ASR models and of everything the app records.
public let speechSampleRate = 16000

/// Speech input exists for these source languages only: the open-source VoxNexus ASR models cover Mandarin (written
/// in simplified characters) and English. Other languages, Traditional Chinese included, point to the VoxHub SDK.
public enum SpeechLanguages {
    public static let zh = "zh"
    public static let en = "en"

    /// Translation language code -> ASR model language.
    private static let models: [(code: String, model: String)] = [("zh-Hans", zh), ("en", en)]

    /// The ASR model language for a translation source language, or nil when speech input is not offered.
    public static func model(_ code: String) -> String? { models.first { $0.code == code }?.model }

    /// The translation language code of an ASR model language.
    public static func code(_ model: String) -> String { models.first { $0.model == model }?.code ?? model }

    public static let all = [zh, en]
}

/// What `SpeechSession` needs from a streaming recognizer; the native one is SherpaRecognizer, tests use a fake. Not
/// thread-safe: every call comes from the speech queue (`SpeechInput.queue`).
public protocol SpeechRecognizer: AnyObject {
    /// Starts a new utterance and drops whatever the last one left.
    func begin()
    /// Feeds the first `count` samples (16 kHz mono, -1...1) and decodes what it can.
    func accept(_ samples: [Float], count: Int)
    /// The text of the current segment so far.
    func text() -> String
    /// True at a pause that ends a segment: take `text()`, then `reset()`.
    func isEndpoint() -> Bool
    /// Starts the next segment of the same utterance.
    func reset()
    /// No more audio: decodes the rest, after which `text()` holds the last segment.
    func finish()
    func close()
}

/// One hold of the speak button: feeds the audio to the recognizer, keeps the segments it ends at pauses and joins
/// them, Chinese without spaces and English with one. Pure logic, tested with a fake recognizer.
public final class SpeechSession {
    /// 1.5 s, as the VoxNexus ASR demo apps pad the end of an utterance.
    public static let tailSamples = speechSampleRate * 3 / 2

    private let recognizer: SpeechRecognizer
    private let language: String
    private var segments: [String] = []

    /// Samples fed so far.
    public private(set) var samples = 0
    /// Input level of the last chunk, 0...1 (`Level`).
    public private(set) var level: Float = 0

    public init(recognizer: SpeechRecognizer, language: String) {
        self.recognizer = recognizer
        self.language = language
        recognizer.begin()
    }

    /// Feeds the first `count` samples of `buffer`; returns the text so far.
    @discardableResult
    public func feed(_ buffer: [Float], count: Int) -> String {
        samples += count
        level = Level.of(buffer, count: count)
        recognizer.accept(buffer, count: count)
        if recognizer.isEndpoint() {
            keep(recognizer.text())
            recognizer.reset()
        }
        return text()
    }

    /// Finished segments and the current one.
    public func text() -> String { join(segments + [clean(recognizer.text())].compactMap { $0 }) }

    /// No more audio: adds `tailSamples` of silence, without which a streaming model drops the last words, and
    /// returns the whole text.
    public func finish() -> String {
        recognizer.accept([Float](repeating: 0, count: Self.tailSamples), count: Self.tailSamples)
        recognizer.finish()
        keep(recognizer.text())
        return join(segments)
    }

    private func keep(_ text: String) {
        if let t = clean(text) { segments.append(t) }
    }

    private func clean(_ text: String) -> String? {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? nil : t
    }

    private func join(_ parts: [String]) -> String { parts.joined(separator: language == SpeechLanguages.zh ? "" : " ") }
}

/// The input level shown on the speak button.
public enum Level {
    /// 0...1 from the RMS of a chunk: -60 dBFS and below is 0, -12 dBFS and above is 1.
    public static func of(_ buffer: [Float], count: Int) -> Float {
        guard count > 0 else { return 0 }
        var sum = 0.0
        for i in 0..<count { sum += Double(buffer[i]) * Double(buffer[i]) }
        let rms = (sum / Double(count)).squareRoot()
        guard rms > 0 else { return 0 }
        let db = 20 * log10(rms)
        return Float(min(max((db + 60) / 48, 0), 1))
    }
}

/// Where the audio of a hold comes from: 16 kHz mono samples in -1...1. Used from the speech queue only.
public protocol AudioSource: AnyObject {
    /// Starts capturing; throws `MicError` when the microphone cannot be used.
    func open() throws
    /// Blocks for the next samples; returns how many were written to `buffer`, or -1 when the source has ended.
    func read(into buffer: inout [Float]) throws -> Int
    /// Stops capturing; safe to call more than once.
    func close()
}

/// The microphone could not be opened or stopped delivering audio.
public struct MicError: Error, CustomStringConvertible {
    public let message: String
    public init(_ message: String) { self.message = message }
    public var description: String { "microphone: \(message)" }
}

/// A 16-bit PCM WAV file at 16 kHz, mono, read as fast as the recognizer takes it. Debug builds use it to run speech
/// cases without speaking (`TranslateModel.runSpeech`).
public final class WavSource: AudioSource {
    private let url: URL
    private var data = Data()
    private var offset = 0
    private var end = 0

    public init(url: URL) { self.url = url }

    public func open() throws {
        let d = try Data(contentsOf: url)
        func u32(_ at: Int) -> Int { Int(d[at]) | Int(d[at + 1]) << 8 | Int(d[at + 2]) << 16 | Int(d[at + 3]) << 24 }
        func u16(_ at: Int) -> Int { Int(d[at]) | Int(d[at + 1]) << 8 }
        guard d.count >= 12, d.prefix(4) == Data("RIFF".utf8), d[8..<12] == Data("WAVE".utf8) else {
            throw MicError("\(url.lastPathComponent) is not a WAV file")
        }
        var at = 12
        var formatOK = false
        while at + 8 <= d.count {
            let id = String(decoding: d[at..<at + 4], as: UTF8.self)
            let size = u32(at + 4)
            let body = at + 8
            if id == "fmt " {
                guard u16(body) == 1, u16(body + 2) == 1, u32(body + 4) == speechSampleRate, u16(body + 14) == 16 else {
                    throw MicError("\(url.lastPathComponent): need 16-bit PCM, mono, \(speechSampleRate) Hz")
                }
                formatOK = true
            } else if id == "data" {
                guard formatOK else { throw MicError("\(url.lastPathComponent): data before fmt") }
                data = d
                offset = body
                end = min(body + size, d.count)
                return
            }
            at = body + size + (size & 1)
        }
        throw MicError("\(url.lastPathComponent) has no samples")
    }

    public func read(into buffer: inout [Float]) throws -> Int {
        let n = min(buffer.count, (end - offset) / 2)
        guard n > 0 else { return -1 }
        for i in 0..<n {
            let lo = UInt16(data[offset + 2 * i]), hi = UInt16(data[offset + 2 * i + 1])
            buffer[i] = Float(Int16(bitPattern: lo | hi << 8)) / 32768
        }
        offset += 2 * n
        return n
    }

    public func close() {}
}

/// What the speak button and the input card show.
public enum SpeechPhase: Equatable, Sendable {
    case idle
    /// The finger is down: `text` is what the recognizer has so far, `level` the input level (0...1).
    case listening(text: String, level: Float)
    /// The finger is up: the recognizer decodes the end of the utterance; `text` is what it had at the release.
    case recognizing(text: String)

    /// The text heard so far, nil when idle.
    public var heard: String? {
        switch self {
        case .idle: return nil
        case let .listening(text, _), let .recognizing(text): return text
        }
    }
}

/// How a hold ended.
public enum SpeechOutcome {
    case text(String, audioMs: Int, recognizeMs: Int)
    /// Released before `SpeechInput.minSamples`: a tap, not speech.
    case tooShort
    /// Audio but no words.
    case noSpeech
    case failed(Error)
}

/// Press and hold to speak, release to translate. One hold at a time: `start` opens the audio source at once (so the
/// first words are not lost while the recognizer loads), `stop` ends the hold, and the outcome goes to the callback of
/// `start`. The audio is read and decoded on `queue`, the single speech queue.
public final class SpeechInput: @unchecked Sendable {
    /// The speech queue: loading, feeding and closing the recognizer all happen here.
    public static let queue = DispatchQueue(label: "voxnexus-asr", qos: .userInitiated)
    /// 60 ms of audio per read.
    public static let chunk = speechSampleRate * 60 / 1000
    /// A hold shorter than 0.5 s is a tap.
    public static let minSamples = speechSampleRate / 2
    /// A hold ends by itself after 60 s.
    public static let maxSamples = speechSampleRate * 60

    private let queue: DispatchQueue
    private let clock: () -> UInt64
    private let onPhase: (SpeechPhase) -> Void
    private let lock = NSLock()
    private var running = false
    private var cancelled = false
    /// When the hold started and when it ended (0 while held), in ms by `clock`.
    private var startedAt: UInt64 = 0
    private var stoppedAt: UInt64 = 0

    /// `onPhase` is called on the speech queue (and once on the caller's for the start).
    public init(queue: DispatchQueue = SpeechInput.queue,
                clock: @escaping () -> UInt64 = { DispatchTime.now().uptimeNanoseconds / 1_000_000 },
                onPhase: @escaping (SpeechPhase) -> Void) {
        self.queue = queue
        self.clock = clock
        self.onPhase = onPhase
    }

    public var active: Bool { lock.withLock { running } }

    /// Starts a hold in `language` ("zh" or "en"). `recognizer` may load the model; it runs on the speech queue.
    /// `onDone` is called on the speech queue once the hold has ended and the phase is back to idle.
    public func start(source: AudioSource, language: String, recognizer: @escaping () throws -> SpeechRecognizer,
                      onDone: @escaping (SpeechOutcome) -> Void) {
        let ok = lock.withLock { () -> Bool in
            if running { return false }
            running = true
            cancelled = false
            // the press: audio from here to the release counts, even if the source takes a moment to open
            startedAt = clock()
            stoppedAt = 0
            return true
        }
        guard ok else { return }
        onPhase(.listening(text: "", level: 0))
        queue.async {
            let outcome: SpeechOutcome
            do {
                outcome = try self.listen(source, language, recognizer)
            } catch {
                outcome = .failed(error)
            }
            source.close()
            let dropped = self.lock.withLock { () -> Bool in
                self.running = false
                return self.cancelled
            }
            self.onPhase(.idle)
            if !dropped { onDone(outcome) }
        }
    }

    /// The finger is up, or the hold was interrupted: recognize what was said up to now.
    public func stop() {
        lock.withLock { if stoppedAt == 0 { stoppedAt = max(clock(), 1) } }
    }

    /// Drops the hold without an outcome (the app goes away).
    public func cancel() {
        lock.withLock {
            cancelled = true
            if stoppedAt == 0 { stoppedAt = max(clock(), 1) }
        }
    }

    private func heldSamples() -> Int {
        lock.withLock {
            stoppedAt == 0 ? Int.max : Int(stoppedAt > startedAt ? stoppedAt - startedAt : 0) * speechSampleRate / 1000
        }
    }

    private func listen(_ source: AudioSource, _ language: String,
                        _ recognizer: () throws -> SpeechRecognizer) throws -> SpeechOutcome {
        try source.open()
        let session = SpeechSession(recognizer: try recognizer(), language: language)
        var buffer = [Float](repeating: 0, count: Self.chunk)
        // after the release, take what the source buffered up to that moment and no more
        while session.samples < heldSamples() && session.samples < Self.maxSamples {
            if lock.withLock({ cancelled }) { break }
            let n = try source.read(into: &buffer)
            if n < 0 { break }
            if n == 0 { continue }
            let text = session.feed(buffer, count: n)
            onPhase(.listening(text: text, level: session.level))
        }
        source.close()
        if session.samples < Self.minSamples { return .tooShort }
        onPhase(.recognizing(text: session.text()))
        let t0 = clock()
        let text = session.finish().trimmingCharacters(in: .whitespacesAndNewlines)
        let audioMs = session.samples * 1000 / speechSampleRate
        return text.isEmpty ? .noSpeech : .text(text, audioMs: audioMs, recognizeMs: Int(clock() - t0))
    }
}
