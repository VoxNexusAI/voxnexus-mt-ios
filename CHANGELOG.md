# Changelog

## Unreleased

First version of the iOS app, with the features of VoxNexus MT for Android 0.1.0.

- Offline text translation between the languages of the loaded voxnexus-mt model (33 for the current model), with
  streaming output, Stop, copy and paste, and the engine's timings under every result.
- Long inputs: every line is translated on its own; a line the model cannot read at once is split into sentences.
- Model sources: an Apple-hosted asset pack that iOS downloads with the app (TestFlight and App Store builds),
  bundled in the app at build time, or imported from Files; the asset pack and a bundled model carry the model's
  LICENSE, NOTICE and GEMMA_TERMS.
- TestFlight: workflows that upload the asset pack and the app (bundle identifier `ai.voxnexus.mt`).
- Bright Song-dynasty styling, light by default with a dark theme one tap away; English, Simplified Chinese and
  Traditional Chinese user interface, also selectable per app in Settings.
- About page with engine, model and CPU details, the privacy statement, the model terms (VoxNexus MT Community
  License 1.0, Gemma Terms of Use) and the open-source licenses.
- iPhone with iOS 26 or later; the engine runs on the CPU (armv8.2-a with dotprod and fp16).
