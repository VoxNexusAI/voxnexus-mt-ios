import Foundation
import Observation

/// Why a press on the speak button opened a dialog instead of listening.
public enum SpeechDialog: String, Sendable {
    /// The source language has no open-source speech model: the VoxHub SDK covers it.
    case unsupported
    /// The speech model of the source language is not on the device yet.
    case noModel
    /// The speech models' asset pack is being downloaded, or that download failed (`SpeechModels.download`); a press
    /// after a failure tries again.
    case downloading
    /// The microphone permission is off: only the app settings can give it back.
    case permission
}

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
    /// Hold to speak: listening or recognizing while not idle.
    public private(set) var speech: SpeechPhase = .idle
    /// A dialog about speech input, opened by a press on the speak button.
    public var dialog: SpeechDialog?

    public let engine: EngineRepository
    public let speechModels: SpeechModels?
    @ObservationIgnored private var speechInput: SpeechInput!
    @ObservationIgnored private let settings: SettingsStore
    @ObservationIgnored private let log: (String) -> Void
    @ObservationIgnored private var job: Task<Void, Never>?
    /// Counts the texts from outside the app, so that a newer one wins over one still waiting for the model.
    @ObservationIgnored private var outsideTexts = 0

    public static let maxInputChars = 5000

    public init(engine: EngineRepository, settings: SettingsStore, speechModels: SpeechModels? = nil,
                speechQueue: DispatchQueue = SpeechInput.queue, log: @escaping (String) -> Void = { _ in }) {
        self.engine = engine
        self.settings = settings
        self.speechModels = speechModels
        self.log = log
        pair = LanguagePair(
            settings.string(Keys.source) ?? LanguagePair.default.source,
            settings.string(Keys.target) ?? LanguagePair.default.target
        )
        dark = settings.bool(Keys.dark)
        speechInput = SpeechInput(queue: speechQueue) { [weak self] phase in
            DispatchQueue.main.async {
                MainActor.assumeIsolated { self?.speech = phase }
            }
        }
        // keep the pair supported by whichever model gets loaded
        engine.onReady = { [weak self] info in
            guard let self else { return }
            self.pair = self.pair.supported(by: info.languages)
            self.savePair()
            // TestFlight and App Store builds (the translation model came from its asset pack): the speech models
            // have an asset pack of their own; when it is not on the device yet, it is downloaded now, with its
            // progress shown like the translation model's. Otherwise a pack already here is looked through again.
            self.speechModels?.refresh()
            if info.modelSource == .hosted {
                self.speechModels?.fetchFromPack { [weak self] in self?.preloadSpeech() }
            } else {
                self.speechModels?.lookAgain { [weak self] in self?.preloadSpeech() }
            }
            self.preloadSpeech()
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

    /// A translation or a hold is running: the languages and the input stay as they are.
    public var busy: Bool { running || speech != .idle }

    /// Speech input is offered for the source language (Chinese (Simplified) or English).
    public var speechSupported: Bool { SpeechLanguages.model(pair.source) != nil }

    public func clearInput() {
        if busy { return }
        setInput("")
        output = ""
        result = nil
        error = nil
        outputLanguage = nil
    }

    public func swap() {
        if busy { return }
        // the translation becomes the new input, like a conversation turning around
        if !output.trimmed.isEmpty && error == nil { setInput(output) }
        pair = pair.swapped()
        output = ""
        result = nil
        outputLanguage = nil
        error = nil
        savePair()
        preloadSpeech()
    }

    public func pick(_ side: LanguagePair.Side, _ code: String) {
        if busy { return }
        pair = pair.pick(side, code)
        savePair()
        preloadSpeech()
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

    public var canTranslate: Bool {
        engine.state.isReady && (running || (!input.trimmed.isEmpty && speech == .idle))
    }

    /// Translate, or stop the running translation.
    public func translateOrStop() {
        if running { stop() } else if speech == .idle { translate() }
    }

    // -----------------------------------------------------------------------------------------------------------
    // Hold to speak, release to translate

    /// The dialog a press on the speak button opens instead of listening, or nil when it can listen (the microphone
    /// permission is the app's part).
    public func speechBlocker() -> SpeechDialog? {
        guard let language = SpeechLanguages.model(pair.source) else { return .unsupported }
        guard let models = speechModels else { return .noModel }
        // look again before saying it is missing: the speech models' asset pack may have arrived since
        if models.models[language] == nil { models.refresh() }
        if models.models[language] != nil { return nil }
        if case .running = models.download { return .downloading }
        if engine.state.info?.modelSource == .hosted,
           models.fetchFromPack(then: { [weak self] in self?.preloadSpeech() }) { return .downloading }
        // a pack that arrived since counts for the next press
        models.lookAgain { [weak self] in self?.preloadSpeech() }
        return .noModel
    }

    /// Loads the speech model of the source language before the first hold.
    public func preloadSpeech() {
        if let language = SpeechLanguages.model(pair.source) { speechModels?.preload(language) }
    }

    /// The finger is down on the speak button (and the permission is there): listen.
    public func startSpeech(source: AudioSource) {
        guard !busy, engine.state.isReady, let models = speechModels,
              let language = SpeechLanguages.model(pair.source) else { return }
        error = nil
        speech = .listening(text: "", level: 0)
        speechInput.start(source: source, language: language, recognizer: { try models.recognizer(language) }) { outcome in
            DispatchQueue.main.async {
                MainActor.assumeIsolated { self.onSpeech(outcome) }
            }
        }
    }

    /// The finger is up, or the hold was interrupted: recognize what was said and translate it.
    public func stopSpeech() { speechInput.stop() }

    /// Drops a hold without an outcome.
    public func cancelSpeech() { speechInput.cancel() }

    /// The microphone permission was denied.
    public func micDenied() { dialog = .permission }

    private func onSpeech(_ outcome: SpeechOutcome) {
        switch outcome {
        case let .text(text, _, _):
            setInput(text)
            translate()
        case .tooShort:
            error = UiText("speech_too_short")
        case .noSpeech:
            error = UiText("speech_no_speech")
        case let .failed(e):
            log("speech input failed: \(e)")
            if let e = e as? AsrModelError, e.kind == .noModel {
                speechModels?.refresh()
                dialog = .noModel
            } else {
                error = Messages.speech(e)
            }
        }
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

    /// Translates text from another app (the Mac app's Services menu and quick translate panel) like typed text: it
    /// replaces the input and is translated into the current pair once a running translation has stopped and the model
    /// is ready. Nil, with the text left in the input, when a hold is running, the model cannot load, the text is
    /// blank or a newer text came in meanwhile.
    @discardableResult
    public func translateText(_ text: String) async -> Translation? {
        if speech != .idle { return nil }
        outsideTexts += 1
        let call = outsideTexts
        if running {
            translator?.cancel()
            await job?.value
        }
        guard call == outsideTexts, speech == .idle, !running else { return nil }
        setInput(text)
        output = ""
        result = nil
        error = nil
        outputLanguage = nil
        guard await modelSettled(), call == outsideTexts, speech == .idle, !running, !input.trimmed.isEmpty else {
            return nil
        }
        let input = self.input
        let pair = self.pair
        let task = Task { await self.run(input, pair, cancelAfterMs: nil) }
        job = Task { _ = await task.value }
        return await task.value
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

    /// Debug builds only: recognizes a WAV file (16 kHz, mono, 16-bit) as a hold in `source` would, shows it like one,
    /// translates the text to `target` and logs both results (VNMT_SPEECH, VNMT_RESULT, VNMT_DONE).
    public func runSpeech(_ file: URL, source: String, target: String) {
        job?.cancel()
        translator?.cancel()
        job = Task {
            guard await modelSettled(), let models = speechModels, let language = SpeechLanguages.model(source) else {
                log("VNMT_DONE {\"error\":\"model not ready or no speech for \(source)\"}")
                return
            }
            let pair = LanguagePair(source, target)
            self.pair = pair
            error = nil
            let started = Date()
            let outcome: SpeechOutcome = await withCheckedContinuation { done in
                speech = .listening(text: "", level: 0)
                speechInput.start(source: WavSource(url: file), language: language,
                                  recognizer: { try models.recognizer(language) }) { done.resume(returning: $0) }
            }
            var json: [String: Any] = ["file": file.lastPathComponent, "source": source,
                                       "listen_ms": Int(Date().timeIntervalSince(started) * 1000)]
            switch outcome {
            case let .text(text, audioMs, recognizeMs):
                json["text"] = text
                json["audio_ms"] = audioMs
                json["recognize_ms"] = recognizeMs
            case let .failed(e): json["error"] = String(describing: e)
            default: json["error"] = String(describing: outcome)
            }
            log("VNMT_SPEECH " + Self.json(json))
            if case let .text(text, _, _) = outcome {
                setInput(text)
                var result: [String: Any] = ["id": file.lastPathComponent, "source": source, "target": target]
                if let r = await run(text, pair, cancelAfterMs: nil) {
                    result["text"] = r.text
                    result["wall_ms"] = r.wallMs
                } else {
                    result["error"] = "exception"
                }
                log("VNMT_RESULT " + Self.json(result))
            } else {
                onSpeech(outcome)   // shown as after a real hold
            }
            savePair()
            log("VNMT_DONE {\"speech\":1}")
        }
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
