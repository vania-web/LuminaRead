import Foundation
import SwiftData
import UIKit

/// Зберігання файлів книг, імпорт та позиція читання.
@MainActor
final class LibraryService {
    private let context: ModelContext
    private let parser = BookParserService()
    private var cachedDocument: (id: UUID, document: BookDocument)?

    init(context: ModelContext) {
        self.context = context
    }

    nonisolated static var booksDirectory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let directory = base.appendingPathComponent("Books", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    func fileURL(for book: BookRecord) -> URL {
        Self.booksDirectory.appendingPathComponent(book.fileName)
    }

    func book(id: UUID) -> BookRecord? {
        var descriptor = FetchDescriptor<BookRecord>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        return try? context.fetch(descriptor).first
    }

    /// Розібраний документ; остання відкрита книга тримається в пам'яті.
    func document(for book: BookRecord) async throws -> BookDocument {
        if let cachedDocument, cachedDocument.id == book.id { return cachedDocument.document }
        let id = book.id
        let document = try await parser.parse(url: fileURL(for: book), format: book.format, fallbackTitle: book.title)
        cachedDocument = (id, document)
        return document
    }

    @discardableResult
    func importBook(from url: URL, isSample: Bool = false) async throws -> BookRecord {
        let accessing = url.startAccessingSecurityScopedResource()
        defer { if accessing { url.stopAccessingSecurityScopedResource() } }

        guard let format = BookFormat(fileExtension: url.pathExtension) else {
            throw BookParseError.unsupportedFormat(url.pathExtension)
        }
        let id = UUID()
        let fileName = "\(id.uuidString).\(url.pathExtension.lowercased())"
        let destination = Self.booksDirectory.appendingPathComponent(fileName)
        let fallbackTitle = url.deletingPathExtension().lastPathComponent

        do {
            try await Task.detached { try LibraryService.coordinatedCopy(from: url, to: destination) }.value
            let size = (try? destination.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            let document = try await parser.parse(url: destination, format: format, fallbackTitle: fallbackTitle)

            if let existing = duplicate(title: document.title, author: document.author, format: format, size: size) {
                try? FileManager.default.removeItem(at: destination)
                return existing
            }

            let cover = await Task.detached { document.coverData.flatMap(LibraryService.thumbnail) }.value
            let record = BookRecord(id: id, title: document.title, author: document.author, format: format,
                                    fileName: fileName, fileSize: size, languageCode: document.languageCode,
                                    coverData: cover, isSample: isSample)
            context.insert(record)
            try context.save()
            cachedDocument = (id, document)
            removeIfInInbox(url)
            return record
        } catch let error as BookParseError {
            try? FileManager.default.removeItem(at: destination)
            throw error
        } catch {
            try? FileManager.default.removeItem(at: destination)
            throw BookParseError.corrupted(error.localizedDescription)
        }
    }

    private func duplicate(title: String, author: String, format: BookFormat, size: Int) -> BookRecord? {
        let descriptor = FetchDescriptor<BookRecord>(predicate: #Predicate { $0.fileSize == size })
        let sameSize = (try? context.fetch(descriptor)) ?? []
        return sameSize.first { $0.title == title && $0.author == author && $0.formatRaw == format.rawValue }
    }

    private func removeIfInInbox(_ url: URL) {
        if url.deletingLastPathComponent().lastPathComponent == "Inbox" {
            try? FileManager.default.removeItem(at: url)
        }
    }

    func delete(_ book: BookRecord) {
        let id = book.id
        try? FileManager.default.removeItem(at: fileURL(for: book))
        try? context.delete(model: Bookmark.self, where: #Predicate { $0.bookID == id })
        try? context.delete(model: Highlight.self, where: #Predicate { $0.bookID == id })
        try? context.delete(model: CachedTranslation.self, where: #Predicate { $0.bookID == id })
        context.delete(book)
        try? context.save()
        if cachedDocument?.id == id { cachedDocument = nil }
    }

    /// Записує зміни одразу: система може закрити застосунок раніше за автозбереження.
    func save() {
        try? context.save()
    }

    func updatePosition(bookID: UUID, chapter: Int, segment: Int, progress: Double) {
        guard let book = book(id: bookID) else { return }
        book.chapterIndex = chapter
        book.segmentIndex = segment
        book.progress = progress
        book.lastOpenedAt = .now
        if progress >= 0.98, book.finishedAt == nil { book.finishedAt = .now }
    }

    /// Стартова бібліотека під час першого запуску.
    func installSamplesIfNeeded() async {
        let key = "samplesInstalled"
        guard !UserDefaults.standard.bool(forKey: key) else { return }
        let samples = [("der_leuchtturm", "fb2"), ("alice_in_wonderland", "epub")]
        var installed = 0
        for (name, ext) in samples {
            guard let url = Bundle.main.url(forResource: name, withExtension: ext) else { continue }
            if (try? await importBook(from: url, isSample: true)) != nil { installed += 1 }
        }
        if installed == samples.count { UserDefaults.standard.set(true, forKey: key) }
    }

    nonisolated private static func coordinatedCopy(from source: URL, to destination: URL) throws {
        var coordinationError: NSError?
        var copyError: Error?
        NSFileCoordinator().coordinate(readingItemAt: source, options: [], error: &coordinationError) { readURL in
            do {
                try FileManager.default.copyItem(at: readURL, to: destination)
            } catch {
                copyError = error
            }
        }
        if let coordinationError { throw coordinationError }
        if let copyError { throw copyError }
    }

    nonisolated private static func thumbnail(_ data: Data) -> Data? {
        guard let image = UIImage(data: data), image.size.width > 0, image.size.height > 0 else { return nil }
        let scale = min(1, 600 / max(image.size.width, image.size.height))
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).jpegData(withCompressionQuality: 0.85) { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
    }
}
