import SwiftUI
import UIKit

struct SpeechHighlight: Equatable {
    let sentence: NSRange?
    let word: NSRange?
}

/// Один абзац (або його частина на сторінці): оригінал, переклад і підсвітки.
struct SegmentView: View {
    @Environment(AppSettings.self) private var settings

    let segment: TextSegment
    /// Частина тексту абзацу, що вміщується на сторінці.
    let slice: NSRange
    let wordRanges: [NSRange]
    let highlights: [ColoredRange]
    let translation: String?
    let isTranslating: Bool
    let failure: String?
    let isRevealed: Bool
    let speech: SpeechHighlight?
    let actions: TextActions
    let onReveal: () -> Void
    let onHide: () -> Void
    let onRetry: () -> Void
    /// Діапазон слова в повному тексті абзацу.
    let onWord: (NSRange) -> Void

    private var mode: ReaderDisplayMode { settings.displayMode }

    private var wordsAreTappable: Bool {
        mode == .parallel || (mode == .tapToReveal && isRevealed)
    }

    private var showsTranslation: Bool {
        mode == .parallel || (mode == .tapToReveal && isRevealed)
    }

    /// Переклад абзацу стоїть під його останньою частиною.
    private var isLastSlice: Bool { NSMaxRange(slice) >= segment.text.utf16.count }

    private var size: CGFloat {
        segment.kind == .heading ? settings.fontSize * 1.3 : settings.fontSize
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            original
            if showsTranslation && isLastSlice { translationBlock }
        }
        .padding(.leading, segment.kind == .quote || segment.kind == .listItem ? 18 : 0)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var original: some View {
        SelectableText(
            text: attributed,
            highlights: local(highlights),
            wordRanges: wordsAreTappable ? wordRanges.compactMap(local) : [],
            actions: shiftedActions,
            onTap: {
                guard mode == .tapToReveal else { return }
                if isRevealed { onHide() } else { onReveal() }
            },
            onWord: { onWord(NSRange(location: $0.location + slice.location, length: $0.length)) }
        )
    }

    /// Переводить діапазон абзацу в координати показаної частини.
    private func local(_ range: NSRange) -> NSRange? {
        let common = NSIntersectionRange(range, slice)
        guard common.length > 0 else { return nil }
        return NSRange(location: common.location - slice.location, length: common.length)
    }

    private func local(_ ranges: [ColoredRange]) -> [ColoredRange] {
        ranges.compactMap { item in local(item.range).map { ColoredRange(range: $0, color: item.color) } }
    }

    private var shiftedActions: TextActions {
        let offset = slice.location
        let base = actions
        var result = actions
        result.highlight = { range, color in
            base.highlight(NSRange(location: range.location + offset, length: range.length), color)
        }
        result.removeHighlight = { range in
            base.removeHighlight(NSRange(location: range.location + offset, length: range.length))
        }
        return result
    }

    private var attributed: NSAttributedString {
        let source = segment.text as NSString
        let visible = NSMaxRange(slice) <= source.length ? source.substring(with: slice) : segment.text
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = settings.lineSpacing
        let font = settings.font.uiFont(size: size, bold: segment.kind == .heading, italic: segment.kind == .quote)
        let result = NSMutableAttributedString(string: visible, attributes: [
            .font: font,
            .foregroundColor: UIColor(settings.theme.text),
            .paragraphStyle: paragraph,
        ])

        func paint(_ range: NSRange?, _ color: UIColor) {
            guard let range, let target = local(range), NSMaxRange(target) <= result.length else { return }
            result.addAttribute(.backgroundColor, value: color, range: target)
        }
        for highlight in highlights {
            paint(highlight.range, highlight.color.uiColor.withAlphaComponent(0.38))
        }
        paint(speech?.sentence, UIColor.systemYellow.withAlphaComponent(0.22))
        paint(speech?.word, UIColor.systemOrange.withAlphaComponent(0.55))
        return result
    }

    @ViewBuilder
    private var translationBlock: some View {
        if let translation {
            Text(translation)
                .font(settings.font.font(size: size * 0.88))
                .lineSpacing(settings.lineSpacing * 0.7)
                .foregroundStyle(settings.theme.translationText)
                .padding(.leading, 10)
                .overlay(alignment: .leading) {
                    Capsule().fill(settings.theme.translationText.opacity(0.35)).frame(width: 3)
                }
                .onTapGesture { if mode == .tapToReveal { onHide() } }
        } else if isTranslating {
            ProgressView().controlSize(.small)
        } else if let failure {
            Button(action: onRetry) {
                Label(failure, systemImage: "arrow.clockwise")
                    .font(.footnote)
                    .multilineTextAlignment(.leading)
            }
            .tint(.secondary)
        }
    }
}
