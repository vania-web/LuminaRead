import XCTest

/// Проходить основні екрани в симуляторі та зберігає знімки для перегляду.
@MainActor
final class SmokeTests: XCTestCase {
    func test1GermanBook() {
        let app = launch()
        snap("01-library")
        openBook("Leuchtturm", in: app)
        expect(element("Als Klara", in: app), "текст німецької книги")
        pause(4)
        snap("02-german-parallel")

        let word = app.links.matching(NSPredicate(format: "label == %@", "Klara")).firstMatch
        if word.waitForExistence(timeout: 5) {
            word.tap()
            expect(element("Зберегти в словник", in: app), "словникова картка")
            pause(2)
            snap("03-word-card")
            tap(app.buttons["Закрити"].firstMatch, "закрити картку")
        } else {
            XCTFail("Слова в паралельному режимі не натискаються")
        }

        assertRunning(app)
    }

    func test4Contents() {
        let app = launch()
        openBook("Leuchtturm", in: app)
        expect(element("Als Klara", in: app), "текст німецької книги")

        tap(app.navigationBars.buttons["Зміст і закладки"], "зміст")
        pause(2)
        snap("04-contents")
        let second = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Zweites Kapitel")).firstMatch
        tap(second, "другий розділ")
        if !element("In der ersten Nacht", in: app).waitForExistence(timeout: 30) {
            snap("05-after-first-tap")
            // Повторний дотик лише для діагностики: тест однаково вважається проваленим.
            if second.exists { second.tap() }
            pause(5)
            XCTFail("Перехід за змістом не спрацював з першого дотику")
        }
        snap("05-chapter-two")

        // Коли зміст не закрився, дотик за координатами влучив би в його кнопки.
        guard !app.buttons["Закрити"].exists else { return }
        tap(app.navigationBars.buttons["Вигляд"], "налаштування вигляду")
        pause(1)
        snap("06-appearance")
        assertRunning(app)
    }

    func test2EnglishBookAndAudio() {
        let app = launch(["-theme", "dark", "-displayMode", "original"])
        openBook("Wonderland", in: app)
        expect(element("Alice was beginning", in: app), "текст англійської книги")
        snap("07-english-dark")

        tap(app.navigationBars.buttons["Аудіокнига"], "кнопка аудіокниги")
        expect(app.buttons["Закрити аудіокнигу"], "панель аудіоплеєра")
        pause(5)
        snap("08-audiobook")
        assertRunning(app)
        tap(app.buttons["Закрити аудіокнигу"], "закрити плеєр")
    }

    func test3OtherTabs() {
        let app = launch()
        tap(app.tabBars.buttons["Словник"], "вкладка словника")
        pause(1)
        snap("09-vocabulary")

        tap(app.tabBars.buttons["Прогрес"], "вкладка прогресу")
        pause(2)
        snap("10-progress-top")
        app.swipeUp()
        pause(1)
        snap("11-progress-middle")
        app.swipeUp()
        app.swipeUp()
        pause(1)
        snap("12-progress-trophies")

        tap(app.tabBars.buttons["Бібліотека"], "вкладка бібліотеки")
        tap(app.navigationBars.buttons["Налаштування"], "налаштування")
        pause(1)
        snap("13-settings")
        assertRunning(app)
    }

    // MARK: - Допоміжне

    private func launch(_ extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(uk)", "-AppleLocale", "uk_UA"] + extra
        app.launch()
        // Під час першого запуску стартові книги ще імпортуються.
        expect(element("Leuchtturm", in: app), "стартова книга в бібліотеці", timeout: 60)
        return app
    }

    private func openBook(_ title: String, in app: XCUIApplication) {
        tap(app.tabBars.buttons["Бібліотека"], "вкладка бібліотеки")
        let cell = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", title)).firstMatch
        tap(cell, "книга \(title)")
    }

    private func element(_ text: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    }

    private func expect(_ element: XCUIElement, _ what: String, timeout: TimeInterval = 20) {
        if !element.waitForExistence(timeout: timeout) {
            XCTFail("Не з'явилося: \(what)")
        }
    }

    private func tap(_ element: XCUIElement, _ what: String) {
        guard element.waitForExistence(timeout: 20) else {
            XCTFail("Не знайдено: \(what)")
            return
        }
        element.tap()
    }

    private func pause(_ seconds: TimeInterval) {
        Thread.sleep(forTimeInterval: seconds)
    }

    private func assertRunning(_ app: XCUIApplication) {
        XCTAssertEqual(app.state, .runningForeground, "Застосунок більше не працює")
    }

    private func snap(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
