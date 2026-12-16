import Foundation

/// Одна доріжка (частина) аудіокниги з інтернету.
struct AudioTrack: Codable, Hashable {
    let title: String
    let url: URL
    let seconds: Double
}

/// Аудіокнига, знайдена в інтернеті.
struct AudioBookResult: Identifiable, Hashable {
    enum Source: Hashable {
        /// LibriVox одразу віддає всі доріжки.
        case librivox(tracks: [AudioTrack])
        /// Internet Archive: доріжки завантажуються після вибору.
        case archive(identifier: String)
    }

    let id: String
    let title: String
    let author: String
    let language: String
    let seconds: Double
    let source: Source

    var isLibriVox: Bool {
        if case .librivox = source { return true }
        return false
    }

    var sourceName: String {
        switch source {
        case .librivox: return "LibriVox"
        case .archive: return "Internet Archive"
        }
    }
}

/// Пошук вільних аудіокниг (суспільне надбання) за назвою чи автором.
/// Записи LibriVox зберігаються на Internet Archive, тож обидва джерела безкоштовні й легальні.
enum AudiobookSearch {
    // MARK: - Пошук

    static func search(_ query: String) async throws -> [AudioBookResult] {
        let text = clean(query)
        guard !text.isEmpty else { return [] }

        async let librivox: Result<[AudioBookResult], Error> = attempt { try await libriVox(text) }
        async let archive: Result<[AudioBookResult], Error> = attempt { try await archiveSearch(text) }
        let (first, second) = await (librivox, archive)

        var results = (try? first.get()) ?? []
        let librivoxWorked: Bool
        if case .success = first { librivoxWorked = true } else { librivoxWorked = false }
        for item in (try? second.get()) ?? [] {
            // Записи LibriVox вже є в першому списку, зі своїми частинами.
            if librivoxWorked, case .archive(let identifier) = item.source, identifier.lowercased().contains("librivox") {
                continue
            }
            results.append(item)
        }
        if results.isEmpty, case .failure(let error) = first, case .failure = second { throw error }
        return results
    }

    /// Частини аудіокниги з Internet Archive.
    static func tracks(for result: AudioBookResult) async throws -> [AudioTrack] {
        switch result.source {
        case .librivox(let tracks):
            return tracks
        case .archive(let identifier):
            return try await archiveTracks(identifier)
        }
    }

    // MARK: - Вставлене посилання

    /// Що можна зробити з посиланням, яке вставив користувач.
    enum LinkResult {
        /// Пряме аудіо чи сторінка Internet Archive: можна грати в застосунку.
        case playable(title: String, tracks: [AudioTrack])
        /// YouTube, Spotify тощо: відкриваємо у відповідному застосунку.
        case external(URL)
        case unsupported
    }

    /// Адреса, якщо весь текст — це одне http(s)-посилання.
    static func link(in text: String) -> URL? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = trimmed.lowercased()
        guard lower.hasPrefix("http://") || lower.hasPrefix("https://"),
              !trimmed.contains(where: \.isWhitespace),
              let url = secureURL(trimmed), url.host != nil else { return nil }
        return url
    }

    static func resolve(_ url: URL) async throws -> LinkResult {
        let host = (url.host ?? "").lowercased()
        for streaming in ["youtube.com", "youtu.be", "spotify.com", "music.apple.com", "podcasts.apple.com"]
        where host == streaming || host.hasSuffix("." + streaming) {
            return .external(url)
        }
        // Що вміє AVPlayer без перетворень.
        let playable: Set<String> = ["mp3", "m4a", "m4b", "aac", "wav", "flac"]
        if playable.contains(url.pathExtension.lowercased()) {
            let name = url.deletingPathExtension().lastPathComponent.removingPercentEncoding
                ?? url.deletingPathExtension().lastPathComponent
            let title = clean(name).isEmpty ? "Аудіозапис" : clean(name)
            return .playable(title: title, tracks: [AudioTrack(title: title, url: url, seconds: 0)])
        }
        if host == "archive.org" || host.hasSuffix(".archive.org") {
            let parts = url.pathComponents
            if let index = parts.firstIndex(of: "details"), index + 1 < parts.count {
                let identifier = parts[index + 1]
                let tracks = try await archiveTracks(identifier)
                return .playable(title: clean(identifier), tracks: tracks)
            }
        }
        return .unsupported
    }

    /// Прибирає з назви файлу зайве: розширення, підкреслення, дужки.
    static func clean(_ text: String) -> String {
        var result = text.replacingOccurrences(of: "_", with: " ")
        result = result.replacingOccurrences(of: "\\(.*?\\)|\\[.*?\\]", with: " ", options: .regularExpression)
        for ext in [".pdf", ".epub", ".fb2", ".txt"] where result.lowercased().hasSuffix(ext) {
            result.removeLast(ext.count)
        }
        return result.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    // MARK: - LibriVox

    private static func libriVox(_ text: String) async throws -> [AudioBookResult] {
        // Сервер шукає за початком назви, тому пробуємо дедалі коротші початки.
        for title in titleStarts(of: text) {
            let books = try await libriVoxBooks(["title": title])
            if !books.isEmpty { return books }
        }
        // Запит міг бути прізвищем автора.
        if let last = text.split(separator: " ").last {
            return try await libriVoxBooks(["author": String(last)])
        }
        return []
    }

    private static func titleStarts(of text: String) -> [String] {
        let words = text.split(separator: " ").map(String.init)
        var starts = [text]
        if words.count > 3 { starts.append(words.prefix(3).joined(separator: " ")) }
        if words.count > 2 { starts.append(words.prefix(2).joined(separator: " ")) }
        return starts
    }

    private static func libriVoxBooks(_ filter: [String: String]) async throws -> [AudioBookResult] {
        var components = URLComponents()
        components.scheme = "https"
        components.host = "librivox.org"
        components.path = "/api/feed/audiobooks/"
        components.queryItems = filter.map { URLQueryItem(name: $0.key, value: $0.value) } + [
            URLQueryItem(name: "format", value: "json"),
            URLQueryItem(name: "extended", value: "1"),
            URLQueryItem(name: "limit", value: "20"),
        ]
        guard let url = components.url,
              let root = try await json(url) as? [String: Any],
              let books = root["books"] as? [[String: Any]] else { return [] }
        return books.compactMap(libriVoxResult)
    }

    private static func libriVoxResult(_ book: [String: Any]) -> AudioBookResult? {
        guard let id = string(book["id"]), let title = string(book["title"]) else { return nil }
        let sections = (book["sections"] as? [[String: Any]] ?? []).sorted { number($0) < number($1) }
        let tracks: [AudioTrack] = sections.compactMap { section in
            guard let link = string(section["listen_url"]), let url = secureURL(link) else { return nil }
            let name = string(section["title"]) ?? "Частина \(number(section))"
            return AudioTrack(title: name, url: url, seconds: Double(string(section["playtime"]) ?? "") ?? 0)
        }
        guard !tracks.isEmpty else { return nil }
        let authors = (book["authors"] as? [[String: Any]] ?? []).map { author in
            [string(author["first_name"]), string(author["last_name"])].compactMap { $0 }.joined(separator: " ")
        }
        let total = Double(string(book["totaltimesecs"]) ?? "") ?? tracks.reduce(0) { $0 + $1.seconds }
        return AudioBookResult(id: "librivox-\(id)", title: title, author: authors.joined(separator: ", "),
                               language: string(book["language"]) ?? "", seconds: total,
                               source: .librivox(tracks: tracks))
    }

    private static func number(_ section: [String: Any]) -> Int {
        Int(string(section["section_number"]) ?? "") ?? 0
    }

    // MARK: - Internet Archive

    private static func archiveSearch(_ text: String) async throws -> [AudioBookResult] {
        let words = String(text.filter { $0.isLetter || $0.isNumber || $0 == " " })
        guard !words.isEmpty else { return [] }
        var components = URLComponents()
        components.scheme = "https"
        components.host = "archive.org"
        components.path = "/advancedsearch.php"
        components.queryItems = [
            URLQueryItem(name: "q", value: "title:(\(words)) AND mediatype:audio AND collection:audio_bookspoetry"),
            URLQueryItem(name: "fl[]", value: "identifier"),
            URLQueryItem(name: "fl[]", value: "title"),
            URLQueryItem(name: "fl[]", value: "creator"),
            URLQueryItem(name: "rows", value: "15"),
            URLQueryItem(name: "output", value: "json"),
        ]
        guard let url = components.url,
              let root = try await json(url) as? [String: Any],
              let response = root["response"] as? [String: Any],
              let docs = response["docs"] as? [[String: Any]] else { return [] }
        return docs.compactMap { doc in
            guard let identifier = string(doc["identifier"]), let title = string(doc["title"]) else { return nil }
            let creator = string(doc["creator"]) ?? (doc["creator"] as? [String])?.first ?? ""
            return AudioBookResult(id: "archive-\(identifier)", title: title, author: creator, language: "",
                                   seconds: 0, source: .archive(identifier: identifier))
        }
    }

    private static func archiveTracks(_ identifier: String) async throws -> [AudioTrack] {
        guard let encoded = identifier.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
              let url = URL(string: "https://archive.org/metadata/\(encoded)"),
              let root = try await json(url) as? [String: Any],
              let files = root["files"] as? [[String: Any]] else { return [] }

        let audio = files.filter { file in
            let format = (string(file["format"]) ?? "").lowercased()
            return format.contains("mp3") && !format.contains("sample")
        }
        // Той самий запис зазвичай лежить у кількох якостях — беремо одну, найлегшу для потокового відтворення.
        let groups = Dictionary(grouping: audio) { string($0["format"]) ?? "" }
        guard let best = groups.max(by: { quality($0) < quality($1) })?.value else { return [] }

        let sorted = best.sorted {
            (string($0["name"]) ?? "").localizedStandardCompare(string($1["name"]) ?? "") == .orderedAscending
        }
        return sorted.compactMap { file in
            guard let name = string(file["name"]),
                  let path = name.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
                  let link = URL(string: "https://archive.org/download/\(encoded)/\(path)") else { return nil }
            let title = string(file["title"]) ?? (name as NSString).deletingPathExtension
            return AudioTrack(title: title, url: link, seconds: Double(string(file["length"]) ?? "") ?? 0)
        }
    }

    private static func quality(_ group: (key: String, value: [[String: Any]])) -> (Int, Int) {
        let format = group.key
        let rank = format.contains("64") ? 3 : (format.contains("VBR") ? 2 : (format.contains("128") ? 1 : 0))
        return (group.value.count, rank)
    }

    // MARK: - Допоміжне

    private static func attempt<T>(_ work: () async throws -> T) async -> Result<T, Error> {
        do {
            return .success(try await work())
        } catch {
            return .failure(error)
        }
    }

    /// `nil`, коли відповідь не JSON. Мережеві збої та помилки сервера — це виняток.
    private static func json(_ url: URL) async throws -> Any? {
        let request = URLRequest(url: url, timeoutInterval: 20)
        let (data, response) = try await URLSession.shared.data(for: request)
        // LibriVox відповідає 404, коли нічого не знайдено.
        if let http = response as? HTTPURLResponse, http.statusCode >= 500 { throw URLError(.badServerResponse) }
        return try? JSONSerialization.jsonObject(with: data)
    }

    private static func string(_ value: Any?) -> String? {
        if let text = value as? String { return text.isEmpty ? nil : text }
        if let number = value as? NSNumber { return number.stringValue }
        return nil
    }

    private static func secureURL(_ link: String) -> URL? {
        let secure = link.hasPrefix("http://") ? "https://" + String(link.dropFirst(7)) : link
        if let url = URL(string: secure) { return url }
        return secure.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed).flatMap(URL.init(string:))
    }
}
