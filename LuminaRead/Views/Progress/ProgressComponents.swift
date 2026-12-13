import SwiftData
import SwiftUI

/// Теплова карта у стилі GitHub: тиждень — стовпчик, понеділок зверху.
struct HeatmapView: View {
    let totals: [Date: DayTotal]

    private var weeks: [[Date]] {
        let calendar = Statistics.calendar
        let today = calendar.startOfDay(for: .now)
        guard let thisWeek = calendar.dateInterval(of: .weekOfYear, for: today)?.start,
              let start = calendar.date(byAdding: .weekOfYear, value: -52, to: thisWeek) else { return [] }
        return (0..<53).compactMap { week -> [Date]? in
            guard let monday = calendar.date(byAdding: .weekOfYear, value: week, to: start) else { return nil }
            return (0..<7).compactMap { calendar.date(byAdding: .day, value: $0, to: monday) }
                .filter { $0 <= today }
        }
    }

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(alignment: .top, spacing: 3) {
                ForEach(weeks, id: \.first) { week in
                    VStack(spacing: 3) {
                        ForEach(week, id: \.self) { day in
                            RoundedRectangle(cornerRadius: 2)
                                .fill(color(for: totals[day]?.seconds ?? 0))
                                .frame(width: 12, height: 12)
                                .accessibilityLabel(
                                    "\(day.formatted(date: .abbreviated, time: .omitted)): \(Formatting.duration(totals[day]?.seconds ?? 0))")
                        }
                    }
                }
            }
            .frame(height: 102, alignment: .top)
        }
        .defaultScrollAnchor(.trailing)
    }

    private func color(for seconds: Double) -> Color {
        let minutes = seconds / 60
        if minutes < 1 { return Color.gray.opacity(0.18) }
        if minutes < 10 { return Color.green.opacity(0.35) }
        if minutes < 30 { return Color.green.opacity(0.6) }
        if minutes < 60 { return Color.green.opacity(0.8) }
        return Color.green
    }
}

struct GoalEditor: View {
    @Bindable var settings: AppSettings

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Цілі").font(.headline)
            Picker("Денна ціль", selection: $settings.goalKind) {
                ForEach(GoalKind.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            Stepper("Щодня: \(settings.goalValue) \(settings.goalKind.unit)",
                    value: $settings.goalValue, in: 5...300, step: 5)
            Stepper("Книг на рік: \(settings.yearlyBookGoal)", value: $settings.yearlyBookGoal, in: 1...200)
        }
        .padding()
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 16))
    }
}

struct TrophyCabinet: View {
    let records: [AchievementRecord]

    var body: some View {
        let byID = Dictionary(records.map { ($0.achievementID, $0) }, uniquingKeysWith: { first, _ in first })
        let unlocked = Achievement.all.filter { byID[$0.id]?.unlockedAt != nil }.count

        VStack(alignment: .leading, spacing: 12) {
            Text("Досягнення: \(unlocked) з \(Achievement.all.count)").font(.headline)
            LazyVGrid(columns: [GridItem(.flexible(), alignment: .top), GridItem(.flexible(), alignment: .top)],
                      spacing: 12) {
                ForEach(Achievement.all) { achievement in
                    badge(achievement, record: byID[achievement.id])
                }
            }
        }
    }

    private func badge(_ achievement: Achievement, record: AchievementRecord?) -> some View {
        let isUnlocked = record?.unlockedAt != nil
        return VStack(spacing: 6) {
            Image(systemName: achievement.symbol)
                .font(.title)
                .foregroundStyle(isUnlocked ? Color.yellow : Color.gray)
                .frame(height: 36)
            Text(achievement.title).font(.subheadline.bold()).multilineTextAlignment(.center)
            Text(achievement.detail)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            ProgressView(value: record?.progress ?? 0)
                .tint(isUnlocked ? Color.yellow : Color.accentColor)
            if let date = record?.unlockedAt {
                Text(date.formatted(date: .abbreviated, time: .omitted)).font(.caption2)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity)
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 14))
        .opacity(isUnlocked ? 1 : 0.75)
        .accessibilityElement(children: .combine)
    }
}
