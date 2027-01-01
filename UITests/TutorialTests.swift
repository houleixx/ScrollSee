import XCTest

final class TutorialTests: XCTestCase {
    @MainActor
    private func launchInChinese(_ app: XCUIApplication) {
        if !app.launchArguments.contains("-appLanguage") {
            app.launchArguments += ["-appLanguage", "zh-Hans"]
        }
        app.launch()
    }

    @MainActor
    private func assertCaptureHomeActionLayout(_ app: XCUIApplication) {
        let start = app.buttons["开始滚动截图"]
        let lastStep = app.staticTexts["点顶部红色标记结束直播"]
        XCTAssertTrue(start.waitForExistence(timeout: 5))
        XCTAssertTrue(start.isHittable)
        XCTAssertTrue(lastStep.exists)
        XCTAssertGreaterThanOrEqual(start.frame.height, 44)
        XCTAssertGreaterThan(start.frame.width, app.frame.width * 0.65)
        XCTAssertGreaterThanOrEqual(start.frame.minY - lastStep.frame.maxY, 24,
                                    "教程和主按钮之间应有独立的分隔空间")
    }

    @MainActor
    func testLightPrimaryActions() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-resetTutorialForUITests", "-appAppearance", "light",
                               "-webCaptureFixture", "-notificationStatusForUITests", "authorized"]
        launchInChinese(app)
        func snapshot(_ name: String) {
            let shot = XCTAttachment(screenshot: app.screenshot())
            shot.name = name
            shot.lifetime = .keepAlways
            add(shot)
        }
        XCTAssertTrue(app.buttons["下一步"].waitForExistence(timeout: 10))
        snapshot("LightTutorial")
        app.buttons["跳过"].tap()
        XCTAssertTrue(app.buttons["开始滚动截图"].waitForExistence(timeout: 8))
        snapshot("LightHome")
        app.buttons["webCapture"].tap()
        let capture = app.buttons["截取整页"]
        XCTAssertTrue(capture.waitForExistence(timeout: 8))
        let enabled = XCTNSPredicateExpectation(predicate: NSPredicate(format: "enabled == true"), object: capture)
        XCTAssertEqual(XCTWaiter.wait(for: [enabled], timeout: 15), .completed)
        snapshot("LightWeb")
    }

    @MainActor
    func testFirstLaunchAndReplay() {
        let app = XCUIApplication()
        func capture(_ name: String) {
            let image = XCTAttachment(screenshot: app.screenshot())
            image.name = name
            image.lifetime = .keepAlways
            add(image)
        }
        app.launchArguments = ["-resetTutorialForUITests", "-appAppearance", "dark"]
        launchInChinese(app)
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
        XCTAssertTrue(app.staticTexts["滑到想截的位置就可以停止，不用等通知。"].exists)
        XCTAssertTrue(app.descendants(matching: .any)["点屏幕顶部的红色标记，手动结束直播。"].exists)
        capture("Scroll")
        app.buttons["开始使用"].tap()
        XCTAssertTrue(app.buttons["使用教程"].waitForExistence(timeout: 4))
        app.terminate()
        app.launchArguments = ["-appAppearance", "dark"]
        launchInChinese(app)
        XCTAssertTrue(app.buttons["使用教程"].waitForExistence(timeout: 6))
        let start = app.buttons["开始滚动截图"]
        XCTAssertTrue(start.isHittable)
        XCTAssertTrue(app.staticTexts["点下方按钮，再点「开始直播」"].exists)
        let stopHint = app.staticTexts["点顶部红色标记结束直播"]
        XCTAssertTrue(stopHint.exists)
        XCTAssertLessThanOrEqual(stopHint.frame.maxY, start.frame.minY)
        XCTAssertTrue(app.staticTexts["截图工具"].exists)
        XCTAssertTrue(app.buttons["webCapture"].isHittable)
        capture("Home")
        XCTAssertGreaterThan(start.frame.width, app.frame.width * 0.65)
        XCTAssertGreaterThan(app.buttons["使用教程"].frame.width, 60)
        app.buttons["使用教程"].tap()
        XCTAssertTrue(app.staticTexts["长按屏幕录制"].waitForExistence(timeout: 4))
        app.buttons["跳过"].tap()
        XCTAssertTrue(app.buttons["使用教程"].waitForExistence(timeout: 4))
        let guide = app.buttons["controlCenterTutorial"]
        let webGuide = app.buttons["webShareTutorial"]
        // A partially visible footer can be hittable behind the home indicator.
        let visibleBottom = app.frame.maxY - 44
        for _ in 0..<10 {
            if guide.isHittable && webGuide.isHittable && webGuide.frame.maxY <= visibleBottom { break }
            app.swipeUp()
        }
        XCTAssertTrue(guide.isHittable)
        XCTAssertTrue(webGuide.isHittable)
        capture("ControlCenterGuide")
        webGuide.tap()
        XCTAssertTrue(app.navigationBars["网页分享教程"].waitForExistence(timeout: 4))
        capture("WebShareGuide")
        app.navigationBars["网页分享教程"].buttons["完成"].tap()
        XCTAssertTrue(guide.waitForExistence(timeout: 4))
        guide.tap()
        XCTAssertTrue(app.staticTexts["长按屏幕录制"].waitForExistence(timeout: 4))
        app.buttons["跳过"].tap()
        XCTAssertTrue(guide.waitForExistence(timeout: 4))
    }
}

#if targetEnvironment(simulator)
extension TutorialTests {
    @MainActor
    func testNotificationButtonFollowsAuthorization() {
        let app = XCUIApplication()
        for status in ["denied", "authorized"] {
            app.launchArguments = ["-tutorialCompleted", "YES", "-notificationStatusForUITests", status]
            launchInChinese(app)
            XCTAssertTrue(app.buttons["settings"].waitForExistence(timeout: 5))
            XCTAssertTrue(app.buttons["使用教程"].exists)
            XCTAssertFalse(app.buttons["系统通知设置"].exists)
            let enable = app.buttons["开启完成通知"]
            if status == "denied" {
                XCTAssertTrue(enable.waitForExistence(timeout: 4))
                XCTAssertTrue(enable.isHittable)
            } else {
                XCTAssertFalse(enable.waitForExistence(timeout: 1))
            }
            app.terminate()
        }
    }
}
#endif

#if targetEnvironment(simulator)
extension TutorialTests {
    @MainActor
    func testLanguageSwitchPersists() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-tutorialCompleted", "YES", "-notificationStatusForUITests", "authorized",
                               "-AppleLanguages", "(zh-Hans)"]
        app.launch()
        func choose(_ language: String, title: String) {
            app.buttons["settings"].tap()
            let option = app.buttons["language-" + language]
            XCTAssertTrue(option.waitForExistence(timeout: 5))
            XCTAssertTrue(app.buttons["appearance-dark"].isHittable)
            option.tap()
            XCTAssertTrue(app.navigationBars[title].waitForExistence(timeout: 5))
            XCTAssertTrue(option.isSelected)
            app.navigationBars[title].buttons.firstMatch.tap()
        }
        choose("en", title: "Settings")
        XCTAssertTrue(app.buttons["Start Scrolling Capture"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Screenshot Tools"].exists)
        let home = XCTAttachment(screenshot: app.screenshot())
        home.name = "EnglishHome"
        home.lifetime = .keepAlways
        add(home)
        app.terminate()
        app.launch()
        XCTAssertTrue(app.buttons["User Guide"].waitForExistence(timeout: 5))
        app.buttons["User Guide"].tap()
        XCTAssertTrue(app.staticTexts["Hold Screen Recording"].waitForExistence(timeout: 5))
        app.buttons["Skip"].tap()
        choose("zh-Hans", title: "设置")
        XCTAssertTrue(app.buttons["开始滚动截图"].waitForExistence(timeout: 5))
        choose("system", title: "设置")
        XCTAssertTrue(app.staticTexts["截图工具"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testAppearanceSwitchPersists() {
        continueAfterFailure = false
        let app = XCUIApplication()
        // Appearance persistence is independent of notification permissions.
        // Use the existing authorized fixture, avoiding a SpringBoard prompt
        // swallowing the first tap when the simulator is starting up.
        app.launchArguments = ["-tutorialCompleted", "YES", "-resetAppearanceForUITests",
                               "-notificationStatusForUITests", "authorized"]
        launchInChinese(app)
        let settings = app.buttons["settings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 15))
        settings.tap()
        XCTAssertTrue(app.navigationBars["设置"].waitForExistence(timeout: 10))
        func verifySelection(_ mode: String) {
            let option = app.buttons["appearance-" + mode]
            XCTAssertTrue(option.waitForExistence(timeout: 10), "设置页面未显示外观选项：\(app.debugDescription)")
            XCTAssertTrue(option.isSelected)
        }
        func choose(_ mode: String) {
            app.buttons["appearance-" + mode].tap()
            verifySelection(mode)
            app.navigationBars["设置"].buttons.firstMatch.tap()
        }
        verifySelection("system")
        choose("dark")
        assertCaptureHomeActionLayout(app)
        let home = XCTAttachment(screenshot: app.screenshot())
        home.name = "DarkHome"
        home.lifetime = .keepAlways
        add(home)
        app.terminate()
        app.launchArguments = ["-tutorialCompleted", "YES", "-notificationStatusForUITests", "authorized"]
        launchInChinese(app)
        settings.tap()
        verifySelection("dark")
        choose("light")
        assertCaptureHomeActionLayout(app)
        let lightHome = XCTAttachment(screenshot: app.screenshot())
        lightHome.name = "LightCaptureHome"
        lightHome.lifetime = .keepAlways
        add(lightHome)
        app.terminate()
        launchInChinese(app)
        settings.tap()
        verifySelection("light")
        choose("system")
    }

    @MainActor
    func testOpenRecentAndReopenEditedFrame() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-tutorialCompleted", "YES", "-recentFixture", "-appAppearance", "dark",
                               "-notificationStatusForUITests", "authorized"]
        launchInChinese(app)
        let row = app.buttons["recentCapture"].firstMatch
        for attempt in 0..<3 {
            XCTAssertTrue(row.waitForExistence(timeout: 10))
            if !row.isHittable { app.swipeUp() }
            row.tap()
            let frames = app.buttons["frameTool"]
            XCTAssertTrue(frames.waitForExistence(timeout: 10))
            frames.tap()
            let silver = app.buttons["frame-silverPhone"]
            if attempt == 0 { silver.tap() }
            XCTAssertTrue(silver.isSelected)
            app.buttons["关闭"].tap()
        }
        XCTAssertTrue(row.waitForExistence(timeout: 5))
    }

    @MainActor
    func testDeletePreviewConfirmsAndRemovesRecent() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-tutorialCompleted", "YES", "-recentFixture", "-appAppearance", "dark",
                               "-notificationStatusForUITests", "authorized"]
        launchInChinese(app)
        let row = app.buttons["recentCapture"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        if !row.isHittable { app.swipeUp() }
        row.tap()
        let delete = app.buttons["deletePreview"]
        XCTAssertTrue(delete.waitForExistence(timeout: 15))
        XCTAssertTrue(app.buttons["frameTool"].waitForExistence(timeout: 15))
        delete.tap()
        let alert = app.alerts["删除这张截图？"]
        XCTAssertTrue(alert.waitForExistence(timeout: 5))
        alert.buttons["取消"].tap()
        XCTAssertTrue(delete.isHittable)
        delete.tap()
        XCTAssertTrue(alert.waitForExistence(timeout: 5))
        alert.buttons["删除"].tap()
        XCTAssertTrue(app.buttons["settings"].waitForExistence(timeout: 10))
        let removed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: row)
        XCTAssertEqual(XCTWaiter.wait(for: [removed], timeout: 10), .completed)
    }

    @MainActor
    func testCropHandles() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-tutorialCompleted", "YES", "-toolbarFixture", "-appAppearance", "dark",
                               "-notificationStatusForUITests", "authorized"]
        launchInChinese(app)
        let crop = app.buttons["裁剪"]
        XCTAssertTrue(crop.waitForExistence(timeout: 15))
        crop.tap()
        let reset = app.buttons["重置裁剪"]
        XCTAssertTrue(reset.waitForExistence(timeout: 4))
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "CropHandles"
        shot.lifetime = .keepAlways
        add(shot)
        for (name, offset) in [("顶部剪刀", 70), ("底部剪刀", -70)] {
            let handle = app.descendants(matching: .any)[name]
            XCTAssertTrue(handle.isHittable)
            let start = handle.coordinate(withNormalizedOffset: CGVector(dx: offset > 0 ? 0.1 : 0.9, dy: 0.5))
            let original = handle.frame.midY
            start.press(forDuration: 0.15, thenDragTo: start.withOffset(CGVector(dx: 0, dy: offset)))
            XCTAssertGreaterThan(abs(handle.frame.midY - original), 30)
            reset.tap()
            XCTAssertEqual(handle.frame.midY, original, accuracy: 2)
        }
    }

    @MainActor
    private func captureEnglish(_ app: XCUIApplication, _ screen: String) {
        let image = XCTAttachment(screenshot: app.screenshot())
        image.name = "English" + screen
        image.lifetime = .keepAlways
        add(image)
    }

    @MainActor
    func testEnglishScreens() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-tutorialCompleted", "YES", "-appLanguage", "en", "-appAppearance", "light",
                               "-notificationStatusForUITests", "authorized"]
        app.launch()
        XCTAssertTrue(app.buttons["settings"].waitForExistence(timeout: 8))
        captureEnglish(app, "Home")
        app.buttons["settings"].tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 4))
        XCTAssertTrue(app.buttons["language-en"].isSelected)
        XCTAssertTrue(app.buttons["appearance-dark"].isHittable)
        captureEnglish(app, "Settings")
        app.navigationBars["Settings"].buttons.firstMatch.tap()
        app.buttons["User Guide"].tap()
        for step in 1...3 {
            XCTAssertTrue(app.staticTexts["Step \(step) of 3"].waitForExistence(timeout: 5))
            captureEnglish(app, "Guide\(step)")
            app.buttons[step == 3 ? "Get Started" : "Next"].tap()
        }
        app.buttons["webCapture"].tap()
        XCTAssertTrue(app.navigationBars["Web Capture"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Capture Full Page"].exists)
        captureEnglish(app, "Web")
    }

    @MainActor
    func testEnglishEditor() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-tutorialCompleted", "YES", "-toolbarFixture", "-appLanguage", "system",
                               "-AppleLanguages", "(en)", "-notificationStatusForUITests", "authorized"]
        app.launch()
        XCTAssertTrue(app.buttons["frameTool"].waitForExistence(timeout: 15))
        XCTAssertEqual(app.buttons["frameTool"].label, "Frame")
        captureEnglish(app, "Editor")
        app.buttons["frameTool"].tap()
        XCTAssertTrue(app.staticTexts["Background"].waitForExistence(timeout: 5))
        app.buttons["frame-graphitePhone"].tap()
        captureEnglish(app, "Frame")
        XCTAssertTrue(app.buttons["watermarkTool"].isHittable)
        app.buttons["watermarkTool"].tap()
        XCTAssertEqual(app.switches["watermarkEnabled"].label, "Add Watermark")
        app.switches["watermarkEnabled"].tap()
        captureEnglish(app, "Watermark")
    }

    @MainActor
    func testToolbarSwitching() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-tutorialCompleted", "YES", "-toolbarFixture", "-appAppearance", "dark",
                               "-notificationStatusForUITests", "authorized"]
        launchInChinese(app)
        XCTAssertTrue(app.buttons["frameTool"].waitForExistence(timeout: 15))
        for name in ["裁剪", "遮挡", "标注", "frameTool", "watermarkTool", "watermarkTool", "裁剪", "裁剪"] {
            let tool = app.buttons[name]
            let expected = !tool.isSelected
            tool.tap()
            XCTAssertEqual(app.state, .runningForeground)
            XCTAssertEqual(tool.isSelected, expected)
            XCTAssertTrue(app.buttons["saveTool"].isHittable)
        }
    }

    @MainActor
    func testSilverFrameOnDarkImage() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-tutorialCompleted", "YES", "-toolbarFixture", "-appAppearance", "dark",
                               "-notificationStatusForUITests", "authorized"]
        launchInChinese(app)
        let frames = app.buttons["frameTool"]
        XCTAssertTrue(frames.waitForExistence(timeout: 12))
        frames.tap()
        XCTAssertTrue(app.staticTexts["背景"].exists)
        XCTAssertTrue(app.staticTexts["外壳"].exists)
        let silver = app.buttons["frame-silverPhone"]
        if !silver.isHittable { app.buttons["frame-mint"].swipeLeft() }
        silver.tap()
        XCTAssertTrue(app.buttons["无开孔"].waitForExistence(timeout: 4))
        XCTAssertTrue(app.buttons["无开孔"].isSelected)
        XCTAssertTrue(silver.isSelected)
        let image = XCTAttachment(screenshot: app.screenshot())
        image.name = "SilverFrame"
        image.lifetime = .keepAlways
        add(image)
        for (style, name) in [("刘海屏", "NotchFrame"), ("灵动岛", "IslandFrame")] {
            app.buttons[style].tap()
            XCTAssertTrue(app.buttons[style].isSelected)
            let shot = XCTAttachment(screenshot: app.screenshot())
            shot.name = name
            shot.lifetime = .keepAlways
            add(shot)
        }
        app.buttons["frame-white"].tap()
        XCTAssertFalse(app.buttons["无开孔"].exists)
    }

    @MainActor
    func testCustomWatermarkPicker() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-tutorialCompleted", "YES", "-toolbarFixture", "-appAppearance", "dark",
                               "-notificationStatusForUITests", "authorized"]
        launchInChinese(app)
        let tool = app.buttons["watermarkTool"]
        XCTAssertTrue(tool.waitForExistence(timeout: 15))
        tool.tap()
        app.switches["watermarkEnabled"].tap()
        let custom = app.descendants(matching: .any)["watermarkCustomColor"].firstMatch
        XCTAssertTrue(custom.waitForExistence(timeout: 5))
        XCTAssertTrue(custom.isHittable)
        XCTAssertTrue(app.buttons["watermarkColor-teal"].isSelected)
        let panel = XCTAttachment(screenshot: app.screenshot())
        panel.name = "CustomWatermark"
        panel.lifetime = .keepAlways
        add(panel)
        custom.tap()
        XCTAssertTrue(app.segmentedControls.firstMatch.waitForExistence(timeout: 5), app.debugDescription)
        let picker = XCTAttachment(screenshot: app.screenshot())
        picker.name = "SystemColorPicker"
        picker.lifetime = .keepAlways
        add(picker)
        XCTAssertEqual(app.state, .runningForeground)
    }

    @MainActor
    func testWebCaptureAndFrames() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-tutorialCompleted", "YES", "-webCaptureFixture", "-appAppearance", "dark"]
        launchInChinese(app)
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
        let toolbar = XCTAttachment(screenshot: app.screenshot())
        toolbar.name = "DarkToolbar"
        toolbar.lifetime = .keepAlways
        add(toolbar)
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
        XCTAssertTrue(watermark.descendants(matching: .any)["watermarkGlyph"].exists, "水印工具应使用 D 款斜纹图标")
        XCTAssertFalse(watermark.images["signature"].exists)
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
        // Tap the visible switch track rather than the nested accessibility wrapper's inferred hit point.
        toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.75, dy: 0.5)).tap()
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "value == %@", "1"), object: toggle)], timeout: 5), .completed,
                       "点击水印开关应真实开启水印")
        let field = app.textFields["watermarkText"]
        XCTAssertTrue(field.waitForExistence(timeout: 10), "开启水印后没有出现文字输入框：\(app.debugDescription)")
        XCTAssertEqual(toggle.value as? String, "1")
        XCTAssertEqual(field.value as? String, "ScrollSee")
        let image = XCTAttachment(screenshot: app.screenshot())
        image.name = "WebCapturePhoneFrame"
        image.lifetime = .keepAlways
        add(image)
        let teal = app.buttons["watermarkColor-teal"]
        XCTAssertTrue(teal.isSelected)
        app.buttons["watermarkColor-white"].tap()
        XCTAssertFalse(teal.isSelected)
        teal.tap()
        field.tap()
        let clear = app.buttons["清空水印文字"]
        XCTAssertTrue(clear.waitForExistence(timeout: 4))
        clear.tap()
        field.typeText("ScrollSee")
        let finish = app.buttons["finishWatermark"]
        XCTAssertTrue(finish.waitForExistence(timeout: 4))
        for name in ["teal", "white", "black", "mint", "red"] {
            XCTAssertTrue(app.buttons["watermarkColor-" + name].isHittable, "输入水印文字时应保留颜色选项")
        }
        XCTAssertTrue(app.descendants(matching: .any)["watermarkCustomColor"].firstMatch.isHittable)
        let editing = XCTAttachment(screenshot: app.screenshot())
        editing.name = "WatermarkEditing"
        editing.lifetime = .keepAlways
        add(editing)

        let preview = app.scrollViews["longImagePreview"]
        XCTAssertTrue(preview.waitForExistence(timeout: 5))
        XCTAssertTrue(preview.isHittable)
        preview.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.25)).tap()
        let dismissed = NSPredicate(format: "exists == false")
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: dismissed, object: finish)], timeout: 5), .completed,
                       "点击图片预览应结束水印输入")
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: dismissed, object: app.keyboards.firstMatch)], timeout: 5), .completed,
                       "结束输入后系统键盘应关闭")
        XCTAssertEqual(field.value as? String, "ScrollSee")

        field.tap()
        XCTAssertTrue(finish.waitForExistence(timeout: 4))
        let red = app.buttons["watermarkColor-red"]
        XCTAssertTrue(red.isHittable)
        red.tap()
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: dismissed, object: finish)], timeout: 5), .completed)
        XCTAssertTrue(red.isSelected)
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: dismissed, object: app.keyboards.firstMatch)], timeout: 5), .completed,
                       "结束输入后系统键盘应关闭")
        teal.tap()

        field.tap()
        XCTAssertTrue(finish.waitForExistence(timeout: 4))
        finish.tap()
        XCTAssertTrue(teal.waitForExistence(timeout: 4))
        XCTAssertEqual(field.value as? String, "ScrollSee")
        let copyButton = app.buttons["复制"]
        let shareButton = app.buttons["分享"]
        XCTAssertTrue(copyButton.isHittable && shareButton.isHittable)
        XCTAssertGreaterThanOrEqual(copyButton.frame.width, 44)
        XCTAssertEqual(copyButton.frame.width, shareButton.frame.width, accuracy: 1)
        XCTAssertEqual(copyButton.frame.midY, shareButton.frame.midY, accuracy: 1)
        copyButton.tap()
        let copied = XCTAttachment(screenshot: app.screenshot())
        copied.name = "CopyFeedback"
        copied.lifetime = .keepAlways
        add(copied)
        XCTAssertFalse(app.alerts.firstMatch.exists)
        shareButton.tap()
        let closeShare = app.buttons["header.closeButton"]
        XCTAssertTrue(closeShare.waitForExistence(timeout: 30), "系统分享面板未加载完成")
        closeShare.tap()
        XCTAssertTrue(closeShare.waitForNonExistence(timeout: 5))
        app.buttons["关闭"].tap()
        let recent = app.buttons["recentCapture"].firstMatch
        XCTAssertTrue(recent.waitForExistence(timeout: 8))
        if !recent.isHittable { app.swipeUp() }
        recent.tap()
        XCTAssertTrue(frames.waitForExistence(timeout: 5))
        XCTAssertTrue(copyButton.isEnabled)
        app.buttons["关闭"].tap()
    }
    @MainActor
    func testEdgeSwipeClosesPresentedScreens() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-tutorialCompleted", "YES", "-joinFixture", "-directionFixture",
                               "-webCaptureFixture", "-appAppearance", "dark",
                               "-notificationStatusForUITests", "authorized"]
        launchInChinese(app)

        func edgeSwipe(y: CGFloat = 0.38) {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.005, dy: y))
                .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.65, dy: y)))
        }
        func show(_ element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
            XCTAssertTrue(element.waitForExistence(timeout: 10), file: file, line: line)
            for _ in 0..<10 {
                if element.isHittable && element.frame.maxY < app.frame.maxY - 44 { break }
                app.swipeUp()
            }
            XCTAssertTrue(element.isHittable, file: file, line: line)
        }
        func closed(_ element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
            XCTAssertTrue(element.waitForNonExistence(timeout: 10),
                          "边缘右滑后页面仍未关闭", file: file, line: line)
        }

        let direction = app.staticTexts["选择拼接方式"]
        XCTAssertTrue(direction.waitForExistence(timeout: 10))
        edgeSwipe(y: 0.5)
        closed(direction)

        app.buttons["settings"].tap()
        let settings = app.navigationBars["设置"]
        XCTAssertTrue(settings.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["appearance-system"].waitForExistence(timeout: 5))
        edgeSwipe()
        closed(settings)

        let tutorial = app.buttons["使用教程"]
        show(tutorial)
        tutorial.tap()
        let tutorialPage = app.staticTexts["长按屏幕录制"]
        XCTAssertTrue(tutorialPage.waitForExistence(timeout: 5))
        app.buttons["下一步"].tap()
        let secondPage = app.staticTexts["选择 ScrollSee"]
        XCTAssertTrue(secondPage.waitForExistence(timeout: 5))
        // A swipe inside the page should page backward rather than dismiss.
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.45))
            .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.45)))
        XCTAssertTrue(tutorialPage.waitForExistence(timeout: 5))
        edgeSwipe()
        closed(tutorialPage)
        XCTAssertTrue(tutorial.waitForExistence(timeout: 5))

        let web = app.buttons["webCapture"]
        show(web)
        web.tap()
        let webBar = app.navigationBars["网页截图"]
        XCTAssertTrue(webBar.waitForExistence(timeout: 5))
        edgeSwipe()
        closed(webBar)

        let row = app.buttons["recentCapture"].firstMatch
        show(row)
        row.tap()
        let editorBar = app.navigationBars["长图预览"]
        XCTAssertTrue(editorBar.waitForExistence(timeout: 10))
        let join = app.buttons["接缝"]
        XCTAssertTrue(join.waitForExistence(timeout: 5))
        join.tap()
        let joinBar = app.navigationBars["调整拼接"]
        XCTAssertTrue(joinBar.waitForExistence(timeout: 10))
        // A horizontal drag within the seam editor must not close it.
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.30, dy: 0.5))
            .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.75, dy: 0.5)))
        XCTAssertTrue(joinBar.exists)
        edgeSwipe()
        closed(joinBar)
        XCTAssertTrue(editorBar.waitForExistence(timeout: 5))

        app.buttons["watermarkTool"].tap()
        let toggle = app.switches["watermarkEnabled"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 5))
        toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.75, dy: 0.5)).tap()
        let red = app.buttons["watermarkColor-red"]
        XCTAssertTrue(red.waitForExistence(timeout: 5))
        red.tap()
        XCTAssertTrue(red.isSelected)
        // Slowly drag a short distance, pause, and release. Native interactive
        // pop must cancel rather than treating any right swipe as a close.
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.005, dy: 0.38))
            .press(forDuration: 0.05,
                   thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.17, dy: 0.38)),
                   withVelocity: .slow, thenHoldForDuration: 0.5)
        XCTAssertTrue(editorBar.waitForExistence(timeout: 5), "取消交互式返回后应保留长图预览")
        XCTAssertTrue(red.isSelected, "取消交互式返回不应丢失编辑")
        edgeSwipe()
        closed(editorBar)

        // Edge closing follows the normal save-to-history path.
        show(row)
        row.tap()
        XCTAssertTrue(editorBar.waitForExistence(timeout: 10))
        app.buttons["watermarkTool"].tap()
        XCTAssertTrue(red.waitForExistence(timeout: 5))
        XCTAssertTrue(red.isSelected, "边缘返回后重新打开应保留红色水印")
        app.buttons["关闭"].tap()
        closed(editorBar)

        let webGuide = app.buttons["webShareTutorial"]
        show(webGuide)
        webGuide.tap()
        let guideBar = app.navigationBars["网页分享教程"]
        XCTAssertTrue(guideBar.waitForExistence(timeout: 5))
        // A system sheet may be inset from the physical screen edge on iOS 26.
        // Start inside its actual leading content edge, not in the dimming region.
        let guideContent = app.scrollViews["webShareGuideScroll"]
        XCTAssertTrue(guideContent.waitForExistence(timeout: 5))
        let sheet = guideContent.frame
        let y = min(sheet.midY, sheet.minY + 80)
        let origin = app.coordinate(withNormalizedOffset: .zero)
        let start = origin.withOffset(CGVector(dx: sheet.minX - app.frame.minX + 8, dy: y - app.frame.minY))
        let end = origin.withOffset(CGVector(dx: sheet.midX - app.frame.minX, dy: y - app.frame.minY))
        start.press(forDuration: 0.05, thenDragTo: end)
        closed(guideBar)
        XCTAssertTrue(webGuide.waitForExistence(timeout: 5))
    }

}
#endif
