import Foundation

struct HTMLBlock {
    let kind: TextSegment.Kind
    let text: String
    /// Рівень заголовка 1...6, або 0.
    let level: Int
}

/// Терпимий до помилок розбір (X)HTML: повертає лише чистий структурований текст.
enum HTMLTextExtractor {
    private enum Token {
        case text(String)
        case open(name: String, attributes: String, selfClosing: Bool)
        case close(name: String)
    }

    private static let skipped: Set<String> = ["script", "style", "head", "svg", "template", "noscript"]
    private static let blockTags: Set<String> = [
        "p", "div", "h1", "h2", "h3", "h4", "h5", "h6", "li", "blockquote", "br", "tr", "section",
        "article", "pre", "figcaption", "dt", "dd", "header", "footer", "table", "ul", "ol", "hr", "body",
    ]

    static func blocks(from html: String) -> [HTMLBlock] {
        var result: [HTMLBlock] = []
        var buffer = ""
        var skipDepth = 0
        var headingLevel = 0
        var quoteDepth = 0
        var listDepth = 0

        func flush() {
            let text = collapse(decodeEntities(buffer))
            buffer = ""
            guard !text.isEmpty else { return }
            let kind: TextSegment.Kind
            if headingLevel > 0 {
                kind = .heading
            } else if quoteDepth > 0 {
                kind = .quote
            } else if listDepth > 0 {
                kind = .listItem
            } else {
                kind = .paragraph
            }
            result.append(HTMLBlock(kind: kind, text: text, level: headingLevel))
        }

        for token in tokenize(html) {
            switch token {
            case .text(let text):
                if skipDepth == 0 { buffer += text }
            case .open(let name, _, let selfClosing):
                if skipped.contains(name) {
                    if !selfClosing { skipDepth += 1 }
                    continue
                }
                guard skipDepth == 0 else { continue }
                if blockTags.contains(name) { flush() }
                guard !selfClosing else { continue }
                if let level = level(of: name) { headingLevel = level }
                if name == "blockquote" { quoteDepth += 1 }
                if name == "li" { listDepth += 1 }
            case .close(let name):
                if skipped.contains(name) {
                    skipDepth = max(0, skipDepth - 1)
                    continue
                }
                guard skipDepth == 0 else { continue }
                if blockTags.contains(name) { flush() }
                if level(of: name) != nil { headingLevel = 0 }
                if name == "blockquote" { quoteDepth = max(0, quoteDepth - 1) }
                if name == "li" { listDepth = max(0, listDepth - 1) }
            }
        }
        flush()
        return result
    }

    static func documentTitle(from html: String) -> String? {
        var inTitle = false
        var title = ""
        for token in tokenize(html) {
            switch token {
            case .open(let name, _, let selfClosing) where name == "title" && !selfClosing:
                inTitle = true
            case .close(let name) where name == "title":
                let cleaned = collapse(decodeEntities(title))
                return cleaned.isEmpty ? nil : cleaned
            case .text(let text) where inTitle:
                title += text
            default:
                break
            }
        }
        return nil
    }

    /// Посилання змісту з `nav.xhtml` (EPUB 3).
    static func tocLinks(from html: String) -> [(href: String, title: String)] {
        var all: [(href: String, title: String)] = []
        var toc: [(href: String, title: String)] = []
        var inTOC = false
        var href: String?
        var label = ""
        for token in tokenize(html) {
            switch token {
            case .open(let name, let attributes, _):
                if name == "nav" { inTOC = attributeValue("epub:type", in: attributes)?.contains("toc") ?? false }
                if name == "a" {
                    href = attributeValue("href", in: attributes)
                    label = ""
                }
            case .close(let name):
                if name == "nav" { inTOC = false }
                if name == "a", let target = href {
                    let entry = (href: decodeEntities(target), title: collapse(decodeEntities(label)))
                    if inTOC { toc.append(entry) }
                    all.append(entry)
                    href = nil
                }
            case .text(let text):
                if href != nil { label += text }
            }
        }
        return toc.isEmpty ? all : toc
    }

    private static func level(of name: String) -> Int? {
        guard name.count == 2, name.first == "h", let digit = name.last?.wholeNumberValue,
              (1...6).contains(digit) else { return nil }
        return digit
    }

    static func collapse(_ text: String) -> String {
        text.replacingOccurrences(of: "\u{00AD}", with: "")
            .split(whereSeparator: { $0.isWhitespace && $0 != "\u{00A0}" })
            .joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func attributeValue(_ name: String, in attributes: String) -> String? {
        let pattern = "(?<![A-Za-z0-9_:-])\(NSRegularExpression.escapedPattern(for: name))\\s*=\\s*(\"[^\"]*\"|'[^']*')"
        guard let range = attributes.range(of: pattern, options: [.regularExpression, .caseInsensitive]) else {
            return nil
        }
        let match = attributes[range]
        guard let quoteIndex = match.firstIndex(where: { $0 == "\"" || $0 == "'" }) else { return nil }
        return String(match[match.index(after: quoteIndex)...].dropLast())
    }

    private static func tokenize(_ html: String) -> [Token] {
        let bytes = Array(html.utf8)
        var tokens: [Token] = []
        var index = 0
        var textStart = 0
        let count = bytes.count

        func string(_ from: Int, _ to: Int) -> String {
            String(decoding: bytes[from..<to], as: UTF8.self)
        }

        while index < count {
            guard bytes[index] == UInt8(ascii: "<") else {
                index += 1
                continue
            }
            if textStart < index { tokens.append(.text(string(textStart, index))) }

            // Коментарі можуть містити «>».
            if index + 3 < count, bytes[index + 1] == UInt8(ascii: "!"),
               bytes[index + 2] == UInt8(ascii: "-"), bytes[index + 3] == UInt8(ascii: "-") {
                var end = index + 4
                while end + 2 < count, !(bytes[end] == UInt8(ascii: "-") && bytes[end + 1] == UInt8(ascii: "-")
                    && bytes[end + 2] == UInt8(ascii: ">")) {
                    end += 1
                }
                index = min(count, end + 3)
                textStart = index
                continue
            }

            var end = index + 1
            var quote: UInt8 = 0
            while end < count {
                let byte = bytes[end]
                if quote != 0 {
                    if byte == quote { quote = 0 }
                } else if byte == UInt8(ascii: "\"") || byte == UInt8(ascii: "'") {
                    quote = byte
                } else if byte == UInt8(ascii: ">") {
                    break
                }
                end += 1
            }
            var body = string(index + 1, min(end, count))
            index = min(count, end + 1)
            textStart = index

            if body.hasPrefix("!") || body.hasPrefix("?") { continue }
            let closing = body.hasPrefix("/")
            if closing { body.removeFirst() }
            let selfClosing = body.hasSuffix("/")
            if selfClosing { body.removeLast() }
            let parts = body.split(maxSplits: 1, whereSeparator: { $0.isWhitespace })
            guard let rawName = parts.first else { continue }
            let name = String(rawName).lowercased().split(separator: ":").last.map(String.init) ?? ""
            if closing {
                tokens.append(.close(name: name))
            } else {
                tokens.append(.open(name: name, attributes: parts.count > 1 ? String(parts[1]) : "",
                                    selfClosing: selfClosing))
            }
        }
        if textStart < count { tokens.append(.text(string(textStart, count))) }
        return tokens
    }

    private static let namedEntities: [String: String] = [
        "amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "nbsp": "\u{00A0}", "shy": "",
        "mdash": "—", "ndash": "–", "hellip": "…", "laquo": "«", "raquo": "»", "lsquo": "‘", "rsquo": "’",
        "ldquo": "“", "rdquo": "”", "bdquo": "„", "sbquo": "‚", "copy": "©", "reg": "®", "trade": "™",
        "deg": "°", "middot": "·", "bull": "•", "sect": "§", "times": "×", "eacute": "é", "egrave": "è",
        "agrave": "à", "ccedil": "ç", "auml": "ä", "ouml": "ö", "uuml": "ü", "Auml": "Ä", "Ouml": "Ö",
        "Uuml": "Ü", "szlig": "ß", "ntilde": "ñ", "thinsp": " ", "ensp": " ", "emsp": " ",
    ]

    static func decodeEntities(_ text: String) -> String {
        guard text.contains("&") else { return text }
        var result = ""
        result.reserveCapacity(text.utf8.count)
        var rest = Substring(text)
        while let ampersand = rest.firstIndex(of: "&") {
            result += rest[..<ampersand]
            let after = rest[rest.index(after: ampersand)...]
            if let semicolon = after.prefix(12).firstIndex(of: ";") {
                let name = String(after[..<semicolon])
                if let replacement = namedEntities[name] ?? numericEntity(name) {
                    result += replacement
                    rest = after[after.index(after: semicolon)...]
                    continue
                }
            }
            result += "&"
            rest = after
        }
        result += rest
        return result
    }

    private static func numericEntity(_ name: String) -> String? {
        guard name.hasPrefix("#") else { return nil }
        let digits = name.dropFirst()
        let value: UInt32?
        if digits.hasPrefix("x") || digits.hasPrefix("X") {
            value = UInt32(digits.dropFirst(), radix: 16)
        } else {
            value = UInt32(digits)
        }
        return value.flatMap(Unicode.Scalar.init).map { String($0) }
    }
}
