import Foundation

/// Мінімальне XML-дерево поверх `XMLParser` зі збереженням порядку тексту й елементів.
final class SimpleXMLNode {
    enum Content {
        case text(String)
        case element(SimpleXMLNode)
    }

    let name: String
    let attributes: [String: String]
    var contents: [Content] = []

    init(name: String, attributes: [String: String]) {
        self.name = name
        self.attributes = attributes
    }

    var elements: [SimpleXMLNode] {
        contents.compactMap { content -> SimpleXMLNode? in
            if case .element(let node) = content { return node }
            return nil
        }
    }

    var text: String {
        var result = ""
        appendText(to: &result)
        return result
    }

    private func appendText(to result: inout String) {
        for content in contents {
            switch content {
            case .text(let string): result += string
            case .element(let node): node.appendText(to: &result)
            }
        }
    }

    var normalizedText: String {
        text.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    }

    /// Прямий нащадок із заданою локальною назвою.
    func child(_ name: String) -> SimpleXMLNode? {
        elements.first { $0.name == name }
    }

    func children(_ name: String) -> [SimpleXMLNode] {
        elements.filter { $0.name == name }
    }

    /// Усі нащадки на будь-якій глибині.
    func descendants(_ name: String) -> [SimpleXMLNode] {
        var result: [SimpleXMLNode] = []
        for element in elements {
            if element.name == name { result.append(element) }
            result.append(contentsOf: element.descendants(name))
        }
        return result
    }

    /// Атрибут за локальною назвою: `attribute("href")` знайде й `l:href`.
    func attribute(_ localName: String) -> String? {
        if let exact = attributes[localName] { return exact }
        return attributes.first { $0.key.hasSuffix(":\(localName)") }?.value
    }

    static func parse(_ data: Data) -> SimpleXMLNode? {
        let builder = Builder()
        let parser = XMLParser(data: data)
        parser.delegate = builder
        _ = parser.parse()
        // Навіть за помилки наприкінці файлу повертаємо те, що вдалося прочитати.
        return builder.root
    }

    private final class Builder: NSObject, XMLParserDelegate {
        var root: SimpleXMLNode?
        private var stack: [SimpleXMLNode] = []

        func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                    qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
            let localName = elementName.split(separator: ":").last.map(String.init) ?? elementName
            let node = SimpleXMLNode(name: localName, attributes: attributeDict)
            if let parent = stack.last {
                parent.contents.append(.element(node))
            } else {
                root = node
            }
            stack.append(node)
        }

        func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?,
                    qualifiedName qName: String?) {
            if !stack.isEmpty { stack.removeLast() }
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) {
            stack.last?.contents.append(.text(string))
        }

        func parser(_ parser: XMLParser, foundCDATA CDATABlock: Data) {
            if let string = String(data: CDATABlock, encoding: .utf8) {
                stack.last?.contents.append(.text(string))
            }
        }
    }
}
