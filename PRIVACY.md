# Privacy

VoxNexus MT for iOS translates on the phone. This statement covers the apps built from this repository. The short
version, also shown in the app under About > Privacy:

> Everything stays on this phone. The app never connects to the network, collects no data and does not write your
> texts or translations to storage. Your settings and an imported model are kept in the app's private storage, are
> not backed up, and are deleted when you delete the app.

## No network, no data collection

- The app contains no networking code and opens no network connections. The links in the app, to the model's
  download page and to license texts, open in Safari.
- TestFlight and App Store builds get the model as an Apple-hosted asset pack: iOS downloads it from Apple's servers
  when it installs the app and keeps it up to date, as it does with the app itself (Apple's privacy policy applies
  to those downloads). The app only asks the system whether the model is there and reads it.
- There are no accounts, ads, analytics, crash reporting or other third-party services in the app. Besides Apple's
  system frameworks the only code is the voxnexus-mt.cpp engine; the list is in [NOTICE](NOTICE) and under
  About > Open-source licenses.
- Translation runs entirely on the phone's CPU with the model stored on the phone.
- The privacy manifest (`App/PrivacyInfo.xcprivacy`) declares no tracking and no collected data; it lists the two
  system APIs the app uses with their reasons: free disk space (to check room for an imported model) and file
  metadata (the size of the model files).

## What stays on the phone

| Data | Where | How long |
| --- | --- | --- |
| The text you type and its translation | Memory of the app | Until you clear it or the app is closed |
| Last language pair and the theme | A settings file in the app's private storage, excluded from backups | Until you change them or delete the app |
| The model (imported) | The app's private storage, excluded from backups, plus the original file name and size | Until you import another model or delete the app |
| The model (bundled) | Inside the app | As long as the app is installed |
| The model (asset pack) | Storage that iOS manages for the app | As long as the app is installed |

- Texts and translations are never written to the app's files and never to the system log.
- To delete everything: delete the app.

## Clipboard and files

- The app reads the clipboard only when you tap Paste (the system paste button), and writes to it only when you tap
  Copy.
- Import model opens the system file picker; the app reads only the file you pick, checks that it is a GGUF model
  and copies it into its private storage.

## System log

The app writes technical messages to the system log: model loading time, the CPU backend in use, and error codes.
It does not log the text you type or the translations.

## Development builds

Debug builds, which developers make from source and which are not published, also:

- load a model from `model.gguf` in the app's Documents folder, which is shared with Finder in debug builds only,
  or on the simulator from a file named by the `VNMT_MODEL` environment variable (for the UI tests);
- run a test file from that folder when started with `-vnmtCases` and write its sentences, translations and timings
  to the system log, for automated tests;
- run against a fake engine when started by the UI tests.

Release builds do none of these: the code paths are compiled out.

## Changes and contact

Changes to this statement are part of the repository history. Questions go to the issue tracker; report security
problems privately as described in [SECURITY.md](SECURITY.md).
