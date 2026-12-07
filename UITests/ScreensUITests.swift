import XCTest

/// The screens against the app's fake engine (VNMT_UI_TEST, debug builds), like the Android app's ScreensTest.
/// Screenshots are attached to the test results; CI exports them.
final class ScreensUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    // MARK: home

    @MainActor
    func testTranslatesCopiesAndSwaps() {
        let app = launch()
        waitFor(app, "vnmt.status", label: "Ready")
        XCTAssertTrue(element(app, "vnmt.from").label.contains(simplified))
        XCTAssertFalse(element(app, "vnmt.translate").isEnabled)
        element(app, "vnmt.swap").tap()
        type(app, meeting)
        XCTAssertTrue(element(app, "vnmt.translate").isEnabled)
        element(app, "vnmt.translate").tap()
        waitFor(app, "vnmt.output", label: "\u{4f1a}\u{8bae}\u{5df2}")
        waitFor(app, "vnmt.stats", label: "encode 26")
        waitFor(app, "vnmt.status", label: "Ready")
        screenshot(app, "home-light")
        element(app, "vnmt.copy").tap()
        XCTAssertTrue(app.staticTexts["Translation copied"].waitForExistence(timeout: 5))
        element(app, "vnmt.swap").tap()
        XCTAssertTrue((element(app, "vnmt.input").value as? String ?? "").contains("\u{4f1a}\u{8bae}\u{5df2}"))
        XCTAssertFalse(element(app, "vnmt.output").exists)
    }

    @MainActor
    func testRunningOffersStopAndLocksThePair() {
        let app = launch()
        waitFor(app, "vnmt.status", label: "Ready")
        // the fake engine streams texts with "slow" in them at 0.3 s a character: about 10 s here
        type(app, "a slow translation for the test")
        element(app, "vnmt.translate").tap()
        waitFor(app, "vnmt.status", label: "Translating")
        waitFor(app, "vnmt.translate", label: "Stop")
        XCTAssertFalse(element(app, "vnmt.swap").isEnabled)
        XCTAssertFalse(element(app, "vnmt.clear").isEnabled)
        element(app, "vnmt.translate").tap()
        waitFor(app, "vnmt.stats", label: "Stopped")
        waitFor(app, "vnmt.translate", label: "Translate")
        XCTAssertTrue(element(app, "vnmt.swap").isEnabled)
    }

    @MainActor
    func testAFailedLineKeepsTheLinesBefore() {
        let app = launch()
        waitFor(app, "vnmt.status", label: "Ready")
        type(app, "first line\nplease fail")
        element(app, "vnmt.translate").tap()
        waitFor(app, "vnmt.error", label: "Translation failed (inference failed: boom).")
        XCTAssertTrue(element(app, "vnmt.output").label.contains("FIRST LINE"))
        XCTAssertFalse(element(app, "vnmt.stats").exists)
    }

    @MainActor
    func testWithoutAModelTheAppOffersAnImport() {
        let app = launch("noModel")
        waitFor(app, "vnmt.status", label: "No model")
        XCTAssertFalse(element(app, "vnmt.translate").isEnabled)
        XCTAssertFalse(element(app, "vnmt.swap").isEnabled)
        XCTAssertTrue(element(app, "vnmt.modelLink").label.contains("Download it from Hugging Face"))
        XCTAssertTrue(element(app, "vnmt.import").isHittable)
        screenshot(app, "no-model")
    }

    @MainActor
    func testAFailedModelOffersRetryAndImport() {
        let app = launch("failed")
        waitFor(app, "vnmt.status", label: "Error")
        XCTAssertTrue(element(app, "vnmt.error").label.contains("The engine does not support this model"))
        XCTAssertTrue(element(app, "vnmt.import").exists)
        element(app, "vnmt.retry").tap()
        waitFor(app, "vnmt.status", label: "Error")
    }

    @MainActor
    func testDownloadsTheModelWithTheApp() {
        // the fake asset pack fails its first download after about 1 s (often before the app is on screen) and
        // takes 5 s for the second
        let app = launch("download")
        waitFor(app, "vnmt.error", label: "The model could not be downloaded")
        element(app, "vnmt.retry").tap()
        waitFor(app, "vnmt.status", label: "Downloading model")
        screenshot(app, "downloading")
        waitFor(app, "vnmt.status", label: "Ready")
        element(app, "vnmt.about").tap()
        let source = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS %@", "Apple-hosted asset pack v1")).firstMatch
        XCTAssertTrue(source.waitForExistence(timeout: 10))
        // the speech models' pack fails its first download as well: About says what the system said
        let problem = element(app, "vnmt.speechProblem")
        XCTAssertTrue(problem.waitForExistence(timeout: 20))
        XCTAssertEqual("Offline()", problem.label)
        element(app, "vnmt.licenses").tap()
        let terms = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Model: license")).firstMatch
        XCTAssertTrue(terms.waitForExistence(timeout: 10))
    }

    @MainActor
    func testSimplifiedChineseUi() {
        let app = launch(language: "zh-Hans", locale: "zh_CN")
        waitFor(app, "vnmt.status", label: "\u{5c31}\u{7eea}")
        XCTAssertEqual("\u{7ffb}\u{8bd1}", element(app, "vnmt.translate").label)
        XCTAssertTrue(app.staticTexts["\u{539f}\u{6587} \u{b7} \u{7b80}\u{4f53}\u{4e2d}\u{6587}"].exists)
        // strings that are not translated come from English
        XCTAssertEqual("VoxNexus MT", element(app, "vnmt.logo").label)
        screenshot(app, "home-zh-Hans")
        element(app, "vnmt.about").tap()
        let notice = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@",
                                                                           "Gemma is provided under"))
        XCTAssertTrue(notice.firstMatch.waitForExistence(timeout: 5))
    }

    @MainActor
    func testTraditionalChineseUi() {
        let app = launch(language: "zh-Hant", locale: "zh_TW")
        // the first launch in a new language can take long on a slow runner
        waitFor(app, "vnmt.status", label: "\u{5c31}\u{7dd2}", timeout: 60)
        XCTAssertEqual("\u{7ffb}\u{8b6f}", element(app, "vnmt.translate").label)
        // the card shows the endonym, the labels the name in the UI language
        XCTAssertTrue(element(app, "vnmt.from").label.contains(simplified))
        XCTAssertTrue(app.staticTexts["\u{539f}\u{6587} \u{b7} \u{7c21}\u{9ad4}\u{4e2d}\u{6587}"].exists)
    }

    @MainActor
    func testDarkTheme() {
        let app = launch()
        waitFor(app, "vnmt.status", label: "Ready")
        element(app, "vnmt.theme").tap()
        XCTAssertEqual("Light theme", element(app, "vnmt.theme").label)
        element(app, "vnmt.swap").tap()
        type(app, "Good morning, everyone.")
        element(app, "vnmt.translate").tap()
        waitFor(app, "vnmt.stats", label: "tok/s")
        screenshot(app, "home-dark")
    }

    /// The engine built for iOS with the real model: VNMT_MODEL (TEST_RUNNER_VNMT_MODEL for xcodebuild) names a model
    /// file on the Mac; skipped without it.
    @MainActor
    func testTranslatesWithTheRealModel() throws {
        guard let model = ProcessInfo.processInfo.environment["VNMT_MODEL"], !model.isEmpty else {
            throw XCTSkip("set TEST_RUNNER_VNMT_MODEL to a model file")
        }
        let app = XCUIApplication()
        app.launchEnvironment["VNMT_MODEL"] = model
        app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        waitFor(app, "vnmt.status", label: "Ready", timeout: 120)
        // English to Simplified Chinese (the pair is kept between runs)
        if !element(app, "vnmt.from").label.contains("English") { element(app, "vnmt.swap").tap() }
        type(app, "Good morning, everyone.")
        element(app, "vnmt.translate").tap()
        waitFor(app, "vnmt.stats", label: "tok/s", timeout: 60)
        XCTAssertTrue(element(app, "vnmt.output").label.contains("\u{65e9}\u{4e0a}\u{597d}"))
        screenshot(app, "real-model")
        element(app, "vnmt.about").tap()
        waitFor(app, "vnmt.privacy", label: "Everything stays")
        screenshot(app, "real-model-about")
    }

    // MARK: hold to speak

    /// The fake microphone "speaks" while the button is held and the fake recognizer hears "Good morning, everyone.",
    /// one word per 0.4 s; the release types the text and translates it.
    @MainActor
    func testHoldToSpeakTypesAndTranslates() {
        let app = launch()
        waitFor(app, "vnmt.status", label: "Ready")
        element(app, "vnmt.swap").tap()
        waitFor(app, "vnmt.from", label: "English")
        waitFor(app, "vnmt.hold", label: "Hold to speak")
        element(app, "vnmt.hold").press(forDuration: 1.8)
        waitFor(app, "vnmt.output", label: "\u{5927}\u{5bb6}\u{65e9}\u{4e0a}\u{597d}")
        waitFor(app, "vnmt.stats", label: "encode 26")
        XCTAssertEqual("Good morning, everyone.", element(app, "vnmt.input").value as? String)
        screenshot(app, "speech-result")
    }

    @MainActor
    func testATapOnTheSpeakButtonExplainsTheHold() {
        let app = launch()
        waitFor(app, "vnmt.status", label: "Ready")
        element(app, "vnmt.hold").tap()
        waitFor(app, "vnmt.error", label: "Keep holding the button while you speak.")
    }

    @MainActor
    func testOtherSourceLanguagesPointToTheVoxHubSdk() {
        let app = launch()
        waitFor(app, "vnmt.status", label: "Ready")
        element(app, "vnmt.from").tap()
        let search = element(app, "vnmt.search")
        XCTAssertTrue(search.waitForExistence(timeout: 20))
        search.tap()
        search.typeText("japan")
        element(app, "vnmt.lang.ja").tap()
        waitFor(app, "vnmt.hold", label: "Speech: Chinese and English")
        screenshot(app, "speech-other-language")
        element(app, "vnmt.hold").tap()
        let alert = app.alerts["Speech input in Japanese"]
        XCTAssertTrue(alert.waitForExistence(timeout: 10))
        XCTAssertTrue(alert.buttons["Apply for the VoxHub SDK"].exists)
        XCTAssertTrue(alert.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "www.voxnexus.ai/app/voxedge")).firstMatch.exists)
        screenshot(app, "speech-voxhub")
        alert.buttons["Close"].tap()
    }

    @MainActor
    func testWithoutASpeechModelTheButtonOffersAnImport() {
        let app = launch("noSpeechModel")
        waitFor(app, "vnmt.status", label: "Ready")
        element(app, "vnmt.hold").tap()
        let alert = app.alerts["No speech model yet"]
        XCTAssertTrue(alert.waitForExistence(timeout: 10))
        XCTAssertTrue(alert.buttons["Import speech model"].exists)
        alert.buttons["Close"].tap()
    }

    /// The speech runtime built for iOS with the real models: TEST_RUNNER_VNMT_MODEL, TEST_RUNNER_VNMT_SPEECH_MODELS (a
    /// folder with zh/ and en/) and TEST_RUNNER_VNMT_SPEECH_WAV (16 kHz mono speech, VNMT_SPEECH_PAIR its pair) name
    /// files on the Mac; the app recognizes the WAV file as a hold and translates it. Skipped without them.
    @MainActor
    func testRecognizesWithTheRealSpeechModel() throws {
        let env = ProcessInfo.processInfo.environment
        guard let model = env["VNMT_MODEL"], let speech = env["VNMT_SPEECH_MODELS"], let wav = env["VNMT_SPEECH_WAV"],
              !model.isEmpty, !speech.isEmpty, !wav.isEmpty
        else { throw XCTSkip("set TEST_RUNNER_VNMT_MODEL, TEST_RUNNER_VNMT_SPEECH_MODELS and TEST_RUNNER_VNMT_SPEECH_WAV") }
        let app = XCUIApplication()
        app.launchEnvironment["VNMT_MODEL"] = model
        app.launchEnvironment["VNMT_SPEECH_MODELS"] = speech
        app.launchEnvironment["VNMT_SPEECH_WAV"] = wav
        app.launchEnvironment["VNMT_SPEECH_PAIR"] = env["VNMT_SPEECH_PAIR"] ?? "zh-Hans:en"
        app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        waitFor(app, "vnmt.stats", label: "tok/s", timeout: 180)
        XCTAssertFalse((element(app, "vnmt.input").value as? String ?? "").isEmpty)
        XCTAssertFalse(element(app, "vnmt.output").label.isEmpty)
        screenshot(app, "real-speech")
    }

    // MARK: other pages

    @MainActor
    func testPickerSearchesAndPicks() {
        let app = launch()
        waitFor(app, "vnmt.status", label: "Ready")
        element(app, "vnmt.to").tap()
        let search = element(app, "vnmt.search")
        XCTAssertTrue(search.waitForExistence(timeout: 20))
        XCTAssertTrue(app.staticTexts["33 LANGUAGES"].exists)
        screenshot(app, "languages")
        search.tap()
        search.typeText("japan")
        XCTAssertTrue(element(app, "vnmt.lang.ja").waitForExistence(timeout: 20))
        XCTAssertFalse(element(app, "vnmt.lang.de").exists)
        element(app, "vnmt.lang.ja").tap()
        waitFor(app, "vnmt.to", label: "\u{65e5}\u{672c}\u{8a9e}")
    }

    @MainActor
    func testAboutShowsPrivacyTermsAndLicenses() {
        let app = launch()
        waitFor(app, "vnmt.status", label: "Ready")
        element(app, "vnmt.about").tap()
        waitFor(app, "vnmt.privacy", label: "Everything stays on this phone")
        let model = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@",
                                                                          "VoxNexus-MT-0.6B-Q4_0.gguf"))
        XCTAssertTrue(model.firstMatch.exists)
        XCTAssertTrue(element(app, "vnmt.modelLicense").label.contains("VoxNexus MT Community License 1.0"))
        screenshot(app, "about")
        element(app, "vnmt.licenses").tap()
        let entry = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "VoxNexus MT for iOS")).firstMatch
        XCTAssertTrue(entry.waitForExistence(timeout: 10))
        let text = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Permission is hereby granted"))
        // a tap while the page is still sliding in can get lost: tap again until the entry opens
        for _ in 0..<3 where !text.firstMatch.exists {
            waitUntilHittable(entry)
            entry.tap()
            _ = text.firstMatch.waitForExistence(timeout: 5)
        }
        XCTAssertTrue(text.firstMatch.exists)
        screenshot(app, "licenses")
        element(app, "vnmt.back").tap()
        XCTAssertTrue(element(app, "vnmt.privacy").waitForExistence(timeout: 5))
        element(app, "vnmt.back").tap()
        XCTAssertTrue(element(app, "vnmt.translate").waitForExistence(timeout: 5))
    }

    // MARK: helpers

    private let simplified = "\u{7b80}\u{4f53}\u{4e2d}\u{6587}"
    private let meeting = "The meeting has been moved to Thursday afternoon because the client's flight was delayed."

    @MainActor
    private func launch(_ mode: String = "ready", language: String = "en", locale: String = "en_US") -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["VNMT_UI_TEST"] = mode
        app.launchArguments += ["-AppleLanguages", "(\(language))", "-AppleLocale", locale]
        app.launch()
        return app
    }

    @MainActor
    private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    @MainActor
    private func type(_ app: XCUIApplication, _ text: String) {
        let input = element(app, "vnmt.input")
        XCTAssertTrue(input.waitForExistence(timeout: 5))
        input.tap()
        input.typeText(text)
    }

    /// Waits until the element exists and its label contains `label`; generous, as the CI runners are sometimes
    /// many times slower than usual.
    @MainActor
    private func waitFor(_ app: XCUIApplication, _ id: String, label: String, timeout: TimeInterval = 30,
                         file: StaticString = #filePath, line: UInt = #line) {
        // polled by hand: a predicate expectation on the element sometimes missed a label that was long there (CI
        // runs where the failure message showed the expected text)
        let e = element(app, id)
        let deadline = Date().addingTimeInterval(timeout)
        repeat {
            if e.exists && e.label.contains(label) { return }
            Thread.sleep(forTimeInterval: 0.5)
        } while Date() < deadline
        // what the screen showed, and whether the app was still running at all
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "failed-\(id)"
        shot.lifetime = .keepAlways
        add(shot)
        let status = element(app, "vnmt.status")
        let input = element(app, "vnmt.input")
        XCTFail("\(id): \"\(e.exists ? e.label : "missing")\" does not contain \"\(label)\" (app state \(app.state.rawValue), "
                + "status \"\(status.exists ? status.label : "missing")\", input \"\(input.exists ? (input.value as? String ?? "") : "missing")\")",
                file: file, line: line)
    }

    @MainActor
    private func waitUntilHittable(_ e: XCUIElement, timeout: TimeInterval = 10) {
        let hittable = XCTNSPredicateExpectation(predicate: NSPredicate(format: "hittable == true"), object: e)
        _ = XCTWaiter().wait(for: [hittable], timeout: timeout)
    }

    @MainActor
    private func screenshot(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }
}
