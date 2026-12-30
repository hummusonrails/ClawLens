import XCTest

@MainActor
final class ReaderFlowTests: XCTestCase {
    private func launch(_ flags: [String] = []) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"] + flags
        app.launch()
        return app
    }

    func testGuideStartsWithAnOfflineHandoffAndCanBeCancelled() {
        let app = launch(["-preview-second"])
        let choice = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Claude Duet")).firstMatch
        XCTAssertTrue(choice.waitForExistence(timeout: 15))
        choice.tap()
        let name = app.textFields["Display name"]
        XCTAssertTrue(name.waitForExistence(timeout: 6))
        XCTAssertEqual(name.value as? String, "Claude Duet")
        let route = app.buttons.matching(NSPredicate(format: "label CONTAINS %@ OR value == %@",
                                                     "Copy for another app", "Copy for another app")).firstMatch
        XCTAssertTrue(route.exists)
        app.buttons["Cancel"].tap()
        XCTAssertTrue(choice.waitForExistence(timeout: 6))
    }

    func testAudienceAndVoiceSharingStartOff() {
        let app = launch(["-preview-slides"])
        // The first accessibility snapshot on a fresh CI simulator can take over 15 seconds.
        let coldStartTimeout: TimeInterval = 30
        let stage = app.buttons["Present on two screens"]
        XCTAssertTrue(stage.waitForExistence(timeout: coldStartTimeout))
        // Let XCTest scroll the button into view, including at larger text sizes.
        stage.tap()
        let preview = app.buttons["Preview cards"]
        XCTAssertTrue(preview.wait(for: \.isHittable, toEqual: true, timeout: coldStartTimeout),
                      preview.exists ? "Preview cards never became tappable" : "Preview cards did not appear")
        preview.tap()
        for title in ["Allow voice access in Even AI", "Enable an audience screen"] {
            let toggle = app.switches[title].firstMatch
            XCTAssertTrue(toggle.waitForExistence(timeout: 6))
            XCTAssertEqual(toggle.value as? String, "0")
        }
        XCTAssertFalse(app.buttons["Start on this server"].exists)
    }

    func testScanCanBeReviewedWithoutSaving() {
        let app = launch(["-preview-scan"])
        let editor = app.textViews.firstMatch
        XCTAssertTrue(editor.waitForExistence(timeout: 35))
        XCTAssertTrue((editor.value as? String)?.localizedCaseInsensitiveContains("lighthouse") == true)
        app.buttons["Open reader"].tap()
        XCTAssertTrue(app.buttons["Save to shelf"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.buttons["Next card"].isEnabled)
        app.buttons["Next card"].tap()
        XCTAssertTrue(app.buttons["Previous card"].isEnabled)
        app.buttons["Close reader"].tap()
        XCTAssertTrue(app.buttons["featured-reading"].waitForExistence(timeout: 8))
        app.buttons["featured-reading"].tap()
        XCTAssertTrue(app.staticTexts["The blue hour"].waitForExistence(timeout: 8))
    }

    func testBlankScanIsNeverSilentlySkipped() {
        let app = launch(["-preview-batch"])
        let button = app.buttons["Open reader"]
        XCTAssertTrue(button.waitForExistence(timeout: 10))
        button.tap()
        let review = app.buttons["Review pages"]
        XCTAssertTrue(review.waitForExistence(timeout: 5))
        review.tap()
        XCTAssertTrue(app.staticTexts["Page 2 of 3"].waitForExistence(timeout: 6))
        app.buttons["Next scan"].tap()
        XCTAssertEqual(app.textViews.firstMatch.value as? String, "We arrived by the sea.")
        button.tap()
        app.buttons["Skip and open reader"].tap()
        XCTAssertTrue(app.buttons["Next card"].waitForExistence(timeout: 8))
        app.buttons["Next card"].tap()
        XCTAssertTrue(app.staticTexts["We arrived by the sea."].waitForExistence(timeout: 5))
    }

    func testRepairingBlankScanKeepsBothNeighbors() {
        let app = launch(["-preview-batch"])
        let next = app.buttons["Next scan"]
        XCTAssertTrue(next.waitForExistence(timeout: 10))
        next.tap()
        let editor = app.textViews.firstMatch
        editor.tap()
        editor.typeText("We walked south.")
        app.navigationBars.buttons["Done"].tap()
        app.buttons["Open reader"].tap()
        XCTAssertTrue(app.staticTexts["A path from the station."].waitForExistence(timeout: 8))
        for line in ["We walked south.", "We arrived by the sea."] {
            app.buttons["Next card"].tap()
            XCTAssertTrue(app.staticTexts[line].waitForExistence(timeout: 5))
        }
    }

    func testOfflineAnswerToGlassesOptions() {
        let app = launch()
        // iOS can put the tabs in a side toolbar on short displays.
        let ask = app.buttons["Ask"]
        XCTAssertTrue(ask.waitForExistence(timeout: 10))
        ask.tap()
        let example = app.buttons["See example answer"]
        if !example.isHittable { app.swipeUp() }
        example.tap()
        let reader = app.buttons["Open in reader"]
        if !reader.isHittable { app.swipeUp() }
        reader.tap()
        let actions = app.buttons["Use on G2"]
        XCTAssertTrue(actions.waitForExistence(timeout: 10))
        actions.tap()
        XCTAssertTrue(app.buttons["Save text to Files"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.buttons["Send as notification"].exists)
    }

    func testFoundCardIsTheStartOfAnOptionalPartialExport() {
        let app = launch(["-preview-reader"])
        let location = app.buttons["find-place"]
        XCTAssertTrue(location.waitForExistence(timeout: 12))
        location.tap()
        let search = app.textFields["Search this reading"]
        XCTAssertTrue(search.waitForExistence(timeout: 6))
        search.tap()
        search.typeText("bicycle")
        let match = app.buttons["found-card-4"]
        XCTAssertTrue(match.waitForExistence(timeout: 6))
        if !match.isHittable { app.swipeUp() }
        match.tap()
        let actions = app.buttons["Use on G2"]
        XCTAssertTrue(actions.waitForExistence(timeout: 6))
        actions.tap()
        let partial = app.switches["Start at card 4"]
        XCTAssertTrue(partial.waitForExistence(timeout: 6))
        XCTAssertEqual(partial.value as? String, "0")
    }

    func testChangingAddressClearsUnverifiedCredential() {
        let app = launch()
        XCTAssertTrue(app.buttons["Settings"].firstMatch.waitForExistence(timeout: 10))
        app.buttons["Settings"].firstMatch.tap()
        app.buttons["Connect OpenClaw"].tap()
        let address = app.textFields["Private HTTPS server address"]
        XCTAssertTrue(address.waitForExistence(timeout: 10))
        // Finish each edit before switching between URL and secure keyboards.
        let keyboard = app.keyboards.firstMatch
        address.tap()
        address.typeText("https://example.invalid\n")
        XCTAssertTrue(keyboard.waitForNonExistence(timeout: 10))
        let secret = app.secureTextFields.firstMatch
        let initial = secret.value as? String
        secret.tap()
        secret.typeText("synthetic\n")
        XCTAssertTrue(keyboard.waitForNonExistence(timeout: 10))
        XCTAssertNotEqual(secret.value as? String, initial)
        address.tap()
        address.typeText("/new")
        XCTAssertTrue((address.value as? String)?.contains("/new") == true)
        XCTAssertEqual(secret.value as? String, initial)
    }
}
