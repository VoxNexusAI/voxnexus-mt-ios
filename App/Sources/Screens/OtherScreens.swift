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
                    .textInputAutocapitalization(.never)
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
                            LanguageRow(code: code, ui: ui, selected: code == selected, isOther: code == other) {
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
        .toolbar(.hidden, for: .navigationBar)
    }
}

private struct LanguageRow: View {
    let code: String
    let ui: Locale
    let selected: Bool
    let isOther: Bool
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
    @Environment(\.vox) private var c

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
        .toolbar(.hidden, for: .navigationBar)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("vnmt.aboutPage")
    }

    private var rows: [(String, String)] {
        var rows = [(L.s("about_app_version"), AppInfo.version)]
        if let i = model.engine.state.info {
            rows.append((L.s("about_engine_version"), "voxnexus-mt \(i.engineVersion)"))
            rows.append((L.s("about_model"), i.modelName))
            rows.append((L.s("about_model_size"), L.s("unit_mb", String(i.modelBytes >> 20))))
            let source: String
            switch i.modelSource {
            case .bundled: source = "about_source_bundled"
            case .imported: source = "about_source_imported"
            case .pushed: source = "about_source_pushed"
            }
            rows.append((L.s("about_model_source"), L.s(source)))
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
        HStack(spacing: 16) {
            Text(key).voxStyle(.body).foregroundStyle(c.ink)
            Spacer(minLength: 0)
            Text(value)
                .voxStyle(.body)
                .foregroundStyle(c.muted)
                .multilineTextAlignment(.trailing)
        }
        .padding(.horizontal, VoxDimens.cardPadding)
        .padding(.vertical, 10)
        .frame(minHeight: 52)
        .accessibilityElement(children: .combine)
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

/// A component shipped in the app and the license text bundled for it.
struct OssComponent: Identifiable {
    let name: String
    let license: String
    /// path of the text in the app bundle
    let path: String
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
    ]

    /// The terms that come with a model bundled at build time, copied from the model repository by
    /// scripts/bundle-model.sh (VoxNexus MT Community License 1.0, section 5.1). Shown only when present.
    static let modelTerms = [
        OssComponent(name: "Bundled model: license", license: "VoxNexus MT Community License 1.0",
                     path: "models/LICENSE"),
        OssComponent(name: "Bundled model: notice", license: "NOTICE of the model repository", path: "models/NOTICE"),
        OssComponent(name: "Bundled model: Gemma", license: "Gemma Terms of Use", path: "models/GEMMA_TERMS"),
    ]

    static func url(_ path: String) -> URL? {
        guard let root = Bundle.main.resourceURL else { return nil }
        let url = root.appendingPathComponent(path)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    static var entries: [OssComponent] {
        components + modelTerms.filter { url($0.path) != nil }
    }
}

struct LicensesScreen: View {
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
                    ForEach(OpenSource.entries) { comp in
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
                                Text(licenseText(comp.path))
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
        .toolbar(.hidden, for: .navigationBar)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("vnmt.licensesPage")
    }

    private func licenseText(_ path: String) -> String {
        guard let url = OpenSource.url(path), let text = try? String(contentsOf: url, encoding: .utf8) else {
            return "\(path) is missing from this build."
        }
        return text
    }
}
