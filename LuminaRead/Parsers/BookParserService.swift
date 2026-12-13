import Foundation

enum BookParseError: LocalizedError {
    case unsupportedFormat(String)
    case corrupted(String)
    case drmProtected
    case passwordProtected
    case noText
    case tooLarge

    var errorDescription: String? {
        switch self {
        case .unsupportedFormat(let ext):
            return "Формат «.\(ext)» не підтримується. Відкрийте EPUB, PDF, FB2, TXT, MD або HTML."
        case .corrupted(let reason):
            return "Файл пошкоджений або має неправильну структуру. \(reason)"
        case .drmProtected:
            return "Книгу захищено DRM, тому її неможливо відкрити. Скористайтеся копією без захисту."
        case .passwordProtected:
            return "PDF захищено паролем. Зніміть захист і додайте файл ще раз."
        case .noText:
            return "У книзі не знайдено тексту."
        case .tooLarge:
            return "Файл завеликий для безпечної обробки на iPhone."
        }
    }
}

/// Зводить усі формати до спільної структури `BookDocument`.
struct BookParserService: Sendable {
    static let maxTextFileSize = 40 * 1024 * 1024

    func parse(url: URL, format: BookFormat, fallbackTitle: String) async throws -> BookDocument {
        try await Task.detached(priority: .userInitiated) {
            try Self.parseSynchronously(url: url, format: format, fallbackTitle: fallbackTitle)
        }.value
    }

    private static func parseSynchronously(url: URL, format: BookFormat, fallbackTitle: String) throws -> BookDocument {
        var document: BookDocument
        switch format {
        case .epub:
            document = try EPUBParser.parse(url: url, fallbackTitle: fallbackTitle)
        case .pdf:
            document = try PDFBookParser.parse(url: url, fallbackTitle: fallbackTitle)
        case .fb2:
            document = try FB2Parser.parse(data: try readData(url), fallbackTitle: fallbackTitle)
        case .txt:
            document = PlainTextParser.parse(text: try readText(url), fallbackTitle: fallbackTitle)
        case .markdown:
            document = MarkdownParser.parse(text: try readText(url), fallbackTitle: fallbackTitle)
        case .html:
            document = HTMLBookParser.parse(text: try readText(url), fallbackTitle: fallbackTitle)
        }

        // Скановані PDF не мають тексту, але їх можна читати в режимі оригінальних сторінок.
        if format != .pdf && document.totalSegments == 0 { throw BookParseError.noText }

        if document.title.isEmpty { document.title = fallbackTitle }
        let sample = document.chapters.lazy
            .flatMap(\.segments)
            .filter { $0.kind == .paragraph }
            .prefix(40)
            .map(\.text)
            .joined(separator: " ")
        if let detected = TextTools.detectLanguage(sample) {
            document.languageCode = detected
        } else {
            document.languageCode = document.languageCode.map { String($0.prefix(2)).lowercased() }
        }
        return document
    }

    private static func readData(_ url: URL) throws -> Data {
        let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        guard size <= maxTextFileSize else { throw BookParseError.tooLarge }
        return try Data(contentsOf: url, options: .mappedIfSafe)
    }

    private static func readText(_ url: URL) throws -> String {
        guard let text = TextEncodingDetector.decode(try readData(url)) else {
            throw BookParseError.corrupted("Не вдалося визначити кодування тексту.")
        }
        return text
    }
}
