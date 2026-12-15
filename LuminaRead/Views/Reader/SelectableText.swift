import SwiftUI
import UIKit

extension HighlightColor {
    var uiColor: UIColor {
        switch self {
        case .yellow: return .systemYellow
        case .green: return .systemGreen
        case .blue: return .systemBlue
        case .pink: return .systemPink
        }
    }

    var menuImage: UIImage? {
        UIImage(systemName: "circle.fill")?.withTintColor(uiColor, renderingMode: .alwaysOriginal)
    }
}

extension ReaderFont {
    func uiFont(size: CGFloat, bold: Bool = false, italic: Bool = false) -> UIFont {
        var descriptor = UIFont.systemFont(ofSize: size).fontDescriptor
        switch self {
        case .sans:
            break
        case .serif:
            descriptor = descriptor.withDesign(.serif) ?? descriptor
        case .georgia:
            descriptor = UIFontDescriptor(fontAttributes: [.family: "Georgia"])
        }
        var traits: UIFontDescriptor.SymbolicTraits = []
        if bold { traits.insert(.traitBold) }
        if italic { traits.insert(.traitItalic) }
        descriptor = descriptor.withSymbolicTraits(traits) ?? descriptor
        return UIFont(descriptor: descriptor, size: size)
    }
}

struct ColoredRange: Equatable {
    let range: NSRange
    let color: HighlightColor
}

/// Дії в меню виділеного тексту. Діапазони — в координатах показаного фрагмента.
struct TextActions {
    var highlight: (NSRange, HighlightColor) -> Void
    var removeHighlight: (NSRange) -> Void
    var listen: () -> Void
    var bookmark: () -> Void
    var retranslate: (() -> Void)?
}

/// Абзац із системним виділенням тексту: дотик відкриває слово, довге натискання — меню з кольорами.
struct SelectableText: UIViewRepresentable {
    let text: NSAttributedString
    let highlights: [ColoredRange]
    let wordRanges: [NSRange]
    let actions: TextActions
    /// Дотик поза словом (або коли слова не натискаються).
    let onTap: () -> Void
    let onWord: (NSRange) -> Void

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> UITextView {
        let view = UITextView(usingTextLayoutManager: true)
        view.isEditable = false
        view.isScrollEnabled = false
        view.isSelectable = true
        view.backgroundColor = .clear
        view.textContainerInset = .zero
        view.textContainer.lineFragmentPadding = 0
        view.delegate = context.coordinator
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.tapped(_:)))
        tap.delegate = context.coordinator
        view.addGestureRecognizer(tap)
        return view
    }

    func updateUIView(_ view: UITextView, context: Context) {
        context.coordinator.parent = self
        // Заміна тексту скидає виділення, тому лише за справжньої зміни.
        if context.coordinator.applied != text {
            context.coordinator.applied = text
            view.attributedText = text
        }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UITextView, context: Context) -> CGSize? {
        guard let width = proposal.width, width.isFinite, width > 0 else { return nil }
        let size = uiView.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude))
        return CGSize(width: width, height: ceil(size.height))
    }

    @MainActor
    final class Coordinator: NSObject, UITextViewDelegate, UIGestureRecognizerDelegate {
        var parent: SelectableText?
        var applied: NSAttributedString?
        /// Чи було щось виділено, коли палець торкнувся екрана.
        private var hadSelection = false

        @objc func tapped(_ gesture: UITapGestureRecognizer) {
            guard let parent, let view = gesture.view as? UITextView else { return }
            // Дотик під час виділення лише знімає його. Виділення, що з'явилося під час
            // цього ж натискання (довге натискання теж може дійти сюди), не чіпаємо.
            if view.selectedRange.length > 0 {
                if hadSelection { view.selectedRange = NSRange(location: 0, length: 0) }
                return
            }
            let point = gesture.location(in: view)
            if let range = word(at: point, in: view) {
                parent.onWord(range)
            } else {
                parent.onTap()
            }
        }

        private func word(at point: CGPoint, in view: UITextView) -> NSRange? {
            guard let parent, let position = view.closestPosition(to: point) else { return nil }
            let offset = view.offset(from: view.beginningOfDocument, to: position)
            let candidates = parent.wordRanges.filter { offset >= $0.location && offset <= NSMaxRange($0) }
            return candidates.first { range in
                guard let start = view.position(from: view.beginningOfDocument, offset: range.location),
                      let end = view.position(from: start, offset: range.length),
                      let textRange = view.textRange(from: start, to: end) else { return false }
                // Дотик по порожньому місцю після рядка не повинен обирати останнє слово.
                return view.selectionRects(for: textRange).contains { $0.rect.insetBy(dx: -4, dy: -4).contains(point) }
            }
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            hadSelection = ((gestureRecognizer.view as? UITextView)?.selectedRange.length ?? 0) > 0
            return true
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
            true
        }

        func textView(_ textView: UITextView, editMenuForTextIn range: NSRange,
                      suggestedActions: [UIMenuElement]) -> UIMenu? {
            guard let parent, range.length > 0 else { return nil }
            let actions = parent.actions
            var colors: [UIMenuElement] = HighlightColor.allCases.map { color in
                UIAction(title: color.title, image: color.menuImage) { [weak textView] _ in
                    textView?.selectedRange = NSRange(location: 0, length: 0)
                    actions.highlight(range, color)
                }
            }
            if parent.highlights.contains(where: { NSIntersectionRange($0.range, range).length > 0 }) {
                colors.append(UIAction(title: "Прибрати виділення", image: UIImage(systemName: "eraser")) { _ in
                    actions.removeHighlight(range)
                })
            }

            var extra: [UIMenuElement] = [
                UIAction(title: "Слухати звідси", image: UIImage(systemName: "headphones")) { _ in actions.listen() },
                UIAction(title: "Закладка", image: UIImage(systemName: "bookmark")) { _ in actions.bookmark() },
            ]
            if let retranslate = actions.retranslate {
                extra.append(UIAction(title: "Перекласти заново",
                                      image: UIImage(systemName: "arrow.triangle.2.circlepath")) { _ in retranslate() })
            }
            return UIMenu(children: [UIMenu(options: .displayInline, children: colors)]
                + suggestedActions
                + [UIMenu(options: .displayInline, children: extra)])
        }
    }
}
