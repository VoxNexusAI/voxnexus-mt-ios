import SwiftUI
import VoxNexusMTCore

/// Localized strings of Localizable.xcstrings, looked up by key like the Android string resources.
enum L {
    /// The string in the UI language; strings that are not translated (the wordmark, the Gemma notice) only exist in
    /// English and are taken from there.
    static func s(_ key: String) -> String {
        #if os(macOS)
        // a Mac wording where the iPhone's would be wrong ("Mac" for "phone", Finder for the Files app): <key>_mac
        if let mac = lookup(key + "_mac") { return mac }
        #endif
        return lookup(key) ?? key
    }

    private static func lookup(_ key: String) -> String? {
        let value = Bundle.main.localizedString(forKey: key, value: missing, table: nil)
        if value != missing { return value }
        let en = english.localizedString(forKey: key, value: missing, table: nil)
        return en != missing ? en : nil
    }

    private static let missing = "\u{0}"
    private static let english = Bundle.main.path(forResource: "en", ofType: "lproj").flatMap(Bundle.init(path:))
        ?? Bundle.main

    static func s(_ key: String, _ args: String...) -> String {
        Template.fill(s(key), args)
    }

    static func plural(_ key: String, _ count: Int) -> String {
        String.localizedStringWithFormat(s(key), count)
    }

    static func text(_ text: UiText) -> String {
        Template.fill(s(text.key), text.args)
    }

    /// The language the UI is shown in, for language names: one of the app's localizations.
    static var ui: Locale {
        Locale(identifier: Bundle.main.preferredLocalizations.first ?? "en")
    }
}

/// Raised surface: moon-white card, small corners, a hairline border.
struct VoxCard<Content: View>: View {
    var padding: CGFloat = VoxDimens.cardPadding
    @ViewBuilder var content: Content
    @Environment(\.vox) private var c

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: VoxDimens.cardRadius)
        VStack(alignment: .leading, spacing: 0) { content }
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(shape.fill(c.card))
            .clipShape(shape)
            .overlay(shape.strokeBorder(c.line, lineWidth: VoxDimens.hairline))
    }
}

/// Dims the label while pressed.
struct VoxPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.opacity(configuration.isPressed ? 0.55 : 1)
    }
}

/// Square icon button (48 pt touch target); on the page it gets the card colour and a hairline.
struct VoxIconButton: View {
    let systemName: String
    let label: String
    let id: String
    var background: Color?
    var tint: Color?
    var iconSize: CGFloat = VoxDimens.icon
    var bordered = false
    var enabled = true
    let action: () -> Void
    @Environment(\.vox) private var c

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: VoxDimens.buttonRadius)
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: iconSize * 0.86, weight: .regular))
                .foregroundStyle(enabled ? (tint ?? c.ink) : c.muted.opacity(0.5))
                .frame(width: VoxDimens.touch, height: VoxDimens.touch)
                .background(shape.fill(background ?? c.card))
                .overlay {
                    if bordered { shape.strokeBorder(c.line, lineWidth: VoxDimens.hairline) }
                }
                .contentShape(shape)
        }
        .buttonStyle(VoxPressStyle())
        .disabled(!enabled)
        .accessibilityLabel(label)
        .accessibilityIdentifier(id)
    }
}

/// Secondary action: outlined, malachite text.
struct VoxSecondaryButton: View {
    let text: String
    let id: String
    let action: () -> Void
    @Environment(\.vox) private var c

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: VoxDimens.buttonRadius)
        Button(action: action) {
            Text(text)
                .voxStyle(.button)
                .foregroundStyle(c.primaryText)
                .padding(.horizontal, 16)
                .frame(minHeight: VoxDimens.touch)
                .overlay(shape.strokeBorder(c.primaryText, lineWidth: VoxDimens.hairline))
                .contentShape(shape)
        }
        .buttonStyle(VoxPressStyle())
        .accessibilityIdentifier(id)
    }
}

/// Full-width primary action: malachite fill, serif label; lighter while pressed.
struct VoxPrimaryButton: View {
    let text: String
    let id: String
    var enabled = true
    let action: () -> Void
    @Environment(\.vox) private var c

    var body: some View {
        Button(action: action) {
            Text(text)
                .voxStyle(.button)
                .frame(maxWidth: .infinity, minHeight: VoxDimens.primaryButton)
                .contentShape(Rectangle())
        }
        .buttonStyle(PrimaryStyle(enabled: enabled, c: c))
        .disabled(!enabled)
        .accessibilityIdentifier(id)
    }

    private struct PrimaryStyle: ButtonStyle {
        let enabled: Bool
        let c: VoxColors

        func makeBody(configuration: Configuration) -> some View {
            let fill = !enabled ? c.stone : configuration.isPressed ? c.primary.opacity(0.85) : c.primary
            configuration.label
                .foregroundStyle(enabled ? c.onPrimary : c.muted)
                .background(RoundedRectangle(cornerRadius: VoxDimens.buttonRadius).fill(fill))
        }
    }
}

/// Upper-case label above a value, as in the FROM / TO columns.
struct VoxLabel: View {
    let text: String
    var color: Color?
    @Environment(\.vox) private var c

    init(_ text: String, color: Color? = nil) {
        self.text = text
        self.color = color
    }

    var body: some View {
        Text(text.uppercased())
            .voxStyle(.label)
            .foregroundStyle(color ?? c.muted)
            .lineLimit(1)
            .truncationMode(.tail)
    }
}

/// The logo: two pages, wen and A, with an arrow from one to the other (tools/brand/make_brand.py).
struct VoxMark: View {
    let size: CGFloat

    var body: some View {
        Image("Mark")
            .resizable()
            .interpolation(.high)
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

/// 64 pt header of a sub page: back button, centred serif title, balancing space.
struct VoxPageHeader: View {
    let title: String
    let onBack: () -> Void
    @Environment(\.vox) private var c

    var body: some View {
        HStack(spacing: 0) {
            VoxIconButton(systemName: "chevron.backward", label: L.s("back"), id: "vnmt.back", bordered: true,
                          action: onBack)
            Text(title)
                .voxStyle(VoxTextStyle.header.with(lineHeight: 24))
                .foregroundStyle(c.ink)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 8)
                .accessibilityAddTraits(.isHeader)
            Color.clear.frame(width: VoxDimens.touch, height: VoxDimens.touch)
        }
        .frame(height: VoxDimens.topBar)
    }
}

/// Hairline divider.
struct VoxDivider: View {
    @Environment(\.vox) private var c

    var body: some View {
        Rectangle().fill(c.line).frame(height: VoxDimens.hairline)
    }
}

/// `text` with its first occurrence of `link` underlined; tapping it opens `url` in the browser. By default `link`
/// is an address without the scheme (see Links) and `url` that address over https.
struct VoxLinkText: View {
    let text: String
    let link: String
    var url: String?
    var style: VoxTextStyle = .body
    var color: Color?
    var alignment: TextAlignment = .leading
    @Environment(\.vox) private var c

    var body: some View {
        Text(attributed)
            .voxStyle(style)
            .foregroundStyle(color ?? c.ink)
            .multilineTextAlignment(alignment)
            .tint(c.primaryText)
    }

    private var attributed: AttributedString {
        var s = AttributedString(text)
        if let range = s.range(of: link), let target = URL(string: url ?? "https://\(link)") {
            s[range].link = target
            s[range].underlineStyle = Text.LineStyle.single
            s[range].foregroundColor = c.primaryText as Color
        }
        return s
    }
}

/// Section title above a card.
struct VoxSection: View {
    let text: String
    @Environment(\.vox) private var c

    var body: some View {
        Text(text)
            .voxStyle(.section)
            .foregroundStyle(c.muted)
            .padding(.leading, 4)
            .padding(.bottom, 8)
            .accessibilityAddTraits(.isHeader)
    }
}

/// A short message at the bottom of the screen, like an Android toast.
struct VoxToast: View {
    let text: String
    @Environment(\.vox) private var c

    var body: some View {
        Text(text)
            .voxStyle(.body)
            .foregroundStyle(c.paper)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
            .background(Capsule().fill(c.ink.opacity(0.92)))
            .padding(.horizontal, 32)
            .padding(.bottom, 96)
            .accessibilityAddTraits(.updatesFrequently)
    }
}

/// The speak button: press and hold to speak, release to translate. `onStart` fires when the finger goes down and
/// `onEnd` when it comes up or the gesture is taken away (a scroll, an alert, the button turning disabled), so every
/// start has an end. `supported` false draws it as a secondary button, for a source language without a speech model.
/// VoiceOver gets two actions instead of the hold.
struct VoxHoldButton: View {
    let label: String
    let listening: Bool
    let level: Float
    let supported: Bool
    var enabled = true
    let onStart: () -> Void
    let onEnd: () -> Void
    @GestureState private var pressed = false
    @Environment(\.vox) private var c

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: VoxDimens.buttonRadius)
        let fill = !enabled ? c.stone : !supported ? c.card : listening ? c.primary.opacity(0.85) : c.primary
        let content = !enabled ? c.muted : !supported ? c.primaryText : c.onPrimary
        HStack(spacing: 10) {
            if listening {
                VoxLevelBars(level: level, color: content)
            } else {
                Image(systemName: "mic.fill").font(.system(size: 17, weight: .semibold))
            }
            Text(label).voxStyle(.button)
        }
        .foregroundStyle(content)
        .frame(maxWidth: .infinity, minHeight: VoxDimens.primaryButton)
        .background(shape.fill(fill))
        .overlay {
            if enabled && !supported { shape.strokeBorder(c.primaryText, lineWidth: VoxDimens.hairline) }
        }
        .contentShape(shape)
        .gesture(DragGesture(minimumDistance: 0).updating($pressed) { _, state, _ in state = true })
        .onChange(of: pressed) { _, down in
            if down { onStart() } else { onEnd() }
        }
        #if os(iOS)
        .sensoryFeedback(trigger: pressed) { _, down in down && supported ? .impact : nil }
        #endif
        .disabled(!enabled)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(named: L.s("speak_start")) { onStart() }
        .accessibilityAction(named: L.s("speak_stop")) { onEnd() }
        .accessibilityIdentifier("vnmt.hold")
    }
}

/// Five bars that follow the input level (0...1).
struct VoxLevelBars: View {
    let level: Float
    let color: Color
    private let weights: [CGFloat] = [0.55, 0.85, 1, 0.75, 0.5]

    var body: some View {
        HStack(spacing: 3) {
            ForEach(weights.indices, id: \.self) { i in
                Capsule()
                    .fill(color)
                    .frame(width: 3, height: 4 + 16 * min(max(CGFloat(level) * weights[i], 0), 1))
            }
        }
        .frame(height: 20)
        .animation(.linear(duration: 0.08), value: level)
    }
}

/// A small button inside a card (48 pt touch target, 36 pt drawn) on the soft malachite tint, so that it does not
/// compete with the speak button below; darker while pressed.
struct VoxCompactButton: View {
    let text: String
    let id: String
    var enabled = true
    let action: () -> Void
    @Environment(\.vox) private var c

    var body: some View {
        Button(action: action) {
            Text(text)
                .voxStyle(.button)
                .padding(.horizontal, 18)
                .frame(minHeight: 36)
                .frame(minHeight: VoxDimens.touch)
                .contentShape(Rectangle())
        }
        .buttonStyle(CompactStyle(enabled: enabled, c: c))
        .disabled(!enabled)
        .accessibilityIdentifier(id)
    }

    private struct CompactStyle: ButtonStyle {
        let enabled: Bool
        let c: VoxColors

        func makeBody(configuration: Configuration) -> some View {
            let fill = !enabled ? c.stone : configuration.isPressed ? c.primary.opacity(0.25) : c.soft
            configuration.label
                .foregroundStyle(enabled ? c.primaryText : c.muted)
                .background(RoundedRectangle(cornerRadius: VoxDimens.buttonRadius).fill(fill).frame(height: 36))
        }
    }
}
