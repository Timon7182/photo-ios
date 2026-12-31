import XCTest

/// Весь путь на настоящем сервере: код → разбор → альбомы → уборка → удаление.
final class FlowTests: XCTestCase {
    private let app = XCUIApplication()

    func testWholePath() throws {
        continueAfterFailure = true
        app.launchEnvironment["FOTO_OWN_ALBUM"] = "1"
        app.launch()
        let code = app.textFields["code"]
        XCTAssert(code.waitForExistence(timeout: 20))
        shot("01-code")
        code.tap()
        code.typeText("7QWHCBZ7PA")
        app.buttons["Войти"].tap()

        let allow = app.buttons["Дать доступ"]
        if allow.waitForExistence(timeout: 20) {
            shot("02-access")
            allow.tap()
            let system = XCUIApplication(bundleIdentifier: "com.apple.springboard")
            let full = system.buttons["Allow Full Access"]
            if full.waitForExistence(timeout: 10) { full.tap() }
        }
        let sort = app.buttons["Разобрать"]
        XCTAssert(sort.waitForExistence(timeout: 20))
        shot("03-start")
        // Выбор: все сразу, потом минус одно.
        app.buttons["Выбрать фото"].tap()
        app.buttons["Выбрать все"].tap()
        XCTAssert(app.buttons["Разобрать 6"].waitForExistence(timeout: 5))
        sleep(2)
        shot("03a-pick-all")
        app.buttons["tile"].firstMatch.tap()
        XCTAssert(app.buttons["Разобрать 5"].exists)
        app.navigationBars.buttons.firstMatch.tap()
        sort.tap()
        sleep(1)
        shot("04-running")
        let apply = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Разложить в'")).firstMatch
        XCTAssert(apply.waitForExistence(timeout: 180))
        sleep(12)
        shot("05-sorted")
        let kid = app.buttons["album-kid"]
        XCTAssert(kid.exists, "альбом владельца «Малыш» не подхвачен")
        kid.tap()
        sleep(2)
        shot("05a-kid")
        XCTAssertEqual(app.buttons.matching(identifier: "tile").count, 2)
        app.navigationBars.buttons.firstMatch.tap()
        let trips = app.buttons["album-travel"]
        XCTAssert(trips.waitForExistence(timeout: 5), "нет ни одной поездки")
        trips.tap()
        sleep(2)
        shot("05b-trips")
        // Ручной перенос: фото уходит из поездок к малышу. Первые два там уже есть, берём третье.
        app.buttons.matching(identifier: "tile").element(boundBy: 2).tap()
        app.buttons["Перенести 1"].tap()
        app.buttons["Малыш"].tap()
        sleep(1)
        app.navigationBars.buttons.firstMatch.tap()
        kid.tap()
        sleep(2)
        shot("05c-kid-moved")
        XCTAssertEqual(app.buttons.matching(identifier: "tile").count, 3)
        app.navigationBars.buttons.firstMatch.tap()
        apply.tap()
        XCTAssert(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Готово'")).firstMatch.waitForExistence(timeout: 40))
        shot("06-applied")
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'album-'")).firstMatch.tap()
        sleep(2)
        shot("07-album")

        app.tabBars.buttons["Уборка"].tap()
        let card = app.descendants(matching: .any)["card"].firstMatch
        XCTAssert(card.waitForExistence(timeout: 10))
        sleep(2)
        shot("08-swipe")
        card.swipeLeft()
        sleep(1)
        card.swipeRight()
        sleep(1)
        card.swipeLeft()
        sleep(1)
        XCTAssertEqual(app.buttons["review"].label, "Удалить 2")
        app.buttons["Вернуть"].tap()
        sleep(1)
        XCTAssertEqual(app.buttons["review"].label, "Удалить 1")
        card.swipeUp()
        sleep(1)
        shot("09-choose")
        app.buttons["Природа"].firstMatch.tap()
        sleep(1)
        app.buttons["review"].tap()
        sleep(2)
        shot("10-trash")
        app.buttons["delete"].tap()
        // Окно подтверждения рисует система, и появляется оно не сразу.
        let yes = NSPredicate(format: "label BEGINSWITH 'Delete'")
        let owners = [XCUIApplication(bundleIdentifier: "com.apple.springboard"), app]
        var confirmed = false
        for _ in 0..<15 where !confirmed {
            sleep(1)
            for owner in owners where !confirmed {
                let button = owner.buttons.matching(yes).firstMatch
                if button.exists {
                    shot("11-confirm")
                    button.tap()
                    confirmed = true
                }
            }
        }
        if !confirmed { shot("11-no-confirm") }
        XCTAssert(confirmed, "система не спросила подтверждение")
        sleep(3)
        XCTAssertFalse(app.buttons["review"].exists)
        shot("12-after")
        app.tabBars.buttons["Настройки"].tap()
        sleep(1)
        shot("13-settings")

        // Приложение «Фото»: папка с альбомами видна там на самом деле.
        let photos = XCUIApplication(bundleIdentifier: "com.apple.mobileslideshow")
        photos.launch()
        sleep(4)
        shot("14-photos", of: XCUIScreen.main)
        for _ in 0..<3 { photos.swipeUp(); sleep(1) }
        shot("15-photos", of: XCUIScreen.main)
    }

    private func shot(_ name: String, of screen: XCUIScreen = .main) {
        let item = XCTAttachment(screenshot: screen.screenshot())
        item.name = name
        item.lifetime = .keepAlways
        add(item)
    }
}
