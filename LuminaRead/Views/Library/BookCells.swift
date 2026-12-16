import SwiftData
import SwiftUI
import UIKit

struct BookCover: View {
    let book: BookRecord

    var body: some View {
        Color.clear
            .aspectRatio(0.68, contentMode: .fit)
            .overlay {
                if let data = book.coverData, let image = UIImage(data: data) {
                    Image(uiImage: image).resizable().scaledToFill()
                } else {
                    placeholder
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .overlay(alignment: .topTrailing) {
                Text(book.format.badge)
                    .font(.system(size: 9, weight: .bold))
                    .padding(.horizontal, 5)
                    .padding(.vertical, 2)
                    .background(.ultraThinMaterial, in: Capsule())
                    .padding(4)
            }
            .shadow(color: .black.opacity(0.18), radius: 4, y: 2)
    }

    private var placeholder: some View {
        let hue = Double(abs(stableHash(book.title) % 360)) / 360
        return ZStack {
            LinearGradient(colors: [Color(hue: hue, saturation: 0.45, brightness: 0.75),
                                    Color(hue: hue, saturation: 0.6, brightness: 0.45)],
                           startPoint: .top, endPoint: .bottom)
            Text(book.title)
                .font(.system(size: 13, weight: .semibold, design: .serif))
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)
                .padding(8)
        }
    }
}

struct BookGridCell: View {
    let book: BookRecord

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            BookCover(book: book)
            Text(book.title).font(.caption).fontWeight(.medium).lineLimit(2)
            ProgressView(value: book.finishedAt != nil ? 1 : book.progress)
        }
    }
}

struct BookRow: View {
    let book: BookRecord

    var body: some View {
        HStack(spacing: 14) {
            BookCover(book: book).frame(width: 56)
            VStack(alignment: .leading, spacing: 4) {
                Text(book.title).font(.headline).lineLimit(2)
                if !book.author.isEmpty {
                    Text(book.author).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                }
                ProgressView(value: book.finishedAt != nil ? 1 : book.progress)
                Text(book.finishedAt != nil ? "Прочитано" : "\(Int(book.progress * 100))%")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .contentShape(Rectangle())
    }
}

/// Кільце денної цілі, серія, тижнева та річна цілі на головному екрані; дотик відкриває редагування.
struct TodaySummaryCard: View {
    @Environment(AppModel.self) private var app
    @Query private var sessions: [ReadingSession]
    @Query private var books: [BookRecord]
    @State private var editing = false

    var body: some View {
        let settings = app.settings
        let totals = Statistics.dailyTotals(sessions)
        let today = totals[Statistics.calendar.startOfDay(for: .now)]
        let fraction = Statistics.goalFraction(today, kind: settings.goalKind, value: settings.goalValue)
        let streak = Statistics.currentStreak(totals, kind: settings.goalKind, value: settings.goalValue)
        let year = Statistics.interval(for: .year)
        let week = Statistics.interval(for: .week)
        let finished = books.filter { book in book.finishedAt.map(year.contains) ?? false }.count
        let weekBooks = books.filter { book in book.finishedAt.map(week.contains) ?? false }.count
        let weekMinutes = Int(totals.filter { week.contains($0.key) }.values.reduce(0) { $0 + $1.seconds } / 60)
        let done = settings.goalKind == .minutes ? (today?.seconds ?? 0) / 60 : (today?.pages ?? 0)

        Button { editing = true } label: {
            HStack(spacing: 18) {
                GoalRing(fraction: fraction, lineWidth: 11)
                    .frame(width: 76, height: 76)
                    .overlay { Text("\(Int(min(fraction, 9.99) * 100))%").font(.footnote.bold()) }
                VStack(alignment: .leading, spacing: 5) {
                    Text("Сьогодні: \(Int(done)) / \(settings.goalValue) \(settings.goalKind.unit)")
                        .font(.headline)
                    Text("🔥 Серія: \(Formatting.plural(streak, "день", "дні", "днів"))")
                    if settings.weeklyMinutesGoal > 0 {
                        Text("🗓 Тиждень: \(weekMinutes) / \(settings.weeklyMinutesGoal) хв")
                    }
                    if settings.weeklyBookGoal > 0 {
                        Text("📖 Книг за тиждень: \(weekBooks) з \(settings.weeklyBookGoal)")
                    }
                    Text("📚 За рік: \(finished) з \(settings.yearlyBookGoal)")
                }
                .font(.subheadline)
                .foregroundStyle(.primary)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.footnote).foregroundStyle(.tertiary)
            }
            .padding()
            .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 18))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint("Відкриває налаштування цілей")
        .sheet(isPresented: $editing) { GoalsSheet(settings: settings) }
    }
}

struct GoalRing: View {
    let fraction: Double
    let lineWidth: CGFloat
    @State private var shown = 0.0

    var body: some View {
        ZStack {
            Circle().stroke(Color.accentColor.opacity(0.18), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: min(shown, 1))
                .stroke(AngularGradient(colors: [.orange, .pink, .orange], center: .center),
                        style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .padding(lineWidth / 2)
        .onAppear { withAnimation(.easeOut(duration: 1)) { shown = fraction } }
        .onChange(of: fraction) { _, value in withAnimation(.easeOut(duration: 0.6)) { shown = value } }
    }
}
