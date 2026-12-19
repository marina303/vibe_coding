import XCTest

final class JianZhangUITests: XCTestCase {
    override func setUpWithError() throws { continueAfterFailure = false }

    @MainActor
    func testDefaultLedgerOpensAndExportPickerAppears() {
        let app = XCUIApplication()
        app.launch()
        XCTAssertTrue(app.buttons["ledger.add"].waitForExistence(timeout: 12))
        app.tabBars.buttons["数据/设置"].tap()
        app.buttons.containing(.staticText, identifier: "创建备份").firstMatch.tap()
        let filename = app.textFields.matching(NSPredicate(format: "value BEGINSWITH %@", "简账备份-")).firstMatch
        if !filename.waitForExistence(timeout: 5) {
            let localFolder = app.cells["DOC.sidebar.item.我的iPhone"]
            XCTAssertTrue(localFolder.waitForExistence(timeout: 5))
            localFolder.tap()
        }
        XCTAssertTrue(filename.waitForExistence(timeout: 8))
    }

    @MainActor
    func testRecordSurvivesRelaunch() {
        let app = openLedger()
        let add = app.buttons["ledger.add"]
        XCTAssertTrue(add.waitForExistence(timeout: 12))
        add.tap()
        let amount = app.textFields["entry.amount"]
        XCTAssertTrue(amount.waitForExistence(timeout: 5))
        amount.tap()
        amount.typeText("12.50")
        app.buttons["entry.category"].tap()
        let lunch = app.buttons["正餐"]
        XCTAssertTrue(lunch.waitForExistence(timeout: 5))
        lunch.tap()
        app.buttons["entry.save"].tap()
        let savedAmount = app.collectionViews["ledger.history"].staticTexts["−¥12.50"]
        XCTAssertTrue(savedAmount.waitForExistence(timeout: 5))
        savedAmount.tap()
        let submittedAt = app.staticTexts["entry.submittedAt"]
        XCTAssertTrue(submittedAt.waitForExistence(timeout: 5))
        let originalTime = submittedAt.label
        XCTAssertTrue(originalTime.range(of: #"\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2}"#, options: .regularExpression) != nil)
        let detail = XCTAttachment(screenshot: app.screenshot())
        detail.name = "账单提交时间"
        detail.lifetime = .keepAlways
        self.add(detail)
        app.buttons["entry.save"].tap()
        XCTAssertTrue(savedAmount.waitForExistence(timeout: 5))
        app.terminate()
        app.launch()
        XCTAssertTrue(savedAmount.waitForExistence(timeout: 8))
        savedAmount.tap()
        XCTAssertTrue(submittedAt.waitForExistence(timeout: 5))
        XCTAssertEqual(submittedAt.label, originalTime)
        app.buttons["取消"].tap()
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "账单保存并重开"
        attachment.lifetime = .keepAlways
        self.add(attachment)
        app.tabBars.buttons["统计"].tap()
        XCTAssertTrue(app.staticTexts["分类占比"].waitForExistence(timeout: 5))
        app.tabBars.buttons["数据/设置"].tap()
        XCTAssertTrue(app.staticTexts["恢复备份"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testScrollToOldestWithFixedSummaryAndTabs() {
        let app = openLedger(longList: true)
        XCTAssertTrue(app.staticTexts["测试账单 60"].waitForExistence(timeout: 12))
        let summary = app.staticTexts["本月结余"]
        let originalPosition = summary.frame.minY
        let history = app.descendants(matching: .any)["ledger.history"].firstMatch
        XCTAssertTrue(history.exists)
        let oldest = app.staticTexts["测试账单 1"]
        for _ in 0..<16 where !oldest.isHittable { history.swipeUp(velocity: .fast) }
        XCTAssertTrue(oldest.isHittable)
        XCTAssertEqual(summary.frame.minY, originalPosition, accuracy: 1)
        XCTAssertTrue(app.tabBars.buttons["统计"].isHittable)
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "最早账单与固定摘要"
        attachment.lifetime = .keepAlways
        add(attachment)
        oldest.tap()
        XCTAssertTrue(app.navigationBars["编辑账单"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["entry.submittedAt"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["entry.submittedAt"].label.contains("未记录"))
    }

    @MainActor
    private func openLedger(longList: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["JIANZHANG_TEST_LEDGER"] = UUID().uuidString
        if longList { app.launchEnvironment["JIANZHANG_TEST_LONG_LIST"] = "1" }
        app.launch()
        return app
    }
}
