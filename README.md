# VoxNexus MT for iOS

An offline translation app for [voxnexus-mt.cpp](https://github.com/VoxNexusAI/voxnexus-mt.cpp) on iPhone, the iOS
counterpart of [VoxNexus MT for Android](https://github.com/VoxNexusAI/voxnexus-mt-android): type or paste text,
pick two of the model's languages, and the translation streams in on the phone. The app never connects to the
network; nothing you type leaves the device. Every result shows the engine's timings (encode, first token, decode
speed).

**Model:** the app does not contain the model, [voxnexusai/VoxNexus-MT-0.6B](https://huggingface.co/voxnexusai/VoxNexus-MT-0.6B) on
Hugging Face, unless you bundle it in your own build. Download its Q4_0 file `VoxNexus-MT-0.6B-Q4_0.gguf` from
[VoxNexus-MT-0.6B-GGUF](https://huggingface.co/voxnexusai/VoxNexus-MT-0.6B-GGUF) (sign in and accept the license there first) and
import it in the app, see [Model](#model). The model has its own license, the
VoxNexus MT Community License 1.0, and is also subject to the Gemma Terms of Use.

<p>
  <img src="docs/screenshots/home-light.png" width="23%" alt="Home, light theme">
  <img src="docs/screenshots/home-dark.png" width="23%" alt="Home, dark theme">
  <img src="docs/screenshots/languages.png" width="23%" alt="Language picker">
  <img src="docs/screenshots/about.png" width="23%" alt="About page with the model loaded">
</p>

- SwiftUI, iPhone with iOS 26 or later (A13 and later).
- The engine is built from source (`scripts/build-engine.sh`) as a static library for the CPU, with the dotprod and
  fp16 instructions every iOS 26 iPhone has.
- The model is bundled in the app at build time, or imported in the app from Files.
- The look of the Android app: bright Song-dynasty styling (rice paper, malachite and azurite, a Song serif for
  titles), light by default with a dark theme one tap away; English, Simplified Chinese and Traditional Chinese user
  interface, also selectable per app in Settings.

## Status

Version 0.1.0 is a demo in development. It is built and tested in CI: the unit tests, the UI tests against a fake
engine, and a translation with the real model through the app on the iOS simulator. It has not been tested on an
iPhone yet (speed and memory there are still to be measured), and there are no signed builds or TestFlight
releases.

## Build

Requirements: a Mac with Xcode 26 (iOS 26 SDK) and CMake, and [XcodeGen](https://github.com/yonaskolb/XcodeGen) if
you change `project.yml`.

```sh
git clone --recurse-submodules https://github.com/VoxNexusAI/voxnexus-mt-ios.git
cd voxnexus-mt-ios
scripts/build-engine.sh          # Engine/build/VoxNexusMT.xcframework (iPhone and Apple-silicon simulator)
open VoxNexusMT.xcodeproj        # or: xcodebuild -scheme VoxNexusMT -destination 'platform=iOS Simulator,name=iPhone 17'
```

The engine (`Engine/voxnexus-mt.cpp`) is a git submodule; rebuild it with `scripts/build-engine.sh` after moving the
submodule. `VoxNexusMT.xcodeproj` is generated from `project.yml` by `xcodegen generate`; edit the spec, not the
project. To run on an iPhone, choose your team under Signing & Capabilities (the bundle identifier is
`ai.voxnexus.mt.demo`).

### Device requirements

- iPhone with iOS 26 or later. The simulator works on Macs with Apple silicon.
- Storage: an imported model takes 363 MB in the app's storage (plus the downloaded file until you delete it); an
  app with a bundled model is about 370 MB.
- Memory: not measured on an iPhone yet; the Android app needs about 700 MB while a model is loaded.

## Model

| repository | contents | for |
| --- | --- | --- |
| [voxnexusai/VoxNexus-MT-0.6B](https://huggingface.co/voxnexusai/VoxNexus-MT-0.6B) | the model card, the license and the BF16 weights in the Hugging Face Transformers format | the model's page; Transformers; converting to other formats |
| [voxnexusai/VoxNexus-MT-0.6B-GGUF](https://huggingface.co/voxnexusai/VoxNexus-MT-0.6B-GGUF) | `VoxNexus-MT-0.6B-Q4_0.gguf` (363 MB): the Q4_0 model as trained (quantization-aware training), for voxnexus-mt.cpp | the app: download it and import it, or bundle it |

Both repositories are gated: sign in to Hugging Face (a free account) and fill in the access form on the model page
("Agree and access"); access is granted right away. Evaluation, research and non-commercial use need no
registration; for commercial use the same form is the registration (see
[License of the model](#license-of-the-model)).

### Try the app

1. Build and run the app (see [Build](#build)). Without a model it shows an import screen.
2. Tap the Hugging Face link on that screen: it opens the model page,
   [voxnexusai/VoxNexus-MT-0.6B](https://huggingface.co/voxnexusai/VoxNexus-MT-0.6B), in Safari.
3. Follow its link to the Q4_0 version, [VoxNexus-MT-0.6B-GGUF](https://huggingface.co/voxnexusai/VoxNexus-MT-0.6B-GGUF); sign in and
   accept the license there. Under "Files and versions", download `VoxNexus-MT-0.6B-Q4_0.gguf` (363 MB). Safari
   saves it in Files, in Downloads.
4. Back in the app, tap Import model and pick the file. The app checks it and copies it into its private storage,
   so the import needs another 363 MB of free space once; after that the download can be deleted.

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
`cp model.gguf "$(xcrun simctl get_app_container booted ai.voxnexus.mt.demo data)/Documents/"`.

### License of the model

The model is released under the
[VoxNexus MT Community License 1.0](https://huggingface.co/voxnexusai/VoxNexus-MT-0.6B/blob/main/LICENSE). It
is derived from T5Gemma 2, so it is also provided under and subject to the
[Gemma Terms of Use](https://gemma.ai/resources/terms/), and its use must follow the
[Gemma Prohibited Use Policy](https://gemma.ai/resources/prohibited-use/). In short (the license text decides):

- evaluation, research and non-commercial use are free and need no registration;
- commercial use is free for organizations with an annual revenue, including affiliates, of up to USD 1,000,000
  after registration (the access form on Hugging Face, or
  [voxnexus.ai/community-license/register](https://voxnexus.ai/community-license/register)); larger organizations
  need an Enterprise License (partner@voxnexus.ai);
- products that use the model commercially show "Powered by VoxNexus";
- every copy of the model that is passed on, also inside an app, comes with the license, the Gemma Terms of Use and
  the unmodified NOTICE of the model repository.

This holds for apps built from this repository with the model as well; the app's own code is under the MIT License.

## Privacy

The app never connects to the network, collects no data and does not write your texts or translations to storage.
The details are in [PRIVACY.md](PRIVACY.md); the app shows a summary under About > Privacy.

## Limitations

- The model translates one line at a time and reads at most 512 tokens per call. Longer lines are split into
  sentences, which loses some context between them.
- Plain text only; formatting is not kept.
- iPhone only; on iPad the app runs in its iPhone layout.
- The engine runs on the CPU; the GPU (Metal) is not used yet.

## Troubleshooting

- "No model": the app was built without `VOXNEXUS_MT_MODEL`; import `VoxNexus-MT-0.6B-Q4_0.gguf` from
  [VoxNexus-MT-0.6B-GGUF](https://huggingface.co/voxnexusai/VoxNexus-MT-0.6B-GGUF) or rebuild with it.
- The download on Hugging Face fails or asks for access: sign in and accept the license on the model page; for
  `hf download`, log in with `hf auth login` (or set `HF_TOKEN`).
- "The model could not be loaded": often a download that was cut off; compare the file with `SHA256SUMS` of the model
  repository (`shasum -a 256 VoxNexus-MT-0.6B-Q4_0.gguf`) and download it again.
- "The engine does not support this model": the file is not a voxnexus-mt GGUF, or it uses Hugging Face tensor
  names; use the file from VoxNexus-MT-0.6B-GGUF.
- The build stops with "LICENSE NOTICE GEMMA_TERMS not found next to ...": download the whole model repository, see
  [Bundle the model in your own build](#bundle-the-model-in-your-own-build).
- Xcode cannot find `VoxNexusMT.xcframework`: run `scripts/build-engine.sh` first.
- "Not enough storage": free the space shown in the message; the model is copied once into the app.
- Logs: Console.app, subsystem `ai.voxnexus.mt.demo`, shows the model load (`VNMT_READY`) and errors.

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
    a `VNMT_RESULT` line per case.
- `tools/brand/make_brand.py` regenerates the title font subset, the logo and the app icon; run it after editing UI
  strings (`Localizable.xcstrings`).
- CI (`.github/workflows/ci.yml`) runs the repository checks and the core tests on Linux, and the engine build, the
  app and the UI tests on a macOS runner. The engine submodule is a public repository, so no secret is needed to
  check it out; the optional secret `HF_TOKEN` (an account that accepted the model license) adds the test with the
  real model. `.github/workflows/bench.yml`, started by hand, measures the engine with the real model on the macOS
  runner itself.

Contributions are welcome, see [CONTRIBUTING.md](CONTRIBUTING.md). Report security issues privately as described in
[SECURITY.md](SECURITY.md).

## License

The app is released under the MIT License ([LICENSE](LICENSE)). Third-party components and their licenses are listed
in [NOTICE](NOTICE) and in the app under About > Open-source licenses. No model file is part of this repository; the
model has its own license, see [License of the model](#license-of-the-model).
