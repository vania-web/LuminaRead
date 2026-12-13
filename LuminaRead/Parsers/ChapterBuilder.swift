import Foundation

/// Накопичує абзаци й ділить їх на розділи однаково для всіх форматів.
struct ChapterBuilder {
    private struct Draft {
        let kind: TextSegment.Kind
        let text: String
        let page: Int?
    }

    private static let maxSegments = 250

    private var chapters: [BookChapter] = []
    private var drafts: [Draft] = []
    private var title = ""

    private var hasBody: Bool { drafts.contains { $0.kind != .heading } }

    mutating func startChapter(_ newTitle: String) {
        if hasBody { flush() }
        let cleaned = newTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        if !cleaned.isEmpty { title = String(cleaned.prefix(120)) }
    }

    mutating func add(_ kind: TextSegment.Kind, _ text: String, page: Int? = nil) {
        let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return }
        for part in TextTools.splitLong(cleaned, limit: 1400) {
            drafts.append(Draft(kind: kind, text: part, page: page))
        }
        if drafts.count >= Self.maxSegments { flush() }
    }

    private mutating func flush() {
        guard !drafts.isEmpty else { return }
        let index = chapters.count
        let segments = drafts.enumerated().map { offset, draft in
            TextSegment(id: offset, kind: draft.kind, text: draft.text, pageIndex: draft.page)
        }
        chapters.append(BookChapter(id: index, title: title.isEmpty ? "Розділ \(index + 1)" : title, segments: segments))
        drafts.removeAll()
    }

    mutating func finish() -> [BookChapter] {
        flush()
        return chapters
    }
}
