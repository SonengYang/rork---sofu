import XCTest

/// Use a new, offline iPhone simulator. Never reset a user's data or grant permissions.
final class ProfileAcceptanceTests: XCTestCase {
    @MainActor private lazy var app = XCUIApplication()
    @MainActor private var springboard: XCUIApplication { XCUIApplication(bundleIdentifier: "com.apple.springboard") }
    @MainActor private func tap(_ element: XCUIElement) {
        XCTAssertTrue(element.wait(for: \.isHittable, toEqual: true, timeout: 8), element.description)
        element.tap()
    }
    @MainActor private func row(_ label: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label CONTAINS %@", label)).firstMatch
    }
    @MainActor private func firstProfile() {
        app.launch()
        guard app.buttons["已有账号？登录"].waitForExistence(timeout: 8) else {
            XCTFail("需要全新模拟器的首次建档页面；未更改已有资料")
            return
        }
        tap(app.buttons["继续"])
        let deny = springboard.alerts.buttons.matching(
            NSPredicate(format: "label IN %@", ["不允许", "Don’t Allow", "Don't Allow"])
        ).firstMatch
        if deny.waitForExistence(timeout: 5) { tap(deny) }

        tap(row("添加"))
        tap(app.alerts.buttons["不用"])
        tap(app.buttons["先跳过"])
        tap(app.buttons["以后在衣橱里补"])
        tap(app.buttons["女"])
        // Height is the first unlabeled number field.
        let height = app.textFields.element(boundBy: 0)
        let start = app.buttons["开始搭配"]
        tap(height)
        height.typeText("16")
        XCTAssertEqual(height.value as? String, "16")
        XCTAssertFalse(start.isEnabled)
        height.typeText("8")
        XCTAssertTrue(start.wait(for: \.isEnabled, toEqual: true, timeout: 5))
        tap(app.staticTexts["最后，简单了解一下你"])
        tap(start)
    }

    @MainActor
    func testFirstProfileAndSignedOutReturn() throws {
        #if !targetEnvironment(simulator)
        throw XCTSkip("仅在全新离线模拟器执行")
        #else
        continueAfterFailure = false
        firstProfile()
        let height = app.textFields.element(boundBy: 0)
        let weight = app.textFields.element(boundBy: 1)
        func back(_ title: String) {
            tap(app.navigationBars[title].buttons.firstMatch)
        }
        func openBody() {
            tap(app.tabBars.buttons["我的"])
            tap(row("身形"))
            XCTAssertTrue(app.navigationBars["身形"].waitForExistence(timeout: 5))
        }

        openBody()
        XCTAssertEqual(height.value as? String, "168")
        tap(weight)
        weight.typeText("53")
        tap(app.segmentedControls.buttons["男"])
        back("身形")

        tap(row("我的画像"))
        XCTAssertTrue(app.staticTexts["还没有画像"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["生成脸部和全身画像"].exists)
        back("我的画像")

        tap(row("登录 / 注册"))
        let phone = app.textFields["手机号"]
        let send = app.buttons["获取验证码"]
        tap(phone)
        phone.typeText("1000000000")
        XCTAssertTrue(send.waitForExistence(timeout: 5))
        XCTAssertFalse(send.isEnabled)
        phone.typeText("0")
        XCTAssertTrue(send.wait(for: \.isEnabled, toEqual: true, timeout: 5))
        XCTAssertTrue(app.buttons["登录"].exists)
        XCTAssertFalse(app.buttons["登录"].isEnabled)
        // Never request a code, enter a code or accept terms on behalf of a user.
        back("登录 / 注册")
        XCTAssertTrue(row("身形").waitForExistence(timeout: 5))
        app.terminate()
        app.launch()
        openBody()
        XCTAssertEqual(height.value as? String, "168")
        XCTAssertEqual(weight.value as? String, "53")
        XCTAssertTrue(app.segmentedControls.buttons["男"].isSelected)
        back("身形")
        XCTAssertTrue(row("登录 / 注册").waitForExistence(timeout: 5))
        #endif
    }
    /// Run the dedicated scheme on its own fresh, offline Chinese simulator.
    @MainActor
    func testFirstWardrobeToJournal() throws {
        #if !targetEnvironment(simulator)
        throw XCTSkip("仅在全新离线模拟器执行")
        #else
        let calendar = Calendar.current
        let day = Date()
        guard calendar.component(.hour, from: day) < 23 else {
            throw XCTSkip("请在当地 23 点前执行，避免测试跨午夜")
        }
        continueAfterFailure = false
        firstProfile()
        func reveal(_ element: XCUIElement) {
            for _ in 0..<8 {
                if element.wait(for: \.isHittable, toEqual: true, timeout: 1) { return }
                app.swipeUp()
            }
            XCTFail("未找到可操作的页面元素：\(element)")
        }
        func add(_ name: String, _ category: String, _ color: String, wish: Bool = false) {
            let entry = app.buttons[wish ? "添加想买的" : "拍一件"]
            tap(entry)
            if wish { tap(app.buttons["商品截图或手动填写"]) }
            tap(app.buttons["手动填写"])
            tap(row("品类"))
            tap(app.buttons[category].firstMatch)
            tap(row("主颜色"))
            tap(app.buttons[color].firstMatch)
            let field = app.textFields["名字"]
            tap(field)
            field.typeText(name)
            tap(app.buttons[wish ? "放进想买的" : "确认并入库"])
            if wish { tap(app.buttons["完成"]) }
            XCTAssertTrue(entry.wait(for: \.isHittable, toEqual: true, timeout: 8))
        }

        tap(app.tabBars.buttons["衣橱"])
        XCTAssertTrue(app.buttons["我的衣服 0"].waitForExistence(timeout: 5))
        add("TestA", "上装", "白色")
        add("TestB", "上装", "灰色")
        add("WashC", "上装", "浅蓝")
        add("TestD", "下装", "藏青")
        add("TestE", "下装", "黑色")
        add("ShoeF", "鞋履", "棕色")
        tap(app.buttons["想买的 0"])
        XCTAssertTrue(app.buttons["添加想买的"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["上装 3"].exists)
        add("WishG", "上装", "酒红", wish: true)
        XCTAssertTrue(app.buttons["想买的 1"].waitForExistence(timeout: 5))
        tap(app.buttons["我的衣服 6"])
        XCTAssertFalse(app.buttons["WishG"].exists)

        func openFolder(_ label: String) {
            let folder = app.buttons[label]
            reveal(folder)
            tap(folder)
            XCTAssertTrue(app.buttons["全部分类"].waitForExistence(timeout: 5))
        }
        openFolder("下装 2")
        reveal(app.buttons["TestD"])
        XCTAssertFalse(app.buttons["WashC"].exists)
        tap(app.buttons["全部分类"])
        openFolder("鞋履 1")
        reveal(app.buttons["ShoeF"])
        XCTAssertFalse(app.buttons["TestD"].exists)
        tap(app.buttons["全部分类"])
        openFolder("上装 3")
        tap(app.buttons["批量管理"])
        reveal(app.buttons["WashC"])
        tap(app.buttons["WashC"])
        tap(app.buttons["丢进脏衣篓"])
        tap(app.buttons["完成"])
        tap(app.buttons["脏衣篓，1 件"])
        tap(app.buttons["全选待洗"])
        tap(app.buttons["取消全选"])
        tap(app.buttons["WashC"])
        XCTAssertTrue(app.staticTexts["待清洗 1"].exists)
        tap(app.buttons["确认送去清洗（1）"])
        let deny = springboard.alerts.buttons.matching(
            NSPredicate(format: "label IN %@", ["不允许", "Don’t Allow", "Don't Allow"])
        ).firstMatch
        if deny.waitForExistence(timeout: 4) { tap(deny) }
        tap(app.buttons["脏衣篓，0 件"])
        XCTAssertTrue(app.staticTexts["洗护中 1"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["暂无待洗衣物"].waitForExistence(timeout: 5))
        let washing = app.buttons["WashC，洗护中"]
        XCTAssertTrue(washing.waitForExistence(timeout: 5))
        XCTAssertTrue(washing.label.contains("洗护中"))
        tap(app.buttons["退出"])

        tap(app.tabBars.buttons["今日"])
        let days = app.segmentedControls
        tap(days.buttons["明日"].firstMatch)
        XCTAssertTrue(days.buttons["明日"].firstMatch.isSelected)
        let tomorrowScene = row("选择明日场景")
        reveal(tomorrowScene)
        tap(tomorrowScene)
        tap(app.buttons["工作通勤"].firstMatch)
        XCTAssertTrue(row("工作通勤").waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["只选定，不画图"].exists)
        app.swipeDown()
        tap(days.buttons["今日"].firstMatch)
        XCTAssertTrue(days.buttons["今日"].firstMatch.isSelected)
        let scene = app.buttons["日常休闲"]
        reveal(scene)
        tap(scene)
        let start = row("开始搭配")
        reveal(start)
        tap(start)
        let choose = app.buttons["只选定，不画图"].firstMatch
        let alert = app.alerts["提示"]
        if alert.waitForExistence(timeout: 5) {
            XCTAssertTrue(alert.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "只搭出 1 套")).firstMatch.exists)
            tap(alert.buttons["好"])
        }
        XCTAssertTrue(choose.waitForExistence(timeout: 25))
        reveal(choose)
        XCTAssertTrue(app.buttons["换一批"].exists)
        let collage = app.descendants(matching: .any).matching(identifier: "current-look").firstMatch
        XCTAssertTrue(collage.waitForExistence(timeout: 5))
        XCTAssertTrue(collage.label.contains("ShoeF"))
        XCTAssertFalse(collage.label.contains("WashC"))
        XCTAssertFalse(collage.label.contains("WishG"))
        XCTAssertFalse(app.staticTexts["WashC"].exists)
        XCTAssertFalse(app.staticTexts["WishG"].exists)
        tap(choose)
        XCTAssertTrue(choose.waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.buttons["ShoeF"].waitForExistence(timeout: 5))
        let selected = ["TestA", "TestB", "TestD", "TestE", "ShoeF"].filter { app.buttons[$0].exists }
        XCTAssertTrue(selected.contains("ShoeF"))
        XCTAssertTrue(selected.contains("TestA") || selected.contains("TestB"))
        XCTAssertTrue(selected.contains("TestD") || selected.contains("TestE"))
        XCTAssertFalse(app.buttons["WashC"].exists)
        XCTAssertFalse(app.buttons["WishG"].exists)
        let wear = app.buttons["今天穿了"]
        reveal(wear)
        tap(wear)
        XCTAssertTrue(app.buttons["记下了 ✓"].waitForExistence(timeout: 5))
        app.terminate()
        app.launch()
        tap(app.tabBars.buttons["衣橱"])
        XCTAssertTrue(app.buttons["我的衣服 6"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["想买的 1"].exists)
        tap(app.buttons["脏衣篓，0 件"])
        XCTAssertTrue(app.staticTexts["洗护中 1"].waitForExistence(timeout: 5))
        tap(app.buttons["WashC，洗护中"])
        tap(app.buttons["已洗好并晾干，可穿（1）"])
        XCTAssertTrue(app.staticTexts["洗护中 1"].waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["洗护中 0"].waitForExistence(timeout: 5))
        XCTAssertFalse(row("WashC").exists)
        tap(app.buttons["退出"])
        openFolder("上装 3")
        reveal(app.buttons["WashC"])
        tap(app.tabBars.buttons["图鉴"])
        let weekday = ["周日", "周一", "周二", "周三", "周四", "周五", "周六"][calendar.component(.weekday, from: day) - 1]
        tap(app.buttons["\(calendar.component(.month, from: day))月\(calendar.component(.day, from: day))日 \(weekday)"])
        XCTAssertTrue(app.staticTexts["这天穿了"].waitForExistence(timeout: 5))
        for name in selected { XCTAssertTrue(app.staticTexts[name].exists, name) }
        XCTAssertFalse(app.staticTexts["WashC"].exists)
        XCTAssertFalse(app.staticTexts["WishG"].exists)
        #endif
    }
}
