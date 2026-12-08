#if os(macOS)
import AppKit
#endif
import Foundation
import os
import SwiftUI
import VoxNexusMTCore

@main
struct VoxNexusMTApp: App {
    @State private var model = AppSetup.model
    #if os(macOS)
    @NSApplicationDelegateAdaptor(MacAppDelegate.self) private var delegate
    #endif

    var body: some Scene {
        WindowGroup(id: AppSetup.mainWindowID) {
            RootView(model: model)
                #if os(macOS)
                .frame(minWidth: 360, minHeight: 560)
                .background(MacWindowBridge())
                #endif
        }
        #if os(macOS)
        // one window of about a phone's proportions, as the pages are laid out for; closing it quits the app unless
        // the app stays in the menu bar (MacPrefs). The title bar is see-through: the page shows under it, next to the
        // window buttons.
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 440, height: 860)
        .windowResizability(.contentMinSize)
        .commands { CommandGroup(replacing: .newItem) {} }
        #endif
        #if os(macOS)
        Settings {
            MacSettingsView(prefs: .shared)
        }
        #endif
    }
}

#if os(macOS)
final class MacAppDelegate: NSObject, NSApplicationDelegate {
    /// The Services menu, the menu bar item and the shortcut are set up before the first service request comes in.
    func applicationDidFinishLaunching(_ notification: Notification) {
        MacQuick.shared.start()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        !MacPrefs.shared.menuBar
    }
}
#endif

enum AppInfo {
    static var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.1.0"
    }
}

enum AppSetup {
    private static let logger = Logger(subsystem: "ai.voxnexus.mt", category: "VNMT")

    /// The app's one model: the window and, on the Mac, the Services menu and the quick translate panel share it.
    @MainActor static let model = makeModel()

    static let mainWindowID = "main"

    /// The system log holds the model load, timings and error codes, never the user's texts (PRIVACY.md); only the
    /// debug-only test cases log their texts.
    static func log(_ message: String) {
        logger.info("\(message, privacy: .public)")
    }

    /// Debug builds started by the UI tests, which run against a fake engine.
    static var uiTest: Bool {
        #if DEBUG
        return ProcessInfo.processInfo.environment["VNMT_UI_TEST"] != nil
        #else
        return false
        #endif
    }

    @MainActor
    static func makeModel() -> TranslateModel {
        let fm = FileManager.default
        let support = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        #if DEBUG
        if let mode = ProcessInfo.processInfo.environment["VNMT_UI_TEST"] {
            let (store, engine) = UITestFakes.make(mode)
            return TranslateModel(engine: EngineRepository(store: store, engine: engine, log: log),
                                  settings: MemorySettings(), speechModels: UITestFakes.speechModels(mode), log: log)
        }
        // debug builds also load Documents/model.gguf, copied there with Finder or `xcrun simctl`, or on the
        // simulator a model file of the Mac named by VNMT_MODEL (the UI test with the real model)
        let pushed: URL? = ProcessInfo.processInfo.environment["VNMT_MODEL"].map { URL(fileURLWithPath: $0) }
            ?? fm.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("model.gguf")
        #else
        let pushed: URL? = nil
        #endif
        let store = ModelStore(
            dir: support.appendingPathComponent("models"),
            pushed: pushed,
            bundled: Bundle.main.url(forResource: "models", withExtension: nil),
            hosted: AppleHostedModel.usable ? AppleHostedModel.translation : nil
        )
        let engine = EngineRepository(store: store, engine: NativeEngine(), log: log)
        if !AppleHostedModel.usable { log("asset packs: not used, the app is not signed by a team") }
        #if DEBUG
        // debug builds also load the files of a speech model zip copied to Documents/asr/zh/ or en/ with Finder, or on
        // the simulator a folder of the Mac named by VNMT_SPEECH_MODELS (the UI test with the real speech model)
        let pushedSpeech: URL? = ProcessInfo.processInfo.environment["VNMT_SPEECH_MODELS"].map { URL(fileURLWithPath: $0) }
            ?? fm.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("asr")
        #else
        let pushedSpeech: URL? = nil
        #endif
        let speechStore = AsrModelStore(
            dir: support.appendingPathComponent("asr"),
            pushed: pushedSpeech,
            bundled: Bundle.main.url(forResource: "asr", withExtension: nil),
            hosted: AppleHostedModel.usable ? AppleHostedModel.speech : nil
        )
        let speech = SpeechModels(store: speechStore, open: { try SherpaRecognizer.open($0) }, log: log)
        return TranslateModel(engine: engine, settings: FileSettings(url: support.appendingPathComponent("settings.json")),
                              speechModels: speech, log: log)
    }

    /// The microphone, or in the UI tests a fake one that "speaks" for as long as the button is held.
    static func makeAudioSource() -> AudioSource {
        #if DEBUG
        if uiTest { return UITestFakes.FakeMic() }
        #endif
        return MicSource()
    }

    /// Debug builds only: `-vnmtCases <file>` runs the cases of Documents/<file> (format: tools/cases.tsv) through
    /// the UI path and logs a VNMT_RESULT line per case, like the Android app's test hook.
    @MainActor
    static func runTestCases(_ model: TranslateModel) {
        #if DEBUG
        guard let name = UserDefaults.standard.string(forKey: "vnmtCases"), !name.isEmpty else { return }
        // only a plain file name: the hook must not read outside the app's own folder
        let file = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent((name as NSString).lastPathComponent)
        guard let text = try? String(contentsOf: file, encoding: .utf8) else {
            log("VNMT_DONE {\"error\":\"cannot read \(file.lastPathComponent)\"}")
            return
        }
        model.runCases(text.components(separatedBy: "\n"))
        #endif
    }

    /// Debug builds only: `-vnmtSpeech <file.wav> -vnmtPair zh-Hans:en` recognizes Documents/<file.wav> (16 kHz, mono,
    /// 16-bit) as a hold would and translates it, logging VNMT_SPEECH and VNMT_RESULT lines; on the simulator
    /// VNMT_SPEECH_WAV may name a file of the Mac instead (the UI test with the real speech model).
    @MainActor
    static func runSpeechCase(_ model: TranslateModel) {
        #if DEBUG
        let env = ProcessInfo.processInfo.environment
        let file: URL
        if let wav = env["VNMT_SPEECH_WAV"] {
            file = URL(fileURLWithPath: wav)
        } else if let name = UserDefaults.standard.string(forKey: "vnmtSpeech"), !name.isEmpty {
            file = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
                .appendingPathComponent((name as NSString).lastPathComponent)
        } else {
            return
        }
        let pair = (UserDefaults.standard.string(forKey: "vnmtPair") ?? env["VNMT_SPEECH_PAIR"] ?? "zh-Hans:en")
            .split(separator: ":").map(String.init)
        model.runSpeech(file, source: pair.first ?? "zh-Hans", target: pair.count > 1 ? pair[1] : "en")
        #endif
    }
}

#if DEBUG
/// Debug builds only: the engine and model store the UI tests run against (VNMT_UI_TEST = ready, noModel, failed or
/// download). The fake "translates" a few known sentences and upper-cases everything else, one character at a time; a
/// text with "slow" in it streams slowly, one with "fail" in it fails halfway. In the download mode the model comes
/// from a fake asset pack.
enum UITestFakes {
    static func make(_ mode: String) -> (ModelStore, EngineFactory) {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("vnmt-ui-test")
        try? fm.removeItem(at: dir)
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        var pushed: URL?
        var hosted: HostedModel?
        switch mode {
        case "noModel":
            break
        case "download":
            let models = dir.appendingPathComponent("pack/models")
            try? fm.createDirectory(at: models, withIntermediateDirectories: true)
            try? Data("GGUF".utf8).write(to: models.appendingPathComponent("voxnexus-mt.gguf"))
            try? Data(#"{"file":"voxnexus-mt.gguf","name":"VoxNexus-MT-0.6B-Q4_0.gguf","size":4}"#.utf8)
                .write(to: models.appendingPathComponent("model.json"))
            for name in ModelStore.termFiles {
                try? Data("\(name) of the model".utf8).write(to: models.appendingPathComponent(name))
            }
            hosted = FakeHosted(root: dir.appendingPathComponent("pack"))
        default:
            let file = dir.appendingPathComponent("VoxNexus-MT-0.6B-Q4_0.gguf")
            try? Data("GGUF".utf8).write(to: file)
            pushed = file
        }
        let store = ModelStore(dir: dir.appendingPathComponent("models"), pushed: pushed, bundled: nil,
                               hosted: hosted)
        let failure = mode == "failed"
            ? VoxNexusMtError(status: Status.modelUnsupported, message: "model unsupported: architecture 'llama'")
            : nil
        return (store, FakeEngine(failure: failure))
    }

    /// The speech models of the UI tests: none in the noSpeechModel mode, in the download mode an empty asset pack
    /// whose first download fails, otherwise fake ones whose recognizer "hears" "Good morning, everyone." word by word.
    @MainActor
    static func speechModels(_ mode: String) -> SpeechModels {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("vnmt-ui-test-asr")
        try? fm.removeItem(at: dir)
        if mode != "noSpeechModel" && mode != "download" {
            for language in SpeechLanguages.all {
                let d = dir.appendingPathComponent("pushed/\(language)")
                try? fm.createDirectory(at: d, withIntermediateDirectories: true)
                for f in AsrModelStore.files { try? Data("fake \(f)".utf8).write(to: d.appendingPathComponent(f)) }
            }
        }
        let store = AsrModelStore(dir: dir.appendingPathComponent("imported"), pushed: dir.appendingPathComponent("pushed"),
                                  bundled: nil,
                                  hosted: mode == "download" ? FakeHosted(root: dir.appendingPathComponent("pack")) : nil)
        return SpeechModels(store: store, open: { _ in FakeRecognizer() })
    }

    /// Hears one word of "Good morning, everyone." per 0.4 s of audio.
    final class FakeRecognizer: SpeechRecognizer {
        private let words = ["Good", "morning,", "everyone."]
        private var voiced = 0
        private var heard: [String] = []

        func begin() {
            voiced = 0
            heard = []
        }

        func accept(_ samples: [Float], count: Int) {
            if samples.prefix(count).allSatisfy({ $0 == 0 }) { return }
            voiced += count
            while voiced >= speechSampleRate * 2 / 5 && heard.count < words.count {
                voiced -= speechSampleRate * 2 / 5
                heard.append(words[heard.count])
            }
        }

        func text() -> String { heard.joined(separator: " ") }
        func isEndpoint() -> Bool { false }
        func reset() {}
        func finish() {}
        func close() {}
    }

    /// A microphone that delivers a quiet tone in real time, 60 ms at a time, for as long as it is read.
    final class FakeMic: AudioSource {
        func open() throws {}

        func read(into buffer: inout [Float]) throws -> Int {
            Thread.sleep(forTimeInterval: Double(buffer.count) / Double(speechSampleRate))
            for i in buffer.indices { buffer[i] = 0.05 * Float(sin(Double(i) * 0.3)) }
            return buffer.count
        }

        func close() {}
    }

    /// An asset pack whose first download fails after 0.9 s; later ones take 5 s.
    final class FakeHosted: HostedModel, @unchecked Sendable {
        struct Offline: Error {}

        let root: URL
        private let lock = NSLock()
        private var attempts = 0

        init(root: URL) {
            self.root = root
        }

        func ensureLocal(onProgress: @escaping @Sendable (Double) -> Void) async throws -> Int? {
            let attempt = lock.withLock {
                attempts += 1
                return attempts
            }
            for step in 1...10 {
                try await Task.sleep(nanoseconds: attempt == 1 ? 300_000_000 : 500_000_000)
                if attempt == 1 && step == 3 { throw Offline() }
                onProgress(Double(step) / 10)
            }
            return 1
        }

        func url(for path: String) throws -> URL { root.appendingPathComponent(path) }
    }

    struct FakeEngine: EngineFactory {
        let failure: VoxNexusMtError?
        let version = "0.1.0"
        let cpuVariant = "arm64 dotprod+fp16"

        func open(modelPath: String) throws -> TranslationBackend {
            if let failure { throw failure }
            return FakeBackend()
        }
    }

    static let languages = [
        "ar", "bn", "cs", "de", "en", "es", "fa", "fil", "fr", "gu", "he", "hi", "id", "it", "ja", "km", "ko", "mr",
        "ms", "my", "nl", "pl", "pt", "ru", "ta", "te", "th", "tr", "uk", "ur", "vi", "zh-Hans", "zh-Hant",
    ]

    static let known = [
        "The meeting has been moved to Thursday afternoon because the client's flight was delayed.":
            "\u{7531}\u{4e8e}\u{5ba2}\u{6237}\u{7684}\u{822a}\u{73ed}\u{5ef6}\u{8bef},\u{4f1a}\u{8bae}\u{5df2}"
            + "\u{63a8}\u{8fdf}\u{5230}\u{5468}\u{56db}\u{4e0b}\u{5348}\u{4e3e}\u{884c}\u{3002}",
        "Good morning, everyone.": "\u{5927}\u{5bb6}\u{65e9}\u{4e0a}\u{597d}\u{3002}",
    ]

    final class FakeBackend: TranslationBackend, @unchecked Sendable {
        let languages = UITestFakes.languages

        func translate(_ text: String, source: String, target: String,
                       onPartial: ((String) -> Bool)?) throws -> NativeResult {
            // the keyboard may type a typographic apostrophe
            let out = UITestFakes.known[text.replacingOccurrences(of: "\u{2019}", with: "'")] ?? text.uppercased()
            let delay = text.contains("slow") ? 0.3 : 0.02
            var shown = ""
            for (i, ch) in out.enumerated() {
                if text.contains("fail") && i == out.count / 2 {
                    throw VoxNexusMtError(status: Status.inference, message: "inference failed: boom")
                }
                Thread.sleep(forTimeInterval: delay)
                shown.append(ch)
                if onPartial?(shown) == false {
                    return NativeResult(text: shown, nInputTokens: text.count, nOutputTokens: i + 1, truncated: false,
                                        cancelled: true, encodeMs: 26, firstTokenMs: 32, decodeMs: Double(i) * 5,
                                        totalMs: Double(i) * 5 + 30)
                }
            }
            return NativeResult(text: out, nInputTokens: text.count, nOutputTokens: out.count, truncated: false,
                                cancelled: false, encodeMs: 26, firstTokenMs: 32, decodeMs: Double(out.count) * 5,
                                totalMs: Double(out.count) * 5 + 30)
        }

        /// The translation stops through its progress callback, as it does in the engine.
        func cancel() {}
        func close() {}
    }
}
#endif
