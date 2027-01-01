import XCTest

@MainActor final class ClipUITests: XCTestCase {
    func shot(_ name: String) {
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); a.name = name; a.lifetime = .keepAlways; add(a)
    }
    func testLookAndSelection() {
        continueAfterFailure = true
        let app = XCUIApplication(bundleIdentifier: "com.uki11.clip")
        app.launchEnvironment["CLIP_DEMO"] = "1"
        app.launch()
        XCTAssertTrue(app.staticTexts["最後の1件"].waitForExistence(timeout: 30), "見本の履歴が出ない")
        sleep(2); shot("1-list")
        XCTAssertGreaterThanOrEqual(app.cells.allElementsBoundByIndex.filter { $0.isHittable }.count, 7, "行が7件見えない")
        app.buttons["選択"].firstMatch.tap(); sleep(1)
        XCTAssertTrue(app.buttons["完了"].exists, "選択モードに入らない")
        shot("2-selecting")
        // 時計のあたり(右端の列の上のほう)を押す
        let f = app.frame
        print("FRAME \(f) cells=\(app.cells.count) done=\(app.buttons["完了"].frame)")
        app.coordinate(withNormalizedOffset: .init(dx: 0, dy: 0)).withOffset(.init(dx: f.width - 42, dy: 60)).tap(); sleep(2)
        shot("3-after-status-tap")
        XCTAssertFalse(app.buttons["完了"].exists, "時計のあたりを押しても選択モードのまま")
        // 選んで削除できるか
        if app.buttons["選択"].exists { app.buttons["選択"].firstMatch.tap(); sleep(1) }
        app.staticTexts["最後の1件"].tap(); sleep(1); shot("4-one-selected")
        app.buttons["選んだものを削除"].firstMatch.tap(); sleep(1); shot("5-confirm")
        XCTAssertTrue(app.alerts.buttons["削除"].exists, "削除の確認が出ない")
        app.alerts.buttons["削除"].tap(); sleep(2); shot("6-deleted")
        XCTAssertFalse(app.staticTexts["最後の1件"].exists, "削除されない")
        XCUIDevice.shared.press(.home); sleep(2); shot("7-home")
    }
}
