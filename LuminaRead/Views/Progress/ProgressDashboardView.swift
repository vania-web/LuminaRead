import Charts
import SwiftData
import SwiftUI

struct ProgressDashboardView: View {
    @Environment(AppModel.self) private var app
    @Query private var sessions: [ReadingSession]
    @Query private var records: [AchievementRecord]
    @State private var timeframe = Timeframe.week

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    TodaySummaryCard()

                    Picker("Період", selection: $timeframe) {
                        ForEach(Timeframe.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)

                    TimeChart(buckets: Statistics.buckets(sessions, timeframe: timeframe), timeframe: timeframe)
                        .id(timeframe)
                    summaryGrid
                    WordsChart(buckets: Statistics.buckets(sessions, timeframe: timeframe), timeframe: timeframe)

                    Text("Активність за рік").font(.headline)
                    HeatmapView(totals: Statistics.dailyTotals(sessions))

                    GoalEditor(settings: app.settings)

                    TrophyCabinet(records: records)
                }
                .padding()
            }
            .navigationTitle("Прогрес")
            .onAppear {
                app.tracker.flush()
            }
        }
    }

    private var summaryGrid: some View {
        let summary = Statistics.summary(sessions, timeframe: timeframe)
        return LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
            StatTile(title: "Читання", value: Formatting.duration(summary.readingSeconds), symbol: "book")
            StatTile(title: "Прослуховування", value: Formatting.duration(summary.listeningSeconds), symbol: "headphones")
            StatTile(title: "Слова", value: "\(summary.words)", symbol: "textformat")
            StatTile(title: "Сторінки", value: String(format: "%.1f", summary.pages), symbol: "doc")
            StatTile(title: "Швидкість читання", value: summary.wordsPerMinute > 0
                        ? "\(summary.wordsPerMinute) сл/хв" : "—", symbol: "speedometer")
        }
    }
}

struct StatTile: View {
    let title: String
    let value: String
    let symbol: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(title, systemImage: symbol).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.title3.bold())
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 14))
    }
}

/// Читання проти прослуховування; торкніться стовпчика, щоб побачити значення.
struct TimeChart: View {
    let buckets: [StatBucket]
    let timeframe: Timeframe
    @State private var selectedDate: Date? = nil

    private var selected: StatBucket? {
        guard let selectedDate else { return nil }
        return buckets.last { $0.date <= selectedDate }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Час, хвилини").font(.headline)
            if let selected {
                Text("\(label(selected.date)): читання \(Int(selected.readingMinutes)) хв, аудіо \(Int(selected.listeningMinutes)) хв")
                    .font(.caption)
            } else {
                Text("Торкніться графіка для деталей").font(.caption).foregroundStyle(.secondary)
            }
            Chart {
                ForEach(buckets) { bucket in
                    BarMark(x: .value("Дата", bucket.date, unit: timeframe.bucketUnit),
                            y: .value("Хвилини", bucket.readingMinutes))
                        .foregroundStyle(by: .value("Тип", "Читання"))
                    BarMark(x: .value("Дата", bucket.date, unit: timeframe.bucketUnit),
                            y: .value("Хвилини", bucket.listeningMinutes))
                        .foregroundStyle(by: .value("Тип", "Аудіо"))
                }
            }
            .chartForegroundStyleScale(["Читання": Color.accentColor, "Аудіо": Color.orange])
            .chartXSelection(value: $selectedDate)
            .frame(height: 220)
        }
    }

    private func label(_ date: Date) -> String {
        let style = Date.FormatStyle(locale: Locale(identifier: "uk_UA"))
        switch timeframe {
        case .day: return date.formatted(style.hour())
        case .week, .month: return date.formatted(style.day().month())
        case .year: return date.formatted(style.month(.wide))
        }
    }
}

struct WordsChart: View {
    let buckets: [StatBucket]
    let timeframe: Timeframe

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Прочитані слова").font(.headline)
            Chart(buckets) { bucket in
                AreaMark(x: .value("Дата", bucket.date, unit: timeframe.bucketUnit),
                         y: .value("Слова", bucket.words))
                    .foregroundStyle(Color.accentColor.opacity(0.25))
                LineMark(x: .value("Дата", bucket.date, unit: timeframe.bucketUnit),
                         y: .value("Слова", bucket.words))
                    .foregroundStyle(Color.accentColor)
            }
            .frame(height: 140)
        }
    }
}
