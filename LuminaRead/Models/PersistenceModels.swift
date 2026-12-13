import Foundation
import SwiftData

@Model
final class BookRecord {
    @Attribute(.unique) var id: UUID
    var title: String
    var author: String
    var formatRaw: String
    var fileName: String
    var fileSize: Int
    var languageCode: String?
    @Attribute(.externalStorage) var coverData: Data?
    var addedAt: Date
    var lastOpenedAt: Date?
    var chapterIndex: Int
    var segmentIndex: Int
    var progress: Double
    var finishedAt: Date?
    var isSample: Bool
    /// Остання сторінка оригіналу PDF (скановані сторінки без тексту не мають абзаців).
    var pdfPageIndex: Int?

    var format: BookFormat { BookFormat(rawValue: formatRaw) ?? .txt }

    init(id: UUID = UUID(), title: String, author: String, format: BookFormat, fileName: String,
         fileSize: Int, languageCode: String?, coverData: Data?, isSample: Bool) {
        self.id = id
        self.title = title
        self.author = author
        self.formatRaw = format.rawValue
        self.fileName = fileName
        self.fileSize = fileSize
        self.languageCode = languageCode
        self.coverData = coverData
        self.addedAt = .now
        self.lastOpenedAt = nil
        self.chapterIndex = 0
        self.segmentIndex = 0
        self.progress = 0
        self.finishedAt = nil
        self.isSample = isSample
    }
}

@Model
final class Bookmark {
    var id: UUID
    var bookID: UUID
    var chapterIndex: Int
    var segmentIndex: Int
    var snippet: String
    var createdAt: Date
    /// Сторінка PDF для закладки, поставленої в режимі оригіналу.
    var pageIndex: Int?

    init(bookID: UUID, chapterIndex: Int, segmentIndex: Int, snippet: String, pageIndex: Int? = nil) {
        self.id = UUID()
        self.bookID = bookID
        self.chapterIndex = chapterIndex
        self.segmentIndex = segmentIndex
        self.snippet = snippet
        self.createdAt = .now
        self.pageIndex = pageIndex
    }
}

@Model
final class SavedWord {
    var id: UUID
    var word: String
    var translation: String
    var sourceLanguage: String
    var targetLanguage: String
    var context: String
    var bookTitle: String
    var createdAt: Date
    /// Коробка системи Лейтнера (0...5).
    var box: Int
    var nextReview: Date
    var reviewCount: Int

    init(word: String, translation: String, sourceLanguage: String, targetLanguage: String,
         context: String, bookTitle: String) {
        self.id = UUID()
        self.word = word
        self.translation = translation
        self.sourceLanguage = sourceLanguage
        self.targetLanguage = targetLanguage
        self.context = context
        self.bookTitle = bookTitle
        self.createdAt = .now
        self.box = 0
        self.nextReview = .now
        self.reviewCount = 0
    }
}

@Model
final class CachedTranslation {
    @Attribute(.unique) var key: String
    var bookID: UUID
    var chapterIndex: Int
    var segmentIndex: Int
    /// -1 — увесь абзац; інакше номер речення (двомовне озвучення).
    var unitIndex: Int
    var targetLanguage: String
    var sourceHash: Int
    var text: String
    var createdAt: Date

    init(key: String, bookID: UUID, chapterIndex: Int, segmentIndex: Int, unitIndex: Int,
         targetLanguage: String, sourceHash: Int, text: String) {
        self.key = key
        self.bookID = bookID
        self.chapterIndex = chapterIndex
        self.segmentIndex = segmentIndex
        self.unitIndex = unitIndex
        self.targetLanguage = targetLanguage
        self.sourceHash = sourceHash
        self.text = text
        self.createdAt = .now
    }
}

enum ActivityMode: String, Codable {
    case reading, audiobook
}

@Model
final class ReadingSession {
    var id: UUID
    var date: Date
    var bookID: UUID
    var modeRaw: String
    var durationSeconds: Double
    var wordsCount: Int
    var pagesEquivalent: Double

    var mode: ActivityMode { ActivityMode(rawValue: modeRaw) ?? .reading }

    init(bookID: UUID, mode: ActivityMode) {
        self.id = UUID()
        self.date = .now
        self.bookID = bookID
        self.modeRaw = mode.rawValue
        self.durationSeconds = 0
        self.wordsCount = 0
        self.pagesEquivalent = 0
    }
}

@Model
final class AchievementRecord {
    @Attribute(.unique) var achievementID: String
    var progress: Double
    var unlockedAt: Date?

    init(achievementID: String) {
        self.achievementID = achievementID
        self.progress = 0
        self.unlockedAt = nil
    }
}

enum HighlightColor: String, CaseIterable, Identifiable {
    case yellow, green, blue, pink

    var id: String { rawValue }

    var title: String {
        switch self {
        case .yellow: return "Жовтим"
        case .green: return "Зеленим"
        case .blue: return "Блакитним"
        case .pink: return "Рожевим"
        }
    }
}

/// Виділений кольором фрагмент: у тексті абзацу або на сторінці PDF.
@Model
final class Highlight {
    var id: UUID
    var bookID: UUID
    var chapterIndex: Int
    /// -1 — виділення на сторінці оригіналу PDF.
    var segmentIndex: Int
    var pageIndex: Int?
    /// Межі в тексті абзацу (або сторінки) в одиницях UTF-16.
    var location: Int
    var length: Int
    var colorRaw: String
    var snippet: String
    var createdAt: Date

    var color: HighlightColor { HighlightColor(rawValue: colorRaw) ?? .yellow }
    var range: NSRange { NSRange(location: location, length: length) }

    init(bookID: UUID, chapterIndex: Int, segmentIndex: Int, pageIndex: Int? = nil, range: NSRange,
         color: HighlightColor, snippet: String) {
        self.id = UUID()
        self.bookID = bookID
        self.chapterIndex = chapterIndex
        self.segmentIndex = segmentIndex
        self.pageIndex = pageIndex
        self.location = range.location
        self.length = range.length
        self.colorRaw = color.rawValue
        self.snippet = snippet
        self.createdAt = .now
    }
}
