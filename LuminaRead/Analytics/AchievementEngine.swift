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

    static let all: [Achievement] = [
        .init(id: "first_steps", title: "Перші кроки", detail: "Читайте чи слухайте 15 хвилин",
              symbol: "figure.walk", metric: .totalMinutes, target: 15),
        .init(id: "polyglot", title: "Поліглот", detail: "Перекладіть 100 абзаців або збережіть 50 слів",
              symbol: "globe.europe.africa.fill", metric: .polyglot, target: 1),
        .init(id: "iron_rhythm", title: "Залізний ритм", detail: "7 днів поспіль із виконаною ціллю",
              symbol: "flame.fill", metric: .longestStreak, target: 7),
        .init(id: "unbreakable", title: "Незламна звичка", detail: "30 днів поспіль із виконаною ціллю",
              symbol: "bolt.shield.fill", metric: .longestStreak, target: 30),
        .init(id: "listener", title: "Слухач", detail: "5 годин у режимі аудіокниги",
              symbol: "headphones", metric: .audioHours, target: 5),
        .init(id: "marathon", title: "Книжковий марафон", detail: "60 хвилин за один день",
              symbol: "figure.run", metric: .bestDayMinutes, target: 60),
        .init(id: "librarian", title: "Бібліотекар", detail: "Додайте книги у 5 різних форматах",
              symbol: "books.vertical.fill", metric: .formats, target: 5),
        .init(id: "night_owl", title: "Нічний читач", detail: "Читайте між 23:00 та 04:00",
              symbol: "moon.stars.fill", metric: .nightSessions, target: 1),
        .init(id: "early_bird", title: "Рання пташка", detail: "Читайте між 05:00 та 08:00",
              symbol: "sunrise.fill", metric: .morningSessions, target: 1),
        .init(id: "first_book", title: "Перша фінішна пряма", detail: "Дочитайте першу книгу",
              symbol: "flag.checkered", metric: .finishedBooks, target: 1),
        .init(id: "bookworm", title: "Книжковий хробак", detail: "Дочитайте 10 книг",
              symbol: "crown.fill", metric: .finishedBooks, target: 10),
        .init(id: "collector", title: "Колекціонер слів", detail: "Збережіть 10 слів у словник",
              symbol: "character.book.closed.fill", metric: .savedWords, target: 10),
        .init(id: "ten_thousand", title: "Десять тисяч", detail: "Прочитайте чи прослухайте 10 000 слів",
              symbol: "textformat.123", metric: .totalWords, target: 10_000),
        .init(id: "mountaineer", title: "Сторінковий альпініст", detail: "Подолайте 500 сторінок",
              symbol: "mountain.2.fill", metric: .totalPages, target: 500),
        .init(id: "memory", title: "Міцна пам'ять", detail: "Повторіть 100 флеш-карток",
              symbol: "brain.head.profile", metric: .flashcards, target: 100),
    ]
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
