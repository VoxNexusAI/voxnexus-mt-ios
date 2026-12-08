#if os(macOS)
import AppKit
import Carbon.HIToolbox
import SwiftUI

/// The Settings window (Command-comma): the menu bar item, the quick translate shortcut and how to use the Services
/// menu.
struct MacSettingsView: View {
    let prefs: MacPrefs
    @Environment(\.openURL) private var openURL

    var body: some View {
        Form {
            Section {
                Toggle(L.s("mac_menu_bar"), isOn: Binding(get: { prefs.menuBar }, set: { prefs.setMenuBar($0) }))
                    .accessibilityIdentifier("vnmt.menuBar")
                Text(L.s("mac_menu_bar_hint"))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Section(L.s("mac_shortcut")) {
                ShortcutRecorder(prefs: prefs)
                if prefs.shortcutTaken {
                    Text(L.s("mac_shortcut_taken"))
                        .font(.callout)
                        .foregroundStyle(.red)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Text(L.s("mac_shortcut_hint"))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Section(L.s("mac_services")) {
                Text(L.s("mac_services_hint"))
                    .font(.callout)
                    .fixedSize(horizontal: false, vertical: true)
                Button(L.s("mac_open_keyboard_settings")) {
                    if let url = URL(string: "x-apple.systempreferences:com.apple.Keyboard-Settings.extension") {
                        openURL(url)
                    }
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 480)
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// Shows the shortcut; a click waits for the next key press with Command, Option or Control and takes it. Escape
/// stops waiting.
private struct ShortcutRecorder: View {
    let prefs: MacPrefs
    @State private var monitor: Any?

    var body: some View {
        HStack {
            Text(L.s("mac_shortcut_label"))
            Spacer()
            Button(prefs.recording ? L.s("mac_shortcut_press") : prefs.shortcut?.display ?? L.s("mac_shortcut_off")) {
                if prefs.recording { stop() } else { record() }
            }
            .accessibilityIdentifier("vnmt.shortcut")
            if !prefs.recording {
                if prefs.shortcut != nil {
                    Button(L.s("mac_shortcut_turn_off")) { prefs.setShortcut(nil) }
                }
                if prefs.shortcut != .standard {
                    Button(L.s("mac_shortcut_default")) { prefs.setShortcut(.standard) }
                }
            }
        }
        .onDisappear { stop() }
    }

    private func record() {
        prefs.setRecording(true)
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if event.keyCode == UInt16(kVK_Escape) {
                stop()
            } else if let shortcut = Shortcut(event: event) {
                prefs.setShortcut(shortcut)
                stop()
            } else {
                NSSound.beep()
            }
            return nil
        }
    }

    private func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        if prefs.recording { prefs.setRecording(false) }
    }
}
#endif
