import Foundation

/// FictionBook 2: дерево будується нативним `XMLParser`.
enum FB2Parser {
    static func parse(data: Data, fallbackTitle: String) throws -> BookDocument {
        guard let root = SimpleXMLNode.parse(normalizedToUTF8(data)), root.name == "FictionBook" else {
            throw BookParseError.corrupted("Це не файл FictionBook.")
        }

        let info = root.child("description")?.child("title-info")
        let title = info?.child("book-title")?.normalizedText ?? fallbackTitle
        let author = (info?.children("author") ?? []).map { node in
            ["first-name", "middle-name", "last-name"]
                .compactMap { node.child($0)?.normalizedText }
                .filter { !$0.isEmpty }
                .joined(separator: " ")
        }.joined(separator: ", ")
        let language = info?.child("lang")?.normalizedText

        var builder = ChapterBuilder()
        for body in root.children("body") where !["notes", "comments"].contains(body.attribute("name") ?? "") {
            walk(body, depth: 0, builder: &builder)
        }

        var cover: Data?
        if let href = info?.child("coverpage")?.child("image")?.attribute("href") {
            let id = String(href.drop(while: { $0 == "#" }))
            if let binary = root.children("binary").first(where: { $0.attribute("id") == id }) {
                cover = Data(base64Encoded: binary.text, options: .ignoreUnknownCharacters)
            }
        }

        return BookDocument(title: title, author: author, languageCode: language,
                            chapters: builder.finish(), coverData: cover)
    }

    private static func walk(_ node: SimpleXMLNode, depth: Int, builder: inout ChapterBuilder) {
        for element in node.elements {
            switch element.name {
            case "section":
                walk(element, depth: depth + 1, builder: &builder)
            case "title":
                let parts = element.elements.map(\.normalizedText).filter { !$0.isEmpty }
                let text = parts.isEmpty ? element.normalizedText : parts.joined(separator: ". ")
                if depth <= 2 { builder.startChapter(text) }
                builder.add(.heading, text)
            case "subtitle":
                builder.add(.heading, element.normalizedText)
            case "p":
                builder.add(.paragraph, element.normalizedText)
            case "epigraph", "cite":
                for line in element.descendants("p") { builder.add(.quote, line.normalizedText) }
            case "poem":
                for stanza in element.descendants("stanza") {
                    let verses = stanza.children("v").map(\.normalizedText)
                    builder.add(.quote, verses.joined(separator: "\n"))
                }
            case "table":
                for row in element.descendants("tr") { builder.add(.paragraph, row.normalizedText) }
            default:
                break
            }
        }
    }

    /// Багато FB2 збережено у Windows-1251 — переводимо все в UTF-8.
    private static func normalizedToUTF8(_ data: Data) -> Data {
        let header = String(decoding: data.prefix(200), as: UTF8.self)
        guard let range = header.range(of: "encoding\\s*=\\s*[\"'][^\"']+[\"']", options: .regularExpression) else {
            return data
        }
        let declaration = header[range].lowercased()
        if declaration.contains("utf-8") { return data }

        let encoding: String.Encoding
        if declaration.contains("1251") {
            encoding = .windowsCP1251
        } else if declaration.contains("1252") {
            encoding = .windowsCP1252
        } else if declaration.contains("utf-16") {
            encoding = .utf16
        } else {
            return data
        }
        guard var text = String(data: data, encoding: encoding),
              let declared = text.range(of: "encoding\\s*=\\s*[\"'][^\"']+[\"']", options: .regularExpression)
        else { return data }
        text.replaceSubrange(declared, with: "encoding=\"utf-8\"")
        return Data(text.utf8)
    }
}
