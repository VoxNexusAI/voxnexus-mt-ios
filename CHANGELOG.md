# Changelog

## Unreleased

- Engine: voxnexus-mt.cpp 0.1.3 (was commit fce178f, after 0.1.0). The iPhone and Mac builds have DotProd and no
  i8mm, so the decoder steps of the Q4_0 model now use the DotProd kernel that takes 4 blocks per pass; its results
  are the same bit for bit. After the padded copy of the output embedding is made, its mapped pages are released,
  which lowers the memory the app needs once the model is loaded. The repetition penalty is off by default (1.0
  instead of 1.05), as in the published quality scores, so a few translations change.

## 0.1.0 - 2026-12-09

- Mac: translate text in other apps. Services > Translate with VoxNexus MT shows the translation of the selected
  text in a small floating panel; Translate and Replace with VoxNexus MT puts it in place of the selection. The app
  has a menu bar item and stays there when its window is closed; Option-Command-T opens the panel and translates
  text copied in the last 30 seconds. A Settings window turns the menu bar item off and changes the shortcut. No
  permission is needed; the shortcut reads the clipboard, which macOS may ask about once.
- A Mac app from the same sources, for Macs with Apple silicon and macOS 26 (scheme VoxNexusMTMac): the same
  screens, translation and speech input, the bundle ID of the iPhone app, the App Sandbox without network access.
  The engine and speech runtime XCFrameworks get a Mac slice; CI builds the Mac app and runs the test sentences and
  a Chinese recording through it with the real models (`scripts/mac-smoke.sh`). The asset pack manifests list
  macOS; the packs still have to be uploaded again for TestFlight builds of the Mac app.
- Speech input in Chinese (Simplified) and English, as in the Android app: press and hold the speak button, speak,
  release, and the recognized text is translated. The text shows up while you speak; pauses split a long hold into
  sentences; a press under half a second does nothing and a hold ends after 60 seconds. Speech is recognized on the
  phone with the open-source VoxNexus ASR models and the prebuilt VoxNexus-sherpa-mnn XCFramework v0.1.1
  (`scripts/fetch-sherpa-mnn.sh`, pinned by SHA-256). There is no language identification.
- For other source languages, Traditional Chinese included, the speak button explains that speech input in those
  languages comes with the VoxHub SDK and opens its application page (www.voxnexus.ai/app/voxedge) in Safari.
- Speech models come in an Apple-hosted asset pack of their own, `asr` (`scripts/make-asr-asset-pack.sh`,
  `asset-pack.yml` with `pack: asr`), which iOS downloads with the app like the translation model's pack `model`;
  or they are imported as the folder the Files app unzips; debug builds also read `Documents/asr/`. Their LICENSE and
  NOTICE are shown under Open-source licenses. When the pack is not on the phone yet, the app downloads it, with its
  progress on the home screen and in About; models that arrive after the app started count without a restart.
- About shows the version of an asset pack only when the app downloaded it: the version the system reports is the
  newest on the server, which the pack on the phone may predate.
- When iOS does not know the speech pack yet (its cached list of the app's asset packs predates it), the app asks
  the server and downloads it. The speech files of the pack are looked up one by one off the main thread, linked
  into one folder if iOS keeps them apart, and copied out of the pack if they cannot be read where they are. When
  the speech models are still missing, About and the speak button's dialog show why: the error iOS gave, or what
  the lookup found missing.
- iOS asks for the microphone on the first hold (localized usage description). PRIVACY.md and About > Privacy say
  how the audio is handled.
- Home screen: the speak button takes the bottom of the screen, the Translate button moves into the text card, and
  the language picker marks the languages with speech input.

First version of the iOS app, with the features of VoxNexus MT for Android 0.1.0.

- Offline text translation between the languages of the loaded voxnexus-mt model (33 for the current model), with
  streaming output, Stop, copy and paste, and the engine's timings under every result.
- Long inputs: every line is translated on its own; a line the model cannot read at once is split into sentences.
- Model sources: an Apple-hosted asset pack that iOS downloads with the app (TestFlight and App Store builds),
  bundled in the app at build time, or imported from Files; the asset pack and a bundled model carry the model's
  LICENSE, NOTICE and GEMMA_TERMS.
- TestFlight: workflows that upload the asset packs and the app (bundle identifier `ai.voxnexus.mt`).
- Bright Song-dynasty styling, light by default with a dark theme one tap away; English, Simplified Chinese and
  Traditional Chinese user interface, also selectable per app in Settings.
- About page with engine, model and CPU details, the privacy statement, the model terms (VoxNexus MT Community
  License 1.0, Gemma Terms of Use) and the open-source licenses.
- iPhone with iOS 26 or later; the engine runs on the CPU (armv8.2-a with dotprod and fp16).
