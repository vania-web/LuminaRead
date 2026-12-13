import Foundation

struct TranslationLanguage: Identifiable, Hashable {
    let code: String
    let name: String

    var id: String { code }

    /// Apple Translation підтримує частину списку; решта доступна через ШІ-перекладач.
    static let all: [TranslationLanguage] = [
        .init(code: "uk", name: "Українська"), .init(code: "en", name: "Англійська"),
        .init(code: "de", name: "Німецька"), .init(code: "pl", name: "Польська"),
        .init(code: "es", name: "Іспанська"), .init(code: "fr", name: "Французька"),
        .init(code: "it", name: "Італійська"), .init(code: "pt", name: "Португальська"),
        .init(code: "nl", name: "Нідерландська"), .init(code: "cs", name: "Чеська"),
        .init(code: "sk", name: "Словацька"), .init(code: "ro", name: "Румунська"),
        .init(code: "hu", name: "Угорська"), .init(code: "sv", name: "Шведська"),
        .init(code: "da", name: "Данська"), .init(code: "nb", name: "Норвезька"),
        .init(code: "fi", name: "Фінська"), .init(code: "el", name: "Грецька"),
        .init(code: "tr", name: "Турецька"), .init(code: "bg", name: "Болгарська"),
        .init(code: "hr", name: "Хорватська"), .init(code: "lt", name: "Литовська"),
        .init(code: "lv", name: "Латиська"), .init(code: "et", name: "Естонська"),
        .init(code: "ja", name: "Японська"), .init(code: "ko", name: "Корейська"),
        .init(code: "zh", name: "Китайська"), .init(code: "ar", name: "Арабська"),
        .init(code: "hi", name: "Гінді"), .init(code: "he", name: "Іврит"),
    ]

    static func name(for code: String) -> String {
        all.first { $0.code == code }?.name
            ?? Locale(identifier: "uk_UA").localizedString(forLanguageCode: code)
            ?? code
    }
}
