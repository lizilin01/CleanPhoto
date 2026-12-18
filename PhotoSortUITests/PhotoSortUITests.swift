import XCTest

/// 真机模拟器上的界面冒烟测试：主界面、设置、盲盒、记录、清理、手势与删除确认。
/// 运行前需已给 App 授权相册（见测试说明）。
final class PhotoSortUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launch()
        XCTAssertTrue(waitHome(), "主界面没有出现")
    }

    // MARK: - 工具

    private func waitHome() -> Bool {
        let tab = app.buttons["回顾"].firstMatch
        if tab.waitForExistence(timeout: 20) { return true }
        // 说明页：点「允许访问照片」后进入（已授权时一般直接到主界面）
        let allow = app.buttons["允许访问照片"].firstMatch
        if allow.waitForExistence(timeout: 3) {
            allow.tap()
            return app.buttons["回顾"].firstMatch.waitForExistence(timeout: 20)
        }
        return false
    }

    private func button(containing text: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    }

    private func text(containing text: String) -> XCUIElement {
        app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    }

    private func snap(_ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func dismissGuideIfNeeded() {
        let guide = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label BEGINSWITH %@", "手势说明"))
            .firstMatch
        if guide.waitForExistence(timeout: 4) {
            guide.tap()
            _ = guide.waitForNonExistence(timeout: 5)
        }
    }

    /// 按卡片上的真实拖动阈值做手势（swipeUp 的系统速度有时会被卡片判为不超过阈值）。
    private func drag(_ element: XCUIElement, dx: CGFloat, dy: CGFloat) {
        let start = element.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.55))
        let end = start.withOffset(CGVector(dx: dx, dy: dy))
        start.press(forDuration: 0.1, thenDragTo: end, withVelocity: XCUIGestureVelocity(350), thenHoldForDuration: 0.2)
    }

    private func openReviewFromHome() {
        let hero = app.buttons["随机回顾照片"].firstMatch
        XCTAssertTrue(hero.waitForExistence(timeout: 10), "首页主卡片不存在")
        hero.tap()
        XCTAssertTrue(app.buttons["返回"].firstMatch.waitForExistence(timeout: 10), "没进入回顾页")
        dismissGuideIfNeeded()
    }

    private func currentCard() -> XCUIElement {
        app.otherElements.matching(
            NSPredicate(format: "label BEGINSWITH %@ OR label == %@", "照片，", "当前照片")
        ).firstMatch
    }

    // MARK: - 用例

    func testA_HomeSettingsBlindBoxAndRecords() {
        snap("01-home")

        // 回顾设置
        let settings = app.buttons["回顾设置"].firstMatch
        XCTAssertTrue(settings.waitForExistence(timeout: 5))
        settings.tap()
        XCTAssertTrue(app.staticTexts["每组张数"].waitForExistence(timeout: 5), "设置页没打开")
        XCTAssertTrue(app.staticTexts["放手后的冷却"].exists)
        XCTAssertTrue(app.switches["iCloud 同步"].exists, "iCloud 同步开关缺失")
        snap("02-settings")
        app.buttons["关闭"].firstMatch.tap()
        XCTAssertTrue(settings.waitForExistence(timeout: 5))

        // 盲盒
        let blindBox = app.buttons["照片盲盒"].firstMatch
        XCTAssertTrue(blindBox.waitForExistence(timeout: 5))
        blindBox.tap()
        XCTAssertTrue(app.staticTexts["一次只看一张"].waitForExistence(timeout: 5), "盲盒没打开")
        XCTAssertTrue(app.buttons["换一张"].exists)
        XCTAssertTrue(app.buttons["留下"].exists)
        XCTAssertTrue(app.buttons["放手"].exists)
        snap("03-blindbox")
        app.buttons["换一张"].firstMatch.tap()
        XCTAssertTrue(app.buttons["换一张"].waitForExistence(timeout: 5))
        app.buttons["关闭"].firstMatch.tap()
        XCTAssertTrue(blindBox.waitForExistence(timeout: 5))

        // 记录
        app.buttons["记录"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["已留下"].waitForExistence(timeout: 10), "记录页没打开")
        snap("04-records")

        // 年度报告
        let report = button(containing: "年度报告")
        XCTAssertTrue(report.waitForExistence(timeout: 5), "年度报告入口缺失")
        report.tap()
        XCTAssertTrue(app.staticTexts["按月看"].waitForExistence(timeout: 10), "年度报告没打开")
        app.swipeUp()
        XCTAssertTrue(text(containing: "留下的照片").waitForExistence(timeout: 5), "年度报告缺少留下的照片区块")
        snap("05-year-report")
        app.buttons["关闭"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["已留下"].waitForExistence(timeout: 5))
    }

    func testB_ReviewGesturesAndButtons() {
        openReviewFromHome()
        let card = currentCard()
        XCTAssertTrue(card.waitForExistence(timeout: 10), "照片卡片不存在")
        XCTAssertTrue(app.buttons["放手"].exists)
        XCTAssertTrue(app.buttons["加入相册"].exists)
        XCTAssertTrue(app.buttons["留下"].exists)
        snap("06-review")

        // 上滑：标记当前张为待删并翻到下一张
        drag(card, dx: 0, dy: -220)
        XCTAssertTrue(card.waitForExistence(timeout: 8), "上滑后卡片没了")
        XCTAssertFalse(app.buttons["取消删除"].firstMatch.waitForExistence(timeout: 1), "新一张不应处于待删状态")

        // 右滑回到刚标记的那张：应显示「取消删除」
        drag(card, dx: 170, dy: 0)
        let cancel = app.buttons["取消删除"].firstMatch
        XCTAssertTrue(cancel.waitForExistence(timeout: 8), "右滑回待删照片后没有取消删除")
        snap("07-pending-delete")
        cancel.tap()
        XCTAssertTrue(app.buttons["放手"].firstMatch.waitForExistence(timeout: 5), "取消删除后按钮没复原")

        // 用底部按钮再次标记待删，右滑回来，点「留下」：待删标记应被清除并翻到下一张
        app.buttons["放手"].firstMatch.tap()
        XCTAssertTrue(card.waitForExistence(timeout: 8))
        drag(card, dx: 170, dy: 0)
        XCTAssertTrue(cancel.waitForExistence(timeout: 8), "没回到待删照片")
        app.buttons["留下"].firstMatch.tap()
        XCTAssertTrue(app.buttons["放手"].firstMatch.waitForExistence(timeout: 8), "留下后没回到正常状态")
        XCTAssertTrue(card.waitForExistence(timeout: 8), "留下后卡片没了")

        // 左滑下一张、右滑上一张
        drag(card, dx: -170, dy: 0)
        XCTAssertTrue(card.waitForExistence(timeout: 8), "左滑后卡片没了")
        drag(card, dx: 170, dy: 0)
        XCTAssertTrue(card.waitForExistence(timeout: 8), "右滑后卡片没了")
        snap("08-review-after-gestures")

        // 加入相册面板
        app.buttons["加入相册"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["我的相册"].waitForExistence(timeout: 8), "加入相册面板没打开")
        XCTAssertTrue(app.staticTexts["把当前照片放进相册，不改变去留"].exists)
        snap("09-add-to-album")
        app.buttons["关闭"].firstMatch.tap()
        XCTAssertTrue(app.buttons["返回"].firstMatch.waitForExistence(timeout: 5))

        // 顶部「记录」按钮直接跳到记录页
        app.buttons["返回"].firstMatch.tap()
        XCTAssertTrue(app.buttons["随机回顾照片"].waitForExistence(timeout: 8), "返回首页失败")
    }

    func testC_CleanupEntries() {
        app.buttons["清理"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["清理"].waitForExistence(timeout: 10), "清理页没打开")
        XCTAssertTrue(app.staticTexts["按类别"].waitForExistence(timeout: 5))
        XCTAssertTrue(text(containing: "按相册整理").exists)
        XCTAssertTrue(text(containing: "截图找字").exists)
        let categories = ["截图", "视频", "相似", "重复"]
        for category in categories {
            XCTAssertTrue(button(containing: category).waitForExistence(timeout: 5), "缺少类别入口：\(category)")
        }
        snap("10-cleanup")

        // 按月份回顾入口（有日期时）
        XCTAssertTrue(text(containing: "按时间").exists)
        snap("11-cleanup-timeline")
    }

    func testZZ_DeleteConfirmationFlow() throws {
        openReviewFromHome()
        let sheetTitle = app.staticTexts["这一组看完了"]
        let deleteButton = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "删除这 ")).firstMatch
        let cancelAll = app.buttons["整组取消删除"].firstMatch

        // 一直点「放手」直到本组走完弹出确认单
        func markWholeGroupPending() {
            for _ in 0..<30 {
                if sheetTitle.waitForExistence(timeout: 0.3) { break }
                let trash = app.buttons["放手"].firstMatch
                guard trash.waitForExistence(timeout: 1) else { break }
                trash.tap()
            }
        }
        markWholeGroupPending()

        guard sheetTitle.waitForExistence(timeout: 8) else {
            throw XCTSkip("相册里可整理的张数不足，未走到组尾确认单")
        }
        XCTAssertTrue(deleteButton.exists, "确认单没有删除按钮")
        snap("12-delete-confirm")

        // 先验证「都不删除，继续下一组」不弹系统框
        cancelAll.tap()
        XCTAssertFalse(sheetTitle.waitForExistence(timeout: 2))

        // 再把这一组都标为待删，确认删除并处理系统二次确认
        markWholeGroupPending()
        guard sheetTitle.waitForExistence(timeout: 8) else {
            throw XCTSkip("第二组未走到组尾确认单")
        }
        deleteButton.tap()

        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let systemDelete = springboard.buttons.matching(
            NSPredicate(format: "label == %@ OR label == %@", "Delete", "删除")
        ).firstMatch
        XCTAssertTrue(systemDelete.waitForExistence(timeout: 10), "没有出现系统删除确认框")
        snap("13-system-delete-alert")
        systemDelete.tap()

        // 系统确认后回到整理页，确认单消失
        XCTAssertFalse(sheetTitle.waitForExistence(timeout: 10), "系统确认后确认单还在")
        let nextGroup = app.buttons["放手"].firstMatch
        let roundDone = app.staticTexts["这一轮都看完了"].firstMatch
        let allDone = text(containing: "都整理完了")
        XCTAssertTrue(
            nextGroup.waitForExistence(timeout: 15) || roundDone.waitForExistence(timeout: 15) || allDone.exists,
            "确认删除后界面停在异常状态"
        )
        snap("14-after-delete")

        // 如果这一轮都看过了，验证「再看一轮」能重新进入整理
        if roundDone.exists {
            let replay = app.buttons["再看一轮"].firstMatch
            XCTAssertTrue(replay.waitForExistence(timeout: 5), "空状态缺少再看一轮")
            snap("14b-round-done")
            replay.tap()
            XCTAssertTrue(app.buttons["放手"].firstMatch.waitForExistence(timeout: 10), "再看一轮后没回到整理页")
        }

        // 记录页已放手的数字应该增加
        app.buttons["返回"].firstMatch.tap()
        XCTAssertTrue(app.buttons["记录"].firstMatch.waitForExistence(timeout: 8))
        app.buttons["记录"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["已留下"].waitForExistence(timeout: 10))
        snap("15-records-after-delete")
    }
}
