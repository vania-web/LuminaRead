import Foundation

enum TextEncodingDetector {
    static func decode(_ data: Data) -> String? {
        if data.starts(with: [0xEF, 0xBB, 0xBF]) {
            return String(data: data.dropFirst(3), encoding: .utf8)
        }
        if data.starts(with: [0xFF, 0xFE]) || data.starts(with: [0xFE, 0xFF]) {
            return String(data: data, encoding: .utf16)
        }
        if let text = String(data: data, encoding: .utf8) { return text }

        // У кириличному тексті Windows-1251 більшість літер — байти 0xC0...0xFF.
        var high = 0
        var letters = 0
        for byte in data.prefix(200_000) {
            if byte >= 0xC0 {
                high += 1
                letters += 1
            } else if (65...90).contains(byte) || (97...122).contains(byte) {
                letters += 1
            }
        }
        let isCyrillic = letters > 0 && Double(high) / Double(letters) > 0.3
        return String(data: data, encoding: isCyrillic ? .windowsCP1251 : .windowsCP1252)
            ?? String(data: data, encoding: .isoLatin1)
    }
}

enum PlainTextParser {
    private static let headingPattern =
        "^(розділ|глава|частина|часть|chapter|kapitel|part|chapitre|rozdział|capítulo)\\s+([0-9]+|[IVXLC]+)\\b.{0,60}$"

    static func parse(text: String, fallbackTitle: String) -> BookDocument {
        let lines = text.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespaces) }

        let blankCount = lines.filter(\.isEmpty).count
        let usesBlankLines = blankCount * 20 > lines.count
        let nonEmpty = lines.filter { !$0.isEmpty }
        let averageLength = nonEmpty.isEmpty ? 0 : nonEmpty.reduce(0) { $0 + $1.count } / nonEmpty.count
        let isHardWrapped = !usesBlankLines && averageLength < 90

        var builder = ChapterBuilder()
        var paragraph: [String] = []

        func flush() {
            guard !paragraph.isEmpty else { return }
            let joined = paragraph.joined(separator: " ")
            paragraph.removeAll()
            if isHeading(joined) {
                builder.startChapter(joined)
                builder.add(.heading, joined)
            } else {
                builder.add(.paragraph, joined)
            }
        }

        for line in lines {
            if line.isEmpty {
                flush()
                continue
            }
            if isHeading(line) {
                flush()
                paragraph = [line]
                flush()
                continue
            }
            paragraph.append(line)
            if !usesBlankLines {
                let endsSentence = line.last.map { ".!?…»\"”:".contains($0) } ?? false
                if !isHardWrapped || endsSentence { flush() }
            }
        }
        flush()

        return BookDocument(title: fallbackTitle, author: "", languageCode: nil,
                            chapters: builder.finish(), coverData: nil)
    }

    private static func isHeading(_ line: String) -> Bool {
        guard line.count <= 80 else { return false }
        if line.range(of: headingPattern, options: [.regularExpression, .caseInsensitive]) != nil { return true }
        let letters = line.filter(\.isLetter)
        return letters.count >= 4 && line.count <= 60 && letters.allSatisfy(\.isUppercase)
    }
}

enum MarkdownParser {
    static func parse(text: String, fallbackTitle: String) -> BookDocument {
        var builder = ChapterBuilder()
        var paragraph: [String] = []
        var kind = TextSegment.Kind.paragraph
        var title: String?
        var inCode = false

        func flush() {
            if !paragraph.isEmpty {
                builder.add(kind, inline(paragraph.joined(separator: " ")))
                paragraph.removeAll()
            }
            kind = .paragraph
        }

        let lines = text.replacingOccurrences(of: "\r\n", with: "\n").split(separator: "\n", omittingEmptySubsequences: false)
        for rawLine in lines {
            var line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("```") {
                flush()
                inCode.toggle()
                continue
            }
            if inCode {
                builder.add(.quote, line)
                continue
            }
            if line.isEmpty || line.range(of: "^([-*_]\\s*){3,}$", options: .regularExpression) != nil {
                flush()
            } else if line.hasPrefix("#") {
                flush()
                let level = line.prefix { $0 == "#" }.count
                let heading = inline(String(line.dropFirst(level)).trimmingCharacters(in: .whitespaces))
                if title == nil && level == 1 { title = heading }
                if level <= 2 { builder.startChapter(heading) }
                builder.add(.heading, heading)
            } else if line.hasPrefix(">") {
                if kind != .quote { flush() }
                kind = .quote
                line.removeFirst()
                if line.trimmingCharacters(in: .whitespaces).isEmpty {
                    flush()
                } else {
                    paragraph.append(line.trimmingCharacters(in: .whitespaces))
                }
            } else if let marker = line.range(of: "^([-*+]|[0-9]+\\.)\\s+", options: .regularExpression) {
                flush()
                kind = .listItem
                paragraph.append(String(line[marker.upperBound...]))
            } else {
                paragraph.append(line)
            }
        }
        flush()

        return BookDocument(title: title ?? fallbackTitle, author: "", languageCode: nil,
                            chapters: builder.finish(), coverData: nil)
    }

    private static func inline(_ text: String) -> String {
        var result = text
        let rules: [(String, String)] = [
            ("!\\[[^\\]]*\\]\\([^)]*\\)", ""),
            ("\\[([^\\]]+)\\]\\([^)]*\\)", "$1"),
            ("(\\*\\*|__)(.+?)\\1", "$2"),
            ("(?<![A-Za-z0-9])[*_](?!\\s)(.+?)(?<!\\s)[*_](?![A-Za-z0-9])", "$1"),
            ("`([^`]*)`", "$1"),
        ]
        for (pattern, template) in rules {
            result = result.replacingOccurrences(of: pattern, with: template, options: .regularExpression)
        }
        return result
    }
}

enum HTMLBookParser {
    static func parse(text: String, fallbackTitle: String) -> BookDocument {
        var builder = ChapterBuilder()
        for block in HTMLTextExtractor.blocks(from: text) {
            if block.kind == .heading && block.level <= 2 { builder.startChapter(block.text) }
            builder.add(block.kind, block.text)
        }
        return BookDocument(title: HTMLTextExtractor.documentTitle(from: text) ?? fallbackTitle,
                            author: "", languageCode: nil, chapters: builder.finish(), coverData: nil)
    }
}
