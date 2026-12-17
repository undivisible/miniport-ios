import XCTest

final class MiniportHostTests: XCTestCase {
    @MainActor
    func testOneHostTwoAppsOfflineStateAndWidgetIsolation() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--minimal-ui-reset"]
        app.launch()
        capture("01-minimal-library", app)
        app.buttons["addApp"].tap()
        app.buttons["Developer connection"].tap()
        let local = app.switches["localHTTP"]
        toggle(local)
        let registry = app.textFields["codeRegistry"]
        registry.tap()
        registry.typeText("http://127.0.0.1:8787/Store")
        let source = app.textFields["appSource"]
        source.tap(); source.typeText("tally")
        app.buttons["findApp"].tap()
        XCTAssertTrue(app.buttons["saveApp"].waitForExistence(timeout: 15))
        capture("02-verified-native-package", app)
        app.buttons["saveApp"].tap()
        XCTAssertTrue(app.staticTexts["tallyCount"].waitForExistence(timeout: 10))
        XCTAssertEqual(app.staticTexts["tallyCount"].label, "0")
        app.buttons["Increase"].tap(); app.buttons["Increase"].tap()
        XCTAssertEqual(app.staticTexts["tallyCount"].label, "2")
        capture("03-native-inside-miniport", app)
        app.buttons["appSettings"].tap()
        XCTAssertEqual(app.switches["widgetPermission"].value as? String, "0")
        toggle(app.switches["widgetPermission"])
        app.buttons["Done"].tap()
        app.navigationBars.buttons.firstMatch.tap()

        app.buttons["addApp"].tap()
        app.textFields["appSource"].tap(); app.textFields["appSource"].typeText("pack")
        app.buttons["findApp"].tap()
        XCTAssertTrue(app.buttons["saveApp"].waitForExistence(timeout: 15))
        app.buttons["saveApp"].tap()
        XCTAssertTrue(app.webViews.buttons["Unpack everything"].waitForExistence(timeout: 15))
        app.webViews.buttons["Unpack everything"].tap()
        XCTAssertTrue(app.webViews.staticTexts["0 of 3 packed"].waitForExistence(timeout: 5))
        app.webViews.switches["Passport"].tap()
        XCTAssertTrue(app.webViews.staticTexts["1 of 3 packed"].waitForExistence(timeout: 5))
        capture("04-web-app-inside-miniport", app)
        app.buttons["appSettings"].tap()
        XCTAssertEqual(app.switches["widgetPermission"].value as? String, "0", "Tally's grant must not authorize Pack Light.")
        toggle(app.switches["widgetPermission"])
        app.buttons["Done"].tap()
        app.buttons["appSettings"].tap()
        app.buttons["Configure widgets"].tap()
        XCTAssertTrue(app.staticTexts["Small"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(
            format: "label == %@", "Pack Light, Ready for the next trip, 1, of 3 packed")).firstMatch.waitForExistence(timeout: 5),
            "The widget must render app-provided state rather than the package's initial snapshot.")
        capture("05-widgets-paper", app)
        app.buttons["Midnight"].tap(); capture("06-widgets-midnight", app)
        app.buttons["App color"].tap(); capture("07-widgets-app-color", app)
        app.swipeUp(); capture("08-widgets-medium", app)
        app.swipeUp(); capture("09-widgets-large-lockscreen", app)
        app.navigationBars.buttons.firstMatch.tap()
        toggle(app.switches["widgetPermission"])
        XCTAssertEqual(app.switches["widgetPermission"].value as? String, "0")
        app.buttons["Done"].tap()
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(app.buttons["open-pocket-tally"].waitForExistence(timeout: 5))
        capture("10-persistent-library", app)
        app.terminate()
        app.launchArguments = []
        app.launch()
        app.buttons["open-pocket-tally"].tap()
        XCTAssertEqual(app.staticTexts["tallyCount"].label, "2")
        app.buttons["appSettings"].tap()
        XCTAssertEqual(app.switches["widgetPermission"].value as? String, "1")
        app.buttons["Done"].tap()
        app.navigationBars.buttons.firstMatch.tap()
        app.buttons["open-pack-light"].tap()
        XCTAssertTrue(app.webViews.staticTexts["1 of 3 packed"].waitForExistence(timeout: 10))
        app.buttons["appSettings"].tap()
        XCTAssertEqual(app.switches["widgetPermission"].value as? String, "0", "Revocation must survive reopening.")
    }

    @MainActor private func toggle(_ element: XCUIElement) {
        element.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
    }

    @MainActor private func capture(_ name: String, _ app: XCUIApplication) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name; attachment.lifetime = .keepAlways; add(attachment)
    }
}
