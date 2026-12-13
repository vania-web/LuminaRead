import UIKit

/// Частина абзацу на сторінці.
struct PageSlice: Equatable, Identifiable, Sendable {
    let segment: Int
    let range: NSRange

    var id: String { "\(segment)-\(range.location)" }
}

struct TextPage: Equatable, Sendable {
    let chapter: Int
    let slices: [PageSlice]

    var firstSegment: Int { slices.first?.segment ?? 0 }
}

struct PageLayout: Equatable, Sendable {
    var width: CGFloat
    var height: CGFloat
    var font: ReaderFont
    var fontSize: CGFloat
    var lineSpacing: CGFloat
    /// Під кожним абзацом буде переклад.
    var parallel: Bool
}

/// Розкладає книгу на сторінки під розмір екрана.
enum TextPaginator {
    static func paginate(_ document: BookDocument, layout: PageLayout) -> [TextPage] {
        var pages: [TextPage] = []
        for chapter in document.chapters {
            var slices: [PageSlice] = []
            var used: CGFloat = 0
            let spacing = layout.fontSize * 0.9

            func closePage() {
                guard !slices.isEmpty else { return }
                pages.append(TextPage(chapter: chapter.id, slices: slices))
                slices = []
                used = 0
            }

            for segment in chapter.segments {
                let full = NSRange(location: 0, length: segment.text.utf16.count)
                let height = blockHeight(segment.text, segment: segment, layout: layout)
                if used + height <= layout.height {
                    slices.append(PageSlice(segment: segment.id, range: full))
                    used += height + spacing
                    continue
                }
                // Абзац із перекладом тримаємо цілим: сторінку можна прокрутити.
                if layout.parallel || segment.kind == .heading {
                    // Заголовок не лишаємо самого: абзац під ним стає на ту саму сторінку.
                    let onlyHeadings = !slices.isEmpty && slices.allSatisfy { slice in
                        chapter.segments.first { $0.id == slice.segment }?.kind == .heading
                    }
                    if !onlyHeadings || segment.kind == .heading { closePage() }
                    slices.append(PageSlice(segment: segment.id, range: full))
                    used += height + spacing
                    continue
                }
                // Без перекладу абзац переноситься на наступну сторінку по реченнях.
                let source = segment.text as NSString
                var start = 0
                var end = 0
                for sentence in TextTools.sentenceRanges(in: segment.text) {
                    let candidate = source.substring(with: NSRange(location: start, length: NSMaxRange(sentence) - start))
                    if used + blockHeight(candidate, segment: segment, layout: layout) > layout.height {
                        if end > start {
                            slices.append(PageSlice(segment: segment.id, range: NSRange(location: start, length: end - start)))
                            start = end
                        }
                        closePage()
                    }
                    end = NSMaxRange(sentence)
                }
                let rest = NSRange(location: start, length: full.length - start)
                if rest.length > 0 {
                    slices.append(PageSlice(segment: segment.id, range: rest))
                    used += blockHeight(source.substring(with: rest), segment: segment, layout: layout) + spacing
                }
            }
            closePage()
            if chapter.segments.isEmpty { pages.append(TextPage(chapter: chapter.id, slices: [])) }
        }
        return pages
    }

    /// Номер сторінки, на якій є абзац (або найближча за ним).
    static func index(of chapter: Int, segment: Int, in pages: [TextPage]) -> Int {
        if let exact = pages.firstIndex(where: { page in
            page.chapter == chapter && page.slices.contains { $0.segment == segment }
        }) {
            return exact
        }
        return pages.firstIndex { $0.chapter >= chapter } ?? max(0, pages.count - 1)
    }

    private static func blockHeight(_ text: String, segment: TextSegment, layout: PageLayout) -> CGFloat {
        let heading = segment.kind == .heading
        let size = heading ? layout.fontSize * 1.3 : layout.fontSize
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = layout.lineSpacing
        let indent: CGFloat = segment.kind == .quote || segment.kind == .listItem ? 18 : 0
        let bounds = (text as NSString).boundingRect(
            with: CGSize(width: layout.width - indent, height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading],
            attributes: [.font: layout.font.uiFont(size: size, bold: heading), .paragraphStyle: paragraph],
            context: nil)
        let height = ceil(bounds.height) + 2
        // Переклад зазвичай трохи довший, хоч і набраний меншим кеглем.
        return layout.parallel ? height * 1.95 + 8 : height
    }
}
