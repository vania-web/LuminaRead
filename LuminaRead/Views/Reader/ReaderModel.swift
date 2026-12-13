import Foundation
import Observation
import SwiftData

struct WordSelection: Identifiable, Equatable {
    let id = UUID()
    let word: String
    let sentence: String
}

struct ScrollRequest: Equatable {
    let id = UUID()
    let segment: Int
}

/// Стан відкритої книги.
@MainActor
@Observable
final class ReaderModel {
    let book: BookRecord
    private(set) var document: BookDocument?
    private(set) var loadError: String?
    private(set) var chapterIndex = 0
    var visibleSegment: Int?
    private(set) var scrollRequest: ScrollRequest?
    private(set) var translations: [Int: String] = [:]
    private(set) var failures: [Int: String] = [:]
    private(set) var pending: Set<Int> = []
    var revealed: Set<Int> = []
    var selectedWord: WordSelection?
    /// Сторінка для режиму оригіналу PDF.
    private(set) var pdfPage = 0
    private(set) var pdfJump = 0

    private let app: AppModel
    /// Мова та провайдер, для яких заповнено `translations`.
    @ObservationIgnored private var translationSetup = ""
    @ObservationIgnored private var lastReadSegment = 0
    @ObservationIgnored private var countedSegments: Set<String> = []
    @ObservationIgnored private var wordRangeCache: [Int: [NSRange]] = [:]

    init(book: BookRecord, app: AppModel) {
        self.book = book
        self.app = app
    }

    var chapter: BookChapter? { document?.chapters[safe: chapterIndex] }

    var topSegment: Int { max(0, visibleSegment ?? 0) }

    func load() async {
        guard document == nil else { return }
        do {
            let loaded = try await app.library.document(for: book)
            document = loaded
            chapterIndex = min(book.chapterIndex, max(0, loaded.chapters.count - 1))
            let segment = book.segmentIndex
            pdfPage = loaded.chapters[safe: chapterIndex]?.segments[safe: segment]?.pageIndex ?? 0
            lastReadSegment = segment
            requestScroll(to: segment)
        } catch {
            loadError = error.localizedDescription
        }
    }

    func wordRanges(for segment: TextSegment) -> [NSRange] {
        if let cached = wordRangeCache[segment.id] { return cached }
        let ranges = TextTools.wordRanges(in: segment.text)
        wordRangeCache[segment.id] = ranges
        return ranges
    }

    // MARK: - Навігація

    func go(toChapter index: Int, segment: Int = 0) {
        guard let document, document.chapters.indices.contains(index) else { return }
        showChapter(index)
        lastReadSegment = segment
        savePosition(segment: segment)
        if let page = document.chapters[index].segments[safe: segment]?.pageIndex {
            pdfPage = page
            pdfJump += 1
        }
        requestScroll(to: segment)
        if app.player.bookID == book.id { app.player.jump(chapter: index, segment: segment) }
    }

    /// Аудіоплеєр перейшов далі — читалка йде за ним.
    func follow(chapter index: Int, segment: Int) {
        if index != chapterIndex { showChapter(index) }
        requestScroll(to: segment)
    }

    private func showChapter(_ index: Int) {
        guard index != chapterIndex else { return }
        chapterIndex = index
        translations = [:]
        failures = [:]
        pending = []
        revealed = []
        wordRangeCache = [:]
        visibleSegment = nil
    }

    private func requestScroll(to segment: Int) {
        scrollRequest = ScrollRequest(segment: segment)
    }

    func topSegmentChanged(to segment: Int) {
        guard segment >= 0, app.player.bookID != book.id || app.player.state != .playing else { return }
        app.tracker.userInteracted()
        // Зараховуємо слова лише під час послідовного читання вперед.
        if segment > lastReadSegment && segment - lastReadSegment <= 15 {
            countWords(lastReadSegment..<segment)
        }
        lastReadSegment = segment
        savePosition(segment: segment)
    }

    func reachedEndOfBook() {
        guard let chapter else { return }
        countWords(lastReadSegment..<chapter.segments.count)
        app.library.updatePosition(bookID: book.id, chapter: chapterIndex, segment: topSegment, progress: 1)
        app.achievements.evaluate()
    }

    private func countWords(_ range: Range<Int>) {
        guard let chapter else { return }
        var words = 0
        for index in range where chapter.segments.indices.contains(index) {
            if countedSegments.insert("\(chapterIndex)-\(index)").inserted {
                words += chapter.segments[index].wordCount
            }
        }
        app.tracker.wordsRead(words)
    }

    private func savePosition(segment: Int) {
        guard let document else { return }
        app.library.updatePosition(bookID: book.id, chapter: chapterIndex, segment: segment,
                                   progress: document.progress(chapter: chapterIndex, segment: segment))
    }

    func pdfPageChanged(_ page: Int) {
        guard page != pdfPage, let document else { return }
        app.tracker.userInteracted()
        if page == pdfPage + 1 {
            let words = document.chapters.flatMap(\.segments)
                .filter { $0.pageIndex == pdfPage }
                .reduce(0) { $0 + $1.wordCount }
            if countedSegments.insert("page-\(pdfPage)").inserted { app.tracker.wordsRead(words) }
        }
        pdfPage = page
        guard let position = document.position(forPage: page) else { return }
        showChapter(position.chapter)
        lastReadSegment = position.segment
        visibleSegment = position.segment
        savePosition(segment: position.segment)
    }

    /// Після перемикання з оригіналу на текст показуємо ту саму сторінку.
    func syncAfterModeChange(showsOriginal: Bool) {
        if showsOriginal {
            if let page = chapter?.segments[safe: topSegment]?.pageIndex {
                pdfPage = page
                pdfJump += 1
            }
        } else {
            requestScroll(to: topSegment)
        }
    }

    // MARK: - Переклад

    private var currentSetup: String {
        "\(app.settings.targetLanguage)|\(app.settings.provider.rawValue)"
    }

    /// Скидає переклади, якщо змінилась мова чи провайдер. Безпечно викликати повторно.
    func syncTranslationSettings() {
        guard translationSetup != currentSetup else { return }
        translationSetup = currentSetup
        translations = [:]
        failures = [:]
        pending = []
    }

    /// Переклад абзацу, що з'явився на екрані. Невдалі спроби повторює лише користувач:
    /// інакше прокручування запускало б їх знову й знову.
    func autoTranslate(_ segment: TextSegment) {
        syncTranslationSettings()
        guard failures[segment.id] == nil else { return }
        translate(segment)
    }

    func translate(_ segment: TextSegment) {
        syncTranslationSettings()
        let id = segment.id
        let chapter = chapterIndex
        let setup = translationSetup
        guard translations[id] == nil, !pending.contains(id) else { return }
        if let cached = app.translation.cached(segment.text, bookID: book.id, chapter: chapter, segment: id) {
            translations[id] = cached
            return
        }
        failures[id] = nil
        pending.insert(id)
        Task {
            do {
                let result = try await app.translation.translate(
                    segment.text, source: document?.languageCode, bookID: book.id, chapter: chapter, segment: id)
                guard chapter == chapterIndex, setup == translationSetup else { return }
                translations[id] = result
            } catch {
                guard chapter == chapterIndex, setup == translationSetup else { return }
                // Українська книга з перекладом українською: не показуємо помилку під кожним абзацом.
                if case TranslatorError.sameLanguage = error, app.settings.displayMode == .parallel {
                    pending.remove(id)
                    return
                }
                failures[id] = error.localizedDescription
            }
            pending.remove(id)
        }
    }

    func retranslate(_ segment: TextSegment) {
        app.translation.removeCached(bookID: book.id, chapter: chapterIndex, segment: segment.id)
        translations[segment.id] = nil
        failures[segment.id] = nil
        translate(segment)
    }

    /// Переклад усього розділу для читання без інтернету.
    func translateChapter() {
        chapter?.segments.forEach { translate($0) }
    }

    // MARK: - Закладки та аудіо

    func addBookmark(segment index: Int) {
        guard let segment = chapter?.segments[safe: index] else { return }
        app.container.mainContext.insert(Bookmark(bookID: book.id, chapterIndex: chapterIndex, segmentIndex: index,
                                                  snippet: String(segment.text.prefix(120))))
        try? app.container.mainContext.save()
    }

    func listen(from segment: Int) {
        guard let document, document.totalSegments > 0 else { return }
        if book.format == .pdf { app.settings.pdfShowsOriginal = false }
        app.player.start(document, bookID: book.id, chapter: chapterIndex, segment: segment, cover: book.coverData)
    }

    func toggleAudiobook() {
        if app.player.bookID == book.id {
            app.player.stop()
        } else {
            listen(from: topSegment)
        }
    }
}
