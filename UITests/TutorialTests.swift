import XCTest

final class TutorialTests: XCTestCase {
    @MainActor
    func testFirstLaunchAndReplay() {
        let app = XCUIApplication()
        func capture(_ name: String) {
            let image = XCTAttachment(screenshot: app.screenshot())
            image.name = name
            image.lifetime = .keepAlways
            add(image)
        }
        app.launchArguments = ["-resetTutorialForUITests"]
        app.launch()
        XCTAssertTrue(app.staticTexts["长按屏幕录制"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["第 1 步，共 3 步"].exists)
        capture("ControlCenter")
        app.buttons["下一步"].tap()
        XCTAssertTrue(app.staticTexts["选择 ScrollSee"].waitForExistence(timeout: 3))
        capture("Broadcast")
        app.buttons["上一步"].tap()
        XCTAssertTrue(app.staticTexts["长按屏幕录制"].waitForExistence(timeout: 3))
        app.buttons["下一步"].tap()
        app.buttons["下一步"].tap()
        XCTAssertTrue(app.staticTexts["慢慢向上滑动"].waitForExistence(timeout: 3))
        capture("Scroll")
        app.buttons["开始使用"].tap()
        XCTAssertTrue(app.buttons["使用教程"].waitForExistence(timeout: 4))
        app.terminate()
        app.launchArguments = []
        app.launch()
        XCTAssertTrue(app.buttons["使用教程"].waitForExistence(timeout: 6))
        let start = app.buttons["开始滚动截图"]
        XCTAssertTrue(start.isHittable)
        XCTAssertGreaterThan(start.frame.width, app.frame.width * 0.65)
        XCTAssertGreaterThan(app.buttons["使用教程"].frame.width, 60)
        app.buttons["使用教程"].tap()
        XCTAssertTrue(app.staticTexts["长按屏幕录制"].waitForExistence(timeout: 4))
        app.buttons["跳过"].tap()
        XCTAssertTrue(app.buttons["使用教程"].waitForExistence(timeout: 4))
    }
}

#if targetEnvironment(simulator)
extension TutorialTests {
    @MainActor
    func testNotificationTapReturnsToHome() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-tutorialCompleted", "YES"]
        app.launch()
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let permission = springboard.alerts.firstMatch
        if permission.waitForExistence(timeout: 4) {
            let allow = permission.buttons.matching(NSPredicate(format: "label IN %@", ["允许", "Allow"])).firstMatch
            if allow.exists { allow.tap() }
        }
        let bell = app.buttons["通知"]
        try XCTSkipUnless(bell.waitForExistence(timeout: 5), "Requires an idle home screen with banner permission")
        bell.tap()
        app.buttons["发送测试通知（5 秒后）"].tap()
        XCUIDevice.shared.press(.home)
        let title = springboard.staticTexts["ScrollSee 通知测试"]
        XCTAssertTrue(title.waitForExistence(timeout: 10))
        title.tap()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 5))
        XCTAssertTrue(bell.waitForExistence(timeout: 5))
        app.buttons["使用教程"].tap()
        XCTAssertTrue(app.buttons["跳过"].waitForExistence(timeout: 4))
        app.buttons["跳过"].tap()
    }
}
#endif
