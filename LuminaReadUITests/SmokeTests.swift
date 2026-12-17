import XCTest

/// Проходить основні екрани в симуляторі та зберігає знімки для перегляду.
@MainActor
final class SmokeTests: XCTestCase {
    func test1GermanBook() {
        let app = launch()
        snap("01-library")
        openBook("Leuchtturm", in: app)
        let paragraph = text("Als Klara", in: app)
        expect(paragraph, "текст німецької книги")
        pause(4)
        snap("02-german-parallel")

        // Дотик по першому слову абзацу відкриває словникову картку.
        if paragraph.exists {
            paragraph.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 14, dy: 12)).tap()
            expect(element("Зберегти в словник", in: app), "словникова картка")
            pause(2)
            snap("03-word-card")
            tap(app.buttons["Закрити"].firstMatch, "закрити картку")
        }

        let number = app.buttons["Номер сторінки"]
        expect(number, "номер сторінки")
        let first = number.label
        app.swipeLeft()
        pause(2)
        XCTAssertNotEqual(number.label, first, "Свайп не перегорнув сторінку")
        snap("03a-next-page")
        app.swipeRight()
        pause(2)
        XCTAssertEqual(number.label, first, "Свайп назад не повернув сторінку")

        assertRunning(app)
    }

    func test4Contents() {
        let app = launch()
        openBook("Leuchtturm", in: app)
        expect(text("Als Klara", in: app), "текст німецької книги")

        tap(app.navigationBars.buttons["Зміст і закладки"], "зміст")
        pause(2)
        snap("04-contents")
        let second = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Zweites Kapitel")).firstMatch
        tap(second, "другий розділ")
        if !text("In der ersten Nacht", in: app).waitForExistence(timeout: 30) {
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
        expect(text("Alice was beginning", in: app), "текст англійської книги")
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

    func test5PDF() {
        let app = launch(["-debugPDF", "YES"])
        openBook("Тестовий PDF", in: app)

        let number = app.buttons["Номер сторінки"]
        expect(number, "номер сторінки PDF")
        pause(3)
        XCTAssertEqual(number.label, "1 із 6")
        snap("14-pdf-first-page")

        // На першій сторінці свайп назад і дотик біля лівого краю нічого не роблять.
        app.swipeRight()
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: 0.5)).tap()
        pause(2)
        XCTAssertEqual(number.label, "1 із 6", "Свайп праворуч на першій сторінці зламав читалку")

        app.swipeLeft()
        pause(3)
        XCTAssertEqual(number.label, "2 із 6", "Свайп не перегорнув сторінку PDF")
        snap("15-pdf-sideways-page")

        tap(number, "меню переходу")
        pause(3)
        snap("16-pdf-navigator")
        tap(app.buttons["Закрити"].firstMatch, "закрити меню переходу")
        pause(1)

        tap(app.buttons["Додати закладку"], "закладка")
        expect(app.buttons["Прибрати закладку"], "позначена закладка")
        snap("17-pdf-bookmark")
        tap(app.buttons["Наступна сторінка"], "наступна сторінка")
        pause(2)
        XCTAssertEqual(number.label, "3 із 6")

        // Четверта сторінка — скан боком без тексту: напрямок визначається за зображенням.
        tap(app.buttons["Наступна сторінка"], "сторінка-скан")
        pause(20)
        XCTAssertEqual(number.label, "4 із 6")
        snap("17a-pdf-scan")
        tap(app.buttons["Попередня сторінка"], "назад до третьої")
        pause(3)

        // Довге натискання на оригіналі: меню з кольорами.
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.34)).press(forDuration: 1.3)
        pause(2)
        snap("18-pdf-selection-menu")
        let original = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "Зеленим")).firstMatch
        if original.waitForExistence(timeout: 5) {
            original.tap()
            pause(2)
            snap("18a-pdf-highlighted")
        } else {
            XCTFail("На оригіналі PDF меню не має кольорів")
        }

        tap(app.buttons["Текст"], "режим тексту")
        pause(3)
        expect(app.buttons["Німецька"], "вибір мови для української книги")
        snap("19-pdf-text")

        let paragraph = app.textViews.firstMatch
        expect(paragraph, "абзац PDF")
        paragraph.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 30, dy: 12)).press(forDuration: 1.3)
        pause(2)
        snap("20-text-selection-menu")
        let yellow = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "Жовтим")).firstMatch
        if yellow.waitForExistence(timeout: 5) {
            yellow.tap()
            pause(2)
            snap("21-highlighted")
            tap(app.navigationBars.buttons["Зміст і закладки"], "зміст")
            tap(app.buttons["Виділення"], "список виділень")
            pause(1)
            snap("22-highlight-list")
        } else {
            XCTFail("У меню виділення немає кольорів")
        }
        assertRunning(app)
    }

    func test6PDFRotation() {
        let app = launch(["-debugPDF", "YES"])
        openBook("Тестовий PDF", in: app)
        let number = app.buttons["Номер сторінки"]
        expect(number, "номер сторінки PDF")
        // Позиція читання зберігається між запусками: починаємо тест з першої сторінки.
        var back = 0
        while number.label != "1 із 6" && back < 6 {
            app.buttons["Попередня сторінка"].tap()
            pause(2)
            back += 1
        }
        pause(3)
        snap("30-rotate-before")

        // Утримання кнопки повороту відкриває варіанти; «усі сторінки» повертають і сусідні.
        let rotate = app.buttons["Повернути сторінку"]
        expect(rotate, "кнопка повороту")
        rotate.press(forDuration: 1.2)
        pause(1)
        snap("31-rotate-menu")
        tap(app.buttons["Усі сторінки — праворуч"], "усі сторінки праворуч")
        pause(3)
        snap("32-rotate-all-first")
        tap(app.buttons["Наступна сторінка"], "наступна сторінка")
        pause(3)
        snap("33-rotate-all-second")

        // Із другої сторінки: ця й наступні — ліворуч (перша лишається як є).
        rotate.press(forDuration: 1.2)
        tap(app.buttons["Ця й наступні — ліворуч"], "ця й наступні ліворуч")
        pause(3)
        snap("34-rotate-following")
        tap(app.buttons["Попередня сторінка"], "назад на першу")
        pause(3)
        snap("35-rotate-first-kept")
        XCTAssertEqual(number.label, "1 із 6")
        assertRunning(app)
    }

    func test7AudioSearch() {
        let app = launch()
        openBook("Wonderland", in: app)
        expect(text("Alice was beginning", in: app), "текст англійської книги")

        tap(app.navigationBars.buttons["Знайти аудіокнигу в інтернеті"], "пошук аудіокниги")
        expect(app.buttons["Шукати на YouTube"], "кнопка YouTube")
        expect(app.buttons["Шукати в Spotify"], "кнопка Spotify")
        expect(app.buttons["Шукати в Google"], "кнопка Google")
        pause(10)
        snap("40-audio-search")
        // Перший знайдений запис: рядок має власний ідентифікатор (назва джерела є ще й у фільтрі).
        let result = app.buttons.matching(identifier: "Результат аудіокниги").firstMatch
        expect(result, "результат пошуку LibriVox", timeout: 40)
        tap(result, "перший результат")
        expect(app.buttons["Закрити аудіокнигу з інтернету"], "панель аудіокниги з інтернету", timeout: 40)
        pause(15)
        snap("41-audio-playing")
        expect(app.buttons["Пауза"], "відтворення йде")
        tap(app.buttons["Закрити аудіокнигу з інтернету"], "закрити плеєр")
        assertRunning(app)
    }

    func test8Goals() {
        let app = launch()
        tap(app.tabBars.buttons["Прогрес"], "вкладка прогресу")
        let card = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Сьогодні")).firstMatch
        tap(card, "картка цілей")
        expect(element("Рекомендовані набори", in: app), "список рекомендованих наборів")
        snap("50-goals")

        let daily = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Читаю щодня")).firstMatch
        tap(daily, "набір «Читаю щодня»")
        pause(1)
        snap("51-goals-daily-preset")

        tap(app.buttons["Зберегти набір цілей"], "зберегти набір")
        let field = app.alerts.textFields.firstMatch
        expect(field, "поле назви набору")
        field.typeText("Test")
        snap("52-goals-name")
        tap(app.alerts.buttons["Зберегти"], "підтвердити назву")
        expect(app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Test")).firstMatch, "власний набір у списку")
        snap("53-goals-custom")

        tap(app.buttons["Готово"], "закрити цілі")
        expect(element("/ 90", in: app), "нова денна ціль на картці")
        snap("54-goals-card")
        assertRunning(app)
    }

    func test9Achievements() {
        let app = launch()
        tap(app.tabBars.buttons["Прогрес"], "вкладка прогресу")
        // Картки досягнень внизу вкладки: гортаємо, поки не побачимо «Нічний читач».
        let night = element("Нічний читач", in: app)
        var swipes = 0
        while !night.exists && swipes < 12 {
            app.swipeUp()
            swipes += 1
        }
        expect(night, "картка «Нічний читач»")
        app.swipeUp()
        snap("60-achievements")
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

    /// Абзац книги: текст системного поля доступний як значення.
    private func text(_ part: String, in app: XCUIApplication) -> XCUIElement {
        app.textViews.matching(NSPredicate(format: "value CONTAINS %@", part)).firstMatch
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
