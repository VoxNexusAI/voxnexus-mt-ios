# Privacy

VoxNexus MT for iOS translates on the phone, and its Mac app on the Mac. This statement covers the apps built from
this repository; for the Mac app read "Mac" for "phone" and "macOS" for "iOS". The short version, also shown in the
app under About > Privacy:

> Everything stays on this phone. The app never connects to the network and collects no data. It uses the
> microphone only while you hold the speak button: the audio is recognized on the phone and never stored. Your texts
> and translations are not written to storage. Your settings and imported models are kept in the app's private
> storage, are not backed up, and are deleted when you delete the app.

## No network, no data collection

- The app contains no networking code and opens no network connections. The Mac app runs in the App Sandbox
  without the network entitlement, so macOS does not let it open any. The links in the app, to the models'
  download pages and to license texts, open in Safari, and so does the VoxHub SDK button
  (www.voxnexus.ai/app/voxedge, where you apply for the SDK).
- TestFlight and App Store builds get the models as Apple-hosted asset packs (one for the translation model, one
  for the speech models): iOS downloads them from Apple's servers when it installs the app and keeps them up to
  date, as it does with the app itself (Apple's privacy policy applies to those downloads). The app only asks the
  system whether the models are there, has it download a pack that is missing, and reads them.
- There are no accounts, ads, analytics, crash reporting or other third-party services in the app. Besides Apple's
  system frameworks the only code is the voxnexus-mt.cpp engine and the VoxNexus-sherpa-mnn speech recognition
  runtime; the list is in [NOTICE](NOTICE) and under About > Open-source licenses.
- Translation and speech recognition run entirely on the phone's CPU with the models stored on the phone.
- The privacy manifest (`App/PrivacyInfo.xcprivacy`) declares no tracking and no collected data; it lists the two
  system APIs the app uses with their reasons: free disk space (to check room for an imported model) and file
  metadata (the size of the model files).

## What stays on the phone

| Data | Where | How long |
| --- | --- | --- |
| The text you type and its translation | Memory of the app | Until you clear it or the app is closed |
| Last language pair and the theme | A settings file in the app's private storage, excluded from backups | Until you change them or delete the app |
| Mac only: the menu bar item on or off, the quick translate shortcut | The app's preferences in its container | Until you change them or delete the container |
| The model (imported) | The app's private storage, excluded from backups, plus the original file name and size | Until you import another model or delete the app |
| The model (bundled) | Inside the app | As long as the app is installed |
| The model (asset pack) | Storage that iOS manages for the app | As long as the app is installed |
| Audio while you hold the speak button | Memory of the app, in small pieces that go straight to the speech recognizer | Recognized and dropped while you speak; nothing is kept after the release |
| Speech models (imported) | The app's private storage, excluded from backups: the model files with their LICENSE and NOTICE, plus the folder name and size | Until you import another speech model of the language or delete the app |
| Speech models (asset pack) | Storage that iOS manages for the app, next to the translation model | As long as the app is installed |

- Texts, audio, recognized speech and translations are never written to the app's files and never to the system
  log.
- To delete everything: delete the app. On the Mac, deleting the app leaves its container: delete
  `~/Library/Containers/ai.voxnexus.mt` as well.

## Microphone

- iOS asks for the microphone permission on the first hold of the speak button. The app records only while your
  finger is on the button (iOS shows its microphone indicator meanwhile), and stops when you lift it or when the app
  leaves the foreground. A hold also ends by itself after 60 seconds.
- The audio goes in pieces of 60 ms to the speech recognizer on the phone; the recognized text is put into the text
  box, as if you had typed it.
- If you deny the permission, everything else works as before; you can allow it later in Settings.
- The microphone's usage description (shown by iOS when it asks) says the same, in English and Chinese.

## Clipboard and files

- The app reads the clipboard only when you tap Paste (the system paste button), and writes to it only when you tap
  Copy.
- On the Mac, text from other apps reaches the app only when you ask for it: the text you select and send with the
  Services menu ("Translate with VoxNexus MT", "Translate and Replace with VoxNexus MT"), or the clipboard when you
  press the quick translate shortcut, and then only text copied in the last 30 seconds (the app notices that the
  clipboard changed without reading it). Such text is handled like typed text: translated in memory, never stored
  or logged. Translate and Replace gives the translation back to the app the text came from.
- Import model opens the system file picker; the app reads only the file you pick, checks that it is a GGUF model
  and copies it into its private storage. Import speech model does the same with the folder of an unzipped
  VoxNexus ASR model and keeps only its model, LICENSE and NOTICE files.

## System log

The app writes technical messages to the system log: model loading time, the CPU backend in use, and error codes.
It does not log the text you type or the translations.

## Development builds

Debug builds, which developers make from source and which are not published, also:

- load a model from `model.gguf` in the app's Documents folder, which is shared with Finder in debug builds only,
  or on the simulator from a file named by the `VNMT_MODEL` environment variable (for the UI tests), and speech
  models from `asr/zh/` and `asr/en/` in that folder or from `VNMT_SPEECH_MODELS`;
- recognize a WAV file from that folder when started with `-vnmtSpeech` and write the recognized text and its
  translation to the system log, for automated tests;
- run a test file from that folder when started with `-vnmtCases` and write its sentences, translations and timings
  to the system log, for automated tests;
- run against a fake engine and a fake microphone when started by the UI tests.

Release builds do none of these: the code paths are compiled out.

## Changes and contact

Changes to this statement are part of the repository history. Questions go to the issue tracker; report security
problems privately as described in [SECURITY.md](SECURITY.md).
