import SwiftUI
import VoxNexusMTCore

/// Height below which the page scrolls instead of sharing the height between the cards (landscape, keyboard).
private let scrollingBelow: CGFloat = 560
/// Height from which the title and subtitle are shown.
private let headingFrom: CGFloat = 680
private let huggingFace = "Hugging Face"

struct HomeScreen: View {
    let model: TranslateModel
    let onPickSource: () -> Void
    let onPickTarget: () -> Void
    let onAbout: () -> Void
    let onImport: () -> Void
    let onCopy: () -> Void
    var onHoldStart: () -> Void = {}
    var onHoldEnd: () -> Void = {}
    @Environment(\.vox) private var c
    @FocusState private var inputFocused: Bool

    private var ready: Bool { model.engine.state.isReady }

    var body: some View {
        GeometryReader { geo in
            let scrolling = geo.size.height < scrollingBelow
            // the iPhone's keyboard is up while the text has the focus
            let keyboard = Platform.hasSoftKeyboard && inputFocused
            let heading = !keyboard && geo.size.height >= headingFrom
            // one view tree in both layouts, so the text field keeps its focus when the layout changes
            ScrollView {
                VStack(spacing: 0) {
                    TopBar(dark: model.dark, onToggleTheme: { model.toggleTheme() }, onAbout: onAbout)
                    Spacer().frame(height: 4)
                    if heading {
                        Text(L.s("home_title"))
                            .voxStyle(.title)
                            .foregroundStyle(c.ink)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Text(L.s("home_subtitle"))
                            .voxStyle(.subtitle)
                            .foregroundStyle(c.muted)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.bottom, 16)
                    }
                    LanguageCard(
                        pair: model.pair, enabled: ready && !model.busy, onPickSource: onPickSource,
                        onSwap: { model.swap() }, onPickTarget: onPickTarget
                    )
                    Spacer().frame(height: 12)
                    CardsLayout(scrolling: scrolling) {
                        InputCard(model: model, focused: $inputFocused)
                        ResultCard(model: model, onCopy: onCopy, onImport: onImport)
                    }
                    // the speak button gives its room to the text while the keyboard is open
                    if !keyboard {
                        Spacer().frame(height: 12)
                        SpeakFooter(model: model, ready: ready, onHoldStart: onHoldStart, onHoldEnd: onHoldEnd)
                    }
                }
                .padding(.horizontal, VoxDimens.pageHorizontal)
                .padding(.vertical, VoxDimens.pageVertical)
                .frame(height: scrolling ? nil : geo.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollDismissesKeyboard(.interactively)
        }
        .background(c.paper.ignoresSafeArea())
        .hidesSystemBar()
        #if os(iOS)
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button(L.s("done")) { inputFocused = false }
                    .tint(c.primaryText)
            }
        }
        #endif
    }
}

/// The input and result cards: fixed heights when the page scrolls, otherwise the free height shared 42 : 58.
private struct CardsLayout: Layout {
    let scrolling: Bool
    private let spacing: CGFloat = 12

    private func heights(_ total: CGFloat) -> (CGFloat, CGFloat) {
        if scrolling { return (184, 232) }
        let free = max(total - spacing, 0)
        let input = max(136, free * 0.42)
        return (input, max(152, free - input))
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 320
        if scrolling { return CGSize(width: width, height: 184 + spacing + 232) }
        let minimum: CGFloat = 136 + spacing + 152
        return CGSize(width: width, height: max(proposal.height ?? minimum, minimum))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard subviews.count == 2 else { return }
        let (h1, h2) = heights(bounds.height)
        subviews[0].place(at: bounds.origin, proposal: ProposedViewSize(width: bounds.width, height: h1))
        subviews[1].place(at: CGPoint(x: bounds.minX, y: bounds.minY + h1 + spacing),
                          proposal: ProposedViewSize(width: bounds.width, height: h2))
    }
}

private struct TopBar: View {
    let dark: Bool
    let onToggleTheme: () -> Void
    let onAbout: () -> Void
    @Environment(\.vox) private var c

    var body: some View {
        HStack(spacing: 8) {
            HStack(spacing: 8) {
                VoxMark(size: VoxDimens.mark)
                Text(L.s("wordmark"))
                    .voxStyle(.wordmark)
                    .foregroundStyle(c.ink)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("vnmt.logo")
            VoxIconButton(
                systemName: dark ? "sun.max" : "moon",
                label: L.s(dark ? "theme_light" : "theme_dark"),
                id: "vnmt.theme",
                bordered: true,
                action: onToggleTheme
            )
            VoxIconButton(systemName: "info.circle", label: L.s("about"), id: "vnmt.about", bordered: true,
                          action: onAbout)
        }
        .frame(height: VoxDimens.topBar)
    }
}

private struct LanguageCard: View {
    let pair: LanguagePair
    let enabled: Bool
    let onPickSource: () -> Void
    let onSwap: () -> Void
    let onPickTarget: () -> Void
    @Environment(\.vox) private var c

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: VoxDimens.cardRadius)
        HStack(spacing: 8) {
            LanguageColumn(label: L.s("from"), code: pair.source, id: "vnmt.from", enabled: enabled,
                           speech: SpeechLanguages.model(pair.source) != nil, action: onPickSource)
            VoxIconButton(
                systemName: "arrow.left.arrow.right",
                label: L.s("swap"),
                id: "vnmt.swap",
                background: c.stone,
                tint: c.primaryText,
                iconSize: 20,
                enabled: enabled,
                action: onSwap
            )
            LanguageColumn(label: L.s("to"), code: pair.target, id: "vnmt.to", enabled: enabled, action: onPickTarget)
        }
        .padding(12)
        .frame(maxWidth: .infinity, minHeight: VoxDimens.languageCard)
        .background(shape.fill(c.card))
        .overlay(shape.strokeBorder(c.line, lineWidth: VoxDimens.hairline))
    }
}

private struct LanguageColumn: View {
    let label: String
    let code: String
    let id: String
    let enabled: Bool
    var speech = false
    let action: () -> Void
    @Environment(\.vox) private var c

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 2) {
                // the mic badge sits next to the label, so that it never shortens the language name
                HStack(spacing: 4) {
                    VoxLabel(label)
                    if speech {
                        Image(systemName: "mic.fill")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(c.primaryText)
                            .accessibilityHidden(true)
                    }
                }
                HStack(spacing: 6) {
                    Text(Languages.nativeName(code))
                        .voxStyle(.language)
                        .foregroundStyle(c.ink)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(c.muted)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .frame(maxWidth: .infinity, minHeight: 48, alignment: .topLeading)
            .contentShape(Rectangle())
        }
        .buttonStyle(VoxPressStyle())
        .disabled(!enabled)
        .accessibilityIdentifier(id)
    }
}

private struct InputCard: View {
    let model: TranslateModel
    let focused: FocusState<Bool>.Binding
    @Environment(\.vox) private var c

    var body: some View {
        VoxCard(padding: 0) {
            HStack(spacing: 4) {
                VoxLabel(L.s("source_label", Languages.localName(model.pair.source, ui: L.ui)))
                    .frame(maxWidth: .infinity, alignment: .leading)
                // the system paste button reads the clipboard without asking each time
                PasteButton(payloadType: String.self) { strings in
                    let text = strings.joined(separator: "\n")
                    Task { @MainActor in model.paste(text) }
                }
                .labelStyle(.iconOnly)
                .buttonBorderShape(.roundedRectangle(radius: VoxDimens.buttonRadius))
                .controlSize(.small)
                .tint(c.primary)
                .accessibilityIdentifier("vnmt.paste")
                .disabled(model.busy)
                if !model.input.isEmpty {
                    VoxIconButton(systemName: "xmark", label: L.s("clear"), id: "vnmt.clear", tint: c.muted,
                                  iconSize: 18, enabled: !model.busy) { model.clearInput() }
                }
            }
            .frame(minHeight: VoxDimens.touch)
            .padding(.leading, VoxDimens.cardPadding)
            .padding(.trailing, 6)
            .padding(.top, 2)
            if let heard = model.speech.heard {
                // while the finger is down the card shows what the recognizer hears; the text field comes back after
                ScrollViewReader { proxy in
                    ScrollView {
                        Text(heard.isEmpty ? L.s("listening") : heard)
                            .voxStyle(.input)
                            .foregroundStyle(c.muted)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.top, 8)
                            .accessibilityIdentifier("vnmt.heard")
                        Color.clear.frame(height: 1).id("end")
                    }
                    .onChange(of: heard) { proxy.scrollTo("end", anchor: .bottom) }
                }
                .padding(.horizontal, VoxDimens.cardPadding)
                .frame(maxHeight: .infinity)
            } else {
                ZStack(alignment: .topLeading) {
                    if model.input.isEmpty {
                        Text(L.s(model.speechSupported ? "input_hint_speech" : "input_hint"))
                            .voxStyle(.input)
                            .foregroundStyle(c.muted)
                            .padding(.top, 8)
                            .padding(.leading, 5)
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                    }
                    TextEditor(text: Binding(get: { model.input }, set: { model.setInput($0) }))
                        .voxStyle(.input)
                        .foregroundStyle(c.ink)
                        .scrollContentBackground(.hidden)
                        .autocorrectionDisabled(AppSetup.uiTest)
                        .focused(focused)
                        .accessibilityLabel(L.s("input_label"))
                        .accessibilityIdentifier("vnmt.input")
                }
                // TextEditor insets its text by 5 pt, so the text lines up with the label
                .padding(.horizontal, VoxDimens.cardPadding - 5)
                .frame(maxHeight: .infinity)
            }
            HStack(spacing: 8) {
                Text(L.plural("char_count", model.input.count))
                    .voxStyle(.caption)
                    .foregroundStyle(c.muted)
                    .frame(maxWidth: .infinity, alignment: .leading)
                VoxCompactButton(text: L.s(model.running ? "stop" : "translate"), id: "vnmt.translate",
                                 enabled: model.canTranslate) {
                    focused.wrappedValue = false
                    model.translateOrStop()
                }
            }
            .padding(.leading, VoxDimens.cardPadding)
            .padding(.trailing, 8)
            .padding(.bottom, 2)
        }
    }
}

/// Hold to speak, release to translate; for other source languages the button explains where speech comes from.
private struct SpeakFooter: View {
    let model: TranslateModel
    let ready: Bool
    let onHoldStart: () -> Void
    let onHoldEnd: () -> Void
    @Environment(\.vox) private var c

    private var level: Float? {
        if case let .listening(_, level) = model.speech { return level }
        return nil
    }

    private var recognizing: Bool {
        if case .recognizing = model.speech { return true }
        return false
    }

    /// Under the button: how it works, or the download of the speech models that it waits for.
    private var hint: String {
        guard model.speechSupported else { return L.s("speak_unsupported_hint") }
        if case let .running(progress) = model.speechModels?.download {
            return L.s("status_downloading_speech", String(Int(progress * 100)))
        }
        return L.s("speak_hint")
    }

    var body: some View {
        let listening = level != nil
        let label = listening ? "release_to_translate" : model.speechSupported ? "hold_to_speak" : "speak_unsupported"
        VStack(spacing: 6) {
            VoxHoldButton(
                label: L.s(label),
                listening: listening,
                level: level ?? 0,
                supported: model.speechSupported,
                enabled: ready && !model.running && !recognizing,
                onStart: onHoldStart,
                onEnd: onHoldEnd
            )
            Text(hint)
                .voxStyle(.caption)
                .foregroundStyle(c.muted)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
        }
    }
}

private struct ResultCard: View {
    let model: TranslateModel
    let onCopy: () -> Void
    let onImport: () -> Void
    @Environment(\.vox) private var c

    var body: some View {
        VoxCard(padding: 0) {
            HStack(spacing: 0) {
                VoxLabel(L.s("translation_label", Languages.localName(model.outputLanguage ?? model.pair.target, ui: L.ui)))
                    .frame(maxWidth: .infinity, alignment: .leading)
                StatusIndicator(model: model)
                if !model.output.isEmpty && !model.running {
                    Spacer().frame(width: 2)
                    VoxIconButton(systemName: "doc.on.doc", label: L.s("copy"), id: "vnmt.copy", tint: c.primaryText,
                                  iconSize: 18, action: onCopy)
                } else {
                    Spacer().frame(width: 14)
                }
            }
            .frame(minHeight: 52)
            .padding(.leading, VoxDimens.cardPadding)
            .padding(.trailing, 6)
            VoxDivider().padding(.horizontal, VoxDimens.cardPadding)
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        content
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, VoxDimens.cardPadding)
                    .padding(.vertical, 12)
                    Color.clear.frame(height: 1).id("end")
                }
                .onChange(of: model.output) {
                    proxy.scrollTo("end", anchor: .bottom)
                }
            }
            .frame(maxHeight: .infinity)
            if let r = model.result, !model.running {
                Text(Stats.format(r, statsStrings))
                    .voxStyle(.caption)
                    .foregroundStyle(c.muted)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, VoxDimens.cardPadding)
                    .padding(.bottom, 12)
                    .accessibilityIdentifier("vnmt.stats")
            }
        }
    }

    @ViewBuilder private var content: some View {
        switch model.engine.state {
        case .noModel:
            NoModel(onImport: onImport)
        case let .failed(error):
            ModelFailed(message: L.text(Messages.model(error)), onRetry: { model.retryModel() }, onImport: onImport)
        default:
            if !model.output.isEmpty {
                Text(model.output)
                    .voxStyle(.output)
                    .foregroundStyle(c.ink)
                    .textSelection(.enabled)
                    .accessibilityIdentifier("vnmt.output")
            }
            if let error = model.error {
                Text(L.text(error))
                    .voxStyle(.body)
                    .foregroundStyle(c.error)
                    .padding(.top, model.output.isEmpty ? 0 : 12)
                    .accessibilityIdentifier("vnmt.error")
            }
            if model.output.isEmpty && model.error == nil {
                EmptyState()
            }
        }
    }

    private var statsStrings: StatsStrings {
        StatsStrings(
            stopped: L.s("stats_stopped"),
            truncated: L.s("stats_truncated"),
            encode: L.s("stats_encode"),
            firstToken: L.s("stats_first_token"),
            speed: L.s("stats_speed"),
            total: L.s("stats_total"),
            separator: L.s("stats_separator")
        )
    }
}

/// The model's state next to the translation: loading, downloading, translating, listening or ready (also in the Mac
/// app's quick translate panel).
struct StatusIndicator: View {
    let model: TranslateModel
    @Environment(\.vox) private var c

    var body: some View {
        let (text, ready) = status
        HStack(spacing: 6) {
            Circle().fill(ready ? c.readyDot : c.accent).frame(width: 6, height: 6)
            Text(text)
                .voxStyle(.caption)
                .foregroundStyle(ready ? c.ready : c.primaryText)
                .lineLimit(1)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("vnmt.status")
    }

    /// The speech models' download, in percent, while it runs.
    private var speechDownload: String? {
        if case let .running(progress) = model.speechModels?.download { return String(Int(progress * 100)) }
        return nil
    }

    private var status: (String, Bool) {
        switch model.engine.state {
        case let .importing(progress): return (L.s("status_importing", String(Int(progress * 100))), false)
        case let .downloading(progress): return (L.s("status_downloading", String(Int(progress * 100))), false)
        case .loading: return (L.s("status_loading"), false)
        case .noModel: return (L.s("status_no_model"), false)
        case .failed: return (L.s("status_error"), false)
        case .ready:
            switch model.speech {
            case .listening: return (L.s("status_listening"), false)
            case .recognizing: return (L.s("status_recognizing"), false)
            case .idle:
                if model.running { return (L.s("status_translating"), false) }
                if let progress = speechDownload { return (L.s("status_downloading_speech", progress), false) }
                return (L.s("status_ready"), true)
            }
        }
    }
}

private struct EmptyState: View {
    @Environment(\.vox) private var c

    var body: some View {
        VStack(spacing: 0) {
            VoxMark(size: 56)
            Spacer().frame(height: 16)
            Text(L.s("empty_title"))
                .voxStyle(.emptyTitle)
                .foregroundStyle(c.ink)
                .multilineTextAlignment(.center)
            Text(L.s("empty_subtitle"))
                .voxStyle(.subtitle)
                .foregroundStyle(c.muted)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 8)
    }
}

private struct NoModel: View {
    let onImport: () -> Void
    @Environment(\.vox) private var c

    var body: some View {
        // no logo here: the top bar shows it, and the import button must stay visible on short screens
        VStack(spacing: 0) {
            Text(L.s("no_model_title"))
                .voxStyle(.emptyTitle)
                .foregroundStyle(c.ink)
                .multilineTextAlignment(.center)
            VoxLinkText(
                text: L.s("no_model_hint", huggingFace),
                link: huggingFace,
                url: "https://\(Links.model)",
                style: .subtitle,
                color: c.muted,
                alignment: .center
            )
            .accessibilityIdentifier("vnmt.modelLink")
            Spacer().frame(height: 16)
            VoxSecondaryButton(text: L.s("import_model"), id: "vnmt.import", action: onImport)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 4)
    }
}

private struct ModelFailed: View {
    let message: String
    let onRetry: () -> Void
    let onImport: () -> Void
    @Environment(\.vox) private var c

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(message)
                .voxStyle(.body)
                .foregroundStyle(c.error)
                .accessibilityIdentifier("vnmt.error")
            Spacer().frame(height: 16)
            HStack(spacing: 12) {
                VoxSecondaryButton(text: L.s("retry"), id: "vnmt.retry", action: onRetry)
                VoxSecondaryButton(text: L.s("import_model"), id: "vnmt.import", action: onImport)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
