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
    func testBellOpensSystemSettings() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-tutorialCompleted", "YES"]
        app.launch()
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let permission = springboard.alerts.firstMatch
        if permission.waitForExistence(timeout: 4) {
            let allow = permission.buttons.matching(NSPredicate(format: "label IN %@", ["允许", "Allow"])).firstMatch
            if allow.exists { allow.tap() }
        }
        let bell = app.buttons["系统通知设置"]
        XCTAssertTrue(bell.waitForExistence(timeout: 5))
        bell.tap()
        let settings = XCUIApplication(bundleIdentifier: "com.apple.Preferences")
        XCTAssertTrue(settings.wait(for: .runningForeground, timeout: 8))
        app.activate()
        XCTAssertTrue(bell.waitForExistence(timeout: 5))
    }
}
#endif

#if targetEnvironment(simulator)
extension TutorialTests {
    @MainActor
    func testAppearanceSwitchPersists() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-tutorialCompleted", "YES", "-resetAppearanceForUITests"]
        app.launch()
        let permission = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
        if permission.waitForExistence(timeout: 3) {
            let allow = permission.buttons.matching(NSPredicate(format: "label IN %@", ["允许", "Allow"])).firstMatch
            if allow.exists { allow.tap() }
        }
        let appearance = app.buttons["appearanceMode"]
        XCTAssertTrue(appearance.waitForExistence(timeout: 8))
        XCTAssertTrue(appearance.isHittable)
        XCTAssertTrue((appearance.value as? String)?.hasPrefix("跟随系统") == true)

        func choose(_ identifier: String, title: String) {
            appearance.tap()
            let identified = app.buttons[identifier]
            let option = identified.exists ? identified : app.buttons[title]
            XCTAssertTrue(option.waitForExistence(timeout: 5))
            option.tap()
        }
        func waitForMode(_ value: String) {
            let predicate = NSPredicate(format: "value == %@", value)
            XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: predicate, object: appearance)],
                                          timeout: 8), .completed)
        }
        choose("appearance-dark", title: "深色")
        waitForMode("深色，当前深色")
        app.terminate()
        app.launchArguments = ["-tutorialCompleted", "YES"]
        app.launch()
        XCTAssertTrue(appearance.waitForExistence(timeout: 8))
        waitForMode("深色，当前深色")
        choose("appearance-light", title: "浅色")
        waitForMode("浅色，当前浅色")
        app.terminate()
        app.launch()
        XCTAssertTrue(appearance.waitForExistence(timeout: 8))
        waitForMode("浅色，当前浅色")
        choose("appearance-system", title: "跟随系统")
        let system = NSPredicate(format: "value BEGINSWITH %@", "跟随系统")
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: system, object: appearance)],
                                      timeout: 8), .completed)
    }

    @MainActor
    func testWebCaptureAndFrames() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-tutorialCompleted", "YES", "-webCaptureFixture"]
        app.launch()
        let permission = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
        if permission.waitForExistence(timeout: 3) {
            let allow = permission.buttons.matching(NSPredicate(format: "label IN %@", ["允许", "Allow"])).firstMatch
            if allow.exists { allow.tap() }
        }
        let entry = app.buttons["webCapture"]
        XCTAssertTrue(entry.waitForExistence(timeout: 8))
        if !entry.isHittable { app.swipeUp() }
        entry.tap()
        let capture = app.buttons["截取整页"]
        XCTAssertTrue(capture.waitForExistence(timeout: 8))
        XCTAssertTrue(NSPredicate(format: "enabled == true").evaluate(with: capture)
            || XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "enabled == true"), object: capture)], timeout: 15) == .completed)
        capture.tap()
        XCTAssertTrue(app.navigationBars["长图预览"].waitForExistence(timeout: 45),
                      "网页截图未进入预览：\(app.debugDescription)")
        let frames = app.buttons["frameTool"]
        XCTAssertTrue(frames.waitForExistence(timeout: 10))
        frames.tap()
        let mint = app.buttons["frame-mint"]
        XCTAssertTrue(mint.waitForExistence(timeout: 5))
        mint.tap()
        let phone = app.buttons["frame-graphitePhone"]
        if !phone.isHittable { mint.swipeLeft() }
        XCTAssertTrue(phone.waitForExistence(timeout: 5))
        phone.tap()
        for title in ["宽", "窄", "标准"] {
            let choice = app.buttons[title]
            XCTAssertTrue(choice.waitForExistence(timeout: 5))
            XCTAssertTrue(choice.isHittable)
            choice.tap()
            XCTAssertTrue(choice.isSelected, "边框宽度选择应更新选中状态")
        }
        let notch = app.buttons["刘海屏"]
        XCTAssertTrue(notch.waitForExistence(timeout: 5))
        notch.tap()
        XCTAssertTrue(notch.isSelected)
        let island = app.buttons["灵动岛"]
        XCTAssertTrue(island.waitForExistence(timeout: 5))
        island.tap()
        XCTAssertTrue(island.isSelected)
        let watermark = app.buttons["watermarkTool"]
        XCTAssertTrue(watermark.waitForExistence(timeout: 5))
        let save = app.buttons["saveTool"]
        XCTAssertTrue(save.waitForExistence(timeout: 5))
        for tool in [app.buttons["裁剪"], app.buttons["遮挡"], app.buttons["标注"], frames, watermark] {
            XCTAssertTrue(tool.isHittable, "工具栏按钮应无需横向滚动即可点击")
        }
        XCTAssertTrue(save.isHittable)
        XCTAssertGreaterThanOrEqual(save.frame.minX - watermark.frame.maxX, 8,
                                     "水印与保存按钮需要保留独立间距")
        watermark.tap()
        let toggle = app.switches["watermarkEnabled"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(toggle.isHittable)
        XCTAssertEqual(toggle.value as? String, "0")
        toggle.tap()
        let field = app.textFields["watermarkText"]
        XCTAssertTrue(field.waitForExistence(timeout: 10), "开启水印后没有出现文字输入框：\(app.debugDescription)")
        XCTAssertEqual(toggle.value as? String, "1")
        XCTAssertEqual(field.value as? String, "ScrollSee")
        let image = XCTAttachment(screenshot: app.screenshot())
        image.name = "WebCapturePhoneFrame"
        image.lifetime = .keepAlways
        add(image)
        app.buttons["关闭"].tap()
        XCTAssertTrue(app.buttons["recentCapture"].firstMatch.waitForExistence(timeout: 8))
    }
}
#endif
