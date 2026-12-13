import Foundation

enum Timeframe: String, CaseIterable, Identifiable {
    case day, week, month, year

    var id: String { rawValue }

    var title: String {
        switch self {
        case .day: return "День"
        case .week: return "Тиждень"
        case .month: return "Місяць"
        case .year: return "Рік"
        }
    }

    var component: Calendar.Component {
        switch self {
        case .day: return .day
        case .week: return .weekOfYear
        case .month: return .month
        case .year: return .year
        }
    }

    /// Крок стовпчиків на графіку.
    var bucketUnit: Calendar.Component {
        switch self {
        case .day: return .hour
        case .week, .month: return .day
        case .year: return .month
        }
    }
}

struct StatBucket: Identifiable {
    let date: Date
    var readingMinutes = 0.0
    var listeningMinutes = 0.0
    var words = 0

    var id: Date { date }
}

struct StatSummary {
    var readingSeconds = 0.0
    var listeningSeconds = 0.0
    var words = 0
    var pages = 0.0

    var wordsPerMinute = 0
}

struct DayTotal {
    var seconds = 0.0
    var pages = 0.0
}

enum Statistics {
    static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: "uk_UA")
        calendar.firstWeekday = 2
        return calendar
    }

    static func interval(for timeframe: Timeframe, now: Date = .now) -> DateInterval {
        calendar.dateInterval(of: timeframe.component, for: now) ?? DateInterval(start: now, duration: 0)
    }

    static func buckets(_ sessions: [ReadingSession], timeframe: Timeframe, now: Date = .now) -> [StatBucket] {
        let calendar = calendar
        let interval = interval(for: timeframe, now: now)
        var buckets: [StatBucket] = []
        var date = interval.start
        while date < interval.end {
            buckets.append(StatBucket(date: date))
            guard let next = calendar.date(byAdding: timeframe.bucketUnit, value: 1, to: date), next > date else { break }
            date = next
        }
        for session in sessions where session.date >= interval.start && session.date < interval.end {
            guard let index = buckets.lastIndex(where: { $0.date <= session.date }) else { continue }
            if session.mode == .reading {
                buckets[index].readingMinutes += session.durationSeconds / 60
            } else {
                buckets[index].listeningMinutes += session.durationSeconds / 60
            }
            buckets[index].words += session.wordsCount
        }
        return buckets
    }

    static func summary(_ sessions: [ReadingSession], timeframe: Timeframe, now: Date = .now) -> StatSummary {
        let interval = interval(for: timeframe, now: now)
        var summary = StatSummary()
        var readingWords = 0
        for session in sessions where session.date >= interval.start && session.date < interval.end {
            if session.mode == .reading {
                summary.readingSeconds += session.durationSeconds
                readingWords += session.wordsCount
            } else {
                summary.listeningSeconds += session.durationSeconds
            }
            summary.words += session.wordsCount
            summary.pages += session.pagesEquivalent
        }
        if summary.readingSeconds >= 60 {
            summary.wordsPerMinute = Int(Double(readingWords) / (summary.readingSeconds / 60))
        }
        return summary
    }

    static func dailyTotals(_ sessions: [ReadingSession]) -> [Date: DayTotal] {
        let calendar = calendar
        var totals: [Date: DayTotal] = [:]
        for session in sessions {
            let day = calendar.startOfDay(for: session.date)
            totals[day, default: DayTotal()].seconds += session.durationSeconds
            totals[day, default: DayTotal()].pages += session.pagesEquivalent
        }
        return totals
    }

    static func goalFraction(_ total: DayTotal?, kind: GoalKind, value: Int) -> Double {
        guard let total, value > 0 else { return 0 }
        let done = kind == .minutes ? total.seconds / 60 : total.pages
        return done / Double(value)
    }

    /// Серія днів із виконаною ціллю. Незавершений сьогоднішній день її не обриває.
    static func currentStreak(_ totals: [Date: DayTotal], kind: GoalKind, value: Int, now: Date = .now) -> Int {
        let calendar = calendar
        var day = calendar.startOfDay(for: now)
        if goalFraction(totals[day], kind: kind, value: value) < 1 {
            guard let yesterday = calendar.date(byAdding: .day, value: -1, to: day) else { return 0 }
            day = yesterday
        }
        var streak = 0
        while goalFraction(totals[day], kind: kind, value: value) >= 1 {
            streak += 1
            guard let previous = calendar.date(byAdding: .day, value: -1, to: day) else { break }
            day = previous
        }
        return streak
    }

    static func longestStreak(_ totals: [Date: DayTotal], kind: GoalKind, value: Int) -> Int {
        let calendar = calendar
        let days = totals.keys.filter { goalFraction(totals[$0], kind: kind, value: value) >= 1 }.sorted()
        var longest = 0
        var current = 0
        var previous: Date?
        for day in days {
            if let previous, calendar.date(byAdding: .day, value: 1, to: previous) == day {
                current += 1
            } else {
                current = 1
            }
            longest = max(longest, current)
            previous = day
        }
        return longest
    }
}
