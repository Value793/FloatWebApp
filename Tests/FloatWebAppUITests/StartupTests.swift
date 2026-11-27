import XCTest

final class StartupTests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    func testColdLaunchAndRelaunchShowHomepage() {
        let app = application()
        app.launch()
        assertHomepage(app)
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "TrollStore homepage after cold launch"
        screenshot.lifetime = .keepAlways
        add(screenshot)
        app.terminate()
        app.launch()
        assertHomepage(app)
    }

    func testInvalidAddressShowsAlertWithoutStartingHelper() {
        let app = application()
        app.launch()
        assertHomepage(app)
        let address = app.textFields.firstMatch
        address.tap()
        let existing = address.value as? String ?? ""
        address.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: existing.count))
        address.typeText("http://" + XCUIKeyboardKey.return.rawValue)
        XCTAssertEqual(address.value as? String, "http://")
        app.buttons["开启悬浮窗"].tap()
        let alert = app.alerts["悬浮网页"]
        XCTAssertTrue(alert.waitForExistence(timeout: 5))
        XCTAssertTrue(alert.staticTexts["请输入有效的 http 或 https 网站地址"].exists)
        alert.buttons["知道了"].tap()
        XCTAssertEqual(app.state, .runningForeground)
    }

    func testCorruptPersistedDimensionsRecoverOnLaunch() {
        let app = application()
        app.launchArguments += ["-floatWidth", "1e309", "-floatHeight", "1e309"]
        app.launch()
        assertHomepage(app)
        XCTAssertTrue(app.staticTexts["宽度：300 pt"].exists)
        XCTAssertTrue(app.staticTexts["高度：450 pt"].exists)
    }

    private func application() -> XCUIApplication {
        let app = XCUIApplication()
        // Normal launch arguments must not be parsed as overlay config or HOME.
        app.launchArguments = ["-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        return app
    }

    private func assertHomepage(_ app: XCUIApplication) {
        XCTAssertTrue(app.navigationBars["悬浮网页 · 巨魔版"].waitForExistence(timeout: 20))
        XCTAssertTrue(app.staticTexts["作者：@ZX404"].exists)
        XCTAssertTrue(app.textFields.firstMatch.exists)
        XCTAssertTrue(app.buttons["开启悬浮窗"].exists)
        XCTAssertEqual(app.state, .runningForeground)
    }
}
