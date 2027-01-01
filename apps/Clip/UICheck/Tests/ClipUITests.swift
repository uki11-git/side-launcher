import XCTest

@MainActor final class ClipUITests: XCTestCase {
    func shot(_ name: String) {
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); a.name = name; a.lifetime = .keepAlways; add(a)
    }
    func start(_ tag: String = "-") -> XCUIApplication {
        continueAfterFailure = true
        let app = XCUIApplication(bundleIdentifier: "com.uki11.clip")
        app.launchEnvironment["CLIP_DEMO"] = "1"; app.launchEnvironment["CLIP_TAG"] = tag
        app.launch()
        XCTAssertTrue(app.staticTexts["最後の1件"].firstMatch.waitForExistence(timeout: 30), "M_LIST")
        sleep(2)
        return app
    }
    func test1Look() {
        let app = start(); shot("1-list")
        let rows = app.cells.allElementsBoundByIndex.filter { $0.isHittable }.count
        XCTAssertGreaterThanOrEqual(rows, 7, "M_ROWS7"); XCTAssertGreaterThanOrEqual(rows, 8, "M_ROWS8")
        XCUIDevice.shared.press(.home); sleep(2); shot("9-home")
    }
    func clock(_ y: CGFloat) {
        let app = start("Y\(Int(y))")
        app.buttons["選択"].firstMatch.tap(); sleep(1)
        XCTAssertTrue(app.buttons["完了"].exists, "M_SELECT")
        let f = app.frame
        app.coordinate(withNormalizedOffset: .init(dx: 0, dy: 0)).withOffset(.init(dx: f.width - 42, dy: y)).tap(); sleep(2)
        shot("3-after-clock-\(Int(y))")
        XCTAssertFalse(app.buttons["完了"].exists, "M_CLOCK\(Int(y))_")
    }
    func test2Clock60() { clock(60) }
    func test2Clock90() { clock(90) }
    func test3Delete() {
        let app = start()
        app.buttons["選択"].firstMatch.tap(); sleep(1)
        let count = app.staticTexts.matching(identifier: "最後の1件").count
        app.staticTexts["最後の1件"].firstMatch.tap(); sleep(1); shot("4-one-selected")
        XCTAssertTrue(app.buttons["選んだものを削除"].firstMatch.exists, "M_TRASHBUTTON")
        XCTAssertTrue(app.buttons["選んだものを削除"].firstMatch.isEnabled, "M_TRASHENABLED")
        app.buttons["選んだものを削除"].firstMatch.tap(); sleep(1); shot("5-confirm")
        XCTAssertTrue(app.alerts.buttons["削除"].firstMatch.exists, "M_ALERT")
        if app.alerts.buttons["削除"].firstMatch.exists { app.alerts.buttons["削除"].firstMatch.tap() }
        sleep(2); shot("6-deleted")
        XCTAssertLessThan(app.staticTexts.matching(identifier: "最後の1件").count, count, "M_DELETED")
    }
}
