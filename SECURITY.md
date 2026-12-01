# Security Policy

## Reporting a vulnerability

Please do not report security vulnerabilities in public issues, pull requests or discussions.

Report them privately through GitHub's private vulnerability reporting: open the **Security** tab of this
repository and click **Report a vulnerability**.

Please include:

- the app version or commit, and the fields of the app's About page
- the iPhone model and iOS version
- steps to reproduce, with a proof of concept (input text, a model file or a script that creates it)
- the impact you expect (crash, memory corruption, code execution, information leak, ...)

This project is maintained on a reasonable-effort basis. Please give us up to 90 days to release a fix before you
disclose the issue publicly.

## Scope

In scope is the code of this repository: the iOS app (`App/`), the Swift package (`Core/`) with the binding of the
engine, and the build. The translation engine is [voxnexus-mt.cpp](https://github.com/VoxNexusAI/voxnexus-mt.cpp);
vulnerabilities in the engine, the GGUF loader or ggml go to that repository (see its security policy).

## How the app handles untrusted input

- The app has no networking code and sends nothing anywhere. Text typed or pasted by the user is passed to the
  engine as UTF-8 and is never parsed for control tokens.
- Model files are untrusted input for the engine. Release builds only load the model bundled in the app or a file
  that the user picked in the system file picker; debug builds also load `model.gguf` from the app's Documents
  folder. Import only model files from sources you trust and check their published SHA-256.
- The debug test hook (`-vnmtCases`) and the fake engine of the UI tests do not exist in release builds; the hook
  only reads a plain file name from the app's own Documents folder.
