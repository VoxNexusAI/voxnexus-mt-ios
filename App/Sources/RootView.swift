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
    @State private var toast: String?
    @State private var toastTask: Task<Void, Never>?

    var body: some View {
        let colors = model.dark ? VoxColors.night : VoxColors.light
        NavigationStack(path: $path) {
            HomeScreen(
                model: model,
                onPickSource: { pick(.pickSource) },
                onPickTarget: { pick(.pickTarget) },
                onAbout: { path.append(.about) },
                onImport: { importing = true },
                onCopy: { copy() }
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
            AppSetup.runTestCases(model)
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
                        onBack: { back() })
        case .licenses:
            LicensesScreen(modelTerms: model.engine.state.info?.modelTerms ?? [:], onBack: { back() })
        }
    }

    /// The language pickers only open when a model is loaded and nothing is running.
    private func pick(_ route: Route) {
        if model.engine.state.isReady && !model.running { path.append(route) }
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
