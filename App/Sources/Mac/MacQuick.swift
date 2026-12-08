#if os(macOS)
import AppKit
import SwiftUI
import VoxNexusMTCore

/// How text from other apps reaches the Mac app: the Services menu ("Translate with VoxNexus MT", "Translate and
/// Replace with VoxNexus MT", declared in App/macOS/Info.plist), the menu bar item and the quick translate shortcut.
/// All of them use the app's one TranslateModel, so the model is loaded once, and the quick translate panel shows the
/// result over the other apps.
@MainActor
final class MacQuick: NSObject {
    static let shared = MacQuick(model: AppSetup.model, prefs: .shared)

    let model: TranslateModel
    let prefs: MacPrefs
    /// Set by the main window (MacWindowBridge): opens a new main window, opens the Settings window.
    var openWindowAction: (() -> Void)?
    var openSettingsAction: (() -> Void)?
    /// The main window while it is open.
    weak var mainWindow: NSWindow?

    private let panelState = QuickPanelState()
    private var panel: QuickPanel?
    private var statusItem: NSStatusItem?
    private var hotKey: HotKey?
    private let clipboard = ClipboardWatch()
    /// When the panel last went away: a click on the menu bar item first takes the keyboard from the panel, which
    /// closes it, and must not open it again.
    private var closedAt = Date.distantPast

    init(model: TranslateModel, prefs: MacPrefs) {
        self.model = model
        self.prefs = prefs
    }

    /// At launch, before any service request comes in.
    func start() {
        NSApp.servicesProvider = self
        NSUpdateDynamicServices()
        prefs.onChange = { [weak self] in self?.apply() }
        apply()
        // the services and the shortcut also work when no window was opened at launch
        model.engine.start()
        #if DEBUG
        runQuickCase()
        #endif
    }

    /// Shows or removes the menu bar item and registers the shortcut, after the settings.
    private func apply() {
        if prefs.menuBar {
            installStatusItem()
        } else if let statusItem {
            NSStatusBar.system.removeStatusItem(statusItem)
            self.statusItem = nil
        }
        hotKey?.unregister()
        hotKey = nil
        if let shortcut = prefs.shortcut, !prefs.recording {
            hotKey = HotKey(shortcut) { [weak self] in self?.shortcutPressed() }
            prefs.shortcutTaken = hotKey == nil
            clipboard.start()
        } else {
            prefs.shortcutTaken = false
            clipboard.stop()
        }
    }

    // -------------------------------------------------------------------------------------------------------------
    // Services menu

    /// "Translate with VoxNexus MT": the panel opens next to the pointer and shows the translation.
    @objc func translateSelection(_ board: NSPasteboard, userData: String?,
                                  error: AutoreleasingUnsafeMutablePointer<NSString?>) {
        guard let text = board.string(forType: .string), !text.isBlank else { return }
        showPanel(at: .pointer)
        Task { await model.translateText(text) }
    }

    /// "Translate and Replace with VoxNexus MT": the other app waits (NSTimeout) and gets the translation in place of
    /// the selected text, its leading and trailing white space kept. It goes straight to the engine and leaves the
    /// window's text alone; while the model is not ready, a translation runs or the text is too long, the panel shows
    /// the translation instead.
    @objc func translateAndReplace(_ board: NSPasteboard, userData: String?,
                                   error: AutoreleasingUnsafeMutablePointer<NSString?>) {
        guard let text = board.string(forType: .string), !text.isBlank else { return }
        guard let translator = model.engine.state.translator, !model.busy,
              text.count <= TranslateModel.maxInputChars else {
            translateSelection(board, userData: userData, error: error)
            return
        }
        let pair = model.pair
        let core = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let box = ResultBox()
        let done = DispatchSemaphore(value: 0)
        let started = Date()
        // the engine runs on its own queue, so the main thread may wait for it here
        Task.detached {
            box.value = try? await translator.translate(core, source: pair.source, target: pair.target)
            done.signal()
        }
        guard done.wait(timeout: .now() + 50) == .success, let r = box.value, r.failure == nil, !r.cancelled,
              !r.text.isEmpty else {
            translator.cancel()
            AppSetup.log("service: translate and replace failed")
            error.pointee = L.s("service_failed") as NSString
            return
        }
        AppSetup.log("service: translate and replace, \(Int(Date().timeIntervalSince(started) * 1000)) ms")
        let lead = String(text.prefix { $0.isWhitespace || $0.isNewline })
        let trail = String(text.reversed().prefix { $0.isWhitespace || $0.isNewline }.reversed())
        board.clearContents()
        board.setString(lead + r.text + trail, forType: .string)
    }

    // -------------------------------------------------------------------------------------------------------------
    // Shortcut and menu bar item

    /// Text copied in the last moments is translated in the panel; otherwise the panel opens for typing. A second press
    /// closes it.
    private func shortcutPressed() {
        if let panel, panel.isVisible, panel.isKeyWindow {
            closePanel()
            return
        }
        let text = clipboard.take()
        showPanel(at: .pointer, focus: text == nil)
        if let text { Task { await model.translateText(text) } }
    }

    private func installStatusItem() {
        guard statusItem == nil else { return }
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = item.button {
            button.image = NSImage(systemSymbolName: "translate", accessibilityDescription: "VoxNexus MT")
            button.image?.isTemplate = true
            button.toolTip = "VoxNexus MT"
            button.target = self
            button.action = #selector(statusItemClicked(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }
        statusItem = item
    }

    /// A click opens or closes the panel under the item; a right click (or Control-click) opens the menu.
    @objc private func statusItemClicked(_ sender: NSStatusBarButton) {
        let event = NSApp.currentEvent
        if event?.type == .rightMouseUp || event?.modifierFlags.contains(.control) == true {
            _ = menu().popUp(positioning: nil, at: NSPoint(x: 0, y: sender.bounds.height + 5), in: sender)
            return
        }
        if let panel, panel.isVisible || Date().timeIntervalSince(closedAt) < 0.3 {
            closePanel()
        } else if let frame = sender.window?.frame {
            showPanel(at: .below(frame), focus: model.input.isEmpty)
        }
    }

    private func menu() -> NSMenu {
        let menu = NSMenu()
        let quick = NSMenuItem(title: L.s("menu_quick_translate"), action: #selector(quickFromMenu), keyEquivalent: "")
        if let shortcut = prefs.shortcut, shortcut.key.count == 1 {
            quick.keyEquivalent = shortcut.key.lowercased()
            quick.keyEquivalentModifierMask = shortcut.modifiers
        }
        let items = [
            quick,
            NSMenuItem(title: L.s("menu_open"), action: #selector(openFromMenu), keyEquivalent: ""),
            NSMenuItem(title: L.s("menu_settings"), action: #selector(settingsFromMenu), keyEquivalent: ""),
            NSMenuItem.separator(),
            NSMenuItem(title: L.s("menu_quit"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: ""),
        ]
        for item in items {
            if item.action != #selector(NSApplication.terminate(_:)) { item.target = self }
            menu.addItem(item)
        }
        return menu
    }

    @objc private func quickFromMenu() {
        if let frame = statusItem?.button?.window?.frame {
            showPanel(at: .below(frame), focus: true)
        } else {
            showPanel(at: .pointer, focus: true)
        }
    }

    @objc private func openFromMenu() { openMainWindow() }

    @objc private func settingsFromMenu() {
        NSApp.activate()
        if let openSettingsAction {
            openSettingsAction()
        } else {
            NSApp.sendAction(Selector(("showSettingsWindow:")), to: nil, from: nil)
        }
    }

    /// Brings the main window back, or opens a new one when it was closed.
    func openMainWindow() {
        closePanel()
        NSApp.activate()
        if let window = mainWindow, window.isVisible || window.isMiniaturized {
            if window.isMiniaturized { window.deminiaturize(nil) }
            window.makeKeyAndOrderFront(nil)
        } else {
            openWindowAction?()
        }
    }

    // -------------------------------------------------------------------------------------------------------------
    // The panel

    enum Anchor {
        /// Below the mouse pointer (above it when there is no room).
        case pointer
        /// Below the menu bar item whose window has this frame.
        case below(NSRect)
    }

    private func showPanel(at anchor: Anchor, focus: Bool = false) {
        let panel = self.panel ?? makePanel()
        self.panel = panel
        place(panel, at: anchor)
        panel.orderFrontRegardless()
        panel.makeKey()
        if focus { panelState.focusRequest += 1 }
    }

    private func closePanel() {
        guard let panel, panel.isVisible else { return }
        panel.orderOut(nil)
        closedAt = Date()
    }

    private func makePanel() -> QuickPanel {
        let panel = QuickPanel(size: QuickTranslateView.size)
        let view = QuickTranslateView(
            model: model,
            state: panelState,
            onCopy: { [weak self] in self?.copyTranslation() },
            onOpenWindow: { [weak self] in self?.openMainWindow() },
            onClose: { [weak self] in self?.closePanel() }
        )
        let host = NSHostingView(rootView: view)
        // the panel keeps its size; the view would make it taller by the hidden title bar
        host.sizingOptions = []
        panel.contentView = host
        panel.onResignKey = { [weak self] in
            guard let self, !self.panelState.pinned else { return }
            self.closePanel()
        }
        return panel
    }

    private func place(_ panel: NSPanel, at anchor: Anchor) {
        let size = panel.frame.size
        let point: NSPoint
        var origin: NSPoint
        switch anchor {
        case .pointer:
            point = NSEvent.mouseLocation
            origin = NSPoint(x: point.x - 24, y: point.y - size.height - 18)
        case let .below(frame):
            point = NSPoint(x: frame.midX, y: frame.minY)
            origin = NSPoint(x: frame.midX - size.width / 2, y: frame.minY - size.height - 6)
        }
        guard let screen = NSScreen.screens.first(where: { NSMouseInRect(point, $0.frame, false) }) ?? NSScreen.main
        else { return panel.setFrameOrigin(origin) }
        let visible = screen.visibleFrame
        if case .pointer = anchor, origin.y < visible.minY + 8 { origin.y = point.y + 18 }
        origin.x = min(max(origin.x, visible.minX + 8), visible.maxX - size.width - 8)
        origin.y = min(max(origin.y, visible.minY + 8), visible.maxY - size.height - 8)
        panel.setFrameOrigin(origin)
    }

    /// Copies the translation and closes the panel, unless it is pinned.
    private func copyTranslation() {
        guard !model.output.isEmpty else { return }
        Platform.copy(model.output)
        if !panelState.pinned { closePanel() }
    }

    // -------------------------------------------------------------------------------------------------------------
    // Debug builds only

    #if DEBUG
    /// VNMT_QUICK_TEXT runs both Services menu entries with that text, in the pair VNMT_QUICK_PAIR (default
    /// en:zh-Hans), and logs a VNMT_SERVICE line for each, then VNMT_DONE; the panel stays open for a screenshot.
    private func runQuickCase() {
        let env = ProcessInfo.processInfo.environment
        guard let text = env["VNMT_QUICK_TEXT"] else { return }
        let pair = (env["VNMT_QUICK_PAIR"] ?? "en:zh-Hans").split(separator: ":").map(String.init)
        Task {
            while true {
                switch model.engine.state {
                case .ready: break
                case .failed, .noModel:
                    AppSetup.log("VNMT_DONE {\"error\":\"model not ready\"}")
                    return
                default:
                    try? await Task.sleep(nanoseconds: 100_000_000)
                    continue
                }
                break
            }
            if let source = pair.first { model.pick(.source, source) }
            if pair.count > 1 { model.pick(.target, pair[1]) }
            let board = NSPasteboard(name: NSPasteboard.Name("ai.voxnexus.mt.test"))
            board.clearContents()
            board.setString(text, forType: .string)
            var failure: NSString?
            translateAndReplace(board, userData: nil, error: &failure)
            AppSetup.log("VNMT_SERVICE " + Self.json(["action": "replace", "text": board.string(forType: .string) ?? "",
                                                       "error": failure.map { $0 as String } ?? ""]))
            board.clearContents()
            board.setString(text, forType: .string)
            translateSelection(board, userData: nil, error: &failure)
            for _ in 0..<300 {
                try? await Task.sleep(nanoseconds: 100_000_000)
                if !model.running && (model.result != nil || model.error != nil) { break }
            }
            AppSetup.log("VNMT_SERVICE " + Self.json(["action": "panel", "text": model.output,
                                                       "panel": panel?.isVisible == true]))
            AppSetup.log("VNMT_DONE {\"quick\":1}")
        }
    }

    private static func json(_ object: [String: Any]) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]) else { return "{}" }
        return String(decoding: data, as: UTF8.self)
    }
    #endif
}

/// The result of the engine call that a service request waits for (the module name tells it from the system
/// Translation framework's type).
private final class ResultBox: @unchecked Sendable {
    var value: VoxNexusMTCore.Translation?
}

/// Notices when another app copies something (the change count only, nothing is read), so that the shortcut can take
/// text copied in the last moments. Reading it may make macOS ask once whether the app may paste from other apps.
@MainActor
final class ClipboardWatch {
    /// How long copied text counts as just copied.
    static let fresh: TimeInterval = 30

    private var count = NSPasteboard.general.changeCount
    private var changedAt = Date.distantPast
    /// Copies made before the app started do not count.
    private var taken = NSPasteboard.general.changeCount
    private var timer: Timer?

    func start() {
        guard timer == nil else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.look() }
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    /// The text copied in another app within the last `fresh` seconds, once; nil otherwise.
    func take() -> String? {
        look()
        guard count != taken, count != Platform.copiedChangeCount,
              Date().timeIntervalSince(changedAt) <= Self.fresh else { return nil }
        taken = count
        guard let text = NSPasteboard.general.string(forType: .string), !text.isBlank else { return nil }
        return text
    }

    private func look() {
        let now = NSPasteboard.general.changeCount
        if now != count {
            count = now
            changedAt = Date()
        }
    }
}

private extension String {
    var isBlank: Bool { trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
}

/// Lets the Mac app's controller reach the main window: its window, and the SwiftUI actions that open a new main
/// window or the Settings window.
struct MacWindowBridge: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { WindowView() }

    func updateNSView(_ view: NSView, context: Context) {
        let openWindow = context.environment.openWindow
        let openSettings = context.environment.openSettings
        MacQuick.shared.openWindowAction = { openWindow(id: AppSetup.mainWindowID) }
        MacQuick.shared.openSettingsAction = { openSettings() }
    }

    private final class WindowView: NSView {
        private var closing: NSObjectProtocol?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard let window else { return }
            MacQuick.shared.mainWindow = window
            if let closing { NotificationCenter.default.removeObserver(closing) }
            closing = NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: window,
                                                             queue: .main) { note in
                MainActor.assumeIsolated {
                    if (note.object as? NSWindow) === MacQuick.shared.mainWindow { MacQuick.shared.mainWindow = nil }
                }
            }
        }
    }
}
#endif
