import Foundation
import ZIPFoundation

enum EPUBParser {
    private static let maxEntrySize: UInt64 = 30 * 1024 * 1024

    private struct ManifestItem {
        let id: String
        let path: String
        let mediaType: String
        let properties: String
    }

    /// Записи архіву, що розпаковуються в пам'ять лише за потреби.
    private struct Package {
        let archive: Archive
        let entries: [String: Entry]

        init(url: URL) throws {
            do {
                archive = try Archive(url: url, accessMode: .read, pathEncoding: nil)
            } catch {
                throw BookParseError.corrupted("Не вдалося відкрити архів EPUB.")
            }
            var map: [String: Entry] = [:]
            for entry in archive { map[entry.path] = entry }
            entries = map
        }

        func data(_ path: String) throws -> Data? {
            guard let entry = entries[path] else { return nil }
            guard entry.uncompressedSize <= EPUBParser.maxEntrySize else { throw BookParseError.tooLarge }
            var data = Data()
            _ = try archive.extract(entry) { data.append($0) }
            return data
        }
    }

    static func parse(url: URL, fallbackTitle: String) throws -> BookDocument {
        let package = try Package(url: url)
        try checkDRM(package)

        guard let containerData = try package.data("META-INF/container.xml"),
              let container = SimpleXMLNode.parse(containerData),
              let opfPath = container.descendants("rootfile").first?.attribute("full-path"),
              let opfData = try package.data(opfPath),
              let opf = SimpleXMLNode.parse(opfData)
        else {
            throw BookParseError.corrupted("Відсутній опис пакета EPUB.")
        }

        let base = directory(of: opfPath)
        let metadata = opf.child("metadata")
        let title = metadata?.descendants("title").first?.normalizedText ?? fallbackTitle
        let author = metadata?.descendants("creator").map(\.normalizedText).joined(separator: ", ") ?? ""
        let language = metadata?.descendants("language").first?.normalizedText

        var manifest: [String: ManifestItem] = [:]
        for node in opf.child("manifest")?.children("item") ?? [] {
            guard let id = node.attribute("id"), let href = node.attribute("href") else { continue }
            manifest[id] = ManifestItem(id: id, path: resolve(href, base: base),
                                        mediaType: node.attribute("media-type") ?? "",
                                        properties: node.attribute("properties") ?? "")
        }

        let spine = opf.child("spine")
        let spineItems = (spine?.children("itemref") ?? []).compactMap { node in
            node.attribute("idref").flatMap { manifest[$0] }
        }
        guard !spineItems.isEmpty else { throw BookParseError.corrupted("У книзі немає жодного розділу.") }

        let toc = try tableOfContents(package, manifest: manifest, ncxID: spine?.attribute("toc"))

        var builder = ChapterBuilder()
        for item in spineItems where !item.properties.contains("nav") {
            try autoreleasepool {
                guard let data = try package.data(item.path),
                      let html = TextEncodingDetector.decode(data) else { return }
                let blocks = HTMLTextExtractor.blocks(from: html)
                guard !blocks.isEmpty else { return }

                if let chapterTitle = toc[item.path] {
                    builder.startChapter(chapterTitle)
                } else if let first = blocks.first, first.kind == .heading, first.level <= 2 {
                    builder.startChapter(first.text)
                } else if toc.isEmpty {
                    builder.startChapter("")
                }
                for block in blocks { builder.add(block.kind, block.text) }
            }
        }

        return BookDocument(title: title, author: author, languageCode: language,
                            chapters: builder.finish(),
                            coverData: try coverData(package, metadata: metadata, manifest: manifest))
    }

    /// Обфускація шрифтів — не DRM; усе інше в encryption.xml читати неможливо.
    private static func checkDRM(_ package: Package) throws {
        if package.entries["META-INF/rights.xml"] != nil { throw BookParseError.drmProtected }
        guard let data = try package.data("META-INF/encryption.xml"),
              let root = SimpleXMLNode.parse(data) else { return }
        let fontAlgorithms = ["http://www.idpf.org/2008/embedding", "http://ns.adobe.com/pdf/enc#RC"]
        let protected = root.descendants("EncryptionMethod").contains { method in
            !fontAlgorithms.contains(method.attribute("Algorithm") ?? "")
        }
        if protected { throw BookParseError.drmProtected }
    }

    private static func tableOfContents(_ package: Package, manifest: [String: ManifestItem],
                                        ncxID: String?) throws -> [String: String] {
        var result: [String: String] = [:]

        if let nav = manifest.values.first(where: { $0.properties.split(separator: " ").contains("nav") }),
           let data = try package.data(nav.path), let html = TextEncodingDetector.decode(data) {
            for link in HTMLTextExtractor.tocLinks(from: html) where !link.title.isEmpty {
                let path = resolve(link.href, base: directory(of: nav.path))
                if result[path] == nil { result[path] = link.title }
            }
        }
        guard result.isEmpty else { return result }

        let ncx = ncxID.flatMap { manifest[$0] }
            ?? manifest.values.first { $0.mediaType == "application/x-dtbncx+xml" }
        if let ncx, let data = try package.data(ncx.path), let root = SimpleXMLNode.parse(data) {
            for point in root.descendants("navPoint") {
                guard let source = point.child("content")?.attribute("src"),
                      let label = point.child("navLabel")?.normalizedText, !label.isEmpty else { continue }
                let path = resolve(source, base: directory(of: ncx.path))
                if result[path] == nil { result[path] = label }
            }
        }
        return result
    }

    private static func coverData(_ package: Package, metadata: SimpleXMLNode?,
                                  manifest: [String: ManifestItem]) throws -> Data? {
        let images = manifest.values.filter { $0.mediaType.hasPrefix("image/") }
        let declaredID = metadata?.descendants("meta")
            .first { $0.attribute("name") == "cover" }?
            .attribute("content")
        let cover = images.first { $0.properties.contains("cover-image") }
            ?? images.first { $0.id == declaredID }
            ?? images.first { $0.id.lowercased().contains("cover") || $0.path.lowercased().contains("cover") }
        guard let cover else { return nil }
        return try package.data(cover.path)
    }

    private static func directory(of path: String) -> String {
        guard let slash = path.lastIndex(of: "/") else { return "" }
        return String(path[..<slash])
    }

    /// Відносне посилання → шлях усередині архіву.
    static func resolve(_ href: String, base: String) -> String {
        let withoutFragment = href.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false)
            .first.map(String.init) ?? href
        let decoded = withoutFragment.removingPercentEncoding ?? withoutFragment
        var components = base.split(separator: "/").map(String.init)
        for part in decoded.split(separator: "/") {
            switch part {
            case ".": continue
            case "..": if !components.isEmpty { components.removeLast() }
            default: components.append(String(part))
            }
        }
        return components.joined(separator: "/")
    }
}
