import Foundation
import Observation
import SwiftData

struct Achievement: Identifiable, Equatable {
    enum Metric {
        case totalMinutes, polyglot, longestStreak, audioHours, bestDayMinutes, formats
        case nightSessions, morningSessions, finishedBooks, savedWords, totalWords, totalPages, flashcards
    }

    let id: String
    let title: String
    let detail: String
    let symbol: String
    let metric: Metric
    let target: Double
    /// Усі рівні одного досягнення мають спільну родину (наприклад, «Нічний читач» I, II, III).
    let family: String
    /// Номер рівня, з одиниці.
    let level: Int
    let levels: Int

    /// Римська цифра рівня: I, II, III…
    var numeral: String { Achievement.numeral(level) }

    static func numeral(_ level: Int) -> String {
        let numerals = ["I", "II", "III", "IV", "V", "VI"]
        return level >= 1 && level <= numerals.count ? numerals[level - 1] : "\(level)"
    }

    /// Один рівень досягнення. Назва за потреби дописується римською цифрою.
    private struct Tier {
        let id: String
        let target: Double
        let detail: String
        let title: String?

        init(_ id: String, _ target: Double, _ detail: String, title: String? = nil) {
            self.id = id
            self.target = target
            self.detail = detail
            self.title = title
        }
    }

    private static func makeFamily(_ key: String, title: String, symbol: String, metric: Metric,
                                   _ tiers: [Tier]) -> [Achievement] {
        tiers.enumerated().map { index, tier in
            let name = tier.title ?? (index == 0 ? title : "\(title) \(numeral(index + 1))")
            return Achievement(id: tier.id, title: name, detail: tier.detail, symbol: symbol, metric: metric,
                               target: tier.target, family: key, level: index + 1, levels: tiers.count)
        }
    }

    /// Родини досягнень: кожна має кілька дедалі складніших рівнів.
    static let families: [[Achievement]] = [
        makeFamily("first_steps", title: "Перші кроки", symbol: "figure.walk", metric: .totalMinutes, [
            Tier("first_steps", 15, "Читайте чи слухайте 15 хвилин"),
            Tier("first_steps_2", 300, "Читайте чи слухайте 5 годин"),
            Tier("first_steps_3", 1_500, "Читайте чи слухайте 25 годин"),
            Tier("first_steps_4", 6_000, "Читайте чи слухайте 100 годин"),
        ]),
        makeFamily("polyglot", title: "Поліглот", symbol: "globe.europe.africa.fill", metric: .polyglot, [
            Tier("polyglot", 1, "Перекладіть 100 абзаців або збережіть 50 слів"),
            Tier("polyglot_2", 5, "Перекладіть 500 абзаців або збережіть 250 слів"),
            Tier("polyglot_3", 20, "Перекладіть 2000 абзаців або збережіть 1000 слів"),
        ]),
        makeFamily("streak", title: "Залізний ритм", symbol: "flame.fill", metric: .longestStreak, [
            Tier("iron_rhythm", 7, "7 днів поспіль із виконаною ціллю"),
            Tier("unbreakable", 30, "30 днів поспіль із виконаною ціллю", title: "Незламна звичка"),
            Tier("streak_100", 100, "100 днів поспіль із виконаною ціллю", title: "Сотня днів"),
        ]),
        makeFamily("listener", title: "Слухач", symbol: "headphones", metric: .audioHours, [
            Tier("listener", 5, "5 годин у режимі аудіокниги"),
            Tier("listener_2", 25, "25 годин у режимі аудіокниги"),
            Tier("listener_3", 100, "100 годин у режимі аудіокниги"),
        ]),
        makeFamily("marathon", title: "Книжковий марафон", symbol: "figure.run", metric: .bestDayMinutes, [
            Tier("marathon", 60, "60 хвилин за один день"),
            Tier("marathon_2", 120, "2 години за один день"),
            Tier("marathon_3", 240, "4 години за один день"),
        ]),
        makeFamily("librarian", title: "Бібліотекар", symbol: "books.vertical.fill", metric: .formats, [
            Tier("librarian", 5, "Додайте книги у 5 різних форматах"),
        ]),
        makeFamily("night_owl", title: "Нічний читач", symbol: "moon.stars.fill", metric: .nightSessions, [
            Tier("night_owl", 1, "Читайте між 23:00 та 04:00"),
            Tier("night_owl_2", 10, "10 нічних сесій між 23:00 та 04:00"),
            Tier("night_owl_3", 30, "30 нічних сесій між 23:00 та 04:00"),
        ]),
        makeFamily("early_bird", title: "Рання пташка", symbol: "sunrise.fill", metric: .morningSessions, [
            Tier("early_bird", 1, "Читайте між 05:00 та 08:00"),
            Tier("early_bird_2", 10, "10 ранкових сесій між 05:00 та 08:00"),
            Tier("early_bird_3", 30, "30 ранкових сесій між 05:00 та 08:00"),
        ]),
        makeFamily("books", title: "Перша фінішна пряма", symbol: "flag.checkered", metric: .finishedBooks, [
            Tier("first_book", 1, "Дочитайте першу книгу"),
            Tier("bookworm", 10, "Дочитайте 10 книг", title: "Книжковий хробак"),
            Tier("books_25", 25, "Дочитайте 25 книг", title: "Знавець книг"),
            Tier("books_50", 50, "Дочитайте 50 книг", title: "Літературний майстер"),
        ]),
        makeFamily("collector", title: "Колекціонер слів", symbol: "character.book.closed.fill", metric: .savedWords, [
            Tier("collector", 10, "Збережіть 10 слів у словник"),
            Tier("collector_2", 50, "Збережіть 50 слів у словник"),
            Tier("collector_3", 200, "Збережіть 200 слів у словник"),
        ]),
        makeFamily("ten_thousand", title: "Десять тисяч", symbol: "textformat.123", metric: .totalWords, [
            Tier("ten_thousand", 10_000, "Прочитайте чи прослухайте 10 000 слів"),
            Tier("words_100k", 100_000, "Прочитайте чи прослухайте 100 000 слів", title: "Сто тисяч"),
            Tier("words_500k", 500_000, "Прочитайте чи прослухайте 500 000 слів", title: "Півмільйона"),
        ]),
        makeFamily("mountaineer", title: "Сторінковий альпініст", symbol: "mountain.2.fill", metric: .totalPages, [
            Tier("mountaineer", 500, "Подолайте 500 сторінок"),
            Tier("mountaineer_2", 2_000, "Подолайте 2000 сторінок"),
            Tier("mountaineer_3", 10_000, "Подолайте 10 000 сторінок"),
        ]),
        makeFamily("memory", title: "Міцна пам'ять", symbol: "brain.head.profile", metric: .flashcards, [
            Tier("memory", 100, "Повторіть 100 флеш-карток"),
            Tier("memory_2", 500, "Повторіть 500 флеш-карток"),
            Tier("memory_3", 2_000, "Повторіть 2000 флеш-карток"),
        ]),
    ]

    static let all: [Achievement] = families.flatMap { $0 }
}

@MainActor
@Observable
final class AchievementEngine {
    /// Черга для анімації розблокування.
    private(set) var unlockQueue: [Achievement] = []

    private let context: ModelContext
    private let settings: AppSettings

    init(context: ModelContext, settings: AppSettings) {
        self.context = context
        self.settings = settings
    }

    func dismissCurrent() {
        if !unlockQueue.isEmpty { unlockQueue.removeFirst() }
    }

    func evaluate() {
        let values = metrics()
        let stored = (try? context.fetch(FetchDescriptor<AchievementRecord>())) ?? []
        var records = Dictionary(stored.map { ($0.achievementID, $0) }, uniquingKeysWith: { first, _ in first })

        for achievement in Achievement.all {
            let record: AchievementRecord
            if let existing = records[achievement.id] {
                record = existing
            } else {
                record = AchievementRecord(achievementID: achievement.id)
                context.insert(record)
                records[achievement.id] = record
            }
            let progress = min(1, (values[achievement.metric] ?? 0) / achievement.target)
            // Прогрес лише зростає: видалення книг чи кешу не забирає нагороди.
            record.progress = max(record.progress, progress)
            if record.progress >= 1 && record.unlockedAt == nil {
                record.unlockedAt = .now
                unlockQueue.append(achievement)
            }
        }
        try? context.save()
    }

    private func metrics() -> [Achievement.Metric: Double] {
        let sessions = (try? context.fetch(FetchDescriptor<ReadingSession>())) ?? []
        let books = (try? context.fetch(FetchDescriptor<BookRecord>())) ?? []
        let words = (try? context.fetch(FetchDescriptor<SavedWord>())) ?? []
        let wholeParagraph = -1
        let translated = (try? context.fetchCount(FetchDescriptor<CachedTranslation>(
            predicate: #Predicate { $0.unitIndex == wholeParagraph }))) ?? 0

        let totals = Statistics.dailyTotals(sessions)
        let calendar = Statistics.calendar
        let meaningful = sessions.filter { $0.durationSeconds >= 60 }
        let night = meaningful.filter {
            let hour = calendar.component(.hour, from: $0.date)
            return hour >= 23 || hour < 4
        }
        let morning = meaningful.filter { (5..<8).contains(calendar.component(.hour, from: $0.date)) }
        let audioSeconds = sessions.filter { $0.mode == .audiobook }.reduce(0) { $0 + $1.durationSeconds }

        var values: [Achievement.Metric: Double] = [:]
        values[.totalMinutes] = sessions.reduce(0) { $0 + $1.durationSeconds } / 60
        values[.polyglot] = max(Double(translated) / 100, Double(words.count) / 50)
        values[.longestStreak] = Double(Statistics.longestStreak(totals, kind: settings.goalKind,
                                                                 value: settings.goalValue))
        values[.audioHours] = audioSeconds / 3600
        values[.bestDayMinutes] = (totals.values.map(\.seconds).max() ?? 0) / 60
        values[.formats] = Double(Set(books.filter { !$0.isSample }.map(\.formatRaw)).count)
        values[.nightSessions] = Double(night.count)
        values[.morningSessions] = Double(morning.count)
        values[.finishedBooks] = Double(books.filter { $0.finishedAt != nil }.count)
        values[.savedWords] = Double(words.count)
        values[.totalWords] = Double(sessions.reduce(0) { $0 + $1.wordsCount })
        values[.totalPages] = sessions.reduce(0) { $0 + $1.pagesEquivalent }
        values[.flashcards] = Double(words.reduce(0) { $0 + $1.reviewCount })
        return values
    }
}
