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

/// Абзац у межах усієї книги: сусідні сторінки можуть належати різним розділам.
struct SegmentKey: Hashable {
    let chapter: Int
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
    private(set) var translations: [SegmentKey: String] = [:]
    private(set) var failures: [SegmentKey: String] = [:]
    private(set) var pending: Set<SegmentKey> = []
    var revealed: Set<SegmentKey> = []
    var selectedWord: WordSelection?

    /// Екранні сторінки тексту та номер поточної.
    private(set) var pages: [TextPage] = []
    private(set) var pagesRevision = 0
    private(set) var textPage = 0

    /// Оригінал PDF: відкритий документ і номер сторінки.
    private(set) var pdf: PDFSession?
    private(set) var pdfPage = 0
    private(set) var pdfRevision = 0

    private(set) var bookmarks: [Bookmark] = []
    private(set) var highlights: [Highlight] = []

    private let app: AppModel
    /// Мова та провайдер, для яких заповнено `translations`.
    @ObservationIgnored private var translationSetup = ""
    @ObservationIgnored private var lastReadSegment = 0
    @ObservationIgnored private var countedSegments: Set<String> = []
    @ObservationIgnored private var wordRangeCache: [SegmentKey: [NSRange]] = [:]
    @ObservationIgnored private var layout: PageLayout?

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
            if book.format == .pdf {
                pdf = PDFSession(url: app.library.fileURL(for: book), bookID: book.id)
            }
            chapterIndex = min(book.chapterIndex, max(0, loaded.chapters.count - 1))
            let segment = book.segmentIndex
            pdfPage = book.pdfPageIndex ?? loaded.chapters[safe: chapterIndex]?.segments[safe: segment]?.pageIndex ?? 0
            lastReadSegment = segment
            visibleSegment = segment
            reloadMarks()
            document = loaded
            requestScroll(to: segment)
        } catch {
            loadError = error.localizedDescription
        }
    }

    func wordRanges(for segment: TextSegment, chapter: Int) -> [NSRange] {
        let key = SegmentKey(chapter: chapter, segment: segment.id)
        if let cached = wordRangeCache[key] { return cached }
        let ranges = TextTools.wordRanges(in: segment.text)
        wordRangeCache[key] = ranges
        return ranges
    }

    // MARK: - Сторінки тексту

    /// Перерозкладає книгу, коли змінився розмір екрана чи оформлення.
    func paginate(_ layout: PageLayout) async {
        guard let document, layout != self.layout, layout.width > 50, layout.height > 100 else { return }
        self.layout = layout
        let result = await Task.detached { TextPaginator.paginate(document, layout: layout) }.value
        guard self.layout == layout else { return }
        pages = result
        pagesRevision += 1
        textPage = TextPaginator.index(of: chapterIndex, segment: topSegment, in: result)
    }

    /// Повертає на сторінку з поточним абзацом (після стрічки або стрибка).
    func syncTextPage() {
        guard !pages.isEmpty else { return }
        if let page = pages[safe: textPage], page.chapter == chapterIndex,
           page.slices.contains(where: { $0.segment == topSegment }) { return }
        textPage = TextPaginator.index(of: chapterIndex, segment: topSegment, in: pages)
    }

    /// Перегортання або перехід на сторінку за номером.
    func turn(to index: Int) {
        guard index != textPage, let page = pages[safe: index] else { return }
        if page.chapter != chapterIndex {
            if index == textPage + 1, let chapter { countWords(lastReadSegment..<chapter.segments.count) }
            showChapter(page.chapter)
            lastReadSegment = page.firstSegment
        }
        textPage = index
        visibleSegment = page.firstSegment
        topSegmentChanged(to: page.firstSegment)
        app.library.save()
    }

    // MARK: - Навігація

    func go(toChapter index: Int, segment: Int = 0) {
        guard let document, document.chapters.indices.contains(index) else { return }
        showChapter(index)
        visibleSegment = segment
        lastReadSegment = segment
        savePosition(segment: segment)
        app.library.save()
        if let page = document.chapters[index].segments[safe: segment]?.pageIndex { setPDFPage(page) }
        if !pages.isEmpty { textPage = TextPaginator.index(of: index, segment: segment, in: pages) }
        requestScroll(to: segment)
        if app.player.bookID == book.id { app.player.jump(chapter: index, segment: segment) }
    }

    /// Аудіоплеєр перейшов далі — читалка йде за ним.
    func follow(chapter index: Int, segment: Int, location: Int, paged: Bool) {
        if index != chapterIndex { showChapter(index) }
        guard paged else {
            requestScroll(to: segment)
            return
        }
        visibleSegment = segment
        let spoken = pages.firstIndex { page in
            page.chapter == index && page.slices.contains { $0.segment == segment && location < NSMaxRange($0.range) }
        }
        if let spoken { textPage = spoken }
    }

    private func showChapter(_ index: Int) {
        guard index != chapterIndex else { return }
        chapterIndex = index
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
        if let chapter { countWords(lastReadSegment..<chapter.segments.count) }
        app.library.updatePosition(bookID: book.id, chapter: chapterIndex, segment: topSegment, progress: 1)
        app.achievements.evaluate()
    }

    private func countWords(_ range: Range<Int>) {
        guard let chapter, range.lowerBound <= range.upperBound else { return }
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

    // MARK: - Оригінал PDF

    private func setPDFPage(_ page: Int) {
        pdfPage = page
        book.pdfPageIndex = page
    }

    func turnPDF(to page: Int) {
        guard let pdf, let document, page >= 0, page < pdf.count, page != pdfPage else { return }
        app.tracker.userInteracted()
        if page == pdfPage + 1 {
            let words = document.chapters.flatMap(\.segments)
                .filter { $0.pageIndex == pdfPage }
                .reduce(0) { $0 + $1.wordCount }
            if countedSegments.insert("page-\(pdfPage)").inserted { app.tracker.wordsRead(words) }
        }
        setPDFPage(page)
        if let position = document.position(forPage: page) {
            showChapter(position.chapter)
            visibleSegment = position.segment
            lastReadSegment = position.segment
        }
        // «Прочитано» книга стає лише після затримки на останній сторінці.
        app.library.updatePosition(bookID: book.id, chapter: chapterIndex, segment: topSegment,
                                   progress: min(0.97, Double(page + 1) / Double(pdf.count)))
        app.library.save()
    }

    func rotatePDF(by degrees: Int, allLandscape: Bool) {
        guard let pdf else { return }
        if allLandscape {
            pdf.rotateLandscapePages(by: degrees)
        } else {
            pdf.rotate(page: pdfPage, by: degrees)
        }
        pdfRevision = pdf.revision
    }

    /// Вирівнює боком лежачі скани: поточну сторінку й заздалегідь сусідні.
    func straightenPDF() async {
        guard let pdf else { return }
        for index in [pdfPage, pdfPage + 1, pdfPage - 1] {
            // Перебудовуємо лише ту сторінку, яку зараз видно.
            if await pdf.straighten(index), index == pdfPage { pdfRevision = pdf.revision }
            if Task.isCancelled { return }
        }
    }

    /// Після перемикання між оригіналом і текстом показуємо те саме місце.
    func syncAfterModeChange(showsOriginal: Bool) {
        if showsOriginal {
            let position = document?.position(forPage: pdfPage)
            guard position?.chapter != chapterIndex || position?.segment != topSegment else { return }
            if let page = chapter?.segments[safe: topSegment]?.pageIndex { setPDFPage(page) }
        } else {
            syncTextPage()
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
    func autoTranslate(_ segment: TextSegment, chapter: Int) {
        syncTranslationSettings()
        guard failures[SegmentKey(chapter: chapter, segment: segment.id)] == nil else { return }
        translate(segment, chapter: chapter)
    }

    func translate(_ segment: TextSegment, chapter: Int) {
        syncTranslationSettings()
        let id = segment.id
        let key = SegmentKey(chapter: chapter, segment: id)
        let setup = translationSetup
        guard translations[key] == nil, !pending.contains(key) else { return }
        if let cached = app.translation.cached(segment.text, bookID: book.id, chapter: chapter, segment: id) {
            translations[key] = cached
            return
        }
        failures[key] = nil
        pending.insert(key)
        Task {
            do {
                let result = try await app.translation.translate(
                    segment.text, source: document?.languageCode, bookID: book.id, chapter: chapter, segment: id)
                guard setup == translationSetup else { return }
                translations[key] = result
            } catch {
                guard setup == translationSetup else { return }
                // Українська книга з перекладом українською: не показуємо помилку під кожним абзацом.
                if case TranslatorError.sameLanguage = error, app.settings.displayMode == .parallel {
                    pending.remove(key)
                    return
                }
                failures[key] = error.localizedDescription
            }
            pending.remove(key)
        }
    }

    func retranslate(_ segment: TextSegment, chapter: Int) {
        let key = SegmentKey(chapter: chapter, segment: segment.id)
        app.translation.removeCached(bookID: book.id, chapter: chapter, segment: segment.id)
        translations[key] = nil
        failures[key] = nil
        translate(segment, chapter: chapter)
    }

    /// Переклад усього розділу для читання без інтернету.
    func translateChapter() {
        chapter?.segments.forEach { translate($0, chapter: chapterIndex) }
    }

    // MARK: - Закладки

    func reloadMarks() {
        let id = book.id
        let context = app.container.mainContext
        let bookmarkRequest = FetchDescriptor<Bookmark>(predicate: #Predicate { $0.bookID == id },
                                                        sortBy: [SortDescriptor(\.createdAt, order: .reverse)])
        let highlightRequest = FetchDescriptor<Highlight>(predicate: #Predicate { $0.bookID == id },
                                                          sortBy: [SortDescriptor(\.createdAt, order: .reverse)])
        bookmarks = (try? context.fetch(bookmarkRequest)) ?? []
        highlights = (try? context.fetch(highlightRequest)) ?? []
    }

    private func saveMarks() {
        try? app.container.mainContext.save()
        reloadMarks()
    }

    /// Закладки, що стосуються сторінки на екрані (у стрічці — верхнього абзацу).
    func visibleBookmarks(originalPDF: Bool, paged: Bool) -> [Bookmark] {
        if originalPDF { return bookmarks.filter { $0.pageIndex == pdfPage } }
        if paged, let page = pages[safe: textPage] {
            return bookmarks.filter { mark in
                mark.chapterIndex == page.chapter && page.slices.contains { $0.segment == mark.segmentIndex }
            }
        }
        return bookmarks.filter { $0.chapterIndex == chapterIndex && $0.segmentIndex == topSegment }
    }

    func toggleBookmark(originalPDF: Bool, paged: Bool) {
        let existing = visibleBookmarks(originalPDF: originalPDF, paged: paged)
        if existing.isEmpty {
            addBookmarkHere(originalPDF: originalPDF, paged: paged)
        } else {
            existing.forEach { app.container.mainContext.delete($0) }
            saveMarks()
        }
    }

    func addBookmarkHere(originalPDF: Bool, paged: Bool) {
        if originalPDF {
            guard !bookmarks.contains(where: { $0.pageIndex == pdfPage }) else { return }
            let position = document?.position(forPage: pdfPage)
            let chapter = position?.chapter ?? chapterIndex
            let segment = position?.segment ?? 0
            let text = document?.chapters[safe: chapter]?.segments[safe: segment]
                .flatMap { $0.pageIndex == pdfPage ? String($0.text.prefix(100)) : nil }
            app.container.mainContext.insert(Bookmark(bookID: book.id, chapterIndex: chapter, segmentIndex: segment,
                                                      snippet: text ?? "", pageIndex: pdfPage))
            saveMarks()
        } else if paged, let page = pages[safe: textPage] {
            addBookmark(chapter: page.chapter, segment: page.firstSegment)
        } else {
            addBookmark(chapter: chapterIndex, segment: topSegment)
        }
    }

    func addBookmark(chapter: Int, segment index: Int) {
        guard let segment = document?.chapters[safe: chapter]?.segments[safe: index],
              !bookmarks.contains(where: { $0.chapterIndex == chapter && $0.segmentIndex == index }) else { return }
        app.container.mainContext.insert(Bookmark(bookID: book.id, chapterIndex: chapter, segmentIndex: index,
                                                  snippet: String(segment.text.prefix(120)),
                                                  pageIndex: segment.pageIndex))
        saveMarks()
    }

    func open(_ bookmark: Bookmark) {
        go(toChapter: bookmark.chapterIndex, segment: bookmark.segmentIndex)
        if let page = bookmark.pageIndex { setPDFPage(page) }
    }

    func delete(_ bookmark: Bookmark) {
        app.container.mainContext.delete(bookmark)
        saveMarks()
    }

    // MARK: - Виділення

    func coloredRanges(chapter: Int, segment: Int) -> [ColoredRange] {
        highlights.filter { $0.chapterIndex == chapter && $0.segmentIndex == segment }
            .map { ColoredRange(range: $0.range, color: $0.color) }
    }

    var pdfMarks: [PDFMark] {
        highlights.compactMap { item in
            guard item.segmentIndex < 0, let page = item.pageIndex else { return nil }
            return PDFMark(page: page, range: item.range, color: item.color)
        }
    }

    private func overlapping(_ range: NSRange, where matches: (Highlight) -> Bool) -> [Highlight] {
        highlights.filter { matches($0) && NSIntersectionRange($0.range, range).length > 0 }
    }

    /// Старі виділення під новим замінюються; того ж кольору — об'єднуються з ним.
    private func replace(_ old: [Highlight], with range: NSRange, color: HighlightColor) -> NSRange {
        let merged = old.filter { $0.color == color }.reduce(range) { NSUnionRange($0, $1.range) }
        old.forEach { app.container.mainContext.delete($0) }
        return merged
    }

    func highlight(_ segment: TextSegment, chapter: Int, range: NSRange, color: HighlightColor) {
        let source = segment.text as NSString
        guard range.length > 0, NSMaxRange(range) <= source.length else { return }
        let old = overlapping(range) { $0.chapterIndex == chapter && $0.segmentIndex == segment.id }
        let merged = replace(old, with: range, color: color)
        app.container.mainContext.insert(Highlight(bookID: book.id, chapterIndex: chapter, segmentIndex: segment.id,
                                                   pageIndex: segment.pageIndex, range: merged, color: color,
                                                   snippet: String(source.substring(with: merged).prefix(160))))
        saveMarks()
    }

    func removeHighlights(chapter: Int, segment: Int, range: NSRange) {
        overlapping(range) { $0.chapterIndex == chapter && $0.segmentIndex == segment }
            .forEach { app.container.mainContext.delete($0) }
        saveMarks()
    }

    func highlightPDF(page: Int, range: NSRange, color: HighlightColor, text: String) {
        let old = overlapping(range) { $0.segmentIndex < 0 && $0.pageIndex == page }
        let merged = replace(old, with: range, color: color)
        let position = document?.position(forPage: page)
        app.container.mainContext.insert(Highlight(bookID: book.id, chapterIndex: position?.chapter ?? chapterIndex,
                                                   segmentIndex: -1, pageIndex: page, range: merged, color: color,
                                                   snippet: String(text.prefix(160))))
        saveMarks()
    }

    func removePDFHighlights(page: Int, range: NSRange) {
        overlapping(range) { $0.segmentIndex < 0 && $0.pageIndex == page }
            .forEach { app.container.mainContext.delete($0) }
        saveMarks()
    }

    /// Переходить до виділення, за потреби перемикаючи режим PDF.
    func open(_ highlight: Highlight) {
        if highlight.segmentIndex >= 0 {
            if book.format == .pdf { app.settings.pdfShowsOriginal = false }
            go(toChapter: highlight.chapterIndex, segment: highlight.segmentIndex)
        } else if let page = highlight.pageIndex {
            setPDFPage(page)
            if let position = document?.position(forPage: page) {
                showChapter(position.chapter)
                visibleSegment = position.segment
                lastReadSegment = position.segment
            }
            app.settings.pdfShowsOriginal = true
        }
    }

    func delete(_ highlight: Highlight) {
        app.container.mainContext.delete(highlight)
        saveMarks()
    }

    // MARK: - Аудіо

    func listen(from segment: Int, chapter: Int? = nil) {
        guard let document, document.totalSegments > 0 else { return }
        if let chapter { showChapter(chapter) }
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
