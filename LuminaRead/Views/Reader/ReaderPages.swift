import SwiftUI

/// Абзац (або його частина) з перекладом і діями — спільний для стрічки та сторінок.
struct ReaderRow: View {
    let model: ReaderModel
    let app: AppModel
    let segment: TextSegment
    let chapter: Int
    let slice: NSRange

    private var settings: AppSettings { app.settings }
    private var key: SegmentKey { SegmentKey(chapter: chapter, segment: segment.id) }

    private var speech: SpeechHighlight? {
        let player = app.player
        guard player.bookID == model.book.id, player.chapterIndex == chapter, player.segmentIndex == segment.id
        else { return nil }
        return SpeechHighlight(sentence: player.sentenceRange, word: player.wordRange)
    }

    var body: some View {
        SegmentView(
            segment: segment,
            slice: slice,
            wordRanges: settings.displayMode == .original ? [] : model.wordRanges(for: segment, chapter: chapter),
            highlights: model.coloredRanges(chapter: chapter, segment: segment.id),
            translation: model.translations[key],
            isTranslating: model.pending.contains(key),
            failure: model.failures[key],
            isRevealed: model.revealed.contains(key),
            speech: speech,
            actions: actions,
            onReveal: {
                app.tracker.userInteracted()
                model.revealed.insert(key)
                model.translate(segment, chapter: chapter)
            },
            onHide: { model.revealed.remove(key) },
            onRetry: { model.translate(segment, chapter: chapter) },
            onWord: select
        )
        .task(id: "\(settings.displayMode.rawValue)-\(settings.targetLanguage)-\(settings.provider.rawValue)") {
            if settings.displayMode == .parallel { model.autoTranslate(segment, chapter: chapter) }
        }
    }

    private var actions: TextActions {
        var result = TextActions(
            highlight: { range, color in model.highlight(segment, chapter: chapter, range: range, color: color) },
            removeHighlight: { range in model.removeHighlights(chapter: chapter, segment: segment.id, range: range) },
            listen: { model.listen(from: segment.id, chapter: chapter) },
            bookmark: { model.addBookmark(chapter: chapter, segment: segment.id) },
            retranslate: nil
        )
        if settings.displayMode != .original {
            result.retranslate = {
                model.revealed.insert(key)
                model.retranslate(segment, chapter: chapter)
            }
        }
        return result
    }

    private func select(_ range: NSRange) {
        let source = segment.text as NSString
        guard NSMaxRange(range) <= source.length else { return }
        let sentence = TextTools.sentenceRanges(in: segment.text)
            .first { NSLocationInRange(range.location, $0) }
            .map { source.substring(with: $0) } ?? segment.text
        app.tracker.userInteracted()
        withAnimation { model.selectedWord = WordSelection(word: source.substring(with: range), sentence: sentence) }
    }
}

/// Одна екранна сторінка тексту.
struct TextPageView: View {
    static let verticalPadding: CGFloat = 12

    let model: ReaderModel
    let app: AppModel
    let page: TextPage

    var body: some View {
        let settings = app.settings
        ScrollView {
            VStack(alignment: .leading, spacing: settings.fontSize * 0.9) {
                if page.slices.isEmpty {
                    Text("На цих сторінках немає тексту. Перегляньте їх у режимі «Оригінал».")
                        .foregroundStyle(.secondary)
                }
                ForEach(page.slices) { slice in
                    if let segment = model.document?.chapters[safe: page.chapter]?.segments[safe: slice.segment] {
                        ReaderRow(model: model, app: app, segment: segment, chapter: page.chapter, slice: slice.range)
                    }
                }
            }
            .padding(.horizontal, settings.margin)
            .padding(.vertical, Self.verticalPadding)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        // Коли переклад не вмістився, сторінку можна прокрутити.
        .scrollBounceBehavior(.basedOnSize)
        .background(settings.theme.background)
    }
}
