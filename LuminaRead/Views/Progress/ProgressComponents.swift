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

struct TrophyCabinet: View {
    let records: [AchievementRecord]

    var body: some View {
        let byID = Dictionary(records.map { ($0.achievementID, $0) }, uniquingKeysWith: { first, _ in first })
        let unlocked = Achievement.all.filter { byID[$0.id]?.unlockedAt != nil }.count

        VStack(alignment: .leading, spacing: 14) {
            Text("Досягнення: \(unlocked) з \(Achievement.all.count)").font(.headline)
            ForEach(Achievement.families, id: \.first?.family) { tiers in
                card(tiers, byID: byID)
            }
        }
    }

    private func card(_ tiers: [Achievement], byID: [String: AchievementRecord]) -> some View {
        let done = tiers.filter { byID[$0.id]?.unlockedAt != nil }
        let current = done.last
        let next = tiers.first { byID[$0.id]?.unlockedAt == nil }
        let shown = current ?? tiers[0]
        let progress = next.flatMap { byID[$0.id]?.progress } ?? 1
        let reached = !done.isEmpty

        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 16) {
                ZStack(alignment: .bottomTrailing) {
                    Image(systemName: shown.symbol)
                        .font(.system(size: 38))
                        .foregroundStyle(reached ? Color.yellow : Color.gray)
                        .frame(width: 72, height: 72)
                        .background((reached ? Color.yellow : Color.gray).opacity(0.15), in: Circle())
                    if tiers.count > 1 {
                        Text(reached ? shown.numeral : "—")
                            .font(.caption.bold())
                            .foregroundStyle(reached ? Color.black : Color.white)
                            .padding(.horizontal, 7).padding(.vertical, 3)
                            .background(reached ? Color.yellow : Color.gray, in: Capsule())
                    }
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(shown.title).font(.title3.bold())
                    Text(next?.detail ?? "Усі рівні пройдено").font(.subheadline).foregroundStyle(.secondary)
                    if let date = current.flatMap({ byID[$0.id]?.unlockedAt }) {
                        Text("Здобуто " + date.formatted(date: .abbreviated, time: .omitted))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 0)
            }

            if next != nil {
                VStack(alignment: .leading, spacing: 4) {
                    ProgressView(value: progress).tint(Color.accentColor)
                    if let next, tiers.count > 1 {
                        Text("До рівня \(next.numeral): \(Int(progress * 100)) %")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            }

            if tiers.count > 1 {
                HStack(spacing: 8) {
                    ForEach(tiers) { tier in
                        let got = byID[tier.id]?.unlockedAt != nil
                        Text(tier.numeral)
                            .font(.footnote.bold())
                            .frame(maxWidth: .infinity, minHeight: 32)
                            .foregroundStyle(got ? Color.black : Color.secondary)
                            .background(got ? Color.yellow : Color.gray.opacity(0.2), in: RoundedRectangle(cornerRadius: 8))
                    }
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 18))
        .opacity(reached ? 1 : 0.8)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(shown.title). \(next?.detail ?? "Усі рівні пройдено")")
    }
}
