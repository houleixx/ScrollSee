import XCTest

final class TutorialTests: XCTestCase {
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
        app.launch()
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
        XCTAssertTrue(app.staticTexts["滑到想截的位置就可以停止，不用等通知。"].exists)
        XCTAssertTrue(app.descendants(matching: .any)["点屏幕顶部的红色标记，手动结束直播。"].exists)
        capture("Scroll")
        app.buttons["开始使用"].tap()
        XCTAssertTrue(app.buttons["使用教程"].waitForExistence(timeout: 4))
        app.terminate()
        app.launchArguments = ["-appAppearance", "dark"]
        app.launch()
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
            app.launch()
            XCTAssertTrue(app.buttons["appearanceMode"].waitForExistence(timeout: 5))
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
        assertCaptureHomeActionLayout(app)
        let home = XCTAttachment(screenshot: app.screenshot())
        home.name = "DarkHome"
        home.lifetime = .keepAlways
        add(home)
        app.terminate()
        app.launchArguments = ["-tutorialCompleted", "YES"]
        app.launch()
        XCTAssertTrue(appearance.waitForExistence(timeout: 8))
        waitForMode("深色，当前深色")
        choose("appearance-light", title: "浅色")
        waitForMode("浅色，当前浅色")
        assertCaptureHomeActionLayout(app)
        let lightHome = XCTAttachment(screenshot: app.screenshot())
        lightHome.name = "LightCaptureHome"
        lightHome.lifetime = .keepAlways
        add(lightHome)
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
    func testOpenRecentAndReopenEditedFrame() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-tutorialCompleted", "YES", "-recentFixture", "-appAppearance", "dark",
                               "-notificationStatusForUITests", "authorized"]
        app.launch()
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
    func testCropHandles() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-tutorialCompleted", "YES", "-toolbarFixture", "-appAppearance", "dark",
                               "-notificationStatusForUITests", "authorized"]
        app.launch()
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
    func testToolbarSwitching() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-tutorialCompleted", "YES", "-toolbarFixture", "-appAppearance", "dark",
                               "-notificationStatusForUITests", "authorized"]
        app.launch()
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
        app.launch()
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
        app.launch()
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
        let editing = XCTAttachment(screenshot: app.screenshot())
        editing.name = "WatermarkEditing"
        editing.lifetime = .keepAlways
        add(editing)
        app.buttons["finishWatermark"].tap()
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
}
#endif
