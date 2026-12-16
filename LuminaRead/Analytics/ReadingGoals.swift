import Foundation

/// Набір цілей читання: рекомендований або власний.
struct GoalPreset: Codable, Identifiable, Hashable {
    var id: String
    var name: String
    var detail: String
    var kind: GoalKind
    /// Щоденна ціль у хвилинах або сторінках, залежно від `kind`.
    var daily: Int
    /// 0 — ціль вимкнено.
    var weeklyMinutes: Int
    var weeklyBooks: Int
    var yearlyBooks: Int

    var summary: String {
        var parts = ["\(daily) \(kind.unit) на день"]
        if weeklyMinutes > 0 { parts.append("\(weeklyMinutes) хв на тиждень") }
        if weeklyBooks > 0 { parts.append(Formatting.plural(weeklyBooks, "книга", "книги", "книг") + " на тиждень") }
        parts.append(Formatting.plural(yearlyBooks, "книга", "книги", "книг") + " на рік")
        return parts.joined(separator: " · ")
    }

    /// Орієнтовні набори для різних звичок читання.
    static let recommended: [GoalPreset] = [
        GoalPreset(id: "start", name: "Хочу почати читати",
                   detail: "Маленький крок щодня, щоб з'явилась звичка.",
                   kind: .minutes, daily: 10, weeklyMinutes: 70, weeklyBooks: 0, yearlyBooks: 3),
        GoalPreset(id: "beginner", name: "Початківець",
                   detail: "Півгодини на день не забирають багато часу, але книги вже рухаються.",
                   kind: .minutes, daily: 20, weeklyMinutes: 140, weeklyBooks: 0, yearlyBooks: 6),
        GoalPreset(id: "often", name: "Читаю часто",
                   detail: "Для тих, хто читає кілька разів на тиждень і хоче більше.",
                   kind: .minutes, daily: 45, weeklyMinutes: 315, weeklyBooks: 0, yearlyBooks: 24),
        GoalPreset(id: "daily", name: "Читаю щодня",
                   detail: "Для постійних читачів: близько книги на тиждень.",
                   kind: .minutes, daily: 90, weeklyMinutes: 630, weeklyBooks: 1, yearlyBooks: 52),
    ]
}

extension AppSettings {
    /// Поточні цілі, зібрані в набір.
    func currentGoals(named name: String, id: String = UUID().uuidString) -> GoalPreset {
        GoalPreset(id: id, name: name, detail: "Мій набір", kind: goalKind, daily: goalValue,
                   weeklyMinutes: weeklyMinutesGoal, weeklyBooks: weeklyBookGoal, yearlyBooks: yearlyBookGoal)
    }

    func apply(_ preset: GoalPreset) {
        goalKind = preset.kind
        goalValue = preset.daily
        weeklyMinutesGoal = preset.weeklyMinutes
        weeklyBookGoal = preset.weeklyBooks
        yearlyBookGoal = preset.yearlyBooks
    }

    func matches(_ preset: GoalPreset) -> Bool {
        goalKind == preset.kind && goalValue == preset.daily && weeklyMinutesGoal == preset.weeklyMinutes
            && weeklyBookGoal == preset.weeklyBooks && yearlyBookGoal == preset.yearlyBooks
    }
}
