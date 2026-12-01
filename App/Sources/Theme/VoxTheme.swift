import SwiftUI

/// Colour tokens in a bright Song-dynasty palette, after the mineral colours of "A Thousand Li of Rivers and
/// Mountains": a white rice-paper ground, ink text, malachite green for actions, azurite blue in the logo and
/// cinnabar used sparingly, for activity. The dark theme is a blue-black ink with the same accents lifted; the app
/// starts light and the user switches to dark in the app. The values are those of the Android app (VoxTheme.kt).
struct VoxColors: Sendable {
    let dark: Bool
    /// page
    let paper: Color
    /// raised surface
    let card: Color
    /// hairline borders and dividers
    let line: Color
    /// secondary surface: swap button, disabled primary
    let stone: Color
    let ink: Color
    let muted: Color
    /// primary action fill, with `onPrimary` text
    let primary: Color
    let onPrimary: Color
    /// accent text and icons, links
    let primaryText: Color
    /// selected row
    let soft: Color
    /// cinnabar: the busy indicator, never body text
    let accent: Color
    let ready: Color
    let readyDot: Color
    let error: Color

    static let light = VoxColors(
        dark: false,
        paper: Color(hex: 0xFCFAF5),
        card: Color(hex: 0xFFFFFF),
        line: Color(hex: 0xE9E3D6),
        stone: Color(hex: 0xF3EFE6),
        ink: Color(hex: 0x24292C),
        muted: Color(hex: 0x66625A),
        primary: Color(hex: 0x1B7A6C),
        onPrimary: Color(hex: 0xFFFFFF),
        primaryText: Color(hex: 0x1B7A6C),
        soft: Color(hex: 0xE8F5F1),
        accent: Color(hex: 0xC8463A),
        ready: Color(hex: 0x1B7A6C),
        readyDot: Color(hex: 0x1FA392),
        error: Color(hex: 0xB3372B)
    )

    static let night = VoxColors(
        dark: true,
        paper: Color(hex: 0x161C20),
        card: Color(hex: 0x1F272C),
        line: Color(hex: 0x313C44),
        stone: Color(hex: 0x28333A),
        ink: Color(hex: 0xEEF0EA),
        muted: Color(hex: 0xA6AFB3),
        primary: Color(hex: 0x1B7A6C),
        onPrimary: Color(hex: 0xFFFFFF),
        primaryText: Color(hex: 0x8FD6C6),
        soft: Color(hex: 0x1E3833),
        accent: Color(hex: 0xE0705C),
        ready: Color(hex: 0x8FD6C6),
        readyDot: Color(hex: 0x3BB59E),
        error: Color(hex: 0xF2A193)
    )
}

extension Color {
    init(hex: UInt32) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: 1
        )
    }
}

extension EnvironmentValues {
    @Entry var vox: VoxColors = .light
}

/// Sizes: small radii and hairlines, 48 pt touch targets.
enum VoxDimens {
    static let pageHorizontal: CGFloat = 24
    static let pageVertical: CGFloat = 8
    static let topBar: CGFloat = 64
    static let touch: CGFloat = 48
    static let icon: CGFloat = 21
    static let cardRadius: CGFloat = 8
    static let buttonRadius: CGFloat = 6
    static let hairline: CGFloat = 1
    static let cardPadding: CGFloat = 20
    static let gap: CGFloat = 16
    static let primaryButton: CGFloat = 52
    static let languageCard: CGFloat = 72
    static let pickerRow: CGFloat = 60
    static let mark: CGFloat = 38
}

/// A text style: size, line height and tracking in points, like the Android app's VoxType.
struct VoxTextStyle {
    var size: CGFloat
    var lineHeight: CGFloat
    var weight: Font.Weight = .regular
    var tracking: CGFloat = 0
    /// Song typeface (Noto Serif CJK SC) for the app's own words: wordmark, titles, headers, button labels.
    /// song_serif.otf only holds the characters of the UI strings (tools/brand/make_brand.py), so it must never
    /// be used for user text, translations or language names; those use the system font.
    var serif = false

    static let songSerif = "NotoSerifCJKsc-Regular"

    var font: Font {
        serif ? .custom(Self.songSerif, fixedSize: size) : .system(size: size, weight: weight)
    }

    /// Extra space between lines to reach `lineHeight`; the natural line heights are those of Noto Serif CJK
    /// (ascent 1.151 + descent 0.286 em) and of the system font (about 1.19 em).
    var lineSpacing: CGFloat { max(0, lineHeight - size * (serif ? 1.437 : 1.19)) }

    func with(lineHeight: CGFloat) -> VoxTextStyle {
        var s = self
        s.lineHeight = lineHeight
        return s
    }

    static let wordmark = VoxTextStyle(size: 22, lineHeight: 28, tracking: 0.5, serif: true)
    static let title = VoxTextStyle(size: 27, lineHeight: 38, serif: true)
    static let header = VoxTextStyle(size: 20, lineHeight: 28, serif: true)
    static let emptyTitle = VoxTextStyle(size: 20, lineHeight: 30, serif: true)
    static let button = VoxTextStyle(size: 17, lineHeight: 22, tracking: 1, serif: true)
    static let section = VoxTextStyle(size: 13, lineHeight: 20, tracking: 1, serif: true)
    static let subtitle = VoxTextStyle(size: 14, lineHeight: 22)
    static let label = VoxTextStyle(size: 10, lineHeight: 14, weight: .medium, tracking: 1.2)
    static let language = VoxTextStyle(size: 16, lineHeight: 22, weight: .medium)
    static let input = VoxTextStyle(size: 18, lineHeight: 28)
    static let output = VoxTextStyle(size: 22, lineHeight: 33)
    static let body = VoxTextStyle(size: 15, lineHeight: 23)
    static let caption = VoxTextStyle(size: 12, lineHeight: 18)
}

extension View {
    func voxStyle(_ style: VoxTextStyle) -> some View {
        font(style.font).tracking(style.tracking).lineSpacing(style.lineSpacing)
    }
}
