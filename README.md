# VoxNexus MT for iOS

An offline translation app for [voxnexus-mt.cpp](https://github.com/VoxNexusAI/voxnexus-mt.cpp) on iPhone and on
Macs with Apple silicon, the iOS counterpart of [VoxNexus MT for Android](https://github.com/VoxNexusAI/voxnexus-mt-android): type or paste text,
or hold the speak button and say it in Chinese or English; pick two of the model's 33 languages and script variants
(it translates directly between any pair, 1,056 directions), and the translation streams in on the phone. The app
itself never connects to the network; nothing you type or say leaves the device. Every result shows the engine's
timings (encode, first token, decode speed).

**Model:** TestFlight builds get the model with the app: iOS downloads it from Apple's servers during the
installation (an Apple-hosted asset pack). A build of your own has no model unless you bundle it; otherwise download
`VoxNexus-MT-0.6B-Q4_0.gguf` from
[voxnexusai/VoxNexus-MT-0.6B-GGUF](https://huggingface.co/voxnexusai/VoxNexus-MT-0.6B-GGUF) (sign in and accept
the license on that page first) and import it in the app, see [Model](#model). The model has its own license, the
VoxNexus MT Community License 1.0, and is also subject to the Gemma Terms of Use.

**Speech input** uses the open-source VoxNexus ASR models, one for Mandarin Chinese and one for English; TestFlight
builds get them with the app, other builds import them, see [Speech input](#speech-input). For speech in other
languages there is the VoxHub SDK (apply at www.voxnexus.ai/app/voxedge).

<p>
  <img src="docs/screenshots/home-light.png" width="23%" alt="Home, light theme">
  <img src="docs/screenshots/home-dark.png" width="23%" alt="Home, dark theme">
  <img src="docs/screenshots/languages.png" width="23%" alt="Language picker">
  <img src="docs/screenshots/about.png" width="23%" alt="About page with the model loaded">
</p>

- SwiftUI, iPhone with iOS 26 or later (A13 and later); the same sources also make a Mac app for Macs with Apple
  silicon and macOS 26, see [Mac app](#mac-app).
- The engine is built from source (`scripts/build-engine.sh`) as a static library for the CPU, with the dotprod and
  fp16 instructions every iOS 26 iPhone has.
- The model comes with the app as an Apple-hosted asset pack (TestFlight and App Store builds), is bundled in the
  app at build time, or is imported in the app from Files.
- Speech input in Chinese (Simplified) and English: press and hold to speak, release to translate. Speech is
  recognized on the phone by [VoxNexus-sherpa-mnn](https://github.com/VoxNexusAI/VoxNexus-sherpa-mnn), linked from
  its prebuilt XCFramework, pinned by SHA-256 (`scripts/fetch-sherpa-mnn.sh`).
- The look of the Android app: bright Song-dynasty styling (rice paper, malachite and azurite, a Song serif for
  titles), light by default with a dark theme one tap away; English, Simplified Chinese and Traditional Chinese user
  interface, also selectable per app in Settings.

## Install

Join the public TestFlight beta: <https://testflight.apple.com/join/BsZcxJcn>. Open the link on an iPhone with iOS 26
or later or on a Mac with Apple silicon and macOS 26 or later, with Apple's TestFlight app installed. The translation
model and the speech models come with the app. The [releases](https://github.com/VoxNexusAI/voxnexus-mt-ios/releases)
on GitHub hold the release notes and the sources only: an iPhone cannot install an app from there. To build the app
yourself see [Build](#build); such a build imports the models, see [Model](#model).

## Status

Version 0.1.0 is the first release of a demo, for the iPhone and the Mac. It is built and tested in CI: the unit
tests, the UI tests against a fake engine, and a translation with the real model through the app on the iOS
simulator; the Mac app translates the test sentences and a Chinese recording with the real models. Speed and memory
on an iPhone are still to be measured. The app is not on the App Store.

## Build

Requirements: a Mac with Xcode 26 (iOS 26 SDK) and CMake, and [XcodeGen](https://github.com/yonaskolb/XcodeGen) if
you change `project.yml`.

```sh
git clone --recurse-submodules https://github.com/VoxNexusAI/voxnexus-mt-ios.git
cd voxnexus-mt-ios
scripts/build-engine.sh          # Engine/build/VoxNexusMT.xcframework (iPhone, Apple-silicon simulator, Mac)
scripts/fetch-sherpa-mnn.sh      # Engine/build/VoxNexusSherpaMnn.xcframework, the speech recognition runtime
open VoxNexusMT.xcodeproj        # or: xcodebuild -scheme VoxNexusMT -destination 'platform=iOS Simulator,name=iPhone 17'
xcodebuild -scheme VoxNexusMTMac -destination 'platform=macOS'   # the Mac app
```

The engine (`Engine/voxnexus-mt.cpp`) is a git submodule; rebuild it with `scripts/build-engine.sh` after moving the
submodule. `VoxNexusMT.xcodeproj` is generated from `project.yml` by `xcodegen generate`; edit the spec, not the
project. To run on an iPhone, choose your team under Signing & Capabilities for the targets VoxNexusMT and
VoxNexusMTDownloader. Their bundle identifiers are `ai.voxnexus.mt` and `ai.voxnexus.mt.downloader`, and they share
the app group `group.ai.voxnexus.mt`; a fork needs identifiers of its own (`project.yml`, `App/Info.plist`,
`App/macOS/Info.plist`). The Mac app's targets, VoxNexusMTMac and VoxNexusMTDownloaderMac, use the same identifiers.

### Device requirements

- iPhone with iOS 26 or later. The simulator works on Macs with Apple silicon.
- Storage: the model takes 346 MiB, whether it comes as the asset pack, bundled (the app is then about 355 MiB) or
  imported (copied into the app's storage; the downloaded file can be deleted afterwards). The speech models take
  another 32.5 MiB (Chinese) and 26.9 MiB (English).
- Memory: not measured on an iPhone yet; the Android app needs about 700 MiB while a model is loaded.

## Model

| repository | contents | for |
| --- | --- | --- |
| [voxnexusai/VoxNexus-MT-0.6B-GGUF](https://huggingface.co/voxnexusai/VoxNexus-MT-0.6B-GGUF) | `VoxNexus-MT-0.6B-Q4_0.gguf` (346 MiB): the Q4_0 model as trained (quantization-aware training), for voxnexus-mt.cpp | the app: the asset pack, or download it and import it, or bundle it |
| [voxnexusai/VoxNexus-MT-0.6B](https://huggingface.co/voxnexusai/VoxNexus-MT-0.6B) | BF16 weights in the Hugging Face Transformers format | Transformers; converting to other formats |

Both repositories are gated: sign in to Hugging Face (a free account) and fill in the access form on the model page
("Agree and access"); access is granted right away. Evaluation, research and non-commercial use need no
registration; for commercial use the same form is the registration (see
[License of the model](#license-of-the-model)).

### Try the app

1. Build and run the app (see [Build](#build)). Without a model it shows an import screen.
2. Tap the Hugging Face link on that screen, or open
   [VoxNexus-MT-0.6B-GGUF](https://huggingface.co/voxnexusai/VoxNexus-MT-0.6B-GGUF) in Safari. Sign in and accept
   the license.
3. Under "Files and versions", download `VoxNexus-MT-0.6B-Q4_0.gguf` (346 MiB; the file list shows it as 363 MB).
   Safari saves it in Files, in Downloads.
4. Back in the app, tap Import model and pick the file. The app checks it and copies it into its private storage,
   so the import needs another 346 MiB of free space once; after that the download can be deleted.

Downloading on a Mac works as well: AirDrop the file to the iPhone or copy it with Finder, then import it as in
step 4. To switch models later use About > Import another model. The app itself never downloads anything.

### Bundle the model in your own build

```sh
pip install -U huggingface_hub
hf auth login                  # a read token of the account that accepted the license
hf download voxnexusai/VoxNexus-MT-0.6B-GGUF --local-dir VoxNexus-MT-0.6B-GGUF
(cd VoxNexus-MT-0.6B-GGUF && shasum -a 256 -c SHA256SUMS)   # VoxNexus-MT-0.6B-Q4_0.gguf: OK
echo "VOXNEXUS_MT_MODEL = $PWD/VoxNexus-MT-0.6B-GGUF/VoxNexus-MT-0.6B-Q4_0.gguf" > Local.xcconfig
```

Then build as usual. Download the whole repository, not only the GGUF: the build (`scripts/bundle-model.sh`) copies
its `LICENSE`, `NOTICE` and `GEMMA_TERMS` into the app next to the model (`models/`, shown under About > Open-source
licenses), because the license requires them with every copy of the model that is passed on, and it stops when
they are missing. `Local.xcconfig` is not committed; `VOXNEXUS_MT_MODEL` can also be set in the environment of
`xcodebuild`.

Debug builds also load `model.gguf` from the app's Documents folder, which you can fill with Finder (the app's files
on the connected iPhone) or, on the simulator, with
`cp model.gguf "$(xcrun simctl get_app_container booted ai.voxnexus.mt data)/Documents/"`.

### TestFlight and App Store builds: the asset packs

These builds do not contain the models. They are two Apple-hosted asset packs (Background Assets) with the essential
download policy: iOS downloads them from Apple's servers together with the app, so the models are there when the app
first opens, and updates each in the background when a new version of it is uploaded.

- `model` (`assets/Manifest.json`): what `scripts/bundle-model.sh` puts into the app bundle, the GGUF, `model.json`
  and the model's `LICENSE`, `NOTICE` and `GEMMA_TERMS` (`models/`).
- `asr` (`assets/Manifest-asr.json`): the Chinese and English speech models, each with the `LICENSE` and `NOTICE` of
  its zip (`asr/<language>/`).

Two packs, so that a new speech model does not download the translation model again, and the other way round. If a
download has not finished or failed, the app shows its progress or an error (Retry for the translation model, the
speak button again for the speech models); importing a model works as in any build.

```sh
scripts/make-asset-pack.sh VoxNexus-MT-0.6B-GGUF/VoxNexus-MT-0.6B-Q4_0.gguf   # build/asset-pack/model.aar
scripts/make-asr-asset-pack.sh <folder with zh/ and en/>                     # build/asset-pack/asr.aar
ASC_KEY_ID=... ASC_ISSUER_ID=... ASC_KEY_FILE=AuthKey.p8 python tools/asc/asc.py upload-asset-pack \
    build/asset-pack/model.aar                                                 # next version of the pack
ASC_KEY_ID=... ASC_ISSUER_ID=... ASC_KEY_FILE=AuthKey.p8 python tools/asc/asc.py upload-asset-pack \
    build/asset-pack/asr.aar --pack asr
ASC_KEY_ID=... ASC_ISSUER_ID=... ASC_KEY_FILE=AuthKey.p8 python tools/asc/asc.py check
```

The packaging tool comes with Xcode 26 (`xcrun ba-package`); Apple also offers it for Linux. The upload needs an App
Store Connect team API key (`pip install -r tools/asc/requirements.txt`); `check` shows when the version is ready for
internal testing. The workflows `.github/workflows/asset-pack.yml` and `.github/workflows/testflight.yml`, started by
hand, do the same and upload the app; asset pack versions go to App Review before external testing and the App
Store. Downloads of Apple-hosted asset packs work only in TestFlight and App Store builds, or from a local mock
server (`xcrun ba-serve`, see Apple's "Testing asset packs locally").

### License of the model

The model is released under the
[VoxNexus MT Community License 1.0](https://huggingface.co/voxnexusai/VoxNexus-MT-0.6B-GGUF/blob/main/LICENSE). It
is derived from T5Gemma 2, so it is also provided under and subject to the
[Gemma Terms of Use](https://gemma.ai/resources/terms/), and its use must follow the
[Gemma Prohibited Use Policy](https://gemma.ai/resources/prohibited-use/). In short (the license text decides):

- evaluation, research and non-commercial use are free and need no registration;
- commercial use is free for organizations with an annual revenue, including affiliates, of up to USD 1,000,000
  after registration (the access form on Hugging Face, or
  [voxnexus.ai/community-license/register](https://voxnexus.ai/community-license/register)); larger organizations
  need an Enterprise License (partner@voxnexus.ai);
- products that use the model commercially show "Powered by VoxNexus";
- every copy of the model that is passed on, also inside an app or an asset pack, comes with the license, the Gemma
  Terms of Use and the unmodified NOTICE of the model repository.

This holds for apps built from this repository with the model as well; the app's own code is under the MIT License.

## Speech input

Press and hold the speak button at the bottom of the home screen and speak; release it, and the recognized text goes
into the text box and is translated. While you hold, the text appears as it is recognized, and pauses split a long
hold into sentences. A press shorter than half a second does nothing; a hold ends by itself after 60 seconds.

- Languages: speech input works when the source language is Chinese (Simplified) or English. The Chinese model
  recognizes Mandarin, also mixed with English words, and writes simplified characters, so speech input is not
  offered for Chinese (Traditional). There is no language identification: the app recognizes the source language
  you picked.
- Other languages: the button says that the open-source models cover Chinese and English. Speech input in other
  languages is available with the VoxHub SDK; the dialog opens its application page, www.voxnexus.ai/app/voxedge,
  in Safari.
- iOS asks for the microphone on the first hold. The audio is recognized on the phone and never stored.

| repository | file | size |
| --- | --- | --- |
| [voxnexusai/VoxNexus-ASR-zh-28M-v1](https://huggingface.co/voxnexusai/VoxNexus-ASR-zh-28M-v1) | `VoxNexus-ASR-zh-mnn.zip` | 29.5 MiB (32.5 MiB unpacked) |
| [voxnexusai/VoxNexus-ASR-en-24M-v1](https://huggingface.co/voxnexusai/VoxNexus-ASR-en-24M-v1) | `VoxNexus-ASR-en-mnn.zip` | 24.5 MiB (26.9 MiB unpacked) |

TestFlight and App Store builds get both models in the asset pack `asr`, which iOS downloads with the app. Should it
not be on the phone yet (an app updated from a build without it, a download that failed), the app downloads it once
the translation model is loaded and shows the progress ("Downloading speech models"). Other builds import them: sign
in to Hugging Face and accept the license on the model page, download the zip in Safari, tap it in the Files app to
unzip it, then hold the speak button and tap Import speech model (or use About > Import a speech model) and pick the
folder. The app copies the model files with the LICENSE and NOTICE of the zip into its private storage and loads the
model once to check it. Debug builds also load the files copied to `Documents/asr/zh/` or `Documents/asr/en/`
(Finder).

The speech models are released under the VoxNexus ASR Community License 1.0 (the LICENSE file of each model
repository). The LICENSE and NOTICE of the zip stay with every copy of the model, also inside the app, where About >
Open-source licenses shows them.

## Mac app

The scheme VoxNexusMTMac builds the app for Macs with Apple silicon and macOS 26 from the same sources, with the same
bundle identifier (one App Store product with the iPhone app). It looks and works like the iPhone app, in a window
of about a phone's proportions:

- Hold the speak button with the mouse or trackpad; there is no on-screen keyboard to make room for.
- The Mac asks for the microphone on the first hold; it can be allowed later in System Settings > Privacy & Security
  > Microphone (the dialog opens it).
- Speech model zips unzip with a double-click in the Finder; import the folder, as on the iPhone.
- The app runs in the App Sandbox without the network entitlement, so macOS itself keeps it off the network. It may
  read only the files you pick, and use the microphone.
- The asset pack manifests list macOS as well, so TestFlight and App Store builds for the Mac get the models like
  the iPhone app once the packs are uploaded again. A Mac build that is not signed by a team (not signed, or signed
  to run locally) does not ask for the packs, as Background Assets would stop it: import the models instead.
- What differs is in `App/macOS/` (Info.plist, the microphone text, the entitlements), `App/Sources/Platform.swift`
  and the strings with a `_mac` key, which `L.s` prefers on the Mac.
- Intel Macs are not supported: the engine and the speech runtime are built for arm64 only.

Text in other apps can be translated without switching to the window:

- **Services menu.** Select text in any app and choose Services > Translate with VoxNexus MT (in the app menu or the
  right-click menu): a small panel opens next to the pointer with the translation, to copy or open in the window.
  Services > Translate and Replace with VoxNexus MT puts the translation in place of the selected text. Both can get
  a keyboard shortcut in System Settings > Keyboard > Keyboard Shortcuts > Services.
- **Menu bar and shortcut.** The app shows an item in the menu bar and keeps running there when its window is
  closed, with the model loaded. Option-Command-T (or the item) opens the panel; text copied in the last 30 seconds
  is translated at once, otherwise you type. Return translates, Command-Return copies the translation and closes,
  Escape closes. The menu bar item and the shortcut are set in Settings (Command-comma, or About > Translate in
  other apps).
- Picking the selected text without copying it would need the Accessibility permission, which App Store apps in the
  sandbox do not get; so the shortcut takes the clipboard. Reading it may make macOS ask once whether the app may
  paste from other apps.
- The panel, the window, the Services menu and the shortcut share one model and one text: the window shows what was
  last translated from another app. Translate and Replace alone goes straight to the engine and leaves the window's
  text as it is.

`scripts/mac-smoke.sh <VoxNexusMT.app> <model.gguf> [<speech models> <zh.wav>]` runs the test sentences, a
recording and both Services menu entries through a Debug build that is not signed (as CI does) and checks the log.

## Privacy

The app itself never connects to the network, uses the microphone only while you hold the speak button, collects no
data and does not write your texts, your speech or the translations to storage; in TestFlight and App Store builds
iOS downloads the models from Apple, like the app. The details are in
[PRIVACY.md](PRIVACY.md); the app shows a summary under About > Privacy.

## Limitations

- The model translates one line at a time and reads at most 512 tokens per call. Longer lines are split into
  sentences, which loses some context between them.
- Plain text only; formatting is not kept.
- iPhone and Mac with Apple silicon; on iPad the app runs in its iPhone layout, on Intel Macs not at all.
- The engine runs on the CPU; the GPU (Metal) is not used yet.
- Speech input covers Chinese (Simplified) and English, without language identification; the text is translated
  after the release, not while you speak.

## Troubleshooting

- "No model": the app was built without `VOXNEXUS_MT_MODEL`; import `VoxNexus-MT-0.6B-Q4_0.gguf` from
  [VoxNexus-MT-0.6B-GGUF](https://huggingface.co/voxnexusai/VoxNexus-MT-0.6B-GGUF) or rebuild with it.
- "The model could not be downloaded": the asset pack did not download (no network, or a build that is not from
  TestFlight or the App Store); tap Retry when online, or import the model.
- "Speech models not downloaded": the asset pack with the speech models did not download (no network); press the
  speak button again when online. About > Speech input shows the error iOS gave, or the files the pack lacks, below
  the models; include it when you report the problem.
- The download on Hugging Face fails or asks for access: sign in and accept the license on the model page; for
  `hf download`, log in with `hf auth login` (or set `HF_TOKEN`).
- "The model could not be loaded": often a download that was cut off; compare the file with `SHA256SUMS` of the model
  repository (`shasum -a 256 VoxNexus-MT-0.6B-Q4_0.gguf`) and download it again.
- "The engine does not support this model": the file is not a voxnexus-mt GGUF, or it uses Hugging Face tensor
  names; use the file from VoxNexus-MT-0.6B-GGUF.
- The build stops with "LICENSE NOTICE GEMMA_TERMS not found next to ...": download the whole model repository, see
  [Bundle the model in your own build](#bundle-the-model-in-your-own-build).
- Xcode cannot find `VoxNexusMT.xcframework`: run `scripts/build-engine.sh` first; for
  `VoxNexusSherpaMnn.xcframework` or the module `CSherpaMnn`, run `scripts/fetch-sherpa-mnn.sh`.
- "No speech model yet": import the unzipped `VoxNexus-ASR-zh-mnn` or `VoxNexus-ASR-en-mnn` folder, see
  [Speech input](#speech-input). "Unzip the model first": pick the folder the Files app made, not the zip.
- "Microphone access is off": allow the microphone under Settings > Apps > VoxNexus MT (the dialog opens it).
- "No clear speech detected": keep the button pressed while you speak.
- "Not enough storage": free the space shown in the message; the model is copied once into the app.
- Logs: Console.app, subsystem `ai.voxnexus.mt`, shows the model load (`VNMT_READY`) and errors.

## Development

- [docs/architecture.md](docs/architecture.md): how the app, the Swift package and the engine fit together.
- Tests:
  - `swift test --package-path Core` runs the translation logic, the model store and the view model with a fake
    engine, on macOS or Linux.
  - With the real engine and model on the development machine (macOS or Linux):
    `scripts/build-engine-host.sh`, then
    `VOXNEXUS_MT_LIB=$PWD/Engine/build/host/bin VOXNEXUS_MT_MODEL=<model.gguf> swift test --package-path Core`; it
    translates the sentences of `tools/cases.tsv` (the same as the Android app's) and can write the results to
    `VOXNEXUS_MT_RESULTS=<file.jsonl>`.
  - `xcodebuild test -scheme VoxNexusMT -destination 'platform=iOS Simulator,name=iPhone 17'` runs the UI tests
    against a fake engine and attaches screenshots; with `TEST_RUNNER_VNMT_MODEL=<model.gguf>` one of them also
    translates with the real model.
  - Debug builds started with `-vnmtCases cases.tsv` run the cases of `Documents/cases.tsv` through the UI and log
    a `VNMT_RESULT` line per case; `-vnmtSpeech hello.wav -vnmtPair zh-Hans:en` recognizes `Documents/hello.wav`
    (16 kHz, mono, 16-bit) as a hold would and translates it (`VNMT_SPEECH`, `VNMT_RESULT`).
  - The speech path with the real runtime and models on Linux: `scripts/fetch-sherpa-mnn.sh host`, then
    `SHERPA_MNN_DIR=$PWD/Engine/build/sherpa-host VNMT_ASR_MODELS=<folder with zh/ and en/> VNMT_ASR_WAVS=<folder>
    swift test --package-path Core --filter AsrEngineTests` (WAV files named `zh-*.wav` and `en-*.wav`). The UI test
    `testRecognizesWithTheRealSpeechModel` does the same on the simulator with `TEST_RUNNER_VNMT_SPEECH_MODELS` and
    `TEST_RUNNER_VNMT_SPEECH_WAV`.
- `tools/brand/make_brand.py` regenerates the title font subset, the logo and the app icon; run it after editing UI
  strings (`Localizable.xcstrings`).
- CI (`.github/workflows/ci.yml`) runs the repository checks and the core tests on Linux, the engine build, the
  app and the UI tests on a macOS runner, and then, on the same runner, the Mac app with `scripts/mac-smoke.sh`. The engine submodule is a public repository, so no secret is needed to
  check it out; the optional secret `HF_TOKEN` (an account that accepted the model licenses) adds the tests with the
  real models (the speech test needs read access to the two ASR repositories). Started by hand: `bench.yml` measures the engine with the real model on the macOS runner itself;
  `asset-pack.yml` uploads an asset pack (`model` or `asr`) and `testflight.yml` the app to App Store Connect (secrets
  `ASC_KEY_ID`, `ASC_ISSUER_ID`, `ASC_KEY_P8`, `APPLE_TEAM_ID`).

Contributions are welcome, see [CONTRIBUTING.md](CONTRIBUTING.md). Report security issues privately as described in
[SECURITY.md](SECURITY.md).

## License

The app is released under the MIT License ([LICENSE](LICENSE)). Third-party components and their licenses are listed
in [NOTICE](NOTICE) and in the app under About > Open-source licenses. No model file is part of this repository; the
model has its own license, see [License of the model](#license-of-the-model).
