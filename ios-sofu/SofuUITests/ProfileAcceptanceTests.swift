import XCTest

/// Use a new, offline iPhone simulator. Never reset a user's data or grant permissions.
final class ProfileAcceptanceTests: XCTestCase {
    @MainActor
    func testFirstProfileAndSignedOutReturn() throws {
        #if !targetEnvironment(simulator)
        throw XCTSkip("仅在全新离线模拟器执行")
        #else
        continueAfterFailure = false
        let app = XCUIApplication()
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        func tap(_ element: XCUIElement) {
            XCTAssertTrue(element.wait(for: \.isHittable, toEqual: true, timeout: 8), element.description)
            element.tap()
        }
        func row(_ label: String) -> XCUIElement {
            app.buttons.matching(NSPredicate(format: "label CONTAINS %@", label)).firstMatch
        }
        func back(_ title: String) {
            tap(app.navigationBars[title].buttons.firstMatch)
        }
        func openBody() {
            tap(app.tabBars.buttons["我的"])
            tap(row("身形"))
            XCTAssertTrue(app.navigationBars["身形"].waitForExistence(timeout: 5))
        }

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
        // These two unlabeled number fields precede BodyMeasureSection in both screens.
        let height = app.textFields.element(boundBy: 0)
        let weight = app.textFields.element(boundBy: 1)
        let start = app.buttons["开始搭配"]
        tap(height)
        height.typeText("16")
        XCTAssertEqual(height.value as? String, "16")
        XCTAssertFalse(start.isEnabled)
        height.typeText("8")
        XCTAssertTrue(start.wait(for: \.isEnabled, toEqual: true, timeout: 5))
        tap(app.staticTexts["最后，简单了解一下你"])
        tap(start)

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
}
