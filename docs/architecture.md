# Architecture

The app is a SwiftUI front end on a Swift package, which drives the voxnexus-mt C library. It mirrors the Android
app (voxnexus-mt-android): the same screens, design tokens, strings, translation logic and test sentences.

```
App/ (SwiftUI)                 RootView: navigation, file importer, clipboard, toast
  Screens/, Components/,       HomeScreen, LanguagePickerScreen, AboutScreen, LicensesScreen
  Theme/                       VoxTheme: colors, sizes and type of the Android app
  AppleHostedModel             an Apple-hosted asset pack (Background Assets), a HostedModel: model or asr
Downloader/                    downloader extension of the asset packs (StoreDownloaderExtension)
        |
Core/ (Swift package)
  VoxNexusMTCore               TranslateModel (state of the translate screen) -> EngineRepository (model state)
                               -> ModelStore (which model file) and Translator (lines, sentences, cancel)
                               -> TranslationBackend (protocol)
  VoxNexusMTEngine             NativeBackend: TranslationBackend over the C API
  VoxNexusASREngine            SherpaRecognizer: SpeechRecognizer over the C API of VoxNexus-sherpa-mnn
        |
Engine/VoxNexusMT.xcframework  libvoxnexus-mt + llama + ggml (CPU), static; header as module CVoxNexusMT
  (scripts/build-engine.sh from the submodule Engine/voxnexus-mt.cpp)
```

## Engine

- `scripts/build-engine.sh` configures `Engine/CMakeLists.txt` for iOS and the simulator (arm64), builds only the
  `voxnexus-mt` target, merges the static libraries with `libtool` and packs them with the header and a module map
  (`CVoxNexusMT`) into `Engine/build/VoxNexusMT.xcframework`. The app target links it and compiles
  `Core/Sources/VoxNexusMTEngine` itself.
- CPU only, like the Android app: no Metal, BLAS or Accelerate backend. One CPU build for `armv8.2-a+dotprod+fp16`
  (every iPhone that runs iOS 26); the Android app instead loads the best of several CPU variants at run time.
- The engine chooses its threads (`n_threads = 0`).
- On the development machine `scripts/build-engine-host.sh` builds shared libraries, and the Swift package then
  also builds `VoxNexusMTEngine` and its tests (`VOXNEXUS_MT_LIB`, see `Core/Package.swift`).

## Threads and cancellation

- Every engine call (load, translate, free) runs on one serial queue, `Translator.engine`; the UI state lives on the
  main actor.
- `voxnexus_mt_translate_stream` resets the engine's cancel flag at the start of each call, so `Translator` also
  keeps a per-call flag, created before the call is queued, and checks it in the streaming callback. Stop sets the
  flag and calls `voxnexus_mt_cancel`.
- A cancelled call is not an error: it returns the text streamed so far.
- The engine keeps its last error per thread; `NativeBackend` reads it right after the failing call.
- Partial results go to the main queue in order, before the final result.

## Translation

`Translator` translates line by line (the model was trained on single lines) and keeps the line breaks; a line the
engine rejects as too long is split into sentences (`NLTokenizer`), and sentences still longer than 200 characters
at spaces. The pieces are joined without spaces for Chinese, Japanese, Thai, Lao, Khmer and Burmese.

## Model sources (ModelStore)

In this order: `Documents/model.gguf` (debug builds only), an imported file (copied to Application Support/models,
excluded from backups, with `imported.json`), the model bundled in the app (`models/` with `model.json`, written by
`scripts/bundle-model.sh`, loaded in place), and when there is none of these the hosted model. An import checks the
GGUF magic and the free space, copies through a temporary file and replaces the earlier import; a bad import keeps
the model that was loaded.

The hosted model is the Apple-hosted asset pack `model` (`AppleHostedModel.translation`,
`scripts/make-asset-pack.sh`), laid out like the bundled `models/`. iOS downloads it with the app (essential download
policy); `EngineRepository` calls `HostedModel.ensureLocal` (state `downloading` with the progress, `failed` with
`ModelError.download` and Retry) and then reads it in place. The engine opens the GGUF by path:
`AssetPackManager.url(for:)`, or the path of a descriptor that Background Assets opens. A bundled or hosted model
brings its terms (`PreparedModel.terms`), which the licenses page shows. The app and the downloader extension share
the app group `group.ai.voxnexus.mt`.

## Settings and privacy

The language pair and the theme are kept in `settings.json` in Application Support, excluded from backups
(`FileSettings`), not in UserDefaults, which would be backed up. Texts and translations are never written to storage
or logged in release builds. See PRIVACY.md and `App/PrivacyInfo.xcprivacy`.

## The Mac app

The targets VoxNexusMTMac and VoxNexusMTDownloaderMac (macOS 26, arm64) compile the same sources as the iPhone app
and link the Mac slices of the two XCFrameworks (`scripts/build-engine.sh` builds `macosx`,
`scripts/fetch-sherpa-mnn.sh` merges the static libraries of the `macos-arm64` package). What differs:

- `App/macOS/`: the Info.plist (the font through `ATSApplicationFontsPath`, the Background Assets keys), the
  microphone text (`InfoPlist.xcstrings`) and the sandbox entitlements (no network).
- `App/Sources/Platform.swift`: clipboard, the microphone settings URL, the hidden system bar, whether a soft keyboard
  takes room. The audio session, the swipe back, the keyboard toolbar and the haptics are iPhone only (`#if os(iOS)`).
- Strings whose iPhone wording is wrong on a Mac have a `<key>_mac` variant, which `L.s` prefers on the Mac.
- One window (`defaultSize` 440 x 860, no New Window, hidden title bar with the window buttons kept); closing it
  quits the app unless it stays in the menu bar.
- Translating in other apps (`App/Sources/Mac/`): `MacQuick` is the service provider of the two Services menu
  entries declared in `App/macOS/Info.plist` (titles in `ServicesMenu.xcstrings`), owns the menu bar item, the
  Carbon hot key (`HotKey`, no permission needed in the sandbox) and the quick translate panel (`QuickPanel`, a
  non-activating floating NSPanel with `QuickTranslateView`). All of them use `AppSetup.model`, the one
  TranslateModel of the app, through `TranslateModel.translateText`, which stops a running translation and waits for
  the model. Translate and Replace must answer synchronously: it calls the `Translator` from a detached task and
  waits on a semaphore (the engine queue never needs the main thread), and falls back to the panel while the model
  is not ready or busy. The shortcut takes text copied in the last 30 seconds (`ClipboardWatch` polls the change
  count only). `MacPrefs` keeps the menu bar setting and the shortcut in UserDefaults; `MacSettingsView` is the
  Settings scene. `MacWindowBridge` hands the main window and the SwiftUI open-window and open-settings actions to
  `MacQuick`, which starts in `applicationDidFinishLaunching` so that a service request at launch finds it.
- `AppleHostedModel.usable`: only a process signed by a team may use Background Assets (it stops any other with a
  fatal error), so a Mac build that is not signed or signed to run locally gets no hosted model.
- CI runs no UI tests on the Mac; `scripts/mac-smoke.sh` drives the debug hooks with the real models instead,
  including both Services menu entries (`VNMT_QUICK_TEXT`).

## Strings, fonts, icons

- `App/Resources/Localizable.xcstrings` holds every UI string under the keys of the Android app's `strings.xml`
  (English, Simplified and Traditional Chinese). The views look them up with `L.s(key)`; formats are filled by
  `Template.fill`, plurals by the catalog.
- Titles use `song_serif.otf`, a subset of Noto Serif CJK SC with only the characters of the strings; never use it
  for user text, translations or language names. `tools/brand/make_brand.py` makes it, the logo (`Mark.svg`) and
  the app icons, with the logo geometry of the Android app.

## Speech input

```
VoxHoldButton (finger down/up) -> RootView (permission, alerts) -> TranslateModel.startSpeech/stopSpeech
SpeechInput, one hold on SpeechInput.queue:  AudioSource (MicSource: AVAudioEngine -> 16 kHz mono; WavSource)
  -> SpeechSession (segments at endpoints, 1.5 s tail of silence, zh joined without spaces)
  -> SpeechRecognizer (SherpaRecognizer -> C API of VoxNexusSherpaMnn.xcframework, module CSherpaMnn)
  -> outcome: text (set as input, then the normal translation), too short, no speech, failure
```

- Press and hold to speak, release to translate; the source language decides the model (`SpeechLanguages`: zh-Hans
  -> the Chinese model, en -> the English model). Other source languages get an alert about the VoxHub SDK instead
  of a recording. There is no language identification. The logic is the Android app's, line for line.
- `SpeechInput.start` opens the audio source at the press and only then loads the recognizer, so the first words are
  buffered while a model loads; after the release it reads what was captured up to the release, pads 1.5 s of
  silence and finishes the stream. A hold under 0.5 s is a tap; 60 s end a hold.
- `MicSource` converts the input tap's buffers with one stateful `AVAudioConverter` and keeps them until the speech
  queue reads them; the audio session is active only during a hold.
- Speech models (`AsrModelStore`): Documents/asr in debug builds, an imported folder (the Files app unzips the model
  zip; only the six expected files are copied, and the runtime must load the model before it replaces the old one),
  `asr/` in the app bundle, or `asr/<language>/` of the asset pack `asr` (`AppleHostedModel.speech`,
  `scripts/make-asr-asset-pack.sh`), a pack of its own: an update of one pack does not download the other's files,
  and a pack new to an installed app is downloaded like a first one, while iOS updates a pack that is already on the
  device only in the background, not at once (`ensureLocalAvailability(of:)` returns as soon as any version is
  there). The pack can arrive after the app started, so `SpeechModels` looks again when the translation model is
  ready and when a press finds no model. When the pack is not on the device (an update from a build without it, a
  download that failed), `SpeechModels.fetchFromPack` downloads it (`HostedModel.ensureLocal`) once the translation
  model came from its pack, and again on a press after a failed download; the progress shows in the status line,
  under the speak button and in About. All asset packs of the app share one namespace, hence `models/` and `asr/`.
  `AsrModelStore.resolveHosted` looks through the pack off the main thread, as `ModelStore.hostedModel` is called
  (Background Assets asks that of `url(for:)`), at launch, once the pack is local and when a press finds no model;
  `find` itself never calls Background Assets. Each file is resolved with `url(for:)`, as the translation model's
  are; files that do not share a folder get links in `asr/.hosted/<language>/` (the runtime takes one folder), and
  files that cannot be read by path are copied through the pack's descriptors (`HostedModel.copy`) into
  `asr/.pack/<language>/`, again only when their sizes change. `assetPack(withID:)` may answer from a cached list of
  the app's packs that predates a new pack; on an error `AppleHostedModel` calls `checkForUpdates()` and asks again.
  `SpeechModels.problem` keeps the error or what the lookup found missing for About and the speak button's dialogs:
  a tester sees it without the system log.
  `AppleHostedModel.ensureLocal` returns a version only when it downloaded the pack: `assetPack(withID:)` gives the
  newest on the server, which the pack on the device may predate.
- `scripts/fetch-sherpa-mnn.sh` downloads the prebuilt XCFramework (SHA-256 pinned), keeps only the C header and adds
  a module map in `Headers/CSherpaMnn/`; the static library needs nothing but libc++. `host` fetches the Linux
  libraries, with which the Swift package builds `VoxNexusASREngine` and runs `AsrEngineTests` on real models.

## Tests

- `Core/Tests/VoxNexusMTCoreTests`: the Android app's JVM tests (Translator, Segmenter, LanguagePair, Stats,
  Languages, test cases) plus the model store, the repository and the view model with a fake engine.
- `Core/Tests/VoxNexusMTEngineTests`: the real engine and model (`VOXNEXUS_MT_MODEL`), with `tools/cases.tsv`.
- `UITests`: the screens on the simulator against the fake engine of debug builds (`VNMT_UI_TEST`; the `download`
  mode has a fake asset pack), with screenshots; accessibility identifiers are the Android app's `vnmt.*` test tags.
  The real asset pack download can only be tested with TestFlight (or a local mock server).
