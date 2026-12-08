import SwiftUI
#if os(iOS)
import UIKit
#else
import AppKit
#endif

/// What the iPhone app and the Mac app do differently; the views stay the same.
enum Platform {
    /// Puts text on the clipboard.
    static func copy(_ text: String) {
        #if os(iOS)
        UIPasteboard.general.string = text
        #else
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        copiedChangeCount = NSPasteboard.general.changeCount
        #endif
    }

    #if os(macOS)
    /// The clipboard's change count after the app's own last copy: the quick translate shortcut does not take back a
    /// translation the app copied.
    static var copiedChangeCount = -1
    #endif

    /// Where the user lets the app use the microphone: the app's page in Settings, or on the Mac the microphone page
    /// of System Settings.
    static var microphoneSettings: URL? {
        #if os(iOS)
        URL(string: UIApplication.openSettingsURLString)
        #else
        URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone")
        #endif
    }

    /// The iPhone shows a keyboard while the text has the focus, so the page makes room for it; a Mac has none.
    static let hasSoftKeyboard: Bool = {
        #if os(iOS)
        true
        #else
        false
        #endif
    }()
}

extension View {
    /// The pages draw their own top bar and back button: no navigation bar on the iPhone; on the Mac no back button
    /// and no toolbar backing, while the window keeps its close, minimize and zoom buttons (hidden title bar).
    func hidesSystemBar() -> some View {
        #if os(iOS)
        toolbar(.hidden, for: .navigationBar)
        #else
        navigationBarBackButtonHidden(true)
            .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
        #endif
    }

    /// No automatic capital letters in a search field (iPhone only; the Mac has none).
    func noAutocapitalization() -> some View {
        #if os(iOS)
        textInputAutocapitalization(.never)
        #else
        self
        #endif
    }
}
