import CSherpaMnn
import Foundation
import VoxNexusMTCore

/// A VoxNexus ASR model loaded in the VoxNexus-sherpa-mnn runtime, through its C API. The app compiles this file with
/// Engine/build/VoxNexusSherpaMnn.xcframework (project.yml); the Swift package builds it on the development machine
/// when SHERPA_MNN_DIR is set. Every call comes from the speech queue.
public final class SherpaRecognizer: SpeechRecognizer {
    private var recognizer: OpaquePointer?
    private var stream: OpaquePointer?

    /// The release of the runtime that scripts/fetch-sherpa-mnn.sh pins (shown under About).
    public static let runtimeVersion = "0.1.1"

    /// Threads of the recognizer, as in the VoxNexus ASR demo apps; the translation engine is idle meanwhile. The
    /// simulator gets one: on the CI's small runners a second thread made the recognizer far slower than real time.
    #if targetEnvironment(simulator)
    private static let threads: Int32 = 1
    #else
    private static let threads: Int32 = 2
    #endif

    private init(recognizer: OpaquePointer) {
        self.recognizer = recognizer
        stream = SherpaMnnCreateOnlineStream(recognizer)
    }

    deinit { close() }

    /// Loads `model`; throws `AsrModelError(.load)` when the runtime rejects it.
    public static func open(_ model: AsrModel) throws -> SherpaRecognizer {
        func path(_ name: String) -> String { model.dir.appendingPathComponent(name).path }
        // the C strings must live until the recognizer is created
        let strings = [path("encoder.mnn"), path("decoder.mnn"), path("joiner.mnn"), path("tokens.txt"), "cpu",
                       "zipformer2", "modified_beam_search"].map { s in s.withCString { strdup($0) } }
        defer { strings.forEach { free($0) } }
        // the settings of the VoxNexus ASR model cards and of the VoxNexus-ASR-Demo apps
        var cfg = SherpaMnnOnlineRecognizerConfig()
        cfg.feat_config.sample_rate = Int32(speechSampleRate)
        cfg.feat_config.feature_dim = 80
        cfg.model_config.transducer.encoder = UnsafePointer(strings[0])
        cfg.model_config.transducer.decoder = UnsafePointer(strings[1])
        cfg.model_config.transducer.joiner = UnsafePointer(strings[2])
        cfg.model_config.tokens = UnsafePointer(strings[3])
        cfg.model_config.num_threads = threads
        cfg.model_config.provider = UnsafePointer(strings[4])
        cfg.model_config.model_type = UnsafePointer(strings[5])
        cfg.decoding_method = UnsafePointer(strings[6])
        cfg.max_active_paths = 4
        // the Chinese model drops fewer characters this way
        cfg.blank_penalty = model.language == SpeechLanguages.zh ? 0.6 : 0
        // endpoints split a long hold into segments at pauses: 2 s of silence before any text, 1 s after some, 20 s
        // at most
        cfg.enable_endpoint = 1
        cfg.rule1_min_trailing_silence = 2.0
        cfg.rule2_min_trailing_silence = 1.0
        cfg.rule3_min_utterance_length = 20.0
        guard let r = SherpaMnnCreateOnlineRecognizer(&cfg) else { throw AsrModelError(.load) }
        return SherpaRecognizer(recognizer: r)
    }

    public func begin() {
        guard let recognizer else { return }
        if let stream { SherpaMnnDestroyOnlineStream(stream) }
        stream = SherpaMnnCreateOnlineStream(recognizer)
    }

    public func accept(_ samples: [Float], count: Int) {
        guard let stream, count > 0 else { return }
        samples.withUnsafeBufferPointer { buf in
            SherpaMnnOnlineStreamAcceptWaveform(stream, Int32(speechSampleRate), buf.baseAddress, Int32(min(count, buf.count)))
        }
        decode()
    }

    public func text() -> String {
        guard let recognizer, let stream, let r = SherpaMnnGetOnlineStreamResult(recognizer, stream) else { return "" }
        defer { SherpaMnnDestroyOnlineRecognizerResult(r) }
        return r.pointee.text.map { String(cString: $0) } ?? ""
    }

    public func isEndpoint() -> Bool {
        guard let recognizer, let stream else { return false }
        return SherpaMnnOnlineStreamIsEndpoint(recognizer, stream) != 0
    }

    public func reset() {
        guard let recognizer, let stream else { return }
        SherpaMnnOnlineStreamReset(recognizer, stream)
    }

    public func finish() {
        guard let stream else { return }
        SherpaMnnOnlineStreamInputFinished(stream)
        decode()
    }

    public func close() {
        if let stream { SherpaMnnDestroyOnlineStream(stream) }
        if let recognizer { SherpaMnnDestroyOnlineRecognizer(recognizer) }
        stream = nil
        recognizer = nil
    }

    private func decode() {
        guard let recognizer, let stream else { return }
        while SherpaMnnIsOnlineStreamReady(recognizer, stream) != 0 {
            SherpaMnnDecodeOnlineStream(recognizer, stream)
        }
    }
}
