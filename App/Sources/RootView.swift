import AVFoundation
import SwiftUI
import UIKit
import UniformTypeIdentifiers
import VoxNexusMTCore

enum Route: Hashable {
    case pickSource, pickTarget, about, licenses
}

struct RootView: View {
    let model: TranslateModel
    @State private var path: [Route] = []
    @State private var importing = false
    @State private var importingSpeech = false
    @State private var toast: String?
    @State private var toastTask: Task<Void, Never>?
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        let colors = model.dark ? VoxColors.night : VoxColors.light
        NavigationStack(path: $path) {
            HomeScreen(
                model: model,
                onPickSource: { pick(.pickSource) },
                onPickTarget: { pick(.pickTarget) },
                onAbout: { path.append(.about) },
                onImport: { importing = true },
                onCopy: { copy() },
                onHoldStart: { holdStart() },
                onHoldEnd: { model.stopSpeech() }
            )
            .navigationDestination(for: Route.self) { route in
                destination(route)
            }
            .background(SwipeBack().frame(width: 0, height: 0))
        }
        .environment(\.vox, colors)
        .tint(colors.primary)
        .preferredColorScheme(model.dark ? .dark : .light)
        .fileImporter(isPresented: $importing, allowedContentTypes: [.item]) { result in
            guard case let .success(url) = result else { return }
            path.removeAll()
            model.importModel(
                from: url,
                access: { url.startAccessingSecurityScopedResource() },
                release: { url.stopAccessingSecurityScopedResource() }
            )
        }
        // the speech models come as zips; the Files app unpacks one into a folder with a tap
        .background(EmptyView().fileImporter(isPresented: $importingSpeech, allowedContentTypes: [.folder, .zip]) { result in
            guard case let .success(url) = result else { return }
            model.speechModels?.importModel(
                from: url,
                access: { url.startAccessingSecurityScopedResource() },
                release: { url.stopAccessingSecurityScopedResource() }
            )
        })
        .alert(dialogTitle, isPresented: Binding(get: { model.dialog != nil }, set: { if !$0 { model.dialog = nil } }),
               presenting: model.dialog) { dialog in
            dialogActions(dialog)
        } message: { dialog in
            Text(dialogMessage(dialog))
        }
        .onChange(of: scenePhase) { _, phase in
            // a hold ends when the app leaves the foreground, as if the finger had come up
            if phase != .active { model.stopSpeech() }
        }
        .onChange(of: model.speechModels?.importResult != nil) {
            guard let result = model.speechModels?.importResult else { return }
            model.speechModels?.importResult = nil
            switch result {
            case let .imported(m):
                show(L.s("speech_imported", Languages.localName(SpeechLanguages.code(m.language), ui: L.ui)))
                model.preloadSpeech()
            case let .failed(e):
                show(L.s("error_asr_import") + " " + L.text(Messages.asrModel(e)))
            }
        }
        .overlay(alignment: .bottom) {
            if let toast {
                VoxToast(text: toast)
                    .environment(\.vox, colors)
                    .transition(.opacity)
            }
        }
        .onChange(of: model.engine.importError != nil) {
            guard let error = model.engine.importError else { return }
            model.engine.importError = nil
            show(L.s("error_import") + " " + L.text(Messages.model(error)))
        }
        .task {
            model.engine.start()
            model.preloadSpeech()
            AppSetup.runTestCases(model)
            AppSetup.runSpeechCase(model)
        }
    }

    /// A press on the speak button: listen, or explain why not. A first press asks for the microphone; the user then
    /// holds again, knowing that it records.
    private func holdStart() {
        if let blocker = model.speechBlocker() {
            model.dialog = blocker
            return
        }
        if AppSetup.uiTest {
            model.startSpeech(source: AppSetup.makeAudioSource())
            return
        }
        switch AVAudioApplication.shared.recordPermission {
        case .granted:
            model.startSpeech(source: AppSetup.makeAudioSource())
        case .denied:
            model.micDenied()
        default:
            Task {
                if !(await AVAudioApplication.requestRecordPermission()) { model.micDenied() }
            }
        }
    }

    private var dialogTitle: String {
        switch model.dialog {
        case .unsupported: return L.s("voxhub_title", Languages.localName(model.pair.source, ui: L.ui))
        case .noModel: return L.s("no_asr_title")
        case .downloading:
            return model.speechModels?.download == .failed ? L.s("asr_download_failed_title") : L.s("asr_download_title")
        case .permission: return L.s("mic_title")
        case nil: return ""
        }
    }

    private func dialogMessage(_ dialog: SpeechDialog) -> String {
        let name = Languages.localName(model.pair.source, ui: L.ui)
        switch dialog {
        case .unsupported: return L.s("voxhub_body", name) + "\n\n" + Links.voxhubEmail
        case .noModel:
            let language = SpeechLanguages.model(model.pair.source) ?? SpeechLanguages.zh
            return L.s("no_asr_body", name, Links.asrZip(language), Links.asrModels[language] ?? "") + problemNote
        case .downloading:
            switch model.speechModels?.download {
            case let .running(progress): return L.s("asr_download_body", String(Int(progress * 100)))
            case .failed: return L.s("asr_download_failed_body") + problemNote
            case nil: return L.s("asr_download_body", "100")
            }
        case .permission: return L.s("mic_body")
        }
    }

    /// What the system said about the speech models' asset pack, below a dialog's text (SpeechModels.problem).
    private var problemNote: String {
        model.speechModels?.problem.map { "\n\n" + $0 } ?? ""
    }

    @ViewBuilder
    private func dialogActions(_ dialog: SpeechDialog) -> some View {
        switch dialog {
        case .unsupported:
            Button(L.s("voxhub_apply")) { applyForVoxHub() }
        case .noModel:
            Button(L.s("import_speech_model")) { importingSpeech = true }
            Button("Hugging Face") {
                let language = SpeechLanguages.model(model.pair.source) ?? SpeechLanguages.zh
                if let link = Links.asrModels[language], let url = URL(string: "https://\(link)") { openURL(url) }
            }
        case .downloading:
            EmptyView()
        case .permission:
            Button(L.s("open_settings")) {
                if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
            }
        }
        Button(L.s("close"), role: .cancel) {}
    }

    /// Opens an email to VoxNexus about the VoxHub SDK; without a mail app the address is copied instead.
    private func applyForVoxHub() {
        let subject = Links.voxhubSubject.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
        guard let url = URL(string: "mailto:\(Links.voxhubEmail)?subject=\(subject)") else { return }
        openURL(url) { accepted in
            if !accepted {
                UIPasteboard.general.string = Links.voxhubEmail
                show(L.s("voxhub_no_mail", Links.voxhubEmail))
            }
        }
    }

    @ViewBuilder
    private func destination(_ route: Route) -> some View {
        let languages = model.engine.state.info?.languages ?? []
        switch route {
        case .pickSource, .pickTarget:
            let side: LanguagePair.Side = route == .pickSource ? .source : .target
            LanguagePickerScreen(
                side: side,
                languages: languages,
                selected: side == .source ? model.pair.source : model.pair.target,
                other: side == .source ? model.pair.target : model.pair.source,
                onPick: { code in
                    model.pick(side, code)
                    path.removeAll()
                },
                onBack: { back() }
            )
        case .about:
            AboutScreen(model: model, onImport: { importing = true }, onLicenses: { path.append(.licenses) },
                        onBack: { back() }, onImportSpeech: { importingSpeech = true })
        case .licenses:
            LicensesScreen(modelTerms: model.engine.state.info?.modelTerms ?? [:],
                           speechModels: model.speechModels?.models ?? [:], onBack: { back() })
        }
    }

    /// The language pickers only open when a model is loaded and nothing is running.
    private func pick(_ route: Route) {
        if model.engine.state.isReady && !model.busy { path.append(route) }
    }

    private func back() {
        if !path.isEmpty { path.removeLast() }
    }

    private func copy() {
        UIPasteboard.general.string = model.output
        show(L.s("copied"))
    }

    private func show(_ text: String) {
        toastTask?.cancel()
        withAnimation { toast = text }
        toastTask = Task {
            try? await Task.sleep(nanoseconds: 2_500_000_000)
            if !Task.isCancelled { withAnimation { toast = nil } }
        }
    }
}

/// Keeps the swipe from the left edge going back although the pages hide the navigation bar: placed in the root
/// page, it becomes the delegate of the navigation controller's pop gesture.
struct SwipeBack: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> Controller { Controller() }

    func updateUIViewController(_ controller: Controller, context: Context) {}

    final class Controller: UIViewController, UIGestureRecognizerDelegate {
        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            navigationController?.interactivePopGestureRecognizer?.delegate = self
        }

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            (navigationController?.viewControllers.count ?? 0) > 1
        }
    }
}
