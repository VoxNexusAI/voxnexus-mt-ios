import SwiftUI
import VoxNexusMTCore

/// Full-screen language list for one side, with search.
struct LanguagePickerScreen: View {
    let side: LanguagePair.Side
    let languages: [String]
    let selected: String
    let other: String
    let onPick: (String) -> Void
    let onBack: () -> Void
    @Environment(\.vox) private var c
    @State private var query = ""

    var body: some View {
        let ui = L.ui
        let sorted = Languages.sorted(languages, ui: ui)
        let shown = sorted.filter { Languages.matches($0, query: query, ui: ui) }
        let field = RoundedRectangle(cornerRadius: VoxDimens.buttonRadius)
        let card = RoundedRectangle(cornerRadius: VoxDimens.cardRadius)
        VStack(spacing: 0) {
            VoxPageHeader(title: L.s(side == .source ? "pick_source" : "pick_target"), onBack: onBack)
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 17))
                    .foregroundStyle(c.muted)
                TextField(L.s("search_languages"), text: $query,
                          prompt: Text(L.s("search_languages")).foregroundStyle(c.muted))
                    .voxStyle(.body)
                    .foregroundStyle(c.ink)
                    .autocorrectionDisabled()
                    .noAutocapitalization()
                    .submitLabel(.search)
                    .accessibilityIdentifier("vnmt.search")
            }
            .padding(.horizontal, 14)
            .frame(minHeight: 48)
            .background(field.fill(c.card))
            .overlay(field.strokeBorder(c.line, lineWidth: VoxDimens.hairline))
            Spacer().frame(height: VoxDimens.gap)
            VStack(alignment: .leading, spacing: 0) {
                VoxLabel(L.plural("language_count", languages.count))
                    .padding(.leading, 12)
                    .padding(.vertical, 8)
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(shown, id: \.self) { code in
                            // speech input is a matter of the source language
                            LanguageRow(code: code, ui: ui, selected: code == selected, isOther: code == other,
                                        speech: side == .source && SpeechLanguages.model(code) != nil) {
                                onPick(code)
                            }
                        }
                    }
                }
                .scrollDismissesKeyboard(.immediately)
            }
            .padding(8)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .background(card.fill(c.card))
            .clipShape(card)
            .overlay(card.strokeBorder(c.line, lineWidth: VoxDimens.hairline))
        }
        .padding(.horizontal, VoxDimens.pageHorizontal)
        .padding(.vertical, VoxDimens.pageVertical)
        .background(c.paper.ignoresSafeArea())
        .hidesSystemBar()
    }
}

private struct LanguageRow: View {
    let code: String
    let ui: Locale
    let selected: Bool
    let isOther: Bool
    var speech = false
    let action: () -> Void
    @Environment(\.vox) private var c

    var body: some View {
        let local = Languages.localName(code, ui: ui)
        Button(action: action) {
            HStack(spacing: 8) {
                // spaced: scripts such as Burmese reach above and below the line of the system font
                VStack(alignment: .leading, spacing: 4) {
                    Text(Languages.nativeName(code))
                        .voxStyle(.language)
                        .foregroundStyle(selected ? c.primaryText : c.ink)
                    Text(isOther ? L.s("other_side", local) : local)
                        .voxStyle(.caption)
                        .foregroundStyle(c.muted)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if speech {
                    Image(systemName: "mic.fill")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(c.primaryText)
                        .padding(.horizontal, 6)
                        .accessibilityLabel(L.s("about_speech"))
                }
                if selected {
                    Image(systemName: "checkmark")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(c.primaryText)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: VoxDimens.pickerRow)
            .background(RoundedRectangle(cornerRadius: VoxDimens.buttonRadius).fill(selected ? c.soft : c.card))
            .contentShape(Rectangle())
        }
        .buttonStyle(VoxPressStyle())
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("vnmt.lang.\(code)")
    }
}

struct AboutScreen: View {
    let model: TranslateModel
    let onImport: () -> Void
    let onLicenses: () -> Void
    let onBack: () -> Void
    var onImportSpeech: () -> Void = {}
    @Environment(\.vox) private var c
    #if os(macOS)
    @Environment(\.openSettings) private var openSettings
    #endif

    var body: some View {
        VStack(spacing: 0) {
            VoxPageHeader(title: L.s("about"), onBack: onBack)
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    VoxMark(size: 48)
                        .padding(.top, 8)
                        .padding(.bottom, 16)
                    Text(L.s("about_title")).voxStyle(.title).foregroundStyle(c.ink)
                    Text(L.s("about_subtitle"))
                        .voxStyle(.subtitle)
                        .foregroundStyle(c.muted)
                        .padding(.bottom, 16)

                    VoxSection(text: L.s("about_engine"))
                    VoxCard(padding: 0) {
                        ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
                            if index > 0 { VoxDivider().padding(.horizontal, VoxDimens.cardPadding) }
                            InfoRow(key: row.0, value: row.1)
                        }
                    }

                    Spacer().frame(height: VoxDimens.gap)
                    VoxCard(padding: 0) {
                        ActionRow(text: L.s("about_import"), id: "vnmt.aboutImport", action: onImport)
                        VoxDivider().padding(.horizontal, VoxDimens.cardPadding)
                        ActionRow(text: L.s("licenses"), id: "vnmt.licenses", action: onLicenses)
                        #if os(macOS)
                        // the Services menu and the quick translate shortcut are set up in the Settings window
                        VoxDivider().padding(.horizontal, VoxDimens.cardPadding)
                        ActionRow(text: L.s("about_other_apps"), id: "vnmt.otherApps") { openSettings() }
                        #endif
                    }

                    Spacer().frame(height: VoxDimens.gap)
                    VoxSection(text: L.s("about_speech"))
                    VoxCard(padding: 0) {
                        InfoRow(key: L.s("about_speech_engine"), value: "VoxNexus-sherpa-mnn \(SherpaRecognizer.runtimeVersion)")
                        ForEach(SpeechLanguages.all, id: \.self) { language in
                            VoxDivider().padding(.horizontal, VoxDimens.cardPadding)
                            InfoRow(key: L.s("about_speech_model", Languages.localName(SpeechLanguages.code(language), ui: L.ui)),
                                    value: speechValue(language))
                        }
                        // what went wrong with the speech models' asset pack, as the system said it (a tester's report)
                        if let problem = model.speechModels?.problem {
                            VoxDivider().padding(.horizontal, VoxDimens.cardPadding)
                            Text(problem)
                                .voxStyle(.caption)
                                .foregroundStyle(c.muted)
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, VoxDimens.cardPadding)
                                .padding(.vertical, 10)
                                .accessibilityIdentifier("vnmt.speechProblem")
                        }
                        VoxDivider().padding(.horizontal, VoxDimens.cardPadding)
                        ActionRow(text: L.s(model.speechModels?.importing == true ? "status_importing_speech_plain" : "about_import_speech"),
                                  id: "vnmt.aboutImportSpeech", action: onImportSpeech)
                    }

                    Spacer().frame(height: VoxDimens.gap)
                    VoxSection(text: L.s("about_privacy"))
                    VoxCard {
                        Text(L.s("privacy_summary"))
                            .voxStyle(.body)
                            .foregroundStyle(c.ink)
                            .accessibilityIdentifier("vnmt.privacy")
                    }

                    Spacer().frame(height: VoxDimens.gap)
                    VoxSection(text: L.s("about_model_terms"))
                    VoxCard {
                        VoxLinkText(text: L.s("model_license", Links.modelLicense), link: Links.modelLicense)
                            .accessibilityIdentifier("vnmt.modelLicense")
                        Spacer().frame(height: 10)
                        // the Gemma notice is kept verbatim in English in every language
                        VoxLinkText(text: L.s("gemma_notice"), link: Links.gemmaTerms)
                        Spacer().frame(height: 10)
                        VoxLinkText(text: L.s("gemma_policy", Links.gemmaPolicy), link: Links.gemmaPolicy)
                        Spacer().frame(height: 10)
                        VoxLinkText(text: L.s("speech_model_license", Links.asrLicense), link: Links.asrLicense)
                        Spacer().frame(height: 10)
                        Text(L.s("license_code")).voxStyle(.caption).foregroundStyle(c.muted)
                    }

                    Text(L.s("about_motto"))
                        .voxStyle(.caption)
                        .foregroundStyle(c.muted)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 20)
                }
            }
            .scrollIndicators(.hidden)
        }
        .padding(.horizontal, VoxDimens.pageHorizontal)
        .padding(.vertical, VoxDimens.pageVertical)
        .background(c.paper.ignoresSafeArea())
        .hidesSystemBar()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("vnmt.aboutPage")
    }

    private func speechValue(_ language: String) -> String {
        guard let m = model.speechModels?.models[language] else {
            // TestFlight and App Store builds: the speech models' asset pack may still be on its way
            switch model.speechModels?.download {
            case let .running(progress)?: return L.s("status_downloading_speech", String(Int(progress * 100)))
            case .failed?: return L.s("asr_download_failed_title")
            case nil: return L.s("about_speech_missing")
            }
        }
        let source: String
        switch m.source {
        case .bundled: source = L.s("about_source_bundled")
        case .imported: source = L.s("about_source_imported")
        case .pushed: source = L.s("about_source_pushed_files")
        case .hosted: source = L.s("about_source_hosted")
        }
        return L.s("about_speech_value", source, L.s("unit_mb", String(Messages.mb(m.bytes))))
    }

    private var rows: [(String, String)] {
        var rows = [(L.s("about_app_version"), AppInfo.version)]
        if let i = model.engine.state.info {
            rows.append((L.s("about_engine_version"), "voxnexus-mt \(i.engineVersion)"))
            rows.append((L.s("about_model"), i.modelName))
            rows.append((L.s("about_model_size"), L.s("unit_mb", String(i.modelBytes >> 20))))
            let source: String
            switch i.modelSource {
            case .bundled: source = L.s("about_source_bundled")
            case .imported: source = L.s("about_source_imported")
            case .pushed: source = L.s("about_source_pushed")
            case .hosted: source = L.s("about_source_hosted") + (i.modelVersion.map { " v\($0)" } ?? "")
            }
            rows.append((L.s("about_model_source"), source))
            rows.append((L.s("about_cpu"), i.cpuVariant))
            rows.append((L.s("about_languages"), String(i.languages.count)))
            rows.append((L.s("about_load_time"), L.s("unit_ms", String(i.copyMs + i.initMs))))
        } else {
            rows.append((L.s("about_model"), L.s("status_no_model")))
        }
        return rows
    }
}

private struct InfoRow: View {
    let key: String
    let value: String
    @Environment(\.vox) private var c

    var body: some View {
        // key and value on one line when they fit; otherwise the value goes below the key, still at the end
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 16) {
                keyText
                Spacer(minLength: 0)
                valueText
            }
            VStack(alignment: .leading, spacing: 2) {
                keyText
                valueText.frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
        .padding(.horizontal, VoxDimens.cardPadding)
        .padding(.vertical, 10)
        .frame(minHeight: 52)
        .accessibilityElement(children: .combine)
    }

    private var keyText: some View { Text(key).voxStyle(.body).foregroundStyle(c.ink) }

    private var valueText: some View {
        Text(value).voxStyle(.body).foregroundStyle(c.muted).multilineTextAlignment(.trailing)
    }
}

private struct ActionRow: View {
    let text: String
    let id: String
    let action: () -> Void
    @Environment(\.vox) private var c

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Text(text)
                    .voxStyle(.body)
                    .foregroundStyle(c.primaryText)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.forward")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(c.muted)
            }
            .padding(.horizontal, VoxDimens.cardPadding)
            .padding(.vertical, 10)
            .frame(minHeight: 52)
            .contentShape(Rectangle())
        }
        .buttonStyle(VoxPressStyle())
        .accessibilityIdentifier(id)
    }
}

/// A component shipped in the app and the license text that comes with it.
struct OssComponent: Identifiable {
    let name: String
    let license: String
    /// path of the text in the app bundle, or for the model's terms their file name (ModelStore.termFiles)
    let path: String
    /// the text's file when it is not in the app bundle: the model's terms of a hosted model
    var url: URL?
    var id: String { name }
}

enum OpenSource {
    /// Everything in the app besides the app itself; the texts are copied in by scripts/copy-licenses.sh.
    static let components = [
        OssComponent(name: "VoxNexus MT for iOS", license: "MIT License", path: "licenses/voxnexus-mt-ios.txt"),
        OssComponent(name: "voxnexus-mt.cpp, llama.cpp and ggml", license: "MIT License",
                     path: "licenses/voxnexus-mt-cpp.txt"),
        OssComponent(
            name: "Code in ggml and llama.cpp from YaRN, ggllm.cpp, FP16, Arm Optimized Routines and OpenVINO",
            license: "MIT License, Apache License 2.0",
            path: "licenses/ggml-third-party.txt"
        ),
        OssComponent(name: "Apache License 2.0 (OpenVINO code in ggml)", license: "Apache License 2.0",
                     path: "licenses/Apache-2.0.txt"),
        OssComponent(name: "Noto Serif CJK (subset, titles)", license: "SIL Open Font License 1.1",
                     path: "licenses/NotoSerifCJK-OFL.txt"),
        OssComponent(
            name: "VoxNexus-sherpa-mnn speech recognition: MNN, sherpa-onnx and sherpa-mnn, kaldi-native-fbank, "
                + "kaldi-decoder, kaldifst, OpenFst and simple-sentencepiece",
            license: "Apache License 2.0",
            path: "licenses/sherpa-mnn.txt"
        ),
        OssComponent(name: "KissFFT (in kaldi-native-fbank)", license: "BSD 3-Clause License", path: "licenses/sherpa-mnn.txt"),
        OssComponent(name: "Eigen (in VoxNexus-sherpa-mnn)", license: "Mozilla Public License 2.0", path: "licenses/MPL-2.0.txt"),
    ]

    /// The terms that come with each speech model on the device: the LICENSE and NOTICE of its zip (VoxNexus ASR
    /// Community License 1.0), kept next to the model files.
    static func speechTerms(_ models: [String: AsrModel]) -> [OssComponent] {
        SpeechLanguages.all.compactMap { models[$0] }.flatMap { m -> [OssComponent] in
            let name = Languages.localName(SpeechLanguages.code(m.language), ui: L.ui)
            return [
                OssComponent(name: "Speech model (\(name)): license", license: "VoxNexus ASR Community License 1.0",
                             path: "LICENSE", url: m.dir.appendingPathComponent("LICENSE")),
                OssComponent(name: "Speech model (\(name)): notice", license: "NOTICE of the model repository",
                             path: "NOTICE", url: m.dir.appendingPathComponent("NOTICE")),
            ]
        }
    }

    /// The terms that come with the model (VoxNexus MT Community License 1.0, section 5.1), copied unchanged from
    /// the model repository by scripts/bundle-model.sh or scripts/make-asset-pack.sh. Shown only when present.
    static let modelTerms = [
        OssComponent(name: "Model: license", license: "VoxNexus MT Community License 1.0", path: "LICENSE"),
        OssComponent(name: "Model: notice", license: "NOTICE of the model repository", path: "NOTICE"),
        OssComponent(name: "Model: Gemma", license: "Gemma Terms of Use", path: "GEMMA_TERMS"),
    ]

    static func url(_ path: String) -> URL? {
        guard let root = Bundle.main.resourceURL else { return nil }
        let url = root.appendingPathComponent(path)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    /// `terms`: the terms of the loaded model; without a loaded model, those of a bundled one.
    static func entries(terms: [String: URL]) -> [OssComponent] {
        components + modelTerms.compactMap { comp -> OssComponent? in
            guard let file = terms[comp.path] ?? OpenSource.url("models/" + comp.path) else { return nil }
            var c = comp
            c.url = file
            return c
        }
    }
}

struct LicensesScreen: View {
    /// the terms of the loaded model (EngineInfo.modelTerms)
    let modelTerms: [String: URL]
    var speechModels: [String: AsrModel] = [:]
    let onBack: () -> Void
    @Environment(\.vox) private var c
    @State private var open: String?

    var body: some View {
        VStack(spacing: 0) {
            VoxPageHeader(title: L.s("licenses"), onBack: onBack)
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Text(L.s("licenses_intro"))
                        .voxStyle(.subtitle)
                        .foregroundStyle(c.muted)
                        .padding(.bottom, 16)
                    ForEach(OpenSource.entries(terms: modelTerms) + OpenSource.speechTerms(speechModels)) { comp in
                        VoxCard(padding: 0) {
                            Button {
                                open = open == comp.name ? nil : comp.name
                            } label: {
                                VStack(alignment: .leading, spacing: 0) {
                                    Text(comp.name).voxStyle(.body).foregroundStyle(c.ink)
                                    Text(comp.license).voxStyle(.caption).foregroundStyle(c.primaryText)
                                }
                                .frame(maxWidth: .infinity, minHeight: VoxDimens.touch, alignment: .leading)
                                .padding(.horizontal, VoxDimens.cardPadding)
                                .padding(.vertical, 14)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(VoxPressStyle())
                            .accessibilityAddTraits(open == comp.name ? .isSelected : [])
                            if open == comp.name {
                                Text(licenseText(comp))
                                    .font(.system(size: 11, design: .monospaced))
                                    .lineSpacing(3)
                                    .foregroundStyle(c.muted)
                                    .textSelection(.enabled)
                                    .padding(.horizontal, VoxDimens.cardPadding)
                                    .padding(.bottom, 16)
                            }
                        }
                        .padding(.bottom, 12)
                    }
                }
            }
            .scrollIndicators(.hidden)
        }
        .padding(.horizontal, VoxDimens.pageHorizontal)
        .padding(.vertical, VoxDimens.pageVertical)
        .background(c.paper.ignoresSafeArea())
        .hidesSystemBar()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("vnmt.licensesPage")
    }

    private func licenseText(_ comp: OssComponent) -> String {
        guard let url = comp.url ?? OpenSource.url(comp.path),
              let text = try? String(contentsOf: url, encoding: .utf8)
        else { return "\(comp.path) is missing from this build." }
        return text
    }
}
