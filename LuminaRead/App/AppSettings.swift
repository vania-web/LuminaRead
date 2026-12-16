import Observation
import SwiftUI

enum ReaderTheme: String, CaseIterable, Identifiable {
    case light, sepia, dark, black

    var id: String { rawValue }

    var title: String {
        switch self {
        case .light: return "Світла"
        case .sepia: return "Сепія"
        case .dark: return "Темна"
        case .black: return "OLED Чорна"
        }
    }

    var background: Color {
        switch self {
        case .light: return Color(red: 0.99, green: 0.99, blue: 0.98)
        case .sepia: return Color(red: 0.96, green: 0.92, blue: 0.83)
        case .dark: return Color(red: 0.11, green: 0.11, blue: 0.12)
        case .black: return .black
        }
    }

    var text: Color {
        switch self {
        case .light: return Color(red: 0.10, green: 0.10, blue: 0.11)
        case .sepia: return Color(red: 0.26, green: 0.19, blue: 0.11)
        case .dark: return Color(red: 0.87, green: 0.87, blue: 0.86)
        case .black: return Color(red: 0.78, green: 0.78, blue: 0.77)
        }
    }

    var translationText: Color {
        switch self {
        case .light: return Color(red: 0.20, green: 0.35, blue: 0.62)
        case .sepia: return Color(red: 0.50, green: 0.30, blue: 0.12)
        case .dark: return Color(red: 0.56, green: 0.71, blue: 0.95)
        case .black: return Color(red: 0.48, green: 0.63, blue: 0.86)
        }
    }

    var isDark: Bool { self == .dark || self == .black }
    var colorScheme: ColorScheme { isDark ? .dark : .light }
}

enum ReaderFont: String, CaseIterable, Identifiable {
    case sans, serif, georgia

    var id: String { rawValue }

    var title: String {
        switch self {
        case .sans: return "SF Pro"
        case .serif: return "New York"
        case .georgia: return "Georgia"
        }
    }

    func font(size: CGFloat) -> Font {
        switch self {
        case .sans: return .system(size: size, design: .default)
        case .serif: return .system(size: size, design: .serif)
        case .georgia: return .custom("Georgia", size: size)
        }
    }
}

enum ReaderDisplayMode: String, CaseIterable, Identifiable {
    case parallel, tapToReveal, original

    var id: String { rawValue }

    var title: String {
        switch self {
        case .parallel: return "Паралельний текст"
        case .tapToReveal: return "Переклад за дотиком"
        case .original: return "Лише оригінал"
        }
    }

    var symbol: String {
        switch self {
        case .parallel: return "text.line.first.and.arrowtriangle.forward"
        case .tapToReveal: return "hand.tap"
        case .original: return "doc.plaintext"
        }
    }
}

enum GoalKind: String, CaseIterable, Identifiable, Codable {
    case minutes, pages

    var id: String { rawValue }
    var title: String { self == .minutes ? "Хвилини" : "Сторінки" }
    var unit: String { self == .minutes ? "хв" : "стор." }
}

@MainActor
@Observable
final class AppSettings {
    private let defaults = UserDefaults.standard

    var targetLanguage: String { didSet { defaults.set(targetLanguage, forKey: "targetLanguage") } }
    var provider: TranslationProvider { didSet { defaults.set(provider.rawValue, forKey: "provider") } }
    var cloudBaseURL: String { didSet { defaults.set(cloudBaseURL, forKey: "cloudBaseURL") } }
    var cloudModel: String { didSet { defaults.set(cloudModel, forKey: "cloudModel") } }
    var theme: ReaderTheme { didSet { defaults.set(theme.rawValue, forKey: "theme") } }
    var font: ReaderFont { didSet { defaults.set(font.rawValue, forKey: "font") } }
    var fontSize: Double { didSet { defaults.set(fontSize, forKey: "fontSize") } }
    var lineSpacing: Double { didSet { defaults.set(lineSpacing, forKey: "lineSpacing") } }
    var margin: Double { didSet { defaults.set(margin, forKey: "margin") } }
    var displayMode: ReaderDisplayMode { didSet { defaults.set(displayMode.rawValue, forKey: "displayMode") } }
    var speed: Double { didSet { defaults.set(speed, forKey: "speed") } }
    var bilingualAudio: Bool { didSet { defaults.set(bilingualAudio, forKey: "bilingualAudio") } }
    var voiceIDs: [String: String] { didSet { defaults.set(voiceIDs, forKey: "voiceIDs") } }
    var goalKind: GoalKind { didSet { defaults.set(goalKind.rawValue, forKey: "goalKind") } }
    var goalValue: Int { didSet { defaults.set(goalValue, forKey: "goalValue") } }
    var yearlyBookGoal: Int { didSet { defaults.set(yearlyBookGoal, forKey: "yearlyBookGoal") } }
    /// Хвилини читання на тиждень; 0 — ціль вимкнено.
    var weeklyMinutesGoal: Int { didSet { defaults.set(weeklyMinutesGoal, forKey: "weeklyMinutesGoal") } }
    /// Книг на тиждень; 0 — ціль вимкнено.
    var weeklyBookGoal: Int { didSet { defaults.set(weeklyBookGoal, forKey: "weeklyBookGoal") } }
    /// Власні набори цілей користувача.
    var customGoalPresets: [GoalPreset] {
        didSet { defaults.set(try? JSONEncoder().encode(customGoalPresets), forKey: "customGoalPresets") }
    }
    var libraryShowsGrid: Bool { didSet { defaults.set(libraryShowsGrid, forKey: "libraryShowsGrid") } }
    var pdfShowsOriginal: Bool { didSet { defaults.set(pdfShowsOriginal, forKey: "pdfShowsOriginal") } }
    /// Книга гортається сторінками з анімацією; інакше — суцільна стрічка.
    var pageTurning: Bool { didSet { defaults.set(pageTurning, forKey: "pageTurning") } }

    init() {
        let d = UserDefaults.standard
        targetLanguage = d.string(forKey: "targetLanguage") ?? "uk"
        provider = TranslationProvider(rawValue: d.string(forKey: "provider") ?? "") ?? .apple
        cloudBaseURL = d.string(forKey: "cloudBaseURL") ?? "https://api.openai.com/v1"
        cloudModel = d.string(forKey: "cloudModel") ?? "gpt-4o-mini"
        theme = ReaderTheme(rawValue: d.string(forKey: "theme") ?? "") ?? .light
        font = ReaderFont(rawValue: d.string(forKey: "font") ?? "") ?? .serif
        fontSize = d.object(forKey: "fontSize") as? Double ?? 19
        lineSpacing = d.object(forKey: "lineSpacing") as? Double ?? 6
        margin = d.object(forKey: "margin") as? Double ?? 20
        displayMode = ReaderDisplayMode(rawValue: d.string(forKey: "displayMode") ?? "") ?? .parallel
        speed = d.object(forKey: "speed") as? Double ?? 1.0
        bilingualAudio = d.bool(forKey: "bilingualAudio")
        voiceIDs = d.dictionary(forKey: "voiceIDs") as? [String: String] ?? [:]
        goalKind = GoalKind(rawValue: d.string(forKey: "goalKind") ?? "") ?? .minutes
        goalValue = d.object(forKey: "goalValue") as? Int ?? 20
        yearlyBookGoal = d.object(forKey: "yearlyBookGoal") as? Int ?? 12
        weeklyMinutesGoal = d.object(forKey: "weeklyMinutesGoal") as? Int ?? 0
        weeklyBookGoal = d.object(forKey: "weeklyBookGoal") as? Int ?? 0
        customGoalPresets = d.data(forKey: "customGoalPresets")
            .flatMap { try? JSONDecoder().decode([GoalPreset].self, from: $0) } ?? []
        libraryShowsGrid = d.object(forKey: "libraryShowsGrid") as? Bool ?? true
        pdfShowsOriginal = d.object(forKey: "pdfShowsOriginal") as? Bool ?? true
        pageTurning = d.object(forKey: "pageTurning") as? Bool ?? true
    }
}
