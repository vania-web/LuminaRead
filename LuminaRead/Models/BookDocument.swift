import Foundation

enum BookFormat: String, Codable, CaseIterable, Identifiable, Sendable {
    case epub, pdf, fb2, txt, markdown, html

    var id: String { rawValue }

    var badge: String {
        switch self {
        case .epub: return "EPUB"
        case .pdf: return "PDF"
        case .fb2: return "FB2"
        case .txt: return "TXT"
        case .markdown: return "MD"
        case .html: return "HTML"
        }
    }

    init?(fileExtension: String) {
        switch fileExtension.lowercased() {
        case "epub": self = .epub
        case "pdf": self = .pdf
        case "fb2": self = .fb2
        case "txt", "text": self = .txt
        case "md", "markdown": self = .markdown
        case "html", "htm", "xhtml": self = .html
        default: return nil
        }
    }
}

/// Один абзац (або заголовок) книги — спільна одиниця для перекладу,
/// озвучення, закладок і прогресу в усіх форматах.
struct TextSegment: Identifiable, Hashable, Sendable {
    enum Kind: Sendable { case heading, paragraph, quote, listItem }

    let id: Int
    let kind: Kind
    let text: String
    let pageIndex: Int?
    let wordCount: Int

    init(id: Int, kind: Kind, text: String, pageIndex: Int? = nil) {
        self.id = id
        self.kind = kind
        self.text = text
        self.pageIndex = pageIndex
        self.wordCount = TextTools.wordCount(text)
    }
}

struct BookChapter: Identifiable, Hashable, Sendable {
    let id: Int
    let title: String
    let segments: [TextSegment]
}

struct BookDocument: Sendable {
    var title: String
    var author: String
    var languageCode: String?
    var chapters: [BookChapter]
    var coverData: Data?

    var totalSegments: Int { chapters.reduce(0) { $0 + $1.segments.count } }

    func progress(chapter: Int, segment: Int) -> Double {
        let total = totalSegments
        guard total > 0 else { return 0 }
        let before = chapters.prefix(max(0, chapter)).reduce(0) { $0 + $1.segments.count }
        return min(1, Double(before + max(0, segment)) / Double(total))
    }

    /// Перший абзац на сторінці PDF (або після неї).
    func position(forPage page: Int) -> (chapter: Int, segment: Int)? {
        for chapter in chapters {
            if let segment = chapter.segments.first(where: { ($0.pageIndex ?? 0) >= page }) {
                return (chapter.id, segment.id)
            }
        }
        return nil
    }
}
