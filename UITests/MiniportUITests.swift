import XCTest

final class MiniportUITests: XCTestCase {
    @MainActor
    func testDeviceMissingGuestCertificate() throws {
        #if targetEnvironment(simulator)
        throw XCTSkip("Guest certificate preflight requires an iPhone without an imported certificate.")
        #else
        continueAfterFailure = false
        try XCTSkipUnless(ProcessInfo.processInfo.environment["MINIPORT_EXPECT_MISSING_CERTIFICATE"] == "1",
                          "Set TEST_RUNNER_MINIPORT_EXPECT_MISSING_CERTIFICATE=1 on an iPhone without a guest certificate.")
        let server = try XCTUnwrap(ProcessInfo.processInfo.environment["MINIPORT_DEVICE_IPA_SERVER"])
        let app = XCUIApplication()
        app.launch()
        for (artifact, bundleID) in [("PocketTally", "com.undivisible.miniport.demo.tally"),
                                     ("PackLight", "com.undivisible.miniport.demo.pack")] {
            var install = URLComponents(string: "livecontainer://install")!
            install.queryItems = [URLQueryItem(name: "url", value: server + "/" + artifact + ".ipa")]
            app.open(install.url!)
            if app.buttons["Abort Installation"].waitForExistence(timeout: 3) {
                app.buttons["Abort Installation"].tap()
            }
            let run = app.buttons["run-" + bundleID]
            XCTAssertTrue(run.waitForExistence(timeout: 30))
            reveal(run, in: app, up: false)
            run.tap()
            let explanation = app.alerts.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Native guest signing is not configured")).firstMatch
            XCTAssertTrue(explanation.waitForExistence(timeout: 5))
            screenshot("device-certificate-preflight-" + artifact, app)
            app.alerts.buttons["OK"].tap()
            XCTAssertTrue(run.isHittable, "Missing signing setup must leave the native library usable.")
        }
        #endif
    }

    @MainActor
    func testSignedDeviceNativeGuests() throws {
        #if targetEnvironment(simulator)
        throw XCTSkip("Native guest execution requires a signed physical iPhone.")
        #else
        continueAfterFailure = false
        let server = try XCTUnwrap(ProcessInfo.processInfo.environment["MINIPORT_DEVICE_IPA_SERVER"],
                                   "Set TEST_RUNNER_MINIPORT_DEVICE_IPA_SERVER to the Mac's device-IPA server URL.")
        let app = XCUIApplication()
        app.launch()
        for (artifact, bundleID, expectedIdentifier) in [
            ("PocketTally", "com.undivisible.miniport.demo.tally", "count"),
            ("PackLight", "com.undivisible.miniport.demo.pack", "packedCount")
        ] {
            var install = URLComponents(string: "livecontainer://install")!
            install.queryItems = [URLQueryItem(name: "url", value: server + "/" + artifact + ".ipa")]
            app.open(install.url!)
            if app.buttons["Abort Installation"].waitForExistence(timeout: 3) {
                app.buttons["Abort Installation"].tap()
            }
            let imported = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", bundleID)).firstMatch
            XCTAssertTrue(imported.waitForExistence(timeout: 30), "The device IPA must import successfully.")
            screenshot("device-import-" + artifact, app)
            let run = app.buttons["run-" + bundleID]
            reveal(run, in: app, up: false)
            run.tap()
            let launched = app.staticTexts[expectedIdentifier]
            let succeeded = launched.waitForExistence(timeout: 20)
            let launchCapture = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            launchCapture.name = "device-launch-" + artifact
            launchCapture.lifetime = .keepAlways
            add(launchCapture)
            XCTAssertTrue(succeeded, "Native guest did not reach its application UI. Inspect the device-launch attachment for the signing/JIT error.")
            if artifact == "PocketTally" {
                app.buttons["Reset count"].tap()
                app.buttons["Increase"].tap()
                XCTAssertEqual(launched.label, "1")
            } else {
                app.buttons["Unpack everything"].tap()
                app.switches["Passport"].tap()
                XCTAssertEqual(launched.label, "1 of 3 packed")
            }
            screenshot("device-interaction-" + artifact, app)
            app.terminate()
            app.launch()
        }
        #endif
    }

    @MainActor
    func testResolvedSourceAndRepeatedProjectLinks() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--miniport-ui-reset"]
        app.launch()
        let local = app.switches["allowLocalHTTP"]
        reveal(local, in: app, up: true)
        if local.value as? String == "0" {
            local.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        }
        XCTAssertEqual(local.value as? String, "1")
        app.launchArguments = []
        var source = URLComponents(string: "miniport://source")!
        source.queryItems = [URLQueryItem(name: "url", value: "http://127.0.0.1:8787/tally.json")]
        app.open(source.url!)
        XCTAssertTrue(app.buttons["saveProject"].waitForExistence(timeout: 10))
        let field = app.textFields["projectSource"]
        field.tap()
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: (field.value as? String)?.count ?? 0))
        field.typeText("http://127.0.0.1:8787/pack.json")
        app.buttons["saveProject"].tap()
        let tally = app.buttons["Pocket Tally, Crepus"]
        reveal(tally, in: app, up: false)
        XCTAssertTrue(tally.waitForExistence(timeout: 5))
        tally.tap()
        app.buttons["Refresh manifest"].tap()
        XCTAssertTrue(app.buttons["saveProject"].waitForExistence(timeout: 10))
        XCTAssertEqual(field.value as? String, "http://127.0.0.1:8787/tally.json",
                       "Saving reviewed content must retain its resolved source, not edited input.")
        app.buttons["saveProject"].tap()
        for _ in 0..<2 {
            app.open(URL(string: "miniport://app?id=pocket-tally")!)
            XCTAssertTrue(app.staticTexts["Reading this week"].waitForExistence(timeout: 10))
            app.navigationBars.buttons.firstMatch.tap()
        }
        screenshot("16-repeated-project-link", app)
    }

    @MainActor
    func testSimulatorNativeImportBoundary() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launch()
        for (artifact, bundleID) in [("PocketTally", "com.undivisible.miniport.demo.tally"),
                                     ("PackLight", "com.undivisible.miniport.demo.pack")] {
            app.open(URL(string: "livecontainer://install?url=http%3A%2F%2F127.0.0.1%3A8788%2F\(artifact).ipa")!)
            let open = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Open"]
            if open.waitForExistence(timeout: 2) { open.tap() }
            if app.buttons["Abort Installation"].waitForExistence(timeout: 3) { app.buttons["Abort Installation"].tap() }
            let imported = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", bundleID)).firstMatch
            XCTAssertTrue(imported.waitForExistence(timeout: 15), "The compiled IPA must appear in the native Apps library.")
        }
        screenshot("10-imported-native-examples", app)
        app.buttons["Run"].firstMatch.tap()
        let explanation = app.alerts.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "requires a signed Miniport installation")).firstMatch
        XCTAssertTrue(explanation.waitForExistence(timeout: 5), "Unsupported simulator execution must show a reason instead of crashing.")
        screenshot("11-native-device-required", app)
        app.alerts.buttons["OK"].tap()
    }

    @MainActor
    func testProjectsNativePreviewAndWidgetRevocation() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--miniport-ui-reset"]
        app.launch()
        XCTAssertTrue(app.textFields["projectSource"].waitForExistence(timeout: 15))
        screenshot("01-workspace", app)

        let local = app.switches["allowLocalHTTP"]
        app.swipeUp()
        XCTAssertTrue(local.waitForExistence(timeout: 5))
        if local.value as? String == "0" {
            local.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        }
        XCTAssertEqual(local.value as? String, "1")
        let registry = app.textFields["registryURL"]
        reveal(registry, in: app, up: true)
        registry.tap()
        registry.typeText("http://127.0.0.1:8787")
        reveal(app.textFields["projectSource"], in: app, up: false)
        add("tally", app: app)
        let tally = app.buttons["Pocket Tally, Crepus"]
        XCTAssertTrue(tally.waitForExistence(timeout: 5))
        tally.tap()
        app.buttons["preview-pocket-tally"].tap()
        XCTAssertTrue(app.staticTexts["Pocket Tally"].waitForExistence(timeout: 10))
        screenshot("02-crepus-tally", app)
        app.navigationBars.buttons.firstMatch.tap()

        add("pack", app: app)
        let pack = app.buttons["Pack Light, Crepus"]
        if !pack.isHittable { app.swipeUp() }
        XCTAssertTrue(pack.waitForExistence(timeout: 5))
        pack.tap()
        app.buttons["preview-pack-light"].tap()
        XCTAssertTrue(app.staticTexts["Pack Light"].waitForExistence(timeout: 10))
        screenshot("03-crepus-pack", app)
        app.swipeUp()
        let packingNotice = app.staticTexts["Static preview · sample packing list. Items cannot be checked off or edited."]
        XCTAssertTrue(packingNotice.isHittable, "Long native IR content must remain reachable by scrolling.")
        screenshot("15-crepus-pack-scrolled", app)
        app.navigationBars.buttons.firstMatch.tap()

        let packWidget = app.switches["widget-pack-light"]
        if !packWidget.isHittable { app.swipeUp() }
        XCTAssertTrue(packWidget.waitForExistence(timeout: 5))
        XCTAssertEqual(packWidget.value as? String, "0")
        packWidget.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        XCTAssertEqual(packWidget.value as? String, "1")
        if !tally.isHittable { app.swipeDown() }
        if !app.switches["widget-pocket-tally"].exists { tally.tap() }
        let tallyWidget = app.switches["widget-pocket-tally"]
        if !tallyWidget.isHittable { app.swipeUp() }
        XCTAssertEqual(tallyWidget.value as? String, "0", "One project's widget grant must not grant another.")
        screenshot("04-per-project-widget-grants", app)

        let gallery = app.buttons["Configure widgets"]
        reveal(gallery, in: app, up: true)
        gallery.tap()
        app.buttons["widgetAppPicker"].tap()
        app.buttons["Pack Light"].tap()
        screenshot("06-widgets-paper", app)
        app.buttons["Midnight"].tap()
        screenshot("07-widgets-midnight", app)
        app.buttons["App color"].tap()
        screenshot("08-widgets-app-color", app)
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.75))
            .press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.5)))
        screenshot("14-widgets-medium", app)
        app.swipeUp()
        screenshot("09-widgets-large-lock-screen", app)
        app.navigationBars.buttons.firstMatch.tap()
        reveal(packWidget, in: app, up: false)
        packWidget.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        XCTAssertEqual(packWidget.value as? String, "0")
        app.terminate()
        app.launchArguments = []
        app.launch()
        XCTAssertTrue(app.buttons["Pocket Tally, Crepus"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["Pack Light, Crepus"].exists)
        screenshot("05-persisted-library", app)
    }

    @MainActor
    private func reveal(_ element: XCUIElement, in app: XCUIApplication, up: Bool) {
        for _ in 0..<8 {
            if element.isHittable { return }
            if up { app.swipeUp() } else { app.swipeDown() }
        }
        XCTAssertTrue(element.isHittable)
    }

    @MainActor
    private func add(_ source: String, app: XCUIApplication) {
        let field = app.textFields["projectSource"]
        if !field.isHittable { app.swipeDown() }
        field.tap()
        if let text = field.value as? String, !text.isEmpty, text != field.placeholderValue {
            field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: text.count))
        }
        field.typeText(source)
        app.buttons["resolveProject"].tap()
        XCTAssertTrue(app.buttons["saveProject"].waitForExistence(timeout: 10))
        app.buttons["saveProject"].tap()
    }

    @MainActor
    private func screenshot(_ name: String, _ app: XCUIApplication) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
