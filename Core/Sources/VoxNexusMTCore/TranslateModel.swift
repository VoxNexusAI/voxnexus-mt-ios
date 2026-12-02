import Foundation
import Observation

/// The state and actions of the translate screen, like the Android app's TranslateViewModel.
@MainActor
@Observable
public final class TranslateModel {
    public private(set) var pair: LanguagePair
    public private(set) var input = ""
    public private(set) var output = ""
    /// Target language of `output`; it stays with the result when the pair changes afterwards.
    public private(set) var outputLanguage: String?
    public private(set) var running = false
    public private(set) var result: Translation?
    public private(set) var error: UiText?
    /// Dark theme, switched on in the app; the app starts light whatever the system appearance is.
    public private(set) var dark: Bool

    public let engine: EngineRepository
    @ObservationIgnored private let settings: SettingsStore
    @ObservationIgnored private let log: (String) -> Void
    @ObservationIgnored private var job: Task<Void, Never>?

    public static let maxInputChars = 5000

    public init(engine: EngineRepository, settings: SettingsStore, log: @escaping (String) -> Void = { _ in }) {
        self.engine = engine
        self.settings = settings
        self.log = log
        pair = LanguagePair(
            settings.string(Keys.source) ?? LanguagePair.default.source,
            settings.string(Keys.target) ?? LanguagePair.default.target
        )
        dark = settings.bool(Keys.dark)
        // keep the pair supported by whichever model gets loaded
        engine.onReady = { [weak self] info in
            guard let self else { return }
            self.pair = self.pair.supported(by: info.languages)
            self.savePair()
        }
    }

    private var translator: Translator? { engine.state.translator }

    public func setInput(_ text: String) {
        input = text.count > Self.maxInputChars ? String(text.prefix(Self.maxInputChars)) : text
    }

    /// Adds the pasted text to the input.
    public func paste(_ text: String) {
        setInput(input + text)
    }

    public func clearInput() {
        if running { return }
        setInput("")
        output = ""
        result = nil
        error = nil
        outputLanguage = nil
    }

    public func swap() {
        if running { return }
        // the translation becomes the new input, like a conversation turning around
        if !output.trimmed.isEmpty && error == nil { setInput(output) }
        pair = pair.swapped()
        output = ""
        result = nil
        outputLanguage = nil
        error = nil
        savePair()
    }

    public func pick(_ side: LanguagePair.Side, _ code: String) {
        if running { return }
        pair = pair.pick(side, code)
        savePair()
    }

    /// Switches between the light (default) and the dark theme; the choice is kept.
    public func toggleTheme() {
        dark.toggle()
        settings.set(dark, for: Keys.dark)
    }

    public func retryModel() { engine.retry() }

    public func importModel(from url: URL, access: @escaping @Sendable () -> Bool = { true },
                            release: @escaping @Sendable () -> Void = {}) {
        if running { translator?.cancel() }
        engine.importModel(from: url, access: access, release: release)
    }

    public var canTranslate: Bool { engine.state.isReady && (running || !input.trimmed.isEmpty) }

    /// Translate, or stop the running translation.
    public func translateOrStop() {
        if running { stop() } else { translate() }
    }

    public func stop() { translator?.cancel() }

    private func translate() {
        if input.trimmed.isEmpty || translator == nil { return }
        let text = input
        let pair = self.pair
        job = Task { _ = await self.run(text, pair, cancelAfterMs: nil) }
    }

    /// Runs one translation through the same path as the Translate button and shows it.
    @discardableResult
    func run(_ text: String, _ pair: LanguagePair, cancelAfterMs: Int?) async -> Translation? {
        guard let tr = translator else { return nil }
        running = true
        output = ""
        outputLanguage = pair.target
        result = nil
        error = nil
        let canceller = cancelAfterMs.map { ms in
            Task {
                try? await Task.sleep(nanoseconds: UInt64(ms) * 1_000_000)
                if !Task.isCancelled { tr.cancel() }
            }
        }
        defer { canceller?.cancel() }
        do {
            // partials arrive on the engine queue; the main queue keeps them in order, before the result
            let r = try await tr.translate(text.trimmed, source: pair.source, target: pair.target) { partial in
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        if self.running { self.output = partial }
                    }
                }
            }
            let failure = r.failure.map { Messages.translation($0) }
            output = r.text
            result = failure == nil ? r : nil
            error = failure
            running = false
            return r
        } catch {
            log("translation failed: \(error)")
            self.error = Messages.translation(error)
            running = false
            return nil
        }
    }

    /// Waits for the running translation or test run, if any (tests).
    public func idle() async {
        await job?.value
    }

    // -----------------------------------------------------------------------------------------------------------
    // Debug builds only: runs the cases of a test file (format: TestCases) and logs every result, so a test can
    // drive the real UI path. `log` gets one VNMT_RESULT line per case and a VNMT_DONE line.

    public func runCases(_ lines: [String]) {
        job?.cancel()
        translator?.cancel()
        job = Task {
            guard await modelSettled() else {
                log("VNMT_DONE {\"error\":\"model not ready\"}")
                return
            }
            let cases = TestCases.parse(lines)
            for c in cases {
                let pair = LanguagePair(c.source, c.target)
                setInput(c.text)
                self.pair = pair
                var json: [String: Any] = ["id": c.id, "source": c.source, "target": c.target]
                if let r = await run(c.text, pair, cancelAfterMs: c.cancelAfterMs) {
                    json["text"] = r.text
                    json["cancelled"] = r.cancelled
                    json["truncated"] = r.truncated
                    json["input_tokens"] = r.inputTokens
                    json["output_tokens"] = r.outputTokens
                    json["encode_ms"] = r.encodeMs
                    json["first_token_ms"] = r.firstTokenMs
                    json["decode_ms"] = r.decodeMs
                    json["wall_ms"] = r.wallMs
                    json["tok_s"] = r.tokensPerSecond
                    if let f = r.failure { json["error"] = f.message }
                } else {
                    json["error"] = "exception"
                }
                log("VNMT_RESULT " + Self.json(json))
            }
            savePair()
            log("VNMT_DONE {\"cases\":\(cases.count)}")
        }
    }

    /// Waits until the model is ready (true) or failed to load (false).
    private func modelSettled() async -> Bool {
        while !Task.isCancelled {
            switch engine.state {
            case .ready: return true
            case .failed, .noModel: return false
            case .importing, .downloading, .loading: try? await Task.sleep(nanoseconds: 100_000_000)
            }
        }
        return false
    }

    private static func json(_ object: [String: Any]) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]) else { return "{}" }
        return String(decoding: data, as: UTF8.self)
    }

    private func savePair() {
        settings.set(pair.source, for: Keys.source)
        settings.set(pair.target, for: Keys.target)
    }

    private enum Keys {
        static let source = "source"
        static let target = "target"
        static let dark = "dark"
    }
}
