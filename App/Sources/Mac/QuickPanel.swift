#if os(macOS)
import AppKit
import Observation
import SwiftUI
import VoxNexusMTCore

/// The quick translate panel: floats over the other apps without making the app active, takes the keyboard, closes
/// with Escape or a click elsewhere unless pinned.
final class QuickPanel: NSPanel {
    var onResignKey: () -> Void = {}

    init(size: NSSize) {
        super.init(contentRect: NSRect(origin: .zero, size: size),
                   styleMask: [.titled, .closable, .fullSizeContentView, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        isFloatingPanel = true
        level = .floating
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        isMovableByWindowBackground = true
        titleVisibility = .hidden
        titlebarAppearsTransparent = true
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        animationBehavior = .utilityWindow
        for button in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
            standardWindowButton(button)?.isHidden = true
        }
        // the content rectangle leaves out the (hidden) title bar; the whole panel is to be `size`
        setFrame(NSRect(origin: .zero, size: size), display: false)
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func resignKey() {
        super.resignKey()
        onResignKey()
    }
}

/// What the panel's view needs besides the model.
@MainActor
@Observable
final class QuickPanelState {
    /// Stays open when another window gets the keyboard.
    var pinned = false
    /// Incremented to put the keyboard into the text field.
    var focusRequest = 0
}

/// The panel's content: the language pair, the text, the translation streaming in, and the actions. It works on the
/// app's TranslateModel, so the main window shows the same text and translation.
struct QuickTranslateView: View {
    let model: TranslateModel
    let state: QuickPanelState
    let onCopy: () -> Void
    let onOpenWindow: () -> Void
    let onClose: () -> Void
    @FocusState private var inputFocused: Bool

    static let size = NSSize(width: 440, height: 380)

    private var ready: Bool { model.engine.state.isReady }

    var body: some View {
        let c = model.dark ? VoxColors.night : VoxColors.light
        VStack(alignment: .leading, spacing: 0) {
            header
            VoxDivider()
            input(c)
            VoxDivider()
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) { content(c) }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(16)
                    Color.clear.frame(height: 1).id("end")
                }
                .onChange(of: model.output) { proxy.scrollTo("end", anchor: .bottom) }
            }
            .frame(maxHeight: .infinity)
            footer(c)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(c.paper)
        // the panel has a hidden title bar: the header takes its place
        .ignoresSafeArea()
        .environment(\.vox, c)
        .environment(\.colorScheme, model.dark ? .dark : .light)
        .tint(c.primary)
        .onChange(of: state.focusRequest) { inputFocused = true }
    }

    private var header: some View {
        HStack(spacing: 4) {
            LanguageMenu(model: model, side: .source)
            VoxIconButton(systemName: "arrow.left.arrow.right", label: L.s("swap"), id: "vnmt.quickSwap",
                          background: .clear, iconSize: 16, enabled: ready && !model.busy) { model.swap() }
            LanguageMenu(model: model, side: .target)
            Spacer(minLength: 8)
            StatusIndicator(model: model)
            VoxIconButton(systemName: state.pinned ? "pin.fill" : "pin", label: L.s("quick_pin"), id: "vnmt.quickPin",
                          background: .clear, iconSize: 15) { state.pinned.toggle() }
                .help(L.s("quick_pin"))
            Button(action: onClose) {
                Image(systemName: "xmark").font(.system(size: 13))
                    .frame(width: 32, height: VoxDimens.touch)
                    .contentShape(Rectangle())
            }
            .buttonStyle(VoxPressStyle())
            .keyboardShortcut(.cancelAction)
            .accessibilityLabel(L.s("close"))
            .accessibilityIdentifier("vnmt.quickClose")
        }
        .padding(.leading, 12)
        .padding(.trailing, 6)
        .padding(.top, 4)
    }

    private func input(_ c: VoxColors) -> some View {
        TextField(L.s("quick_hint"), text: Binding(get: { model.input }, set: { model.setInput($0) }), axis: .vertical)
            .textFieldStyle(.plain)
            .font(.system(size: 15))
            .foregroundStyle(c.ink)
            .lineLimit(1...5)
            .focused($inputFocused)
            .disabled(model.busy)
            .onSubmit { if !model.running { model.translateOrStop() } }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .accessibilityIdentifier("vnmt.quickInput")
    }

    @ViewBuilder
    private func content(_ c: VoxColors) -> some View {
        switch model.engine.state {
        case .noModel:
            Text(L.s("no_model_title")).voxStyle(.body).foregroundStyle(c.muted)
        case let .failed(error):
            Text(L.text(Messages.model(error))).voxStyle(.body).foregroundStyle(c.error)
        default:
            if !model.output.isEmpty {
                Text(model.output)
                    .font(.system(size: 17))
                    .lineSpacing(4)
                    .foregroundStyle(c.ink)
                    .textSelection(.enabled)
                    .accessibilityIdentifier("vnmt.quickOutput")
            }
            if let error = model.error {
                Text(L.text(error))
                    .voxStyle(.body)
                    .foregroundStyle(c.error)
                    .padding(.top, model.output.isEmpty ? 0 : 10)
            }
        }
    }

    private func footer(_ c: VoxColors) -> some View {
        HStack(spacing: 8) {
            Button(L.s("quick_open_window"), action: onOpenWindow)
                .buttonStyle(.plain)
                .font(.system(size: 13))
                .foregroundStyle(c.primaryText)
                .accessibilityIdentifier("vnmt.quickOpen")
            Spacer(minLength: 8)
            Button(action: onCopy) {
                Label(L.s("copy"), systemImage: "doc.on.doc").font(.system(size: 13))
            }
            .buttonStyle(.plain)
            .foregroundStyle(canCopy ? c.primaryText : c.muted)
            .disabled(!canCopy)
            .keyboardShortcut(.return, modifiers: .command)
            .help(L.s("quick_copy_help"))
            .accessibilityIdentifier("vnmt.quickCopy")
            VoxCompactButton(text: L.s(model.running ? "stop" : "translate"), id: "vnmt.quickTranslate",
                             enabled: model.canTranslate) { model.translateOrStop() }
        }
        .padding(.leading, 16)
        .padding(.trailing, 8)
        .padding(.vertical, 2)
        .background(c.card)
        .overlay(alignment: .top) { VoxDivider() }
    }

    private var canCopy: Bool { !model.output.isEmpty && !model.running }
}

/// The language of one side, picked from a menu; a new pick translates the text again.
private struct LanguageMenu: View {
    let model: TranslateModel
    let side: LanguagePair.Side
    @Environment(\.vox) private var c

    var body: some View {
        let code = side == .source ? model.pair.source : model.pair.target
        let languages = Languages.sorted(model.engine.state.info?.languages ?? [], ui: L.ui)
        Menu {
            ForEach(languages, id: \.self) { language in
                Button(Languages.nativeName(language)) { pick(language) }
            }
        } label: {
            Text(Languages.nativeName(code))
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(c.ink)
        }
        .menuStyle(.button)
        .buttonStyle(.borderless)
        .menuIndicator(.visible)
        .fixedSize()
        .disabled(!model.engine.state.isReady || model.busy)
        .accessibilityLabel(L.s(side == .source ? "from" : "to"))
        .accessibilityIdentifier(side == .source ? "vnmt.quickFrom" : "vnmt.quickTo")
    }

    private func pick(_ language: String) {
        model.pick(side, language)
        if !model.input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { model.translateOrStop() }
    }
}
#endif
