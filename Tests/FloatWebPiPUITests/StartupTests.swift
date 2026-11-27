import XCTest

final class StartupTests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    func testColdLaunchShowsHomepage() {
        let app = XCUIApplication()
        app.launch()
        assertHomepage(app)
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "PiP homepage after cold launch"
        screenshot.lifetime = .keepAlways
        add(screenshot)
        app.terminate()
        app.launch()
        assertHomepage(app)
    }

    func testViewportSettingsSurviveRelaunch() {
        let app = XCUIApplication()
        app.launch()
        assertHomepage(app)
        let width = app.textFields["网页视口宽度，240 至 1920 点"]
        let height = app.textFields["网页视口高度，160 至 1920 点"]
        replaceText(in: width, with: "420")
        replaceText(in: height, with: "640")
        app.buttons["应用尺寸"].tap()
        XCTAssertEqual(width.value as? String, "420")
        XCTAssertEqual(height.value as? String, "640")
        app.terminate()
        app.launch()
        assertHomepage(app)
        XCTAssertEqual(app.textFields["网页视口宽度，240 至 1920 点"].value as? String, "420")
        XCTAssertEqual(app.textFields["网页视口高度，160 至 1920 点"].value as? String, "640")
    }

    private func assertHomepage(_ app: XCUIApplication) {
        XCTAssertTrue(app.staticTexts["作者：@ZX404"].exists)
        XCTAssertTrue(app.staticTexts["网页画中画"].waitForExistence(timeout: 20))
        XCTAssertTrue(app.textFields["网页地址"].exists)
        XCTAssertTrue(app.buttons["应用尺寸"].exists)
        XCTAssertTrue(app.buttons["开始画中画"].exists)
        XCTAssertEqual(app.state, .runningForeground)
    }

    private func replaceText(in field: XCUIElement, with text: String) {
        XCTAssertTrue(field.exists)
        field.tap()
        let existing = field.value as? String ?? ""
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: existing.count))
        field.typeText(text)
    }
}
