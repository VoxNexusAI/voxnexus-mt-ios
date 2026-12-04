# Contributing

## What this repository is

VoxNexus MT for iOS is the iPhone demo app of [voxnexus-mt.cpp](https://github.com/VoxNexusAI/voxnexus-mt.cpp), the
on-device inference engine of the voxnexus-mt translation model, and the counterpart of
[VoxNexus MT for Android](https://github.com/VoxNexusAI/voxnexus-mt-android). The app is SwiftUI; everything that is
not UI lives in the Swift package in `Core/`; the engine is a git submodule in `Engine/voxnexus-mt.cpp`, built by
`scripts/build-engine.sh`. [docs/architecture.md](docs/architecture.md) explains how the pieces fit together.

## Which changes are welcome

- fixes for crashes, wrong behavior and layout problems on real iPhones
- accessibility, translations of the user interface, and support for more screen sizes
- performance and memory work in the app and in the Swift binding of the engine
- tests and documentation

Changes to the engine itself (the library, model support, conversion, speed of inference) belong in
voxnexus-mt.cpp; this repository only moves the submodule to a new engine commit. Keep the two apps alike: a change
to the look or the behavior usually belongs in the Android app as well.

For a large change or a new feature, open an issue first.

## Developer Certificate of Origin

Every commit must be signed off under the [Developer Certificate of Origin](https://developercertificate.org/)
(DCO). The sign-off certifies that you wrote the change or otherwise have the right to submit it under the license
of this repository. Add it with `git commit -s`; to add a missing sign-off to the commits of your branch:
`git rebase --signoff main`.

## AI-assisted contributions

AI-assisted contributions are allowed, with two conditions:

- Disclose in the pull request how AI was used. Trivial autocomplete needs no disclosure.
- You must understand every line you submit and be able to explain it to a reviewer without AI help. You are
  responsible for the change, however it was produced.

## Coding style

- Swift: 4 spaces, lines up to 120 characters. Keep logic that can be tested without the UI in `Core/` (see
  `TranslateModel.swift`, `Translator.swift`, `ModelStore.swift`); the app target only holds SwiftUI views.
- Python (`tools/`): must pass `flake8` with the repository's `.flake8`.
- ASCII only in code and docs (`-` not an em-dash, `->` not an arrow). Exceptions: the string catalog
  (`App/Resources/Localizable.xcstrings`) and the test sentences in `tools/cases.tsv`. Write other characters in
  Swift strings as `\u{XXXX}`.
- Colors, sizes and type come from `App/Sources/Theme/VoxTheme.swift`, with the values of the Android app; do not add
  system colors or literal sizes to screens.
- Every user-visible string goes into `Localizable.xcstrings` with English, Simplified Chinese and Traditional
  Chinese, under the same key as in the Android app's `strings.xml`.
- `VoxNexusMT.xcodeproj` is generated: edit `project.yml` and run `xcodegen generate`.

### Strings, the title font and the logo

Titles use `App/Resources/Fonts/song_serif.otf`, a subset of Noto Serif CJK that only contains the characters of the
UI strings. After adding or changing strings, regenerate it (CI fails otherwise). The same script draws the logo and
the app icons, whose two letters come from Noto Serif CJK Bold:

```sh
python3 -m venv .venv && .venv/bin/pip install -r tools/brand/requirements.txt
.venv/bin/python tools/brand/make_brand.py \
    --serif /path/to/NotoSerifCJK-Regular.ttc#2 --bold /path/to/NotoSerifCJK-Bold.ttc#2
```

On Debian and Ubuntu both fonts are in the `fonts-noto-cjk` package
(`/usr/share/fonts/opentype/noto/NotoSerifCJK-Regular.ttc` and `NotoSerifCJK-Bold.ttc`; index 2 is the SC face).

## Tests to run before a pull request

```sh
swift test --package-path Core
scripts/fetch-sherpa-mnn.sh      # once: the prebuilt speech recognition runtime
xcodebuild test -project VoxNexusMT.xcodeproj -scheme VoxNexusMT \
    -destination 'platform=iOS Simulator,name=iPhone 17'
```

For changes to the engine binding or translation, also run the engine tests with the real model
(`scripts/build-engine-host.sh`, see the README); for changes to speech input, the speech tests with the real models
(`scripts/fetch-sherpa-mnn.sh host`, `AsrEngineTests`), and hold the speak button on an iPhone. Attach screenshots of UI changes to
the pull request; the UI tests attach the main screens to their results.

A new dependency, framework, font or asset needs its license notice in `licenses/`, NOTICE and
`OpenSource.components` (`App/Sources/Screens/OtherScreens.swift`).
