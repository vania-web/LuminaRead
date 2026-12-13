import Foundation
import PDFKit
import UIKit

/// Витягує з PDF перетікаючий текст сторінка за сторінкою.
enum PDFBookParser {
    static func parse(url: URL, fallbackTitle: String) throws -> BookDocument {
        guard let pdf = PDFDocument(url: url) else {
            throw BookParseError.corrupted("PDF не вдалося відкрити.")
        }
        if pdf.isLocked { throw BookParseError.passwordProtected }

        let attributes = pdf.documentAttributes
        let title = (attributes?[PDFDocumentAttribute.titleAttribute] as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let author = attributes?[PDFDocumentAttribute.authorAttribute] as? String

        let outline = outlineTitles(pdf)
        var builder = ChapterBuilder()
        let pageCount = pdf.pageCount
        for index in 0..<pageCount {
            autoreleasepool {
                if let chapterTitle = outline[index] {
                    builder.startChapter(chapterTitle)
                } else if outline.isEmpty && index % 10 == 0 {
                    builder.startChapter("Сторінки \(index + 1)–\(min(index + 10, pageCount))")
                }
                guard let text = pdf.page(at: index)?.string else { return }
                for paragraph in paragraphs(from: text) {
                    builder.add(.paragraph, paragraph, page: index)
                }
            }
        }

        let cover = pdf.page(at: 0)?
            .thumbnail(of: CGSize(width: 420, height: 600), for: .cropBox)
            .jpegData(compressionQuality: 0.85)

        let resolvedTitle = (title?.isEmpty == false ? title : nil) ?? fallbackTitle
        return BookDocument(title: resolvedTitle, author: author ?? "", languageCode: nil,
                            chapters: builder.finish(), coverData: cover)
    }

    private static func outlineTitles(_ pdf: PDFDocument) -> [Int: String] {
        guard let root = pdf.outlineRoot else { return [:] }
        var result: [Int: String] = [:]
        for index in 0..<root.numberOfChildren {
            guard let item = root.child(at: index), let label = item.label,
                  let page = item.destination?.page else { continue }
            let pageIndex = pdf.index(for: page)
            if result[pageIndex] == nil { result[pageIndex] = label }
        }
        return result
    }

    /// PDF зберігає рядки, а не абзаци: склеюємо їх і прибираємо переноси.
    static func paragraphs(from text: String) -> [String] {
        let lines = text.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }
        let fullWidth = lines.map(\.count).max() ?? 0
        var result: [String] = []
        var current = ""

        func flush() {
            let cleaned = current.trimmingCharacters(in: .whitespaces)
            if !cleaned.isEmpty { result.append(cleaned) }
            current = ""
        }

        for line in lines {
            if line.isEmpty {
                flush()
                continue
            }
            // Номер сторінки.
            if line.count <= 4 && line.allSatisfy(\.isNumber) { continue }

            if current.hasSuffix("-"), line.first?.isLowercase == true {
                current.removeLast()
                current += line
            } else {
                current += current.isEmpty ? line : " " + line
            }

            let endsSentence = line.last.map { ".!?…»\"”".contains($0) } ?? false
            if endsSentence && line.count * 4 < fullWidth * 3 { flush() }
        }
        flush()
        return result
    }
}
