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
    func testIncomeExpenseScopesSearchAndSavedEntryNavigation() {
        let app = openLedger()
        let scope = app.segmentedControls["ledger.kind"]
        let history = app.collectionViews["ledger.history"]
        let search = app.textFields["ledger.search"]
        let filter = app.buttons["ledger.filter"]
        let balance = app.staticTexts["ledger.balance"]
        let firstExpense = history.staticTexts["−¥12.50"]
        let income = history.staticTexts["+¥30.00"]
        let latestExpense = history.staticTexts["−¥3.25"]
        XCTAssertTrue(scope.waitForExistence(timeout: 12))
        XCTAssertTrue(scope.buttons["支出"].isSelected)
        addEntry(app, amount: "12.50", category: "正餐")
        XCTAssertTrue(firstExpense.waitForExistence(timeout: 5))

        filter.tap()
        XCTAssertTrue(app.buttons["正餐"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["工资"].exists)
        app.buttons["正餐"].tap()
        search.tap()
        search.typeText("nomatch")
        XCTAssertTrue(app.staticTexts["无匹配账单"].waitForExistence(timeout: 5))
        scope.buttons["收入"].tap()
        XCTAssertTrue(app.staticTexts["暂无收入账单"].waitForExistence(timeout: 5))
        XCTAssertNotEqual(search.value as? String, "nomatch")
        XCTAssertEqual(balance.label, "−¥12.50")
        filter.tap()
        XCTAssertTrue(app.buttons["工资"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["正餐"].exists)
        app.buttons["所有分类"].tap()
        scope.buttons["支出"].tap()
        XCTAssertTrue(firstExpense.waitForExistence(timeout: 5))

        // Saving an income while viewing expenses switches to the income list.
        addEntry(app, amount: "30.00", category: "工资", income: true)
        XCTAssertTrue(income.waitForExistence(timeout: 5))
        XCTAssertTrue(scope.buttons["收入"].isSelected)
        XCTAssertFalse(firstExpense.exists)
        XCTAssertEqual(balance.label, "¥17.50")
        let incomeScreenshot = XCTAttachment(screenshot: app.screenshot())
        incomeScreenshot.name = "收入明细"
        incomeScreenshot.lifetime = .keepAlways
        add(incomeScreenshot)

        // New entries still default to expenses, even when the income tab is active.
        addEntry(app, amount: "3.25", category: "交通")
        XCTAssertTrue(latestExpense.waitForExistence(timeout: 5))
        XCTAssertTrue(scope.buttons["支出"].isSelected)
        XCTAssertTrue(firstExpense.exists)
        XCTAssertLessThan(latestExpense.frame.minY, firstExpense.frame.minY)
        XCTAssertFalse(income.exists)
        XCTAssertEqual(balance.label, "¥14.25")
        let expenseScreenshot = XCTAttachment(screenshot: app.screenshot())
        expenseScreenshot.name = "支出明细"
        expenseScreenshot.lifetime = .keepAlways
        add(expenseScreenshot)

        filter.tap()
        app.buttons["交通"].tap()
        XCTAssertTrue(firstExpense.waitForNonExistence(timeout: 5))
        XCTAssertTrue(latestExpense.exists)
        scope.buttons["收入"].tap()
        XCTAssertTrue(income.waitForExistence(timeout: 5))
        XCTAssertEqual(balance.label, "¥14.25")
        scope.buttons["支出"].tap()
        XCTAssertTrue(firstExpense.waitForExistence(timeout: 5))
        scope.buttons["收入"].tap()
        XCTAssertTrue(income.waitForExistence(timeout: 5))
        app.terminate()
        app.launch()
        XCTAssertTrue(firstExpense.waitForExistence(timeout: 8))
        XCTAssertTrue(scope.buttons["支出"].isSelected)
        XCTAssertFalse(income.exists)
    }

    @MainActor
    private func addEntry(_ app: XCUIApplication, amount value: String, category: String, income: Bool = false) {
        app.buttons["ledger.add"].tap()
        let amount = app.textFields["entry.amount"]
        XCTAssertTrue(amount.waitForExistence(timeout: 5))
        let kind = app.segmentedControls["entry.kind"]
        XCTAssertTrue(kind.buttons["支出"].isSelected)
        if income { kind.buttons["收入"].tap() }
        amount.tap()
        amount.typeText(value)
        app.buttons["entry.category"].tap()
        XCTAssertTrue(app.buttons[category].waitForExistence(timeout: 5))
        app.buttons[category].tap()
        app.buttons["entry.save"].tap()
    }

    @MainActor
    func testSwipeAndEditorDeletionWithUndo() {
        let app = openLedger()
        XCTAssertTrue(app.buttons["ledger.add"].waitForExistence(timeout: 12))
        app.buttons["ledger.add"].tap()
        let amount = app.textFields["entry.amount"]
        XCTAssertTrue(amount.waitForExistence(timeout: 5))
        amount.tap()
        amount.typeText("19.87")
        app.buttons["entry.category"].tap()
        XCTAssertTrue(app.buttons["正餐"].waitForExistence(timeout: 5))
        app.buttons["正餐"].tap()
        app.buttons["entry.save"].tap()

        let row = app.collectionViews["ledger.history"].cells.firstMatch
        let amountText = row.staticTexts["−¥19.87"]
        let balance = app.staticTexts["ledger.balance"]
        let undo = app.buttons["撤销"]
        XCTAssertTrue(amountText.waitForExistence(timeout: 5))
        XCTAssertEqual(balance.label, "−¥19.87")

        // A long, fast swipe must reveal the action, without committing deletion.
        row.swipeLeft(velocity: .fast)
        let delete = app.buttons.matching(NSPredicate(format: "identifier == %@ OR label == %@", "ledger.delete", "删除")).firstMatch
        XCTAssertTrue(delete.waitForExistence(timeout: 5))
        XCTAssertEqual(balance.label, "−¥19.87")
        XCTAssertFalse(undo.exists)
        let detail = XCTAttachment(screenshot: app.screenshot())
        detail.name = "左滑仅显示删除按钮"
        detail.lifetime = .keepAlways
        add(detail)
        delete.tap()
        XCTAssertTrue(undo.waitForExistence(timeout: 3))
        XCTAssertTrue(amountText.waitForNonExistence(timeout: 2))
        XCTAssertFalse(app.alerts.firstMatch.exists)
        XCTAssertEqual(balance.label, "¥0.00")
        undo.tap()
        XCTAssertTrue(amountText.waitForExistence(timeout: 5))
        XCTAssertEqual(balance.label, "−¥19.87")

        row.tap()
        let editorDelete = app.buttons["entry.delete"]
        XCTAssertTrue(editorDelete.waitForExistence(timeout: 5))
        editorDelete.tap()
        XCTAssertTrue(undo.waitForExistence(timeout: 3))
        XCTAssertFalse(app.alerts.firstMatch.exists)
        XCTAssertTrue(amountText.waitForNonExistence(timeout: 2))
        XCTAssertTrue(undo.waitForNonExistence(timeout: 7))
        app.terminate()
        app.launch()
        XCTAssertTrue(app.staticTexts["暂无账单"].waitForExistence(timeout: 8))
        XCTAssertEqual(balance.label, "¥0.00")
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
    func testVisualRefreshAcrossPages() {
        let app = XCUIApplication()
        app.launchEnvironment["JIANZHANG_TEST_LEDGER"] = UUID().uuidString
        app.launchEnvironment["JIANZHANG_TEST_VISUAL"] = "1"
        app.launch()
        let history = app.collectionViews["ledger.history"]
        let expense = history.staticTexts["−¥36.50"]
        XCTAssertTrue(expense.waitForExistence(timeout: 12))
        let category = history.staticTexts["正餐"]
        let summary = app.staticTexts["本月结余"]
        XCTAssertEqual(category.frame.minX, summary.frame.minX, accuracy: 2)
        XCTAssertEqual(expense.frame.maxX, history.staticTexts["−¥8.00"].frame.maxX, accuracy: 2)
        snapshot(app, "visual-ledger")
        expense.tap()
        XCTAssertTrue(app.staticTexts["entry.submittedAt"].waitForExistence(timeout: 5))
        snapshot(app, "visual-editor")
        app.buttons["取消"].tap()
        let scope = app.segmentedControls["ledger.kind"]
        scope.buttons["收入"].tap()
        XCTAssertTrue(history.staticTexts["+¥5800.00"].waitForExistence(timeout: 5))
        snapshot(app, "visual-income")
        app.tabBars.buttons["统计"].tap()
        XCTAssertTrue(app.staticTexts["分类占比"].waitForExistence(timeout: 5))
        snapshot(app, "visual-statistics")
        let trend = app.staticTexts["时间趋势"]
        let scroll = app.scrollViews.firstMatch
        for _ in 0..<3 where !trend.isHittable { scroll.swipeUp() }
        XCTAssertTrue(trend.isHittable)
        scroll.swipeUp()
        snapshot(app, "visual-trend")
        app.tabBars.buttons["数据/设置"].tap()
        XCTAssertTrue(app.staticTexts["恢复备份"].waitForExistence(timeout: 5))
        snapshot(app, "visual-settings")
        app.buttons.containing(.staticText, identifier: "分类管理").firstMatch.tap()
        XCTAssertTrue(app.navigationBars["分类管理"].waitForExistence(timeout: 5))
        snapshot(app, "visual-categories")
    }

    @MainActor
    private func snapshot(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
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
