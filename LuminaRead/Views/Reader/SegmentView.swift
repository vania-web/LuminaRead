import SwiftUI

struct SpeechHighlight: Equatable {
    let sentence: NSRange?
    let word: NSRange?
}

/// Один абзац: оригінал, переклад і підсвітка озвучення.
struct SegmentView: View {
    @Environment(AppSettings.self) private var settings

    let segment: TextSegment
    let wordRanges: [NSRange]
    let translation: String?
    let isTranslating: Bool
    let failure: String?
    let isRevealed: Bool
    let highlight: SpeechHighlight?
    let onReveal: () -> Void
    let onHide: () -> Void
    let onRetry: () -> Void
    let onWord: (NSRange) -> Void

    private var mode: ReaderDisplayMode { settings.displayMode }

    private var wordsAreTappable: Bool {
        mode == .parallel || (mode == .tapToReveal && isRevealed)
    }

    private var showsTranslation: Bool {
        mode == .parallel || (mode == .tapToReveal && isRevealed)
    }

    private var size: CGFloat {
        segment.kind == .heading ? settings.fontSize * 1.3 : settings.fontSize
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            original
            if showsTranslation { translationBlock }
        }
        .padding(.leading, segment.kind == .quote || segment.kind == .listItem ? 18 : 0)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var original: some View {
        Text(attributed)
            .font(settings.font.font(size: size))
            .fontWeight(segment.kind == .heading ? .bold : .regular)
            .italic(segment.kind == .quote)
            .lineSpacing(settings.lineSpacing)
            .foregroundStyle(settings.theme.text)
            .tint(settings.theme.text)
            .environment(\.openURL, OpenURLAction { url in
                handle(url)
                return .handled
            })
            .contentShape(Rectangle())
            .onTapGesture {
                guard mode == .tapToReveal else { return }
                if isRevealed { onHide() } else { onReveal() }
            }
    }

    private var attributed: AttributedString {
        var result = AttributedString(segment.text)
        if wordsAreTappable {
            for range in wordRanges {
                guard let target = Range<AttributedString.Index>(range, in: result) else { continue }
                result[target].link = URL(string: "lumina-word://w/\(range.location)/\(range.length)")
            }
        }
        if let sentence = highlight?.sentence, let target = Range<AttributedString.Index>(sentence, in: result) {
            result[target].backgroundColor = Color.yellow.opacity(0.22)
        }
        if let word = highlight?.word, let target = Range<AttributedString.Index>(word, in: result) {
            result[target].backgroundColor = Color.orange.opacity(0.55)
        }
        return result
    }

    private func handle(_ url: URL) {
        let parts = url.pathComponents.compactMap(Int.init)
        guard parts.count == 2 else { return }
        onWord(NSRange(location: parts[0], length: parts[1]))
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
