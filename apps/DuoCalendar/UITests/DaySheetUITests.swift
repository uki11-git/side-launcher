import XCTest

/// 「その日の予定」のシートが、閉じた iPhone Duo でカレンダーの幅に収まり、うしろも押せるかを確かめる
final class DaySheetUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-seedEvents"]
        app.launch()
        XCTAssertTrue(app.buttons["gear"].waitForExistence(timeout: 20))
        sleep(4)
    }

    private func shot(_ name: String) {
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    private var title: XCUIElement {
        app.descendants(matching: .any)["dayPanelTitle"].firstMatch
    }

    /// 月の col 列・画面の高さの割合 y を押す
    private func tapDay(_ col: Int, _ y: CGFloat) {
        let w = app.frame.width - 84
        app.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: w / 7 * (CGFloat(col) + 0.5), dy: app.frame.height * y)).tap()
        sleep(2)
    }

    private func openSheet() {
        tapDay(3, 0.45)
        XCTAssertTrue(title.waitForExistence(timeout: 5), "シートが出ない")
        shot("open")
    }

    /// 閉じた Duo(幅 466 前後)で動いているか
    func test1ClosedDuo() {
        shot("launch")
        XCTAssertLessThan(app.frame.width, 500)
        XCTAssertGreaterThan(app.frame.height, app.frame.width)
    }

    func test2Opens() {
        openSheet()
    }

    /// 閉じるボタンが、右端の列の手前に収まっているか
    func test3WidthFits() {
        openSheet()
        let close = app.buttons["dayPanelClose"]
        XCTAssertLessThan(close.frame.maxX, app.frame.width - 84)
        XCTAssertGreaterThan(close.frame.maxX, (app.frame.width - 84) * 0.8)
    }

    /// 出したまま、右端の列の「週」で切り替えられるか(シートは閉じる)
    func test4RailWorks() {
        openSheet()
        XCTAssertTrue(app.buttons["週"].isHittable)
        app.buttons["週"].tap()
        sleep(2)
        shot("week")
        XCTAssertFalse(title.exists)
    }

    /// 出したまま、うしろの別の日を押せるか
    func test5DayBehind() {
        openSheet()
        let before = title.label
        tapDay(1, 0.25)
        shot("other-day")
        XCTAssertTrue(title.exists)
        XCTAssertNotEqual(title.label, before)
    }

    /// 下へ引くと閉じ、もう一度出せるか
    func test6SwipeClose() {
        openSheet()
        let from = title.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        from.press(forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: 0, dy: 500)))
        sleep(2)
        XCTAssertFalse(title.exists)
        openSheet()
    }

    /// 少し(高さの 3 分の 1 ほど)引き下げて、ゆっくり離しただけでも、1 回で閉じるか
    func test10ShortPullCloses() {
        openSheet()
        let from = title.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        from.press(forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: 0, dy: 110)), withVelocity: 200, thenHoldForDuration: 0.3)
        sleep(2)
        XCTAssertFalse(title.exists)
    }

    /// 日を替えても、縮まず(題の位置が下がらず)、字の左右の位置も動かないか
    func test7HeightAndPosition() {
        openSheet()
        var top = title.frame.minY
        let x = title.frame.minX
        let w = title.frame.width
        for i in 0..<8 {
            app.swipeSheet(left: i % 3 != 2, from: title)
            sleep(1)
            XCTAssertFalse(app.buttons["一覧に戻る"].exists, "はらっただけで予定が開いた")
            XCTAssertLessThanOrEqual(title.frame.minY, top + 1)
            XCTAssertEqual(title.frame.minX, x, accuracy: 0.6)
            XCTAssertEqual(title.frame.width, w, accuracy: 0.6)
            top = title.frame.minY
            shot("day-\(i)")
        }
    }

    /// 予定の詳細を出しているとき、途中で止まらずに 1 回で閉じるか
    func test9DetailClosesOnce() {
        openSheet()
        app.buttons.containing(NSPredicate(format: "label CONTAINS '見本'")).firstMatch.tap()
        sleep(2)
        shot("detail")
        let from = title.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        from.press(forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: 0, dy: 320)))
        sleep(2)
        XCTAssertFalse(title.exists)
    }

    /// ＋で入力画面が手前に出て、閉じるとシートが戻るか
    func test8Form() {
        openSheet()
        app.buttons["予定を追加"].firstMatch.tap()
        sleep(2)
        shot("form")
        XCTAssertFalse(title.isHittable)
    }
}

extension XCUIApplication {
    /// 一覧を左右にはらって、前後の日に替える
    func swipeSheet(left: Bool, from title: XCUIElement) {
        let start = title.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: left ? 240 : 40, dy: 70))
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: left ? -200 : 200, dy: 0)))
    }
}
